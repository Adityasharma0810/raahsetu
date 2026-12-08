from types import SimpleNamespace
from uuid import UUID

import pytest
from sqlalchemy.exc import IntegrityError

from app.models.booking import Booking
from app.models.enums import (
    BookingStatus,
    ShipmentStatus,
    TripStatus,
    UserRole,
    VehicleStatus,
)
from app.models.profile import Profile, ShipperProfile, TransporterProfile
from app.models.shipment import Shipment
from app.models.trip import Trip
from app.models.vehicle import Vehicle
from fakes import (
    booking as make_booking,
    profile as make_profile,
    shipment as make_shipment,
    shipper_profile as make_shipper_profile,
    transporter_profile as make_transporter_profile,
    trip as make_trip,
    trip_order as make_trip_order,
    vehicle as make_vehicle,
)

USER_ID = UUID("00000000-0000-0000-0000-000000000001")
OTHER_ID = UUID("00000000-0000-0000-0000-000000000002")
TRIP_ID = UUID("00000000-0000-0000-0000-000000000003")
SHIPMENT_ID = UUID("00000000-0000-0000-0000-000000000004")
VEHICLE_ID = UUID("00000000-0000-0000-0000-000000000005")
BOOKING_ID = UUID("00000000-0000-0000-0000-000000000006")


@pytest.fixture
def headers(enable_dev_auth):
    return {"X-Dev-User-Id": str(USER_ID)}


def set_current(db, role=UserRole.shipper, *, phone=None):
    current = make_profile(role, USER_ID, phone=phone)
    db.set_get(Profile, USER_ID, current)
    return current


def set_shipper_setup(db):
    db.set_get(ShipperProfile, USER_ID, make_shipper_profile(USER_ID))


def set_transporter_setup(db):
    db.set_get(TransporterProfile, USER_ID, make_transporter_profile(USER_ID))


def assert_error(response, code, detail):
    assert response.status_code == code, response.text
    assert response.json() == {"detail": detail}


# ---------------------------------------------------------------------------
# Profiles
# ---------------------------------------------------------------------------

def test_profile_missing_authenticated_profile_is_403(client, db_session, headers):
    db_session.set_get(Profile, USER_ID, None)
    assert_error(
        client.get("/api/profiles/me", headers=headers),
        403,
        "Authenticated user has no profile. Create a profile first via POST /api/profiles.",
    )


def test_get_other_profile_is_403(client, db_session, headers):
    set_current(db_session)
    db_session.set_get(Profile, OTHER_ID, make_profile(UserRole.shipper, OTHER_ID))
    assert_error(
        client.get(f"/api/profiles/{OTHER_ID}", headers=headers),
        403,
        "Not allowed to view this profile.",
    )


def test_admin_get_missing_profile_is_404(client, db_session, headers):
    set_current(db_session, UserRole.admin)
    db_session.set_get(Profile, OTHER_ID, None)
    assert_error(
        client.get(f"/api/profiles/{OTHER_ID}", headers=headers),
        404,
        "Profile not found.",
    )


def test_create_profile_conflict_for_existing_user(client, db_session, headers):
    db_session.set_get(Profile, USER_ID, make_profile(UserRole.shipper, USER_ID))
    assert_error(
        client.post(
            "/api/profiles",
            headers=headers,
            json={"full_name": "New", "role": "shipper"},
        ),
        409,
        "Profile already exists for this user.",
    )


def test_create_profile_with_admin_role_is_422(client, db_session, headers):
    db_session.set_get(Profile, USER_ID, None)
    response = client.post(
        "/api/profiles",
        headers=headers,
        json={"full_name": "New", "role": "admin"},
    )
    assert response.status_code == 422


def test_update_profile_duplicate_phone_is_409(client, db_session, headers):
    current = set_current(db_session, phone="9999999999")
    db_session.set(Profile, current)
    db_session.fail_commit(IntegrityError("UPDATE profiles", {}, Exception("unique phone")))
    assert_error(
        client.patch("/api/profiles/me", headers=headers, json={"phone": "9999999999"}),
        409,
        "Phone number is already in use.",
    )
    assert db_session.rollbacks == 1
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)


# ---------------------------------------------------------------------------
# Vehicles
# ---------------------------------------------------------------------------

