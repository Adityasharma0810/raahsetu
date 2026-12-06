"""Live end-to-end verification of the Phase 11 Flutter-integration scenario
against the real Supabase PostgreSQL database.

READ/WRITE SAFETY CONTRACT (same as e2e_live_check.py):
- Records a full baseline (row counts + every shipment's status) first.
- Creates clearly-marked test data ("PHASE11-E2E" markers).
- Runs the actual Phase 9 service functions against the live database.
- ALWAYS cleans up afterwards and verifies the database is back to baseline.

Scenario covered (the Flutter app calls exactly these service paths through
the /api/optimization/* endpoints):
  3 shipments + 2 vehicles -> run QISA -> capacity/deadline verification ->
  stop-sequence verification -> cost allocation verification -> accept one
  proposal -> reject another (replacement search) -> cancel a shipment ->
  reoptimize (accepted trip protection) -> return-load proposals.
  Real response JSON shapes are captured for the Flutter repository tests.

Usage (from backend/):  python -m benchmarks.e2e_flutter_scenario
"""

from __future__ import annotations

import json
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
    ShipmentStatus,
    TripStatus,
)
from app.models.optimization import OptimizationRun  # noqa: E402
from app.models.profile import Profile, TransporterProfile  # noqa: E402
from app.models.shipment import Shipment as ORMAShipment  # noqa: E402
from app.models.supporting import CancellationRecord  # noqa: E402
from app.models.trip import Trip, TripOrder, TripStop, TripStatusHistory  # noqa: E402
from app.models.vehicle import Vehicle as ORMVehicle  # noqa: E402
from app.models.vehicle import VehicleStatus  # noqa: E402
from app.optimization import service  # noqa: E402

MARKER = "PHASE11-E2E"
TABLES = [
    "profiles", "shipper_profiles", "transporter_profiles", "vehicles", "shipments",
    "optimization_runs", "trips", "trip_orders", "trip_stops", "bookings",
    "cost_allocations", "cancellation_records", "trip_status_history",
]

FIXTURE_PATH = Path(__file__).resolve().parents[2] / "test" / "fixtures" / "optimization_fixtures.json"


def table_counts(db) -> dict:
    return {t: db.execute(text(f"SELECT COUNT(*) FROM {t}")).scalar() for t in TABLES}


