from uuid import UUID

import pytest

from app.models.booking import Booking
from app.models.enums import (
    AssignmentStatus,
    BookingStatus,
    ShipmentStatus,
    StopType,
    TripStatus,
    UserRole,
    VehicleStatus,
)
from app.models.profile import Profile, ShipperProfile
from app.models.shipment import Shipment
from app.models.trip import Trip, TripOrder, TripStatusHistory, TripStop
from app.models.vehicle import Vehicle
from fakes import (
    booking as make_booking,
    profile as make_profile,
    shipment as make_shipment,
    trip as make_trip,
    trip_order as make_trip_order,
    trip_stop as make_trip_stop,
    vehicle as make_vehicle,
)

USER_ID = UUID("00000000-0000-0000-0000-000000000011")
SHIPPER_ID = UUID("00000000-0000-0000-0000-000000000012")
TRIP_ID = UUID("00000000-0000-0000-0000-000000000013")
SHIPMENT_ID = UUID("00000000-0000-0000-0000-000000000014")
SHIPMENT_2_ID = UUID("00000000-0000-0000-0000-000000000015")
VEHICLE_ID = UUID("00000000-0000-0000-0000-000000000016")
BOOKING_ID = UUID("00000000-0000-0000-0000-000000000017")


def set_transporter(db, status=TripStatus.proposed):
    current = make_profile(UserRole.transporter, USER_ID)
    db.set_get(Profile, USER_ID, current)
    trip_row = make_trip(VEHICLE_ID, TRIP_ID, status)
    db.set(Trip, trip_row)
    db.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID, status=VehicleStatus.available))
    return current, trip_row


@pytest.fixture
def headers_for(enable_dev_auth):
    return {"X-Dev-User-Id": str(USER_ID)}


def test_accept_trip_locks_row_and_records_history(client, db_session, headers_for):
    _, trip_row = set_transporter(db_session)
    response = client.patch(
        f"/api/trips/{TRIP_ID}/accept", headers=headers_for
    )
    assert response.status_code == 200
    assert response.json()["status"] == TripStatus.accepted.value
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)
    assert any(isinstance(row, TripStatusHistory) for row in db_session.added)
    assert db_session.commits == 1


def test_reject_trip_releases_only_active_shipments(client, db_session, headers_for):
    _, trip_row = set_transporter(db_session)
    shipment = make_shipment(SHIPPER_ID, SHIPMENT_ID, ShipmentStatus.proposed)
    cancelled = make_shipment(SHIPPER_ID, SHIPMENT_2_ID, ShipmentStatus.cancelled)
    active = make_trip_order(TRIP_ID, SHIPMENT_ID, AssignmentStatus.proposed, shipment)
    inactive = make_trip_order(TRIP_ID, SHIPMENT_2_ID, AssignmentStatus.released, cancelled)
    trip_row.trip_orders = [active, inactive]

    response = client.patch(f"/api/trips/{TRIP_ID}/reject", headers=headers_for)

    assert response.status_code == 200
    assert response.json()["status"] == TripStatus.rejected.value
    assert active.assignment_status == AssignmentStatus.released
    assert shipment.status == ShipmentStatus.pending
    assert inactive.assignment_status == AssignmentStatus.released
    assert cancelled.status == ShipmentStatus.cancelled


def test_cancel_trip_frees_vehicle_and_keeps_cancelled_shipment(client, db_session, headers_for):
    _, trip_row = set_transporter(db_session, TripStatus.in_transit)
    db_session.set(
        Vehicle,
        make_vehicle(USER_ID, VEHICLE_ID, status=VehicleStatus.on_trip),
    )
    pending = make_shipment(SHIPPER_ID, SHIPMENT_ID, ShipmentStatus.in_transit)
    cancelled = make_shipment(SHIPPER_ID, SHIPMENT_2_ID, ShipmentStatus.cancelled)
    orders = [
        make_trip_order(TRIP_ID, SHIPMENT_ID, AssignmentStatus.in_transit, pending),
        make_trip_order(TRIP_ID, SHIPMENT_2_ID, AssignmentStatus.released, cancelled),
    ]
    trip_row.trip_orders = orders

    response = client.patch(f"/api/trips/{TRIP_ID}/cancel", headers=headers_for)

    assert response.status_code == 200
    assert db_session.rows[Vehicle].status == VehicleStatus.available
    assert pending.status == ShipmentStatus.pending
    assert cancelled.status == ShipmentStatus.cancelled
    assert any("FROM vehicles" in query and "FOR UPDATE" in query for query in db_session.lock_queries)


