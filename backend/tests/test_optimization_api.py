"""Integration tests for the optimization API (Phase 9).

Uses the FakeSession infrastructure: no real database, but full HTTP +
service-layer behavior including locking queries, status rechecks, rollback
and concurrency responses.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from decimal import Decimal
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
from sqlalchemy.exc import IntegrityError

from app.models.enums import ShipmentStatus, StopType, TripStatus, UserRole
from app.models.optimization import OptimizationRun
from app.models.trip import Trip, TripOrder, TripStop
from app.optimization import service as optimization_service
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

    def test_scoped_rerun_combines_shipments_from_existing_vehicle_proposal(
        self, client, db_session, enable_dev_auth
    ):
        transporter, vehicles, shipments = world(db_session, n_shipments=2)
        vehicle = vehicles[0]
        old_trip = make_trip_row(vehicle.id)
        old_order = make_trip_order_row(old_trip.id, shipments[0].id)
        old_stops = [
            make_trip_stop_row(old_trip.id, shipments[0].id, StopType.pickup, 1),
            make_trip_stop_row(old_trip.id, shipments[0].id, StopType.delivery, 2),
        ]
        shipments[0].status = ShipmentStatus.proposed
        shipments[1].pickup_location = "En-route village"
        shipments[1].pickup_latitude = 12.5
        shipments[1].pickup_longitude = 77.5
        db_session.set_scalars("trips", [old_trip])
        db_session.set_scalars("trip_orders", [old_order])
        db_session.set_scalars("trip_stops", old_stops)

        response = client.post(
            OPTIMIZATION_RUNS_URL,
            json={"vehicle_ids": [str(vehicle.id)]},
            headers=auth_headers(transporter.id),
        )

        assert response.status_code == 201, response.text
        result = response.json()
        assert result["trips_created"] == 1
        assert result["shipments_assigned"] == 2
        assert old_trip.status == TripStatus.rejected
        assert old_order.assignment_status.value == "released"
        assert all(shipment.status == ShipmentStatus.proposed for shipment in shipments)

        replacement_trip = next(
            trip
            for trip in db_session.added
            if isinstance(trip, Trip) and trip.id != old_trip.id
        )
        replacement_orders = [
            order
            for order in db_session.added
            if isinstance(order, TripOrder) and order.trip_id == replacement_trip.id
        ]
        assert {order.shipment_id for order in replacement_orders} == {
            shipment.id for shipment in shipments
        }
        replacement_stops = [
            stop
            for stop in db_session.added
            if isinstance(stop, TripStop) and stop.trip_id == replacement_trip.id
        ]
        db_session.set_get(Trip, replacement_trip.id, replacement_trip)
        db_session.set(type(vehicle), vehicle)
        db_session.set_scalars("trip_orders", replacement_orders)
        db_session.set_scalars("trip_stops", replacement_stops)
        db_session.set_scalars("shipments", shipments)

        accept_response = client.patch(
            f"/api/optimization/proposals/{replacement_trip.id}/accept",
            headers=auth_headers(transporter.id),
        )

        assert accept_response.status_code == 200, accept_response.text
        assert all(shipment.status == ShipmentStatus.booked for shipment in shipments)
        assert all(order.assignment_status.value == "accepted" for order in replacement_orders)

    def test_scoped_rerun_releases_proposals_on_duplicate_registration_records(
        self, db_session
    ):
        transporter, vehicles, shipments = world(db_session, n_shipments=2)
        first_vehicle = vehicles[0]
        duplicate_vehicle = make_vehicle_row(transporter.id)
        first_vehicle.vehicle_name = duplicate_vehicle.vehicle_name = "KA-01-1234"
        trips = [
            make_trip_row(first_vehicle.id),
            make_trip_row(duplicate_vehicle.id),
        ]
        orders = [
            make_trip_order_row(trip.id, shipment.id)
            for trip, shipment in zip(trips, shipments)
        ]
        for shipment in shipments:
            shipment.status = ShipmentStatus.proposed

        db_session.set_scalars("vehicles", [first_vehicle, duplicate_vehicle])
        db_session.set_scalars("trips", trips)
        db_session.set_scalars("trip_orders", orders)
        db_session.set_scalars("shipments", shipments)

        optimization_service._supersede_vehicle_proposals(
            db_session,
            transporter.id,
            {first_vehicle.id},
            transporter.id,
        )

        assert all(trip.status == TripStatus.rejected for trip in trips)
        assert all(order.assignment_status.value == "released" for order in orders)
        assert all(shipment.status == ShipmentStatus.pending for shipment in shipments)

    def test_global_refresh_releases_open_proposals_across_transporters(self, db_session):
        first_transporter = make_profile_row(UserRole.transporter, uuid4())
        second_transporter = make_profile_row(UserRole.transporter, uuid4())
        first_vehicle = make_vehicle_row(first_transporter.id)
        second_vehicle = make_vehicle_row(second_transporter.id)
        shipments = [
            make_shipment_row(first_transporter.id, status=ShipmentStatus.proposed),
            make_shipment_row(second_transporter.id, status=ShipmentStatus.proposed),
        ]
        trips = [
            make_trip_row(first_vehicle.id),
            make_trip_row(second_vehicle.id),
        ]
        orders = [
            make_trip_order_row(trip.id, shipment.id)
            for trip, shipment in zip(trips, shipments)
        ]
        db_session.set_scalars("vehicles", [first_vehicle, second_vehicle])
        db_session.set_scalars("trips", trips)
        db_session.set_scalars("trip_orders", orders)
        db_session.set_scalars("shipments", shipments)

        optimization_service._supersede_vehicle_proposals(
            db_session, None, None, first_transporter.id
        )

        assert all(trip.status == TripStatus.rejected for trip in trips)
        assert all(order.assignment_status.value == "released" for order in orders)
        assert all(shipment.status == ShipmentStatus.pending for shipment in shipments)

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

    def test_run_does_not_assign_a_vehicle_with_an_accepted_trip(
        self, client, db_session, enable_dev_auth
    ):
        transporter, vehicles, shipments = world(db_session)
        accepted_trip = make_trip_row(vehicles[0].id, status=TripStatus.accepted)
        db_session.set_scalars("trips", [accepted_trip])

        response = client.post(
            OPTIMIZATION_RUNS_URL, json={}, headers=auth_headers(transporter.id)
        )

        assert response.status_code == 201, response.text
        assert response.json()["trips_created"] == 0
        assert response.json()["shipments_unassigned"] == len(shipments)
        assert all(shipment.status == ShipmentStatus.pending for shipment in shipments)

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
        second_shipment = make_shipment_row(transporter.id, quantity_kg=Decimal("250"))
        second_shipment.goods_type = "mango"
        second_shipment.pickup_location = "Hosakote"
        second_shipment.destination = "Devanahalli"
        second_order = make_trip_order_row(trip_row.id, second_shipment.id)
        db_session.set_scalars("shipments", [shipment_row, second_shipment])
        db_session.set_scalars("trip_orders", [order, second_order])
        db_session.set_scalars(
            "trip_stops",
            [
                make_trip_stop_row(trip_row.id, shipment_row.id, StopType.pickup, 1),
                make_trip_stop_row(trip_row.id, shipment_row.id, StopType.delivery, 2),
                make_trip_stop_row(trip_row.id, second_shipment.id, StopType.pickup, 3),
                make_trip_stop_row(trip_row.id, second_shipment.id, StopType.delivery, 4),
            ],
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
        assert len(body["stops"]) == 4
        shipments_by_id = {
            shipment["shipment_id"]: shipment for shipment in body["shipments"]
        }
        assert len(shipments_by_id) == 2
        assert shipments_by_id[str(shipment_row.id)]["goods_type"] == "grain"
        assert shipments_by_id[str(shipment_row.id)]["quantity_kg"] == 100.0
        assert shipments_by_id[str(second_shipment.id)] == {
            "shipment_id": str(second_shipment.id),
            "goods_type": "mango",
            "quantity_kg": 250.0,
            "pickup_location": "Hosakote",
            "destination": "Devanahalli",
            "is_return_leg": False,
        }
        assert body["allocations"][0]["estimated_amount"] == 123.45
        assert body["allocations"][0]["final_amount"] is None  # confirmed stays separate


class TestReturnJourneyAcceptance:
    def test_return_journey_is_persisted_as_a_distinct_leg_on_the_trip(
        self, client, db_session, enable_dev_auth, monkeypatch
    ):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        vehicle = make_vehicle_row(transporter.id)
        trip = make_trip_row(vehicle.id)
        outbound_shipment = make_shipment_row(
            transporter.id, quantity_kg=Decimal("100")
        )
        return_shipment = make_shipment_row(
            transporter.id, quantity_kg=Decimal("80")
        )
        outbound_order = make_trip_order_row(trip.id, outbound_shipment.id)
        outbound_stops = [
            make_trip_stop_row(
                trip.id, outbound_shipment.id, StopType.pickup, 1
            ),
            make_trip_stop_row(
                trip.id, outbound_shipment.id, StopType.delivery, 2
            ),
        ]
        return_stop_rows = [
            {
                "shipment_id": str(return_shipment.id),
                "stop_type": "pickup",
                "stop_sequence": 1,
                "location_name": "Return pickup",
                "latitude": 13.0,
                "longitude": 78.0,
                "planned_arrival": None,
            },
            {
                "shipment_id": str(return_shipment.id),
                "stop_type": "delivery",
                "stop_sequence": 2,
                "location_name": "Home",
                "latitude": 12.0,
                "longitude": 77.0,
                "planned_arrival": None,
            },
        ]
        route = SimpleNamespace(
            peak_load_kg=Decimal("80"),
            total_route_distance_km=40.0,
            total_duration_hours=2.0,
            trip_stop_rows=lambda trip_id: return_stop_rows,
        )
        journey = SimpleNamespace(
            shipment_ids=(str(return_shipment.id),),
            route=route,
            estimated_operating_cost=Decimal("1000"),
        )

        db_session.set_get(Trip, trip.id, trip)
        db_session.set(vehicle.__class__, vehicle)
        db_session.set_scalars("trip_orders", [outbound_order])
        db_session.set_scalars("trip_stops", outbound_stops)
        db_session.set_scalars("shipments", [return_shipment])
        monkeypatch.setattr(
            optimization_service,
            "_return_journey_for_trip",
            lambda *_args: (
                {"shipment_ids": [str(return_shipment.id)]},
                journey,
            ),
        )
        monkeypatch.setattr(
            optimization_service,
            "trip_shipment_rows",
            lambda *_args: [outbound_shipment],
        )

        response = client.post(
            f"/api/optimization/return-journeys/{trip.id}/accept",
            json={"shipment_ids": [str(return_shipment.id)]},
            headers=auth_headers(transporter.id),
        )

        assert response.status_code == 200, response.text
        assert response.json() == {
            "trip_id": str(trip.id),
            "status": "return_journey_accepted",
            "shipment_ids": [str(return_shipment.id)],
            "requires_shipper_booking": True,
        }
        added_order = next(
            row
            for row in db_session.added
            if isinstance(row, TripOrder) and row.is_return_leg
        )
        added_stops = [
            row
            for row in db_session.added
            if isinstance(row, TripStop) and row.is_return_leg
        ]
        assert added_order.trip_id == trip.id
        assert added_order.shipment_id == return_shipment.id
        assert [row.stop_sequence for row in added_stops] == [3, 4]
        assert all(row.trip_id == trip.id for row in added_stops)
        assert return_shipment.status == ShipmentStatus.proposed
        assert trip.total_distance_km == Decimal("40.0")
        assert trip.estimated_duration_hours == Decimal("2.0")
        assert trip.total_cargo_kg == Decimal("100")