def test_create_vehicle_wrong_role_is_403(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    assert_error(
        client.post(
            "/api/vehicles",
            headers=headers,
            json={"vehicle_type": "truck", "capacity_kg": 100},
        ),
        403,
        "Only transporters can perform this action.",
    )


def test_create_vehicle_without_transporter_profile_is_403(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set_get(TransporterProfile, USER_ID, None)
    assert_error(
        client.post(
            "/api/vehicles",
            headers=headers,
            json={"vehicle_type": "truck", "capacity_kg": 100},
        ),
        403,
        "Transporter profile not found. Complete transporter setup first.",
    )


def test_get_missing_vehicle_is_404(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set_get(Vehicle, VEHICLE_ID, None)
    assert_error(
        client.get(f"/api/vehicles/{VEHICLE_ID}", headers=headers),
        404,
        "Vehicle not found.",
    )


def test_get_other_transporter_vehicle_is_403(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(OTHER_ID, VEHICLE_ID))
    assert_error(
        client.get(f"/api/vehicles/{VEHICLE_ID}", headers=headers),
        403,
        "Not allowed to view this vehicle.",
    )


def test_list_vehicles_invalid_pagination_is_422(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    response = client.get("/api/vehicles?limit=0", headers=headers)
    assert response.status_code == 422


def test_delete_vehicle_with_trips_is_409_and_locks_row(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    set_transporter_setup(db_session)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    db_session.set_scalar_for("trips", TRIP_ID)
    assert_error(
        client.delete(f"/api/vehicles/{VEHICLE_ID}", headers=headers),
        409,
        "Cannot delete vehicle because it is associated with existing trips.",
    )
    assert any("FROM vehicles" in query and "FOR UPDATE" in query for query in db_session.lock_queries)


# ---------------------------------------------------------------------------
# Shipments
# ---------------------------------------------------------------------------

def shipment_payload(**overrides):
    payload = {
        "pickup_location": "Village",
        "pickup_latitude": 12.0,
        "pickup_longitude": 77.0,
        "destination": "Market",
        "destination_latitude": 13.0,
        "destination_longitude": 78.0,
        "goods_type": "grain",
        "quantity_kg": 100,
        "pickup_time": "2026-12-01T09:00:00Z",
        "delivery_deadline": "2026-12-02T09:00:00Z",
    }
    payload.update(overrides)
    return payload


def test_create_shipment_wrong_role_is_403(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    assert_error(
        client.post("/api/shipments", headers=headers, json=shipment_payload()),
        403,
        "Only shippers can perform this action.",
    )


def test_create_shipment_without_shipper_profile_is_403(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set_get(ShipperProfile, USER_ID, None)
    assert_error(
        client.post("/api/shipments", headers=headers, json=shipment_payload()),
        403,
        "Shipper profile not found. Complete shipper setup first.",
    )


def test_create_shipment_bad_deadline_is_422(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    set_shipper_setup(db_session)
    assert_error(
        client.post(
            "/api/shipments",
            headers=headers,
            json=shipment_payload(delivery_deadline="2026-11-30T09:00:00Z"),
        ),
        422,
        "delivery_deadline must be after pickup_time.",
    )


def test_get_missing_shipment_is_404(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set(Shipment, None)
    assert_error(
        client.get(f"/api/shipments/{SHIPMENT_ID}", headers=headers),
        404,
        "Shipment not found.",
    )


def test_get_other_shipment_is_403(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set(Shipment, make_shipment(OTHER_ID, SHIPMENT_ID))
    assert_error(
        client.get(f"/api/shipments/{SHIPMENT_ID}", headers=headers),
        403,
        "Not allowed to view this shipment.",
    )


def test_update_assigned_shipment_is_409(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    set_shipper_setup(db_session)
    db_session.set(Shipment, make_shipment(USER_ID, SHIPMENT_ID))
    db_session.set_scalar_for("trip_orders", TRIP_ID)
    assert_error(
        client.patch(f"/api/shipments/{SHIPMENT_ID}", headers=headers, json={}),
        409,
        "Cannot edit shipment that is assigned to an active trip (proposed/accepted/in_transit).",
    )
    assert any("FROM shipments" in query and "FOR UPDATE" in query for query in db_session.lock_queries)


def test_update_shipment_bad_merged_deadline_is_422(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    set_shipper_setup(db_session)
    db_session.set(Shipment, make_shipment(USER_ID, SHIPMENT_ID))
    db_session.set_scalar_for("trip_orders", None)
    assert_error(
        client.patch(
            f"/api/shipments/{SHIPMENT_ID}",
            headers=headers,
            json={"delivery_deadline": "2020-01-01T00:00:00Z"},
        ),
        422,
        "delivery_deadline must be after pickup_time.",
    )


def test_delete_booked_shipment_is_409(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    set_shipper_setup(db_session)
    db_session.set(Shipment, make_shipment(USER_ID, SHIPMENT_ID, ShipmentStatus.booked))
    assert_error(
        client.delete(f"/api/shipments/{SHIPMENT_ID}", headers=headers),
        409,
        "Cannot delete shipment with status 'booked' or 'in_transit'.",
    )


def test_cancel_delivered_shipment_is_409(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    set_shipper_setup(db_session)
    db_session.set(Shipment, make_shipment(USER_ID, SHIPMENT_ID, ShipmentStatus.delivered))
    assert_error(
        client.patch(f"/api/shipments/{SHIPMENT_ID}/cancel", headers=headers),
        409,
        "Shipment cannot be cancelled in its current state.",
    )


def test_cancel_shipment_with_active_trip_is_409(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    set_shipper_setup(db_session)
    db_session.set(Shipment, make_shipment(USER_ID, SHIPMENT_ID))
    db_session.set_scalar_for("trip_orders", TRIP_ID)
    assert_error(
        client.patch(f"/api/shipments/{SHIPMENT_ID}/cancel", headers=headers),
        409,
        "Reject or cancel its trip before cancelling this shipment.",
    )


def test_list_shipments_bad_status_is_422(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    assert client.get("/api/shipments?status=unknown", headers=headers).status_code == 422


# ---------------------------------------------------------------------------
# Trips
# ---------------------------------------------------------------------------

def trip_payload(**overrides):
    payload = {"vehicle_id": str(VEHICLE_ID), "shipment_ids": [str(SHIPMENT_ID)]}
    payload.update(overrides)
    return payload


def test_create_trip_wrong_role_is_403(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    assert_error(
        client.post("/api/trips", headers=headers, json=trip_payload()),
        403,
        "Only transporters can create trips.",
    )


def test_create_trip_foreign_vehicle_is_404(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(OTHER_ID, VEHICLE_ID))
    assert_error(
        client.post("/api/trips", headers=headers, json=trip_payload()),
        404,
        "Available vehicle not found.",
    )


def test_create_trip_unavailable_vehicle_is_409(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID, VehicleStatus.on_trip))
    assert_error(
        client.post("/api/trips", headers=headers, json=trip_payload()),
        409,
        "Vehicle is not available.",
    )


def test_create_trip_duplicate_shipment_ids_is_422(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    assert_error(
        client.post(
            "/api/trips",
            headers=headers,
            json=trip_payload(shipment_ids=[str(SHIPMENT_ID), str(SHIPMENT_ID)]),
        ),
        422,
        "Shipment IDs must be unique.",
    )


def test_create_trip_missing_shipment_is_404(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    db_session.set_scalars("shipments", [])
    assert_error(
        client.post("/api/trips", headers=headers, json=trip_payload()),
        404,
        "One or more shipments were not found.",
    )


def test_create_trip_unavailable_shipment_is_409(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    db_session.set_scalars("shipments", [make_shipment(OTHER_ID, SHIPMENT_ID, ShipmentStatus.booked)])
    assert_error(
        client.post("/api/trips", headers=headers, json=trip_payload()),
        409,
        "One or more shipments are no longer available.",
    )


def test_create_trip_active_assignment_is_409(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    db_session.set_scalars("shipments", [make_shipment(OTHER_ID, SHIPMENT_ID)])
    db_session.set_scalar_for("trip_orders", TRIP_ID)
    assert_error(
        client.post("/api/trips", headers=headers, json=trip_payload()),
        409,
        "A shipment already has an active trip.",
    )


def test_create_trip_over_capacity_is_422(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID, capacity_kg=__import__("decimal").Decimal("10")))
    db_session.set_scalars("shipments", [make_shipment(OTHER_ID, SHIPMENT_ID)])
    db_session.set_scalar_for("trip_orders", None)
    assert_error(
        client.post("/api/trips", headers=headers, json=trip_payload()),
        422,
        "Shipment weight exceeds vehicle capacity.",
    )


def test_create_trip_concurrent_assignment_is_409(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    db_session.set_scalars("shipments", [make_shipment(OTHER_ID, SHIPMENT_ID)])
    db_session.set_scalar_for("trip_orders", None)
    db_session.fail_commit(IntegrityError("INSERT trip_orders", {}, Exception("unique")))
    assert_error(
        client.post("/api/trips", headers=headers, json=trip_payload()),
        409,
        "A shipment or vehicle was assigned concurrently.",
    )
    assert db_session.rollbacks == 1


def test_create_trip_empty_shipments_is_422(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    assert client.post("/api/trips", headers=headers, json=trip_payload(shipment_ids=[])).status_code == 422


def test_list_trips_bad_status_and_pagination_are_422(client, db_session, headers):
    set_current(db_session, UserRole.admin)
    assert client.get("/api/trips?status=unknown", headers=headers).status_code == 422
    assert client.get("/api/trips?offset=-1", headers=headers).status_code == 422


def test_list_trips_applies_status_filter(client, db_session, headers):
    set_current(db_session, UserRole.admin)
    db_session.set_scalars("trips", [])
    response = client.get("/api/trips?status=in_transit", headers=headers)
    assert response.status_code == 200
    assert any("trips.status" in query for query in db_session.queries)


def test_list_trips_wrong_role_is_403(client, db_session, headers):
    current = set_current(db_session, UserRole.shipper)
    current.role = SimpleNamespace(value="viewer")
    assert_error(
        client.get("/api/trips", headers=headers),
        403,
        "Not allowed.",
    )


def test_my_trips_admin_is_403(client, db_session, headers):
    set_current(db_session, UserRole.admin)
    assert_error(
        client.get("/api/trips/my", headers=headers),
        403,
        "Only transporters or shippers have 'my trips'.",
    )


def test_get_missing_trip_is_404(client, db_session, headers):
    set_current(db_session, UserRole.admin)
    db_session.set(Trip, None)
    assert_error(
        client.get(f"/api/trips/{TRIP_ID}", headers=headers),
        404,
        "Trip not found.",
    )


def test_get_other_transporter_trip_is_403(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Trip, make_trip(VEHICLE_ID, TRIP_ID))
    db_session.set(Vehicle, make_vehicle(OTHER_ID, VEHICLE_ID))
    db_session.set_scalar_for("trip_orders", None)
    assert_error(
        client.get(f"/api/trips/{TRIP_ID}", headers=headers),
        403,
        "Not allowed to view this trip.",
    )


@pytest.mark.parametrize(
    ("action", "status", "detail"),
    [
        ("accept", TripStatus.accepted, "Only proposed trips can be accepted."),
        ("reject", TripStatus.accepted, "Only proposed trips can be rejected."),
        ("start", TripStatus.proposed, "Only accepted trips can be started."),
        ("complete", TripStatus.proposed, "Only in_transit trips can be completed."),
        ("cancel", TripStatus.completed, "Trip cannot be cancelled in its current state."),
    ],
)
def test_trip_status_transition_conflicts_are_409(
    client, db_session, headers, action, status, detail
):
    set_current(db_session, UserRole.transporter)
    trip_row = make_trip(VEHICLE_ID, TRIP_ID, status)
    db_session.set(Trip, trip_row)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    assert_error(
        client.patch(f"/api/trips/{TRIP_ID}/{action}", headers=headers),
        409,
        detail,
    )
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)


def test_start_trip_missing_vehicle_is_403(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Trip, make_trip(VEHICLE_ID, TRIP_ID, TripStatus.accepted))
    db_session.set(Vehicle, None)
    assert_error(
        client.patch(f"/api/trips/{TRIP_ID}/start", headers=headers),
        403,
        "Only the owning transporter can manage this trip.",
    )


def test_manage_trip_not_owner_is_403(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Trip, make_trip(VEHICLE_ID, TRIP_ID))
    db_session.set(Vehicle, make_vehicle(OTHER_ID, VEHICLE_ID))
    assert_error(
        client.patch(f"/api/trips/{TRIP_ID}/accept", headers=headers),
        403,
        "Only the owning transporter can manage this trip.",
    )


@pytest.mark.parametrize("status", [TripStatus.accepted, TripStatus.in_transit])
def test_reroute_trip_success_updates_distance_duration_and_locks(
    client, db_session, headers, status
):
    set_current(db_session, UserRole.transporter)
    trip_row = make_trip(VEHICLE_ID, TRIP_ID, status)
    trip_row.total_distance_km = None
    trip_row.estimated_duration_hours = None
    db_session.set(Trip, trip_row)
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))

    response = client.patch(
        f"/api/trips/{TRIP_ID}/reroute",
        headers=headers,
        json={"additional_km": 8.5, "additional_minutes": 30, "reason": "Traffic"},
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert isinstance(body["total_distance_km"], (int, float))
    assert isinstance(body["estimated_duration_hours"], (int, float))
    assert body["total_distance_km"] == pytest.approx(8.5)
    assert body["estimated_duration_hours"] == pytest.approx(0.5)
    assert body["updated_at"] is not None
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)


def test_reroute_trip_missing_is_404(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Trip, None)
    assert_error(
        client.patch(
            f"/api/trips/{TRIP_ID}/reroute",
            headers=headers,
            json={"additional_km": 5, "additional_minutes": 15},
        ),
        404,
        "Trip not found.",
    )


def test_reroute_trip_wrong_owner_is_403(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    db_session.set(Trip, make_trip(VEHICLE_ID, TRIP_ID, TripStatus.in_transit))
    db_session.set(Vehicle, make_vehicle(OTHER_ID, VEHICLE_ID))
    assert_error(
        client.patch(
            f"/api/trips/{TRIP_ID}/reroute",
            headers=headers,
            json={"additional_km": 5, "additional_minutes": 15},
        ),
        403,
        "Only the owning transporter can manage this trip.",
    )


@pytest.mark.parametrize(
    "status",
    [TripStatus.proposed, TripStatus.completed, TripStatus.cancelled],
)
def test_reroute_trip_invalid_status_is_409_and_locks(
    client, db_session, headers, status
):
    set_current(db_session, UserRole.transporter)
    db_session.set(Trip, make_trip(VEHICLE_ID, TRIP_ID, status))
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    assert_error(
        client.patch(
            f"/api/trips/{TRIP_ID}/reroute",
            headers=headers,
            json={"additional_km": 5, "additional_minutes": 15},
        ),
        409,
        "Only accepted or in_transit trips can be rerouted.",
    )
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)


def test_reroute_trip_negative_values_is_422(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    response = client.patch(
        f"/api/trips/{TRIP_ID}/reroute",
        headers=headers,
        json={"additional_km": -1, "additional_minutes": -5},
    )
    assert response.status_code == 422


# ---------------------------------------------------------------------------
# Bookings
# ---------------------------------------------------------------------------

def test_create_booking_wrong_role_is_403(client, db_session, headers):
    set_current(db_session, UserRole.transporter)
    assert_error(
        client.post("/api/bookings", headers=headers, json={"trip_id": str(TRIP_ID)}),
        403,
        "Only shippers can create bookings.",
    )


def test_create_booking_without_shipper_profile_is_403(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set_get(ShipperProfile, USER_ID, None)
    assert_error(
        client.post("/api/bookings", headers=headers, json={"trip_id": str(TRIP_ID)}),
        403,
        "Shipper profile not found.",
    )


def test_create_booking_missing_trip_is_404(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set_get(ShipperProfile, USER_ID, make_shipper_profile(USER_ID))
    db_session.set(Trip, None)
    assert_error(
        client.post("/api/bookings", headers=headers, json={"trip_id": str(TRIP_ID)}),
        404,
        "Trip not found.",
    )


def test_create_booking_invalid_trip_status_is_409(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set_get(ShipperProfile, USER_ID, make_shipper_profile(USER_ID))
    db_session.set(Trip, make_trip(VEHICLE_ID, TRIP_ID, TripStatus.in_transit))
    assert_error(
        client.post("/api/bookings", headers=headers, json={"trip_id": str(TRIP_ID)}),
        409,
        "Booking not allowed for this trip status.",
    )


def test_create_booking_without_shipment_in_trip_is_403(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set_get(ShipperProfile, USER_ID, make_shipper_profile(USER_ID))
    db_session.set(Trip, make_trip(VEHICLE_ID, TRIP_ID))
    db_session.set_scalar_for("trip_orders", None)
    assert_error(
        client.post("/api/bookings", headers=headers, json={"trip_id": str(TRIP_ID)}),
        403,
        "You have no shipment in this trip.",
    )


def test_duplicate_booking_is_409(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set_get(ShipperProfile, USER_ID, make_shipper_profile(USER_ID))
    db_session.set(Trip, make_trip(VEHICLE_ID, TRIP_ID))
    db_session.set_scalar_for("trip_orders", TRIP_ID)
    db_session.fail_commit(IntegrityError("INSERT bookings", {}, Exception("unique")))
    assert_error(
        client.post("/api/bookings", headers=headers, json={"trip_id": str(TRIP_ID)}),
        409,
        "Booking already exists for this trip and shipper.",
    )
    assert db_session.rollbacks == 1


def test_list_bookings_bad_status_is_422(client, db_session, headers):
    set_current(db_session, UserRole.admin)
    assert client.get("/api/bookings?status=unknown", headers=headers).status_code == 422


def test_get_missing_booking_is_404(client, db_session, headers):
    set_current(db_session, UserRole.admin)
    db_session.set(Booking, None)
    assert_error(
        client.get(f"/api/bookings/{BOOKING_ID}", headers=headers),
        404,
        "Booking not found.",
    )


def test_get_other_booking_is_403(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set(Booking, make_booking(TRIP_ID, OTHER_ID, BOOKING_ID))
    db_session.set_get(Trip, TRIP_ID, make_trip(VEHICLE_ID, TRIP_ID))
    assert_error(
        client.get(f"/api/bookings/{BOOKING_ID}", headers=headers),
        403,
        "Not allowed to view this booking.",
    )


@pytest.mark.parametrize(
    ("action", "detail"),
    [
        ("accept", "Only the owning transporter can accept this booking."),
        ("reject", "Only the owning transporter can reject this booking."),
    ],
)
def test_booking_transition_non_owner_is_403(client, db_session, headers, action, detail):
    set_current(db_session, UserRole.transporter)
    db_session.set(Booking, make_booking(TRIP_ID, OTHER_ID, BOOKING_ID))
    db_session.set_get(Trip, TRIP_ID, make_trip(VEHICLE_ID, TRIP_ID))
    db_session.set(Vehicle, make_vehicle(OTHER_ID, VEHICLE_ID))
    assert_error(
        client.patch(f"/api/bookings/{BOOKING_ID}/{action}", headers=headers),
        403,
        detail,
    )


@pytest.mark.parametrize(
    ("action", "status", "detail"),
    [
        ("accept", BookingStatus.accepted, "Only pending bookings can be accepted."),
        ("reject", BookingStatus.rejected, "Only pending bookings can be rejected."),
    ],
)
def test_booking_transition_conflicts_are_409(client, db_session, headers, action, status, detail):
    set_current(db_session, UserRole.transporter)
    db_session.set(Booking, make_booking(TRIP_ID, OTHER_ID, BOOKING_ID, status))
    db_session.set_get(Trip, TRIP_ID, make_trip(VEHICLE_ID, TRIP_ID))
    db_session.set(Vehicle, make_vehicle(USER_ID, VEHICLE_ID))
    assert_error(
        client.patch(f"/api/bookings/{BOOKING_ID}/{action}", headers=headers),
        409,
        detail,
    )
    assert any("FOR UPDATE" in query for query in db_session.lock_queries)


def test_cancel_booking_unauthorized_is_403(client, db_session, headers):
    set_current(db_session, UserRole.shipper)
    db_session.set(Booking, make_booking(TRIP_ID, OTHER_ID, BOOKING_ID))
    db_session.set_get(Trip, TRIP_ID, make_trip(VEHICLE_ID, TRIP_ID))
    assert_error(
        client.patch(f"/api/bookings/{BOOKING_ID}/cancel", headers=headers),
        403,
        "Not authorized to cancel this booking.",
    )


def test_cancel_completed_booking_is_409(client, db_session, headers):
    set_current(db_session, UserRole.admin)
    db_session.set(Booking, make_booking(TRIP_ID, OTHER_ID, BOOKING_ID, BookingStatus.completed))
    assert_error(
        client.patch(f"/api/bookings/{BOOKING_ID}/cancel", headers=headers),
        409,
        "Booking cannot be cancelled in its current state.",
    )
