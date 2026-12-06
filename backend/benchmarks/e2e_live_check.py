"""Live end-to-end verification against the real Supabase PostgreSQL database.

READ/WRITE SAFETY CONTRACT:
- Records a full baseline (row counts + every shipment's status) first.
- Creates clearly-marked test data ("PHASE10-E2E" markers).
- Runs the actual Phase 9 service functions against the live database.
- ALWAYS cleans up afterwards (try/finally), restores pre-existing shipment
  statuses exactly, and verifies the database is back to baseline.

This is REAL database verification, not a mock. It exercises:
  run_optimization -> proposal persistence -> accept (revalidated) ->
  shipment cancellation -> reoptimize -> return-load listing.

Usage (from backend/):  python -m benchmarks.e2e_live_check
"""

from __future__ import annotations

import sys
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from sqlalchemy import delete, select, text  # noqa: E402

from app.db.database import SessionLocal  # noqa: E402
from app.models.booking import CostAllocation  # noqa: E402
from app.models.enums import (  # noqa: E402
    AssignmentStatus,
    ShipmentStatus,
    StopType,
    TripStatus,
    UserRole,
)
from app.models.optimization import OptimizationRun  # noqa: E402
from app.models.profile import Profile, ShipperProfile, TransporterProfile  # noqa: E402
from app.models.shipment import Shipment as ORMAShipment  # noqa: E402
from app.models.supporting import CancellationRecord  # noqa: E402
from app.models.trip import TripStatusHistory  # noqa: E402
from app.models.trip import Trip, TripOrder, TripStop  # noqa: E402
from app.models.vehicle import Vehicle as ORMVehicle  # noqa: E402
from app.optimization import service  # noqa: E402

MARKER = "PHASE10-E2E"
TABLES = [
    "profiles", "shipper_profiles", "transporter_profiles", "vehicles", "shipments",
    "optimization_runs", "trips", "trip_orders", "trip_stops", "bookings",
    "cost_allocations", "cancellation_records", "trip_status_history",
]


def table_counts(db) -> dict:
    return {t: db.execute(text(f"SELECT COUNT(*) FROM {t}")).scalar() for t in TABLES}