def test_start_and_complete_trip_advance_statuses(client, db_session, headers_for):
    _, trip_row = set_transporter(db_session, TripStatus.accepted)
    shipment = make_shipment(SHIPPER_ID, SHIPMENT_ID, ShipmentStatus.pending)
    trip_row.trip_orders = [
        make_trip_order(TRIP_ID, SHIPMENT_ID, AssignmentStatus.accepted, shipment)
    ]

    started = client.patch(f"/api/trips/{TRIP_ID}/start", headers=headers_for)
    assert started.status_code == 200
    assert started.json()["status"] == TripStatus.in_transit.value
    assert db_session.rows[Vehicle].status == VehicleStatus.on_trip
    assert shipment.status == ShipmentStatus.in_transit

    db_session.set(Trip, trip_row)
    completed = client.patch(f"/api/trips/{TRIP_ID}/complete", headers=headers_for)
    assert completed.status_code == 200
    assert completed.json()["status"] == TripStatus.completed.value
    assert db_session.rows[Vehicle].status == VehicleStatus.available
    assert shipment.status == ShipmentStatus.delivered


def test_cancel_shipment_updates_state(client, db_session, headers_for):
    current = make_profile(UserRole.shipper, USER_ID)
    db_session.set_get(Profile, USER_ID, current)
    db_session.set_get(ShipperProfile, USER_ID, ShipperProfile(id=USER_ID))
    shipment = make_shipment(USER_ID, SHIPMENT_ID)
    db_session.set(Shipment, shipment)
    db_session.set_scalar_for("trip_orders", None)

    response = client.patch(f"/api/shipments/{SHIPMENT_ID}/cancel", headers=headers_for)

    assert response.status_code == 200
    assert response.json()["status"] == ShipmentStatus.cancelled.value
    assert shipment.status == ShipmentStatus.cancelled
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)


def test_booking_accept_reject_and_cancel_transitions(client, db_session, headers_for):
    transporter = make_profile(UserRole.transporter, USER_ID)
    db_session.set_get(Profile, USER_ID, transporter)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    db_session.set_get(Trip, TRIP_ID, make_trip(VEHICLE_ID, TRIP_ID))

    booking_row = make_booking(TRIP_ID, SHIPPER_ID, BOOKING_ID)
    db_session.set(Booking, booking_row)

    accepted = client.patch(f"/api/bookings/{BOOKING_ID}/accept", headers=headers_for)
    assert accepted.status_code == 200
    assert accepted.json()["status"] == BookingStatus.accepted.value

    db_session.set(Booking, booking_row)
    booking_row.status = BookingStatus.pending
    rejected = client.patch(f"/api/bookings/{BOOKING_ID}/reject", headers=headers_for)
    assert rejected.status_code == 200
    assert rejected.json()["status"] == BookingStatus.rejected.value

    booking_row.status = BookingStatus.pending
    cancelled = client.patch(f"/api/bookings/{BOOKING_ID}/cancel", headers=headers_for)
    assert cancelled.status_code == 200
    assert cancelled.json()["status"] == BookingStatus.cancelled.value
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)


def test_create_trip_persists_stops_from_real_shipments(client, db_session, headers_for):
    _, _ = set_transporter(db_session)
    shipment = make_shipment(SHIPPER_ID, SHIPMENT_ID)
    db_session.set_scalars("shipments", [shipment])
    db_session.set_scalar_for("trip_orders", None)

    response = client.post(
        "/api/trips",
        headers=headers_for,
        json={"vehicle_id": str(VEHICLE_ID), "shipment_ids": [str(SHIPMENT_ID)]},
    )

    assert response.status_code == 201
    assert shipment.status == ShipmentStatus.proposed
    assert sum(isinstance(row, TripOrder) for row in db_session.added) == 1
    assert sum(isinstance(row, TripStop) for row in db_session.added) == 2
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)
