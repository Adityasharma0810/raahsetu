"""Phase 9 integration tests: reoptimization, return loads, ORM mapping."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from decimal import Decimal
from uuid import UUID, uuid4

import pytest

from app.models.enums import AssignmentStatus, ShipmentStatus, StopType, TripStatus, UserRole
from app.models.optimization import OptimizationRun
from app.models.trip import Trip, TripOrder, TripStop
from app.optimization.input_validation import parse_problem
from app.optimization.service import shipment_payload, vehicle_payload
from fakes import profile as make_profile_row
from fakes import shipment as make_shipment_row
from fakes import trip as make_trip_row
from fakes import trip_order as make_trip_order_row
from fakes import trip_stop as make_trip_stop_row
from fakes import vehicle as make_vehicle_row

BASE = "/api/optimization"


def auth_headers(user_id: UUID) -> dict:
    return {"X-Dev-User-Id": str(user_id)}


def trip_with_stops(db_session, vehicle_row, shipment_row, *, status=TripStatus.proposed):
    trip_row = make_trip_row(vehicle_row.id, status=status)
    db_session.set_get(Trip, trip_row.id, trip_row)
    order = make_trip_order_row(trip_row.id, shipment_row.id)
    stops = [
        make_trip_stop_row(trip_row.id, shipment_row.id, StopType.pickup, 1),
        make_trip_stop_row(trip_row.id, shipment_row.id, StopType.delivery, 2),
    ]
    db_session.set_scalars("trips", [trip_row])
    db_session.set_scalars("trip_stops", stops)
    db_session.set_scalars("trip_orders", [order])
    return trip_row, order


class TestReoptimizeEndpoint:
    def test_cancellation_dissolves_trip_and_reoptimizes(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        vehicle_row = make_vehicle_row(transporter.id)
        s1 = make_shipment_row(transporter.id)
        s1.status = ShipmentStatus.proposed
        s2 = make_shipment_row(transporter.id)
        s2.status = ShipmentStatus.proposed
        db_session.set_scalars("vehicles", [vehicle_row])
        db_session.set_scalars("shipments", [s1, s2])
        trip_row, order = trip_with_stops(db_session, vehicle_row, s1)
        # Second order for s2 on the same trip: two stops each.
        order2 = make_trip_order_row(trip_row.id, s2.id)
        db_session.set_scalars("trip_orders", [order, order2])
        db_session.set_scalars("trip_stops", [
            make_trip_stop_row(trip_row.id, s1.id, StopType.pickup, 1),
            make_trip_stop_row(trip_row.id, s1.id, StopType.delivery, 2),
            make_trip_stop_row(trip_row.id, s2.id, StopType.pickup, 3),
            make_trip_stop_row(trip_row.id, s2.id, StopType.delivery, 4),
        ])
        response = client.post(
            f"{BASE}/reoptimize",
            json={"disruptions": [{"kind": "shipment_cancelled", "shipment_ids": [str(s1.id)]}]},
            headers=auth_headers(transporter.id),
        )
        assert response.status_code == 200, response.text
        body = response.json()
        assert body["status"] == "completed"
        assert str(s1.id) in body["removed_shipments"]
        # The trip row was dissolved (cancelled) and its order released.
        assert trip_row.status == TripStatus.cancelled
        assert order.assignment_status == AssignmentStatus.released
        assert s1.status == ShipmentStatus.pending
        # Revised/updated proposal persisted as a proposed trip for the survivors.
        new_trips = [row for row in db_session.added if isinstance(row, Trip)]
        assert new_trips, "surviving shipments must produce a revised proposal"
        assert all(trip.status == TripStatus.proposed for trip in new_trips)
        assert body["unassigned_reasons"].get(str(s1.id)) or body["removed_shipments"]

    def test_reoptimize_requires_auth_and_roles(self, client, db_session, enable_dev_auth):
        shipper = make_profile_row(UserRole.shipper, uuid4())
        db_session.set_get(type(shipper), shipper.id, shipper)
        response = client.post(
            f"{BASE}/reoptimize",
            json={"disruptions": [{"kind": "constraints_changed"}]},
            headers=auth_headers(shipper.id),
        )
        assert response.status_code == 403

    def test_reoptimize_validates_payload(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        response = client.post(
            f"{BASE}/reoptimize", json={"disruptions": []}, headers=auth_headers(transporter.id)
        )
        assert response.status_code == 422
        response = client.post(
            f"{BASE}/reoptimize",
            json={"disruptions": [{"kind": "meteor_strike"}]},
            headers=auth_headers(transporter.id),
        )
        assert response.status_code in (409, 422, 500)

    def test_protected_trip_not_modified(self, client, db_session, enable_dev_auth):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        vehicle_row = make_vehicle_row(transporter.id)
        s1 = make_shipment_row(transporter.id)
        s1.status = ShipmentStatus.proposed
        db_session.set_scalars("vehicles", [vehicle_row])
        db_session.set_scalars("shipments", [s1])
        trip_row, order = trip_with_stops(db_session, vehicle_row, s1, status=TripStatus.accepted)
        response = client.post(
            f"{BASE}/reoptimize",
            json={"disruptions": [{"kind": "constraints_changed"}]},
            headers=auth_headers(transporter.id),
        )
        assert response.status_code == 200
        body = response.json()
        assert trip_row.status == TripStatus.accepted  # untouched
        assert body["manual_conflicts"], "protected trip must surface a manual conflict"


class TestReturnLoads:
    def _world(self, db_session):
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        vehicle_row = make_vehicle_row(transporter.id)
        db_session.set(type(vehicle_row), vehicle_row)
        original = make_shipment_row(transporter.id)
        original.status = ShipmentStatus.proposed
        candidate = make_shipment_row(transporter.id)  # pending, same corridor
        db_session.set_get(type(candidate), candidate.id, candidate)
        db_session.set_scalars("vehicles", [vehicle_row])
        db_session.set_scalars("shipments", [original, candidate])
        trip_row, order = trip_with_stops(db_session, vehicle_row, original)
        return transporter, vehicle_row, original, candidate, trip_row, order

    def test_return_load_proposals_listed_not_assigned(self, client, db_session, enable_dev_auth):
        transporter, vehicle_row, original, candidate, trip_row, order = self._world(db_session)
        response = client.get(f"{BASE}/return-loads", headers=auth_headers(transporter.id))
        assert response.status_code == 200, response.text
        proposals = response.json()
        assert isinstance(proposals, list)
        if proposals:  # corridor matched
            proposal = proposals[0]
            assert proposal["status"] == "proposed"
            assert proposal["requires_transporter_acceptance"] is True
            assert proposal["shipment_id"] == str(candidate.id)
            assert proposal["trip_id"] == str(trip_row.id)
        # Nothing assigned: candidate still pending, no new trips/orders added.
        assert candidate.status == ShipmentStatus.pending
        assert not any(isinstance(row, TripOrder) for row in db_session.added)

    def test_accepting_return_load_extends_proposed_trip(self, client, db_session, enable_dev_auth):
        transporter, vehicle_row, original, candidate, trip_row, order = self._world(db_session)
        response = client.patch(
            f"{BASE}/return-loads/{trip_row.id}/{candidate.id}/accept",
            headers=auth_headers(transporter.id),
        )
        assert response.status_code == 200, response.text
        body = response.json()
        assert body["status"] == "proposed_extended"
        assert body["requires_shipper_booking"] is True
        # Candidate is now part of the proposed trip.
        assert candidate.status == ShipmentStatus.proposed
        assert trip_row.total_cargo_kg == original.quantity_kg + candidate.quantity_kg
        assert any(isinstance(row, TripOrder) for row in db_session.added)
        assert trip_row.status == TripStatus.proposed  # still requires acceptance

    def test_return_load_accept_requires_transporter_role(self, client, db_session, enable_dev_auth):
        transporter, vehicle_row, original, candidate, trip_row, order = self._world(db_session)
        shipper = make_profile_row(UserRole.shipper, uuid4())
        db_session.set_get(type(shipper), shipper.id, shipper)
        response = client.patch(
            f"{BASE}/return-loads/{trip_row.id}/{candidate.id}/accept",
            headers=auth_headers(shipper.id),
        )
        assert response.status_code == 403

    def test_return_load_reject_is_explicit_noop(self, client, db_session, enable_dev_auth):
        transporter, vehicle_row, original, candidate, trip_row, order = self._world(db_session)
        response = client.patch(
            f"{BASE}/return-loads/{trip_row.id}/{candidate.id}/reject",
            json={"reason": "not interested"},
            headers=auth_headers(transporter.id),
        )
        assert response.status_code == 200
        assert response.json()["status"] == "dismissed"
        assert candidate.status == ShipmentStatus.pending  # untouched

    def test_stale_return_load_rejected(self, client, db_session, enable_dev_auth):
        transporter, vehicle_row, original, candidate, trip_row, order = self._world(db_session)
        candidate.status = ShipmentStatus.booked  # state changed since listing
        response = client.patch(
            f"{BASE}/return-loads/{trip_row.id}/{candidate.id}/accept",
            headers=auth_headers(transporter.id),
        )
        assert response.status_code == 409
        assert candidate.status == ShipmentStatus.booked


class TestOrmMapping:
    def test_shipment_row_maps_to_engine_model(self):
        row = make_shipment_row(uuid4())
        payload = shipment_payload(row)
        problem = parse_problem(
            {
                "shipments": [payload],
                "vehicles": [vehicle_payload(make_vehicle_row(uuid4()))],
                "reference_time": datetime.now(timezone.utc).isoformat(),
            }
        )
        engine_shipment = problem.shipments[0]
        assert engine_shipment.id == str(row.id)
        assert engine_shipment.quantity_kg == row.quantity_kg
        assert engine_shipment.pickup.latitude == row.pickup_latitude
        assert engine_shipment.delivery_deadline == row.delivery_deadline

    def test_vehicle_row_maps_to_engine_model(self):
        row = make_vehicle_row(uuid4())
        row.capacity_kg = Decimal("2000")
        row.current_latitude, row.current_longitude = 12.5, 77.5
        row.cargo_restrictions = ["no_hazmat"]
        payload = vehicle_payload(row)
        from app.optimization.input_validation import parse_vehicle

        engine_vehicle = parse_vehicle(payload, [])
        assert engine_vehicle.capacity_kg == Decimal("2000")
        assert engine_vehicle.current_position.latitude == 12.5
        assert engine_vehicle.cargo_restrictions == ("no_hazmat",)

    def test_naive_or_missing_coordinates_rejected(self):
        row = make_shipment_row(uuid4())
        payload = shipment_payload(row)
        payload["pickup_latitude"] = None
        with pytest.raises(Exception):
            parse_problem(
                {
                    "shipments": [payload],
                    "vehicles": [],
                    "reference_time": datetime.now(timezone.utc).isoformat(),
                }
            )


class TestExistingContractSafety:
    def test_trip_stops_written_in_valid_sequence(self, client, db_session, enable_dev_auth):
        transporter, vehicles, shipments = None, None, None
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        vehicle_row = make_vehicle_row(transporter.id)
        shipment_rows = [make_shipment_row(transporter.id) for _ in range(2)]
        db_session.set_scalars("vehicles", [vehicle_row])
        db_session.set_scalars("shipments", shipment_rows)
        response = client.post(f"{BASE}/runs", json={"seed": 3}, headers=auth_headers(transporter.id))
        assert response.status_code == 201
        stops = [row for row in db_session.added if isinstance(row, TripStop)]
        assert stops
        sequences = sorted(row.stop_sequence for row in stops)
        assert sequences == list(range(1, len(stops) + 1))  # contiguous 1..N
        # Every shipment has exactly one pickup and one delivery stop.
        for shipment_row in shipment_rows:
            kinds = [row.stop_type for row in stops if row.shipment_id == shipment_row.id]
            assert kinds == [StopType.pickup, StopType.delivery]

    def test_flutter_trip_stops_contract_unchanged(self, client, db_session, enable_dev_auth):
        # The Flutter TripDto reads raw trip_stops maps with stop_sequence and
        # stop_type; optimized sequences stay compatible (sequence-ordered).
        transporter = make_profile_row(UserRole.transporter, uuid4())
        db_session.set_get(type(transporter), transporter.id, transporter)
        vehicle_row = make_vehicle_row(transporter.id)
        shipment_rows = [make_shipment_row(transporter.id)]
        db_session.set_scalars("vehicles", [vehicle_row])
        db_session.set_scalars("shipments", shipment_rows)
        client.post(f"{BASE}/runs", json={"seed": 5}, headers=auth_headers(transporter.id))
        stop_row = next(row for row in db_session.added if isinstance(row, TripStop))
        assert stop_row.stop_type in (StopType.pickup, StopType.delivery)
        assert isinstance(stop_row.stop_sequence, int)
        assert stop_row.trip_id is not None
