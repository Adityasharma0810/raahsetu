import pytest

USER_ID = "00000000-0000-0000-0000-000000000001"

SHIPMENT_BODY = {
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

PROTECTED_ROUTES = [
    ("GET", "/api/profiles/me", None),
    ("PATCH", "/api/profiles/me", {}),
    ("GET", f"/api/profiles/{USER_ID}", None),
    ("POST", "/api/profiles", {"full_name": "New", "role": "shipper"}),
    ("POST", "/api/vehicles", {"vehicle_type": "truck", "capacity_kg": 100}),
    ("GET", "/api/vehicles", None),
    ("GET", f"/api/vehicles/{USER_ID}", None),
    ("PATCH", f"/api/vehicles/{USER_ID}", {}),
    ("DELETE", f"/api/vehicles/{USER_ID}", None),
    ("POST", "/api/shipments", SHIPMENT_BODY),
    ("GET", "/api/shipments", None),
    ("GET", f"/api/shipments/{USER_ID}", None),
    ("PATCH", f"/api/shipments/{USER_ID}", {}),
    ("DELETE", f"/api/shipments/{USER_ID}", None),
    ("PATCH", f"/api/shipments/{USER_ID}/cancel", {}),
    ("POST", "/api/trips", {"vehicle_id": USER_ID, "shipment_ids": [USER_ID]}),
    ("GET", "/api/trips", None),
    ("GET", "/api/trips/my", None),
    ("GET", f"/api/trips/{USER_ID}", None),
    ("PATCH", f"/api/trips/{USER_ID}/accept", {}),
    ("PATCH", f"/api/trips/{USER_ID}/reject", {}),
    ("PATCH", f"/api/trips/{USER_ID}/cancel", {}),
    ("PATCH", f"/api/trips/{USER_ID}/start", {}),
    ("PATCH", f"/api/trips/{USER_ID}/complete", {}),
    ("POST", "/api/bookings", {"trip_id": USER_ID}),
    ("GET", "/api/bookings", None),
    ("GET", f"/api/bookings/{USER_ID}", None),
    ("PATCH", f"/api/bookings/{USER_ID}/accept", {}),
    ("PATCH", f"/api/bookings/{USER_ID}/reject", {}),
    ("PATCH", f"/api/bookings/{USER_ID}/cancel", {}),
]


@pytest.mark.parametrize(("method", "path", "payload"), PROTECTED_ROUTES)
def test_protected_route_requires_auth(client, method, path, payload):
    response = client.request(method, path, json=payload)
    assert response.status_code == 401
    assert response.json() == {
        "detail": "Missing or invalid Authorization header. Use Bearer <Supabase JWT>."
    }