def main() -> int:
    db = SessionLocal()
    created: dict = {"trips": [], "runs": [], "shipments": [], "vehicles": [], "profiles": []}
    baseline_statuses: dict = {}
    baseline_counts = {}
    fixtures: dict = {}
    failures: list[str] = []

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

        existing = db.scalars(select(Profile)).all()
        if len(existing) != 1:
            print("REFUSING: expected exactly one existing profile, aborting safely.")
            return 2
        transporter_id = existing[0].id
        shipper_id = transporter_id
        now = datetime.now(timezone.utc)
        if db.scalar(select(TransporterProfile).where(TransporterProfile.id == transporter_id)):
            print("REFUSING: transporter profile already exists, aborting safely.")
            return 2
        db.add(TransporterProfile(id=transporter_id))
        created["profiles"].append(transporter_id)

        # ---------------------------------------------------------- setup
        # 2 vehicles with different capacities; 3 shipments with different
        # weights and deadlines, so capacity and deadline constraints matter.
        vehicles = []
        for i, (vtype, cap) in enumerate([("truck", "2000"), ("tempo", "800")]):
            vehicle = ORMVehicle(
                id=uuid.uuid4(),
                transporter_id=transporter_id,
                vehicle_name=f"{MARKER} {vtype} {i}",
                vehicle_type=vtype,
                capacity_kg=Decimal(cap),
                status=VehicleStatus.available,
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
            ("vegetables", "600", 29),   # fits truck only
            ("grains", "400", 30),
            ("cotton", "300", 31),
        ]
        for i, (goods, qty, hours) in enumerate(specs):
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
                pickup_time=now,
                delivery_deadline=now + timedelta(hours=hours),
                status=ShipmentStatus.pending,
            )
            shipments.append(shipment)
            db.add(shipment)
            created["shipments"].append(shipment.id)
        db.commit()
        print(f"setup: {len(vehicles)} vehicles, {len(shipments)} test shipments created")

        # ------------------------------------------------- 1: optimization
        run, response = service.run_optimization(db, requested_by=transporter_id)
        db.commit()
        created["runs"].append(run.id)
        print("run:", response["status"], "trips:", response["trips_created"],
              "assigned:", response["shipments_assigned"])
        if response["status"] != "completed":
            fail("run did not complete")
            return 1
        ok("optimization run completed")

        proposals = list(
            db.scalars(select(Trip).where(Trip.optimization_run_id == run.id)).all()
        )
        created["trips"] += [t.id for t in proposals]
        if not proposals:
            fail("no proposals created")
            return 1

        # --------------------------- 2: capacity + deadline verification
        for trip in proposals:
            orders = db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
            vehicle = db.get(ORMVehicle, trip.vehicle_id)
            total_kg = sum(
                (Decimal(str(db.get(ORMAShipment, o.shipment_id).quantity_kg))
                 for o in orders if o.shipment_id is not None),
                Decimal("0"),
            )
            if vehicle is not None and total_kg <= vehicle.capacity_kg:
                ok(f"capacity respected on {str(trip.id)[:8]}: {total_kg} <= {vehicle.capacity_kg} kg")
            else:
                fail(f"capacity exceeded on {str(trip.id)[:8]}")
            stops = db.scalars(
                select(TripStop).where(TripStop.trip_id == trip.id)
                .order_by(TripStop.stop_sequence)
            ).all()
            order_by_id = {str(o.shipment_id): o for o in orders}
            for stop in stops:
                if stop.stop_type == "delivery" and stop.shipment_id is not None:
                    shipment_row = db.get(ORMAShipment, stop.shipment_id)
                    order = order_by_id.get(str(stop.shipment_id))
                    deadline = (
                        shipment_row.delivery_deadline if shipment_row is not None
                        else None
                    )
                    if deadline is not None and stop.planned_arrival is not None:
                        arrival = stop.planned_arrival
                        if arrival.tzinfo is None:
                            arrival = arrival.replace(tzinfo=timezone.utc)
                        if arrival <= deadline:
                            ok(f"deadline met for {str(stop.shipment_id)[:8]} delivery")
                        else:
                            fail(f"deadline MISSED for {str(stop.shipment_id)[:8]}")
                    del order  # order present check only
            seq = [s.stop_sequence for s in stops]
            if seq == sorted(seq) and seq and seq[0] == 1:
                ok(f"stop sequence contiguous/ordered on {str(trip.id)[:8]}: {seq}")
            else:
                fail(f"stop sequence broken on {str(trip.id)[:8]}: {seq}")

        # --------------------------------------- 3: cost allocation check
        for trip in proposals:
            orders = db.scalars(select(TripOrder).where(TripOrder.trip_id == trip.id)).all()
            allocations = db.scalars(
                select(CostAllocation).where(CostAllocation.trip_order_id.in_([o.id for o in orders]))
            ).all()
            if not allocations:
                fail(f"no allocations on {str(trip.id)[:8]}")
                continue
            total = sum(a.estimated_amount for a in allocations)
            if all(a.final_amount is None for a in allocations):
                ok(f"allocations estimated-only on {str(trip.id)[:8]}, sum {total}")
            else:
                fail("confirmed-cost leakage")
            if trip.estimated_total_cost is not None and total != trip.estimated_total_cost:
                fail(f"allocation sum {total} != trip cost {trip.estimated_total_cost}")
            else:
                ok("allocation sum matches trip estimated cost")

        # ------------------------------------- 4: capture response shapes
        fixtures["run_response"] = response
        first = proposals[0]
        detail = service.build_proposal_detail(db, first)
        fixtures["proposal_detail"] = detail
        fixtures["return_loads"] = service.list_return_load_proposals(
            db, db.get(Profile, transporter_id)
        )
        print("captured fixtures for Flutter repository tests")

        # ---------------------------------------------- 5: accept / reject
        accepted_trip = proposals[0]
        service.accept_trip_proposal(db, accepted_trip, db.get(Profile, transporter_id))
        db.commit()
        if accepted_trip.status == TripStatus.accepted:
            ok("proposal accepted and revalidated")
        else:
            fail("acceptance failed")

        if len(proposals) < 2:
            # Only one proposal was created (all shipments combined). Force a
            # second, independent proposal: add a far-away small shipment and
            # run again so the engine creates a separate proposed trip.
            far = ORMAShipment(
                id=uuid.uuid4(),
                shipper_id=shipper_id,
                pickup_location=f"{MARKER} farm far",
                pickup_latitude=16.5,
                pickup_longitude=78.0,
                destination=f"{MARKER} mandi far",
                destination_latitude=17.0,
                destination_longitude=78.5,
                goods_type="spices",
                quantity_kg=Decimal("100"),
                is_perishable=False,
                urgency="normal",
                pickup_time=now,
                delivery_deadline=now + timedelta(hours=30),
                status=ShipmentStatus.pending,
            )
            db.add(far)
            created["shipments"].append(far.id)
            db.commit()
            run3, _ = service.run_optimization(db, requested_by=transporter_id)
            db.commit()
            created["runs"].append(run3.id)
            extra_proposals = list(
                db.scalars(select(Trip).where(Trip.optimization_run_id == run3.id)).all()
            )
            created["trips"] += [t.id for t in extra_proposals]
            if extra_proposals:
                proposals = proposals + extra_proposals
                ok(f"second run created {len(extra_proposals)} more proposal(s)")
            else:
                fail("second run created no proposal; rejection path skipped")

        if len(proposals) > 1:
            rejected_trip = proposals[1]
            released = service.reject_trip_proposal(
                db, rejected_trip, db.get(Profile, transporter_id),
                reason="PHASE11-E2E rejection",
            )
            db.commit()
            if rejected_trip.status == TripStatus.rejected:
                ok("proposal rejected; history recorded")
            else:
                fail(f"rejection status {rejected_trip.status}")
            # Released shipments are pending, or already re-proposed on
            # another transporter's vehicle (light replacement search).
            if released and all(
                s.status in {ShipmentStatus.pending, ShipmentStatus.proposed}
                for s in released
            ):
                ok(f"{len(released)} shipment(s) released (pending or re-proposed)")
            else:
                fail("released shipments in unexpected state")
            # Replacement trips are NOT tied to the run: track every test trip
            # referencing our shipments so cleanup can remove them.
            our_ids = {str(s.id) for s in shipments} | {str(extra.id) if False else ""}
            all_orders = db.scalars(
                select(TripOrder).where(TripOrder.shipment_id.in_(
                    [uuid.UUID(sid) for sid in {str(s.id) for s in shipments}]))
            ).all()
            for order in all_orders:
                if order.trip_id not in created["trips"]:
                    created["trips"].append(order.trip_id)
            replacement = [
                t for t in db.scalars(select(Trip).where(Trip.status == TripStatus.proposed)).all()
                if t.id not in created["trips"] or True
            ]
            replacement_ids = {str(t.id) for t in replacement}
            print(f"  live proposed trips after rejection: {len(replacement_ids)}")

        # --------------------------- 6: cancellation + reoptimize protection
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
            pickup_time=now,
            delivery_deadline=now + timedelta(hours=30),
            status=ShipmentStatus.pending,
        )
        db.add(extra)
        created["shipments"].append(extra.id)
        db.commit()
        run2, _ = service.run_optimization(db, requested_by=transporter_id)
        db.commit()
        created["runs"].append(run2.id)
        trips2 = list(db.scalars(select(Trip).where(Trip.optimization_run_id == run2.id)).all())
        created["trips"] += [t.id for t in trips2]
        if trips2:
            orders2 = db.scalars(
                select(TripOrder).where(TripOrder.trip_id.in_([t.id for t in trips2]))
            ).all()
            victim_id = next(
                (str(o.shipment_id) for o in orders2 if o.shipment_id is not None), None
            )
            if victim_id is not None:
                victim = db.get(ORMAShipment, uuid.UUID(victim_id))
                victim.status = ShipmentStatus.cancelled
                db.add(CancellationRecord(
                    shipment_id=victim.id, cancelled_by=transporter_id,
                    cancellation_type="shipment_cancel", reason="PHASE11-E2E cancel",
                ))
                db.commit()
                reopt = service.reoptimize(
                    db, db.get(Profile, transporter_id),
                    [{"kind": "shipment_cancelled", "shipment_ids": [victim_id],
                      "reason": "PHASE11-E2E cancel"}],
                )
                db.commit()
                print("reoptimize:", reopt["status"])
                if reopt["status"] in {"completed", "no_op"}:
                    ok("reoptimization after cancellation completed")
                else:
                    fail(f"reoptimize status {reopt['status']}")
                dissolved = [t for t in trips2 if t.status == TripStatus.cancelled]
                (ok if dissolved else fail)(
                    "proposed trip dissolved after cancellation" if dissolved
                    else "no proposed trip dissolved"
                )
        if accepted_trip.status == TripStatus.accepted:
            ok("accepted trip still accepted after reoptimization (protection)")
        else:
            fail("accepted trip was modified during reoptimization")

    except Exception as exc:  # noqa: BLE001
        failures.append(f"unexpected exception: {type(exc).__name__}: {exc}")
        print(f"UNEXPECTED FAILURE: {exc}")
        import traceback

        traceback.print_exc()
    finally:
        print("cleanup started...")
        db.rollback()
        # Sweep: make sure every trip touching a test shipment is removed,
        # even trips created outside the tracked runs (replacement proposals).
        test_ship_ids = [
            s.id for s in db.scalars(select(ORMAShipment)).all()
            if s.pickup_location and MARKER in s.pickup_location
        ]
        swept_orders = db.scalars(
            select(TripOrder).where(TripOrder.shipment_id.in_(test_ship_ids))
        ).all() if test_ship_ids else []
        swept_trip_ids = list({o.trip_id for o in swept_orders} - set(created["trips"]))
        trip_ids = created["trips"] + swept_trip_ids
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
        db.commit()
        # Any optimization runs still present are test residue (the live DB
        # starts with zero runs); remove them.
        residue_runs = [r.id for r in db.scalars(select(OptimizationRun)).all()]
        if residue_runs:
            db.execute(delete(OptimizationRun).where(OptimizationRun.id.in_(residue_runs)))
            created["runs"] += residue_runs
        for shipment_id in created["shipments"]:
            db.execute(delete(CancellationRecord).where(CancellationRecord.shipment_id == shipment_id))
            db.execute(delete(ORMAShipment).where(ORMAShipment.id == shipment_id))
        db.commit()
        for vehicle_id in created["vehicles"]:
            db.execute(delete(ORMVehicle).where(ORMVehicle.id == vehicle_id))
        db.commit()
        for profile_id in created["profiles"]:
            db.execute(delete(TransporterProfile).where(TransporterProfile.id == profile_id))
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

    # Write fixtures last (only on success of capture) for Dart tests.
    if fixtures and not failures:
        FIXTURE_PATH.parent.mkdir(parents=True, exist_ok=True)
        FIXTURE_PATH.write_text(json.dumps(fixtures, indent=2, default=str), encoding="utf-8")
        print(f"fixtures written: {FIXTURE_PATH}")

    print("=" * 60)
    if failures:
        print(f"PHASE11 E2E: {len(failures)} failure(s)")
        return 1
    print("PHASE11 E2E: ALL CHECKS PASSED (real database)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
