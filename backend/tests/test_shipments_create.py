"""Contract tests for POST /api/shipments (the Requester publish flow)."""

from datetime import datetime, timedelta, timezone
from uuid import UUID

import pytest

from app.models.enums import UserRole
from app.models.profile import Profile, ShipperProfile
from app.models.shipment import Shipment
from fakes import (
    profile as make_profile,
    shipment as make_shipment,
    shipper_profile as make_shipper_profile,
)

USER_ID = UUID("00000000-0000-0000-0000-0000000000aa")
_FUTURE = datetime.now(timezone.utc)

BODY = {
    "pickup_location": "Tumakuru",
    "pickup_latitude": 13.2,
    "pickup_longitude": 77.1,
    "destination": "Nelamangala",
    "destination_latitude": 13.0,
    "destination_longitude": 77.0,
    "goods_type": "Rice",
    "quantity_kg": 500,
    "is_perishable": False,
    # This is the exact value the Flutter UI sent before the fix.
    "urgency": "standard",
    "pickup_time": (_FUTURE + timedelta(hours=1)).isoformat(),
    "delivery_deadline": (_FUTURE + timedelta(days=1)).isoformat(),
    "vehicle_preference": "Any available vehicle",
    "additional_notes": "",
}


@pytest.fixture
def headers(enable_dev_auth):
    return {"X-Dev-User-Id": str(USER_ID)}


@pytest.fixture(autouse=True)
def disable_background_optimization(monkeypatch):
    from app.optimization import service

    monkeypatch.setattr(service, "auto_optimize_after_shipment", lambda _requested_by: None)


def setup_profile(db, role=UserRole.shipper, *, with_shipper_profile=True):
    db.set_get(Profile, USER_ID, make_profile(role, USER_ID))
    db.set_get(
        ShipperProfile,
        USER_ID,
        make_shipper_profile(USER_ID) if with_shipper_profile else None,
    )


@pytest.mark.parametrize(
    ("urgency", "stored"),
    [
        ("standard", "normal"),
        ("priority", "urgent"),
        ("critical", "urgent"),
        ("normal", "normal"),
    ],
)
def test_create_shipment_accepts_ui_urgency_values(
    client, db_session, headers, urgency, stored
):
    setup_profile(db_session)
    body = dict(BODY, urgency=urgency)

    response = client.post("/api/shipments", headers=headers, json=body)

    assert response.status_code == 201, response.text
    assert response.json()["urgency"] == stored
    assert db_session.commits == 1
    assert db_session.rollbacks == 0


def test_create_shipment_schedules_route_reoptimization(
    client, db_session, headers, monkeypatch
):
    setup_profile(db_session)
    scheduled = []
    monkeypatch.setattr(
        "app.optimization.service.auto_optimize_after_shipment",
        lambda requested_by: scheduled.append(requested_by),
    )

    response = client.post("/api/shipments", headers=headers, json=BODY)

    assert response.status_code == 201, response.text
    assert scheduled == [USER_ID]


def test_create_shipment_requires_auth(client):
    response = client.post("/api/shipments", json=BODY)
    assert response.status_code == 401
    assert response.json() == {
        "detail": "Missing or invalid Authorization header. Use Bearer <Supabase JWT>."
    }


def test_create_shipment_rejects_wrong_role(client, db_session, headers):
    setup_profile(db_session, UserRole.transporter, with_shipper_profile=False)

    response = client.post("/api/shipments", headers=headers, json=BODY)

    assert response.status_code == 403
    assert response.json() == {"detail": "Only shippers can perform this action."}
    assert db_session.commits == 0


def test_create_shipment_requires_shipper_profile(client, db_session, headers):
    setup_profile(db_session, with_shipper_profile=False)

    response = client.post("/api/shipments", headers=headers, json=BODY)

    assert response.status_code == 403
    assert response.json() == {
        "detail": "Shipper profile not found. Complete shipper setup first."
    }
    assert db_session.commits == 0


@pytest.mark.parametrize(
    "deadline",
    ["2026-12-01T08:00:00Z", "2026-12-01T09:00:00Z"],
)
def test_create_shipment_rejects_deadline_not_after_pickup(
    client, db_session, headers, deadline
):
    setup_profile(db_session)

    response = client.post(
        "/api/shipments", headers=headers, json=dict(BODY, delivery_deadline=deadline)
    )

    assert response.status_code == 422
    assert response.json() == {"detail": "delivery_deadline must be after pickup_time."}
    assert db_session.commits == 0


def test_create_shipment_rejects_expired_deadline(client, db_session, headers):
    setup_profile(db_session)
    now = datetime.now(timezone.utc)
    pickup = now - timedelta(days=2)
    deadline = now - timedelta(days=1)

    response = client.post(
        "/api/shipments",
        headers=headers,
        json=dict(
            BODY,
            pickup_time=pickup.isoformat(),
            delivery_deadline=deadline.isoformat(),
        ),
    )

    assert response.status_code == 422
    assert response.json() == {"detail": "delivery_deadline must be in the future."}
    assert db_session.commits == 0


def test_update_shipment_can_reschedule_expired_pending_shipment(
    client, db_session, headers
):
    setup_profile(db_session)
    now = datetime.now(timezone.utc)
    shipment = make_shipment(USER_ID)
    shipment.pickup_time = now - timedelta(days=2)
    shipment.delivery_deadline = now - timedelta(days=1)
    db_session.set(Shipment, shipment)

    pickup = now + timedelta(hours=1)
    deadline = now + timedelta(days=1)
    response = client.patch(
        f"/api/shipments/{shipment.id}",
        headers=headers,
        json={
            "pickup_time": pickup.isoformat(),
            "delivery_deadline": deadline.isoformat(),
        },
    )

    assert response.status_code == 200, response.text
    returned_deadline = datetime.fromisoformat(
        response.json()["delivery_deadline"].replace("Z", "+00:00")
    )
    assert returned_deadline == deadline
    assert db_session.commits == 1


@pytest.mark.parametrize("quantity", [0, -1])
def test_create_shipment_rejects_non_positive_weight(client, db_session, headers, quantity):
    setup_profile(db_session)

    response = client.post(
        "/api/shipments", headers=headers, json=dict(BODY, quantity_kg=quantity)
    )

    assert response.status_code == 422
    assert "quantity_kg" in response.text
    assert db_session.commits == 0


def test_create_shipment_rejects_unknown_urgency_with_clear_detail(
    client, db_session, headers
):
    setup_profile(db_session)

    response = client.post(
        "/api/shipments", headers=headers, json=dict(BODY, urgency="express")
    )

    assert response.status_code == 422
    assert "Urgency must be normal or urgent" in response.json()["detail"]
    assert db_session.commits == 0
