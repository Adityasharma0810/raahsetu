"""Integration tests for the optimization API (Phase 9).

Uses the FakeSession infrastructure: no real database, but full HTTP +
service-layer behavior including locking queries, status rechecks, rollback
and concurrency responses.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from decimal import Decimal
from uuid import UUID, uuid4

import pytest
from sqlalchemy.exc import IntegrityError

from app.models.enums import ShipmentStatus, StopType, TripStatus, UserRole
from app.models.optimization import OptimizationRun
from app.models.trip import Trip, TripOrder, TripStop
from fakes import profile as make_profile_row
from fakes import shipment as make_shipment_row
from fakes import trip as make_trip_row
from fakes import trip_order as make_trip_order_row
from fakes import trip_stop as make_trip_stop_row
from fakes import vehicle as make_vehicle_row

OPTIMIZATION_RUNS_URL = "/api/optimization/runs"


def auth_headers(user_id: UUID) -> dict:
    return {"X-Dev-User-Id": str(user_id)}


def world(db_session, *, n_shipments=2, transporter_id=None):
    transporter = make_profile_row(UserRole.transporter, transporter_id or uuid4())
    db_session.set_get(type(transporter), transporter.id, transporter)
    vehicle_rows = []
    from fakes import vehicle as make_vehicle_row_  # local alias

    vehicle_rows.append(make_vehicle_row_(transporter.id))
    shipment_rows = [make_shipment_row(transporter.id) for _ in range(n_shipments)]
    db_session.set_scalars("vehicles", vehicle_rows)
    db_session.set_scalars("shipments", shipment_rows)
    return transporter, vehicle_rows, shipment_rows


class TestOptimizationRun:
    def test_successful_run_creates_proposals(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = world(db_session)
        response = client.post(OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(transporter.id))
        assert response.status_code == 201, response.text
        body = response.json()
        assert body["status"] == "completed"
        assert body["algorithm_name"] == "quantum_inspired_simulated_annealing"
        assert body["trips_created"] >= 1
        assert body["shipments_assigned"] >= 1
        # Persistence: run + trip + orders + stops + allocations, all proposed.
        added_types = [type(row).__name__ for row in db_session.added]
        assert "OptimizationRun" in added_types
        assert "Trip" in added_types
        assert "TripOrder" in added_types
        assert "TripStop" in added_types
        assert "CostAllocation" in added_types
        run_row = next(row for row in db_session.added if isinstance(row, OptimizationRun))
        assert run_row.status == "completed"
        assert run_row.algorithm_version == "qisa-1.0.0"
        assert run_row.execution_time_ms is not None
        assert run_row.input_snapshot is not None
        assert "seed" in run_row.input_snapshot["config"]["annealing"]
        trip_row = next(row for row in db_session.added if isinstance(row, Trip))
        assert trip_row.status == TripStatus.proposed
        assert trip_row.optimization_run_id == run_row.id
        # Shipments flipped to proposed, never booked/confirmed.
        assert all(row.status == ShipmentStatus.proposed for row in shipments)
        # Estimated vs confirmed: allocations carry estimated only.
        allocations = [row for row in db_session.added if type(row).__name__ == "CostAllocation"]
        assert allocations
        assert all(row.final_amount is None for row in allocations)
        assert all(row.allocation_method == "quantity_distance" for row in allocations)

    def test_unassigned_shipments_reported_with_reasons(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        # Deadline 30 minutes out: infeasible for any vehicle -> unassigned.
        tight = make_shipment_row(transporter.id)
        tight.delivery_deadline = datetime.now(timezone.utc) + timedelta(minutes=30)
        db_session.set_scalars("vehicles", [make_vehicle_row(transporter.id)])
        db_session.set_scalars("shipments", [tight])
        response = client.post(OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(transporter.id))
        assert response.status_code == 201
        body = response.json()
        assert body["shipments_unassigned"] == 1
        assert body["unassigned_reasons"], "every unassigned shipment needs a reason"

    def test_run_with_no_shipments(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        db_session.set_scalars("vehicles", [make_vehicle_row(transporter.id)])
        db_session.set_scalars("shipments", [])
        response = client.post(OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(transporter.id))
        assert response.status_code == 201
        assert response.json()["trips_created"] == 0

    def test_shipper_cannot_start_run(self, client, db_session, enable_dev_auth):
        shipper = make_profile_row(UserRole.shipper, uuid4())
        db_session.set_get(type(shipper), shipper.id, shipper)
        response = client.post(OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(shipper.id))
        assert response.status_code == 403

    def test_unauthenticated_rejected(self, client, db_session):
        response = client.post(OPTIMIZATION_RUNS_URL, json={})
        assert response.status_code == 401

    def test_preview_returns_routes_and_costs_without_changing_shipments(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = world(db_session)
        response = client.post("/api/optimization/preview", headers=auth_headers(transporter.id), json={
            "shipment_ids": [str(row.id) for row in shipments],
            "vehicle_ids": [str(row.id) for row in vehicles],
        })
        assert response.status_code == 200, response.text
        result = response.json()
        assert result["shipments_assigned"] == len(shipments)
        assert result["trips"][0]["cost"]["reconciles"]
        assert result["trips"][0]["stops"]
        assert all(row.status == ShipmentStatus.pending for row in shipments)
        assert not any(isinstance(row, OptimizationRun) for row in db_session.added)

    def test_seed_override_respected(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = world(db_session)
        response = client.post(
            OPTIMIZATION_RUNS_URL, json={"seed": 1234}, headers=auth_headers(transporter.id)
        )
        assert response.status_code == 201
        run_row = next(row for row in db_session.added if isinstance(row, OptimizationRun))
        assert run_row.input_snapshot["config"]["annealing"]["seed"] == 1234

    def test_deterministic_results_same_seed(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = world(db_session)
        first = client.post(
            OPTIMIZATION_RUNS_URL, json={"seed": 7}, headers=auth_headers(transporter.id)
        ).json()
        # Reset the fake rows: a real database re-SELECTs fresh pending rows.
        for row in shipments:
            row.status = ShipmentStatus.pending
        second = client.post(
            OPTIMIZATION_RUNS_URL, json={"seed": 7}, headers=auth_headers(transporter.id)
        ).json()
        assert first["objective_score"] == second["objective_score"]


class TestConcurrency:
    def test_advisory_lock_contention_returns_409(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = world(db_session)
        db_session.set_execute_result(False)  # pg_try_advisory_xact_lock -> false
        response = client.post(OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(transporter.id))
        assert response.status_code == 409
        assert "in progress" in response.json()["detail"]

    def test_integrity_error_maps_to_409_and_rolls_back(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = world(db_session)
        db_session.fail_commit(IntegrityError("dup", {}, Exception()))
        response = client.post(OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(transporter.id))
        assert response.status_code == 409
        assert db_session.rollbacks >= 1

    def test_status_recheck_excludes_stale_shipment(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = world(db_session)
        # Shipment no longer pending at lock time: the in-transaction recheck
        # excludes it from the run entirely and never touches its status.
        shipments[0].status = ShipmentStatus.booked
        response = client.post(OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(transporter.id))
        assert response.status_code == 201
        body = response.json()
        assert body["shipments_assigned"] <= 1
        assert shipments[0].status == ShipmentStatus.booked  # untouched

    def test_lock_queries_use_for_update(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = world(db_session)
        client.post(OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(transporter.id))
        assert any("FOR UPDATE" in q and "vehicles" in q for q in db_session.lock_queries)
        assert any("FOR UPDATE" in q and "shipments" in q for q in db_session.lock_queries)


class TestRunRetrieval:
    def test_get_own_run(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        run = OptimizationRun(
            id=uuid4(), algorithm_name="quantum_inspired_simulated_annealing",
            status="completed", requested_by=transporter.id,
        )
        db_session.set_get(OptimizationRun, run.id, run)
        response = client.get(f"/api/optimization/runs/{run.id}", headers=auth_headers(transporter.id))
        assert response.status_code == 200
        assert response.json()["status"] == "completed"

    def test_other_users_run_forbidden(self, client, db_session, enable_dev_auth):
        owner = uuid4()
        run = OptimizationRun(id=uuid4(), algorithm_name="x", status="completed", requested_by=owner)
        db_session.set_get(OptimizationRun, run.id, run)
        outsider = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(outsider), outsider.id, outsider)
        response = client.get(f"/api/optimization/runs/{run.id}", headers=auth_headers(outsider.id))
        assert response.status_code == 403

    def test_missing_run_404(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        response = client.get(f"/api/optimization/runs/{uuid4()}", headers=auth_headers(transporter.id))
        assert response.status_code == 404


class TestProposalAcceptReject:
    def _proposed_trip(self, db_session, transporter, shipment_row):
        vehicle_row = make_vehicle_row(transporter.id)
        trip_row = make_trip_row(vehicle_row.id)
        order = make_trip_order_row(trip_row.id, shipment_row.id)
        stops = [
            make_trip_stop_row(trip_row.id, shipment_row.id, StopType.pickup, 1),
            make_trip_stop_row(trip_row.id, shipment_row.id, StopType.delivery, 2),
        ]
        db_session.set_get(Trip, trip_row.id, trip_row)
        db_session.set(vehicle_row.__class__, vehicle_row)
        db_session.set_scalars("shipments", [shipment_row])
        db_session.set_scalars("trip_stops", stops)
        db_session.set_scalars("trip_orders", [order])
        return trip_row, vehicle_row, shipment_row, order

    def test_transporter_accepts_own_proposal(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        shipment_row = make_shipment_row(transporter.id)
        shipment_row.status = ShipmentStatus.proposed
        trip_row, vehicle_row, shipment_row, order = self._proposed_trip(
            db_session, transporter, shipment_row
        )
        response = client.patch(
            f"/api/optimization/proposals/{trip_row.id}/accept", headers=auth_headers(transporter.id)
        )
        assert response.status_code == 200, response.text
        assert trip_row.status == TripStatus.accepted
        assert trip_row.accepted_at is not None
        assert shipment_row.status == ShipmentStatus.booked
        assert order.assignment_status.value == "accepted"
        assert any(type(row).__name__ == "TripStatusHistory" for row in db_session.added)

    def test_transporter_cannot_accept_other_vehicle(self, client, db_session, enable_dev_auth):
        owner = make_profile_row(UserRole.transporter, uuid4())
        other = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(other), other.id, other)
        shipment_row = make_shipment_row(owner.id)
        shipment_row.status = ShipmentStatus.proposed
        trip_row, vehicle_row, shipment_row, order = self._proposed_trip(
            db_session, owner, shipment_row
        )
        response = client.patch(
            f"/api/optimization/proposals/{trip_row.id}/accept", headers=auth_headers(other.id)
        )
        assert response.status_code == 404  # other transporter cannot even see it

    def test_shipper_cannot_accept_proposal(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        shipper = make_profile_row(UserRole.shipper, uuid4())
        db_session.set_get(type(shipper), shipper.id, shipper)
        shipment_row = make_shipment_row(transporter.id)
        shipment_row.status = ShipmentStatus.proposed
        trip_row, vehicle_row, shipment_row, order = self._proposed_trip(
            db_session, transporter, shipment_row
        )
        response = client.patch(
            f"/api/optimization/proposals/{trip_row.id}/accept", headers=auth_headers(shipper.id)
        )
        assert response.status_code == 403

    def test_stale_proposal_rejected_on_accept(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        shipment_row = make_shipment_row(transporter.id)
        shipment_row.status = ShipmentStatus.booked  # changed since proposal
        trip_row, vehicle_row, shipment_row, order = self._proposed_trip(
            db_session, transporter, shipment_row
        )
        response = client.patch(
            f"/api/optimization/proposals/{trip_row.id}/accept", headers=auth_headers(transporter.id)
        )
        assert response.status_code == 409
        assert trip_row.status == TripStatus.proposed  # unchanged

    def test_transporter_rejects_proposal_releases_shipment(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        shipment_row = make_shipment_row(transporter.id)
        shipment_row.status = ShipmentStatus.proposed
        trip_row, vehicle_row, shipment_row, order = self._proposed_trip(
            db_session, transporter, shipment_row
        )
        db_session.set_scalars("trips", [])  # no replacement vehicles' trips
        response = client.patch(
            f"/api/optimization/proposals/{trip_row.id}/reject",
            json={"reason": "vehicle needed elsewhere"},
            headers=auth_headers(transporter.id),
        )
        assert response.status_code == 200, response.text
        assert trip_row.status == TripStatus.rejected
        assert order.assignment_status.value == "released"
        assert shipment_row.status == ShipmentStatus.pending
        assert any(type(row).__name__ == "TripStatusHistory" for row in db_session.added)

    def test_rejection_can_create_replacement_proposal(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        other_transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        shipment_row = make_shipment_row(transporter.id)
        shipment_row.status = ShipmentStatus.proposed
        trip_row, vehicle_row, shipment_row, order = self._proposed_trip(
            db_session, transporter, shipment_row
        )
        # Another transporter's free vehicle: replacement proposal goes there.
        replacement_vehicle = make_vehicle_row(other_transporter.id)
        db_session.set_scalars("vehicles", [replacement_vehicle])
        db_session.set_scalars("trips", [])  # v2 has no existing proposed trips
        response = client.patch(
            f"/api/optimization/proposals/{trip_row.id}/reject", headers=auth_headers(transporter.id)
        )
        assert response.status_code == 200
        new_trips = [row for row in db_session.added if isinstance(row, Trip)]
        assert any(trip.vehicle_id == replacement_vehicle.id for trip in new_trips)
        assert shipment_row.status == ShipmentStatus.proposed  # re-proposed on v2

    def test_proposal_detail_includes_allocations(self, client, db_session, enable_dev_auth):
        from app.models.booking import CostAllocation

        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        shipment_row = make_shipment_row(transporter.id)
        shipment_row.status = ShipmentStatus.proposed
        trip_row, vehicle_row, shipment_row, order = self._proposed_trip(
            db_session, transporter, shipment_row
        )
        allocation = CostAllocation(
            id=uuid4(), trip_order_id=order.id, estimated_amount=Decimal("123.45"),
            allocation_method="quantity_distance",
        )
        db_session.set_scalars("cost_allocations", [allocation])
        response = client.get(
            f"/api/optimization/proposals/{trip_row.id}", headers=auth_headers(transporter.id)
        )
        assert response.status_code == 200
        body = response.json()
        assert body["status"] == "proposed"
        assert body["requires_acceptance"] is True
        assert len(body["stops"]) == 2
        assert body["allocations"][0]["estimated_amount"] == 123.45
        assert body["allocations"][0]["final_amount"] is None  # confirmed stays separate