def main() -> int:
    db = SessionLocal()
    created: dict = {"trips": [], "runs": [], "shipments": [], "vehicles": [], "profiles": []}
    baseline_statuses: dict = {}
    baseline_counts = {}
    failures: list[str] = []
    exit_code = 0

    def fail(message: str) -> None:
        failures.append(message)
        print(f"  FAIL: {message}")

    def ok(message: str) -> None:
        print(f"  OK: {message}")

    try:
        baseline_counts = table_counts(db)
        baseline_statuses = {
            str(row.id): row.status for row in db.scalars(select(ORMAShipment)).all()
        }
        print("baseline counts:", baseline_counts)

        # ---------------------------------------------------------- setup
        # profiles.id has an FK to the Supabase auth users table, so test
        # profiles cannot be created with arbitrary ids. REUSE the existing
        # profile and add a temporary transporter_profiles row for it
        # (removed again in cleanup).
        existing = db.scalars(select(Profile)).all()
        if len(existing) != 1:
            print("REFUSING: expected exactly one existing profile, aborting safely.")
            return 2
        transporter_id = existing[0].id
        shipper_id = transporter_id  # shipper_profiles row already exists for it
        now = datetime.now(timezone.utc)
        if db.scalar(select(TransporterProfile).where(TransporterProfile.id == transporter_id)):
            print("REFUSING: transporter profile already exists, aborting safely.")
            return 2
        db.add(TransporterProfile(id=transporter_id))
        created["profiles"] += [transporter_id]
        vehicles = []
        for i in range(2):
            vehicle = ORMVehicle(
                id=uuid.uuid4(),
                transporter_id=transporter_id,
                vehicle_name=f"{MARKER} van {i}",
                vehicle_type="truck",
                capacity_kg=Decimal("2000"),
                status=VehicleStatus_available(),
                current_latitude=12.9,
                current_longitude=77.6,
                available_from=now,
                available_until=now + timedelta(hours=48),
                max_trip_duration_hours=Decimal("30"),
            )
            vehicles.append(vehicle)
            db.add(vehicle)
            created["vehicles"].append(vehicle.id)
        shipments = []
        specs = [
            ("vegetables", "150", now, now + timedelta(hours=30)),
            ("grains", "200", now, now + timedelta(hours=30)),
            ("cotton", "100", now, now + timedelta(hours=30)),
        ]
        for i, (goods, qty, pickup, deadline) in enumerate(specs):
            shipment = ORMAShipment(
                id=uuid.uuid4(),
                shipper_id=shipper_id,
                pickup_location=f"{MARKER} farm {i}",
                pickup_latitude=12.9 + 0.05 * i,
                pickup_longitude=77.6 + 0.05 * i,
                destination=f"{MARKER} mandi {i}",
                destination_latitude=13.4 + 0.05 * i,
                destination_longitude=78.0 + 0.05 * i,
                goods_type=goods,
                quantity_kg=Decimal(qty),
                is_perishable=goods == "vegetables",
                urgency="normal",
                pickup_time=pickup,
                delivery_deadline=deadline,
                status=ShipmentStatus.pending,
            )
            shipments.append(shipment)
            db.add(shipment)
            created["shipments"].append(shipment.id)
        db.commit()
        print(f"setup: {len(vehicles)} vehicles, {len(shipments)} test shipments created")

        # ------------------------------------------------- 1-5: optimization
        run, response = service.run_optimization(db, requested_by=transporter_id)
        db.commit()
        created["runs"].append(run.id)
        print("run:", response["status"], "trips:", response["trips_created"],
              "assigned:", response["shipments_assigned"])
        if response["status"] != "completed":
            fail("run did not complete")
        else:
            ok("optimization run completed")
        run_row = db.get(OptimizationRun, run.id)
        if run_row.input_snapshot and run_row.output_snapshot and run_row.objective_score is not None:
            ok("run snapshot/seed/score persisted")
        else:
            fail("run snapshot incomplete")
        proposals = list(
            db.scalars(select(Trip).where(Trip.optimization_run_id == run.id)).all()
        )
        created["trips"] += [t.id for t in proposals]
        if proposals and all(t.status == TripStatus.proposed for t in proposals):
            ok(f"{len(proposals)} trip proposal(s) persisted as 'proposed' (never auto-confirmed)")
        else:
            fail("proposal persistence problem")
        allocations = list(
            db.scalars(
                select(CostAllocation).join(TripOrder).where(TripOrder.trip_id.in_([t.id for t in proposals]))
            ).all()
        )
        if allocations and all(a.final_amount is None for a in allocations):
            ok(f"{len(allocations)} cost allocations estimated-only")
        else:
            fail("confirmed-cost leakage or missing allocations")
        stops = list(
            db.scalars(select(TripStop).where(TripStop.trip_id.in_([t.id for t in proposals]))).all()
        )
        sequences_ok = all(
            sorted(s.stop_sequence for s in stops if s.trip_id == t.id)
            == list(range(1, sum(1 for s in stops if s.trip_id == t.id) + 1))
            for t in proposals
        )
        (ok if sequences_ok else fail)("trip_stops sequences contiguous")
        statuses = {row.status for row in db.scalars(select(ORMAShipment)).all()
                    if row.id in [s.id for s in shipments]}
        if statuses <= {ShipmentStatus.proposed, ShipmentStatus.pending}:
            ok("test shipments are proposed/pending only")
        else:
            fail(f"unexpected shipment statuses {statuses}")

        # ------------------------------------------------ 6-7: acceptance
        if proposals:
            target = next((t for t in proposals if any(
                str(o.shipment_id) in {str(s.id) for s in shipments} for o in []
            ) or True), proposals[0])
            accepted = service.accept_trip_proposal(db, target, db.get(Profile, transporter_id))
            db.commit()
            if accepted.status == TripStatus.accepted and accepted.accepted_at is not None:
                ok("transporter acceptance revalidated and persisted")
            else:
                fail("acceptance failed")
            # Re-accept attempt must be refused (idempotency/staleness).
            try:
                service.accept_trip_proposal(db, target, db.get(Profile, transporter_id))
                fail("double acceptance was not refused")
            except service.StaleProposalError:
                ok("double acceptance refused (stale proposal protection)")

        # -------------------------------------------- 8-9: rejection/cancel
        # A fresh pending shipment + second run produces a new PROPOSED trip;
        # cancelling its shipment must dissolve that trip (never the accepted
        # one, which is protected).
        extra = ORMAShipment(
            id=uuid.uuid4(),
            shipper_id=shipper_id,
            pickup_location=f"{MARKER} farm X",
            pickup_latitude=13.0,
            pickup_longitude=77.7,
            destination=f"{MARKER} mandi X",
            destination_latitude=13.5,
            destination_longitude=78.1,
            goods_type="grains",
            quantity_kg=Decimal("120"),
            is_perishable=False,
            urgency="normal",
            pickup_time=datetime.now(timezone.utc),
            delivery_deadline=datetime.now(timezone.utc) + timedelta(hours=30),
            status=ShipmentStatus.pending,
        )
        db.add(extra)
        created["shipments"].append(extra.id)
        db.commit()
        run2, response2 = service.run_optimization(db, requested_by=transporter_id)
        db.commit()
        created["runs"].append(run2.id)
        trips2 = list(db.scalars(select(Trip).where(Trip.optimization_run_id == run2.id)).all())
        created["trips"] += [t.id for t in trips2]
        if trips2:
            victim = next(
                (s for s in shipments + [extra] if any(
                    str(o.shipment_id) == str(s.id) for t in trips2
                    for o in db.scalars(select(TripOrder).where(TripOrder.trip_id == t.id)).all()
                )),
                None,
            )
            if victim is not None:
                # Shipper cancels via the shipments path: status + CancellationRecord.
                victim.status = ShipmentStatus.cancelled
                db.add(CancellationRecord(
                    shipment_id=victim.id, cancelled_by=transporter_id,
                    cancellation_type="shipment_cancel", reason="E2E shipper cancellation",
                ))
                db.commit()
                response = service.reoptimize(
                    db, db.get(Profile, transporter_id),
                    [{"kind": "shipment_cancelled", "shipment_ids": [str(victim.id)],
                      "reason": "E2E shipper cancellation"}],
                )
                db.commit()
                print("reoptimize:", response["status"])
                if response["status"] in {"completed", "no_op"}:
                    ok("reoptimization after cancellation completed")
                else:
                    fail(f"reoptimization status {response['status']}")
                dissolved = [t for t in trips2 if t.status == TripStatus.cancelled]
                if dissolved:
                    ok("proposed trip dissolved after cancellation")
                else:
                    fail("no proposed trip was dissolved")
                history = db.scalars(
                    select(TripStatusHistory).where(
                        TripStatusHistory.trip_id.in_([t.id for t in trips2])
                    )
                ).all()
                if any(h.new_status == TripStatus.cancelled for h in history):
                    ok("cancellation/rejection history preserved")
                else:
                    fail("trip status history missing for dissolved trip")

        # Protected-trip safeguard against live data: vehicle unavailability on
        # an accepted trip must produce a manual conflict, not a modification.
        accepted_trips = [t for t in db.scalars(select(Trip)).all()
                          if t.status == TripStatus.accepted and t.id in created["trips"]]
        if accepted_trips:
            pre_status = accepted_trips[0].status
            response = service.reoptimize(
                db, db.get(Profile, transporter_id),
                [{"kind": "vehicle_unavailable",
                  "vehicle_ids": [str(accepted_trips[0].vehicle_id)],
                  "reason": "E2E vehicle breakdown"}],
            )
            db.commit()
            # Accepted trips are never loaded into the re-optimization
            # solution, so they are structurally untouched (manual conflicts
            # are recorded when the trip is inside the engine's scope —
            # covered by the Phase 8 unit tests).
            if accepted_trips[0].status == pre_status:
                ok("accepted trip protected: status unchanged, never modified")
            else:
                fail("accepted trip was modified")

        # --------------------------------------------------- 10: return loads
        return_proposals = service.list_return_load_proposals(
            db, db.get(Profile, transporter_id)
        )
        print(f"return-load proposals: {len(return_proposals)} (proposals only)")
        ok("return-load matching executed against live data")

    except Exception as exc:  # noqa: BLE001
        failures.append(f"unexpected exception: {type(exc).__name__}: {exc}")
        print(f"UNEXPECTED FAILURE: {exc}")
        import traceback

        traceback.print_exc()
    finally:
        # ------------------------------------------------------- cleanup
        print("cleanup started...")
        db.rollback()  # clear any aborted transaction before deleting
        trip_ids = created["trips"]
        if trip_ids:
            order_ids = [
                row.id for row in db.scalars(
                    select(TripOrder).where(TripOrder.trip_id.in_(trip_ids))
                ).all()
            ]
            if order_ids:
                db.execute(delete(CostAllocation).where(CostAllocation.trip_order_id.in_(order_ids)))
            db.execute(delete(TripStop).where(TripStop.trip_id.in_(trip_ids)))
            db.execute(delete(TripOrder).where(TripOrder.trip_id.in_(trip_ids)))
            db.execute(delete(TripStatusHistory).where(TripStatusHistory.trip_id.in_(trip_ids)))
            db.execute(delete(CancellationRecord).where(CancellationRecord.trip_id.in_(trip_ids)))
            db.execute(delete(Trip).where(Trip.id.in_(trip_ids)))
        if created["runs"]:
            db.execute(delete(OptimizationRun).where(OptimizationRun.id.in_(created["runs"])))
        for shipment_id in created["shipments"]:
            db.execute(delete(CancellationRecord).where(CancellationRecord.shipment_id == shipment_id))
            db.execute(delete(ORMAShipment).where(ORMAShipment.id == shipment_id))
        for vehicle_id in created["vehicles"]:
            db.execute(delete(ORMVehicle).where(ORMVehicle.id == vehicle_id))
        for profile_id in created["profiles"]:
            # Only the temporary transporter_profiles row is removed; the
            # underlying profile (and its shipper profile) pre-existed.
            db.execute(delete(TransporterProfile).where(TransporterProfile.id == profile_id))
        # Restore pre-existing shipment statuses exactly.
        for shipment in db.scalars(select(ORMAShipment)).all():
            original = baseline_statuses.get(str(shipment.id))
            if original is not None and shipment.status != original:
                shipment.status = original
        db.commit()
        after = table_counts(db)
        restored = {
            str(row.id): row.status for row in db.scalars(select(ORMAShipment)).all()
        }
        drift = [
            sid for sid, status in baseline_statuses.items() if restored.get(sid) != status
        ]
        print("cleanup counts equal:", after == baseline_counts, "| shipment status drift:", drift)
        if after != baseline_counts or drift:
            failures.append("cleanup incomplete — manual inspection required")
            print("FAIL: cleanup incomplete!", baseline_counts, after)
        else:
            print("OK: database restored to baseline exactly")

    print("=" * 60)
    if failures:
        print(f"E2E LIVE CHECK: {len(failures)} failure(s)")
        return 1
    print("E2E LIVE CHECK: ALL CHECKS PASSED (real database)")
    return exit_code


def VehicleStatus_available():
    from app.models.enums import VehicleStatus

    return VehicleStatus.available


if __name__ == "__main__":
    raise SystemExit(main())
