"""Decimal columns must be JSON numbers on the wire, not strings."""

from decimal import Decimal
from uuid import UUID

import pytest

from app.models.enums import UserRole
from app.models.profile import Profile
from app.schemas.shipment import ShipmentCreate
from fakes import (
    booking as make_booking,
    profile as make_profile,
    shipment as make_shipment,
    trip as make_trip,
    vehicle as make_vehicle,
)

USER_ID = UUID("00000000-0000-0000-0000-0000000000bb")
TRIP_ID = UUID("00000000-0000-0000-0000-0000000000cc")


@pytest.fixture
def headers(enable_dev_auth):
    return {"X-Dev-User-Id": str(USER_ID)}


def setup_admin(db):
    db.set_get(Profile, USER_ID, make_profile(UserRole.admin, USER_ID))


def assert_json_number(body, field, expected):
    value = body[field]
    assert isinstance(value, (int, float)) and not isinstance(value, bool), (
        f"{field} was encoded as {type(value).__name__}: {value!r}"
    )
    assert value == pytest.approx(expected)


def test_shipment_decimal_is_a_json_number(client, db_session, headers):
    setup_admin(db_session)
    row = make_shipment(USER_ID, quantity_kg=Decimal("1000.00"))
    db_session.set_scalars("shipments", [row])

    response = client.get("/api/shipments", headers=headers)

    assert response.status_code == 200, response.text
    assert_json_number(response.json()[0], "quantity_kg", 1000.0)


def test_vehicle_decimals_are_json_numbers(client, db_session, headers):
    setup_admin(db_session)
    row = make_vehicle(USER_ID, capacity_kg=Decimal("12000.00"))
    row.capacity_m3 = Decimal("45.50")
    row.max_trip_duration_hours = Decimal("10.25")
    db_session.set_scalars("vehicles", [row])

    response = client.get("/api/vehicles", headers=headers)

    assert response.status_code == 200, response.text
    body = response.json()[0]
    assert_json_number(body, "capacity_kg", 12000.0)
    assert_json_number(body, "capacity_m3", 45.5)
    assert_json_number(body, "max_trip_duration_hours", 10.25)


def test_trip_decimals_are_json_numbers(client, db_session, headers):
    setup_admin(db_session)
    row = make_trip(USER_ID, ident=TRIP_ID)
    row.total_distance_km = Decimal("120.75")
    row.estimated_duration_hours = Decimal("3.50")
    row.estimated_total_cost = Decimal("4500.00")
    row.actual_total_cost = Decimal("4700.25")
    row.total_cargo_kg = Decimal("950.00")
    row.trip_orders = []
    row.trip_stops = []
    db_session.set_scalars("trips", [row])

    response = client.get("/api/trips", headers=headers)

    assert response.status_code == 200, response.text
    body = response.json()[0]
    for field, expected in (
        ("total_distance_km", 120.75),
        ("estimated_duration_hours", 3.5),
        ("estimated_total_cost", 4500.0),
        ("actual_total_cost", 4700.25),
        ("total_cargo_kg", 950.0),
    ):
        assert_json_number(body, field, expected)


def test_booking_decimals_are_json_numbers(client, db_session, headers):
    setup_admin(db_session)
    row = make_booking(TRIP_ID, USER_ID)
    row.estimated_cost = Decimal("4500.00")
    row.confirmed_cost = Decimal("4600.50")
    db_session.set_scalars("bookings", [row])

    response = client.get("/api/bookings", headers=headers)

    assert response.status_code == 200, response.text
    body = response.json()[0]
    assert_json_number(body, "estimated_cost", 4500.0)
    assert_json_number(body, "confirmed_cost", 4600.5)


def test_input_validation_still_uses_decimal():
    payload = {
        "pickup_location": "Village",
        "pickup_latitude": 12.0,
        "pickup_longitude": 77.0,
        "destination": "Market",
        "destination_latitude": 13.0,
        "destination_longitude": 78.0,
        "goods_type": "grain",
        "quantity_kg": "1000.00",
        "pickup_time": "2026-12-01T09:00:00Z",
        "delivery_deadline": "2026-12-02T09:00:00Z",
    }
    parsed = ShipmentCreate(**payload)
    assert isinstance(parsed.quantity_kg, Decimal)
