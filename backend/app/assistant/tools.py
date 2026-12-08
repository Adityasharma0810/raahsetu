"""Logic behind the tool gateway (``/internal/agent/tools/*``).

Each function receives the user already resolved from the Lyzr session id. The
model never supplies a user id. Read tools reuse the existing route functions
so ownership/role rules are not duplicated. ``propose_*`` tools only validate
and *store* a pending action; they never write domain data.

Business-rule problems come back as ``{"ok": False, "error": <code>, ...}`` so
the agent can explain them; auth/role problems raise HTTP errors.
"""

from __future__ import annotations

import re
from datetime import datetime, timedelta
from typing import Any
from uuid import UUID

from fastapi import HTTPException, status
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.assistant import locations, pricing
from app.assistant.protocol import MAX_WEIGHT_KG, VEHICLES
from app.assistant.service import IST, audit, store_proposal, utcnow
from app.core.config import settings
from app.models.assistant import AssistantSession
from app.models.enums import AssignmentStatus, ShipmentStatus, VehicleStatus
from app.models.profile import Profile
from app.models.shipment import Shipment
from app.models.trip import TripOrder
from app.models.vehicle import Vehicle
from app.schemas.shipment import ShipmentResponse
from app.schemas.trip import TripResponse
from app.schemas.vehicle import VehicleResponse

_CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f]")
_UUID = re.compile(r"\b[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\b", re.IGNORECASE)
_ACTIVE = {AssignmentStatus.proposed, AssignmentStatus.accepted, AssignmentStatus.in_transit}
MAX_RESULTS = 5


def fail(code: str, message: str, **extra: Any) -> dict[str, Any]:
    return {"ok": False, "error": code, "message": message, **extra}


def _require_role(profile: Profile, role: str) -> None:
    if profile.role.value != role:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This tool is not available for this user.")


def _clean(text: str | None, limit: int) -> str:
    return _CONTROL.sub("", text or "").strip()[:limit]


def _aware(value: datetime) -> datetime:
    return value if value.tzinfo else value.replace(tzinfo=IST)


def _fmt(value: datetime) -> str:
    return _aware(value).astimezone(IST).strftime("%d %b %Y, %I:%M %p")


def _kg(value: Any) -> float:
    return float(value)


# --------------------------------------------------------------------------
# Shared / read tools
# --------------------------------------------------------------------------
def get_profile(db: Session, session: AssistantSession, profile: Profile) -> dict[str, Any]:
    return {
        "ok": True,
        "first_name": (profile.full_name or "").split(" ")[0],
        "role": session.role,
        "business_name": profile.business_name,
        "base_town": profile.base_location_name,
        "locale": session.locale,
    }


def resolve_location(q: str) -> dict[str, Any]:
    found = locations.resolve(_clean(q, 80))
    if found["match"] is not None:
        return {"ok": True, "match": found["match"].public(), "candidates": []}
    if found["candidates"]:
        return {"ok": True, "match": None, "candidates": [c.public() for c in found["candidates"]],
                "hint": "Ask the user which one they mean."}
    return {"ok": True, "match": None, "candidates": [],
            "known_locations": [loc.name for loc in locations.LOCATIONS],
            "hint": "That place is not supported yet. Offer the known locations."}


def get_price_estimate(pickup: str, delivery: str, weight_kg: float, pooled: bool) -> dict[str, Any]:
    a, b = locations.resolve(pickup)["match"], locations.resolve(delivery)["match"]
    if a is None or b is None:
        return fail("unknown_location", "Use resolve_location first; one of the places is not recognised.")
    if a.id == b.id:
        return fail("same_location", "Pickup and delivery must be different.")
    if not (0 < weight_kg <= MAX_WEIGHT_KG):
        return fail("bad_weight", f"Weight must be between 0 and {MAX_WEIGHT_KG} kg.")
    return {"ok": True, "pickup": a.public(), "delivery": b.public(), "weight_kg": weight_kg,
            **pricing.estimate(a.id, b.id, weight_kg, pooled)}


# --------------------------------------------------------------------------
# Requester tools
# --------------------------------------------------------------------------
def _shipment_view(row: Shipment) -> dict[str, Any]:
    data = ShipmentResponse.model_validate(row).model_dump(mode="json")
    keys = ("id", "goods_type", "quantity_kg", "pickup_location", "destination", "pickup_time",
            "delivery_deadline", "urgency", "is_perishable", "vehicle_preference", "status")
    return {k: data.get(k) for k in keys}


def list_my_shipments(db: Session, profile: Profile, status_filter: str | None, limit: int) -> dict[str, Any]:
    from app.api.routes.shipments import list_shipments

    _require_role(profile, "shipper")
    wanted = None
    if status_filter:
        try:
            wanted = ShipmentStatus(status_filter)
        except ValueError:
            return fail("bad_status", f"status must be one of {[s.value for s in ShipmentStatus]}")
    rows = list_shipments(db=db, current_profile=profile, status_filter=wanted, goods_type=None,
                          urgency=None, limit=max(1, min(limit, 10)), offset=0)
    return {"ok": True, "count": len(rows), "shipments": [_shipment_view(r) for r in rows]}


def get_shipment(db: Session, profile: Profile, shipment_id: UUID) -> dict[str, Any]:
    _require_role(profile, "shipper")
    row = db.scalar(select(Shipment).where(Shipment.id == shipment_id))
    if row is None or row.shipper_id != profile.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Shipment not found.")
    view = _shipment_view(row)
    assignment = None
    for order in getattr(row, "trip_orders", None) or []:
        if order.assignment_status in (AssignmentStatus.cancelled, AssignmentStatus.released):
            continue
        trip = order.trip
        stops = sorted((s for s in trip.trip_stops if s.shipment_id == row.id), key=lambda s: s.stop_sequence)
        assignment = {
            "assignment_status": getattr(order.assignment_status, "value", None),
            "trip_status": getattr(trip.status, "value", None),
            "stops": [
                {"type": s.stop_type.value, "location": s.location_name, "completed": bool(s.completed)}
                for s in stops
            ],
        }
        break
    return {"ok": True, "shipment": view, "assignment": assignment}


class ProposeCreateShipment(BaseModel):
    model_config = ConfigDict(extra="ignore")  # lat/lng, user_id etc. are ignored

    pickup_location: str = Field(min_length=1, max_length=80)
    destination: str = Field(min_length=1, max_length=80)
    goods_type: str = Field(min_length=1, max_length=80)
    quantity_kg: float = Field(gt=0)
    is_perishable: bool = False
    urgency: str = "normal"
    pickup_time: datetime
    pickup_window_end: datetime | None = None
    delivery_deadline: datetime
    vehicle_preference: str | None = None
    additional_notes: str | None = Field(default=None, max_length=500)

    @field_validator("quantity_kg")
    @classmethod
    def _bounded(cls, value: float) -> float:
        if value > MAX_WEIGHT_KG:
            raise ValueError(f"quantity_kg must be at most {MAX_WEIGHT_KG}")
        return value


def propose_create_shipment(
    db: Session, session: AssistantSession, profile: Profile, body: ProposeCreateShipment,
    *, coordinates: tuple[float, float, float, float] | None = None,
) -> dict[str, Any]:
    from app.api.routes.shipments import _normalize_urgency

    _require_role(profile, "shipper")
    if coordinates is None:
        a = locations.resolve(body.pickup_location)
        b = locations.resolve(body.destination)
        for label, found, raw in (("pickup", a, body.pickup_location), ("destination", b, body.destination)):
            if found["match"] is None:
                return fail("unknown_location", f"Could not recognise the {label} place '{_clean(raw, 40)}'.",
                            candidates=[c.public() for c in found["candidates"]],
                            known_locations=[loc.name for loc in locations.LOCATIONS])
        pickup_loc, drop_loc = a["match"], b["match"]
        if pickup_loc.id == drop_loc.id:
            return fail("same_location", "Pickup and delivery must be different places.")
        pickup_label, drop_label = pickup_loc.short_label, drop_loc.short_label
        pickup_name, drop_name = pickup_loc.name, drop_loc.name
        coordinates = (pickup_loc.latitude, pickup_loc.longitude, drop_loc.latitude, drop_loc.longitude)
        estimate = pricing.estimate(pickup_loc.id, drop_loc.id, body.quantity_kg, pooled=True)["total_inr"]
    else:
        if coordinates[:2] == coordinates[2:]:
            return fail("same_location", "Pickup and delivery must be different places.")
        pickup_label = _clean(body.pickup_location, 80)
        drop_label = _clean(body.destination, 80)
        if not pickup_label or not drop_label:
            return fail("unknown_location", "Provide a name for each stop.")
        pickup_name = f"{pickup_label} ({coordinates[0]:g}, {coordinates[1]:g})"
        drop_name = f"{drop_label} ({coordinates[2]:g}, {coordinates[3]:g})"
        estimate = None

    pickup, deadline = _aware(body.pickup_time), _aware(body.delivery_deadline)
    now = utcnow()
    if pickup.astimezone(IST).date() < now.astimezone(IST).date():
        return fail("pickup_in_past", "Pickup date cannot be in the past.")
    if pickup > now + timedelta(days=90):
        return fail("pickup_too_far", "Pickup must be within 90 days.")
    if deadline <= pickup:
        return fail("bad_deadline", "Delivery deadline must be after pickup time.")
    window_end = _aware(body.pickup_window_end) if body.pickup_window_end else None
    if window_end is not None and not pickup <= window_end <= deadline:
        return fail("bad_pickup_window", "The pickup window must end between pickup time and the delivery deadline.")
    if deadline > pickup + timedelta(days=30):
        return fail("deadline_too_far", "Delivery deadline must be within 30 days of pickup.")

    try:
        urgency = _normalize_urgency(body.urgency) or "normal"
    except HTTPException:
        return fail("bad_urgency", "urgency must be normal or urgent.")
    goods = _clean(body.goods_type, 80)
    if not goods:
        return fail("bad_goods", "goods_type is required.")
    vehicle_pref = next((v for v in VEHICLES if v.lower() == (body.vehicle_preference or "").strip().lower()),
                        "Any available vehicle")
    notes = _clean(body.additional_notes, 500)

    display = {
        "Cargo": goods,
        "Weight": f"{body.quantity_kg:g} kg",
        "Route": f"{pickup_name} → {drop_name}",
        "Pickup": f"{_fmt(pickup)}–{_fmt(window_end)}" if window_end else _fmt(pickup),
        "Deadline": _fmt(deadline),
        "Vehicle": vehicle_pref,
        "Urgency": urgency,
    }
    if estimate is not None:
        display["Estimated price"] = f"₹{estimate:,} (estimate)"
    payload = {
        "pickup_location": pickup_label,
        "pickup_latitude": coordinates[0],
        "pickup_longitude": coordinates[1],
        "destination": drop_label,
        "destination_latitude": coordinates[2],
        "destination_longitude": coordinates[3],
        "goods_type": goods,
        "quantity_kg": body.quantity_kg,
        "is_perishable": body.is_perishable,
        "urgency": urgency,
        "pickup_time": pickup.isoformat(),
        "pickup_window_end": window_end.isoformat() if window_end else None,
        "delivery_deadline": deadline.isoformat(),
        "vehicle_preference": vehicle_pref,
        "additional_notes": notes,
        # Display-only facts for the confirmation sheet; stripped before execution.
        "_display": display,
    }
    summary = (f"{body.quantity_kg:g} kg {goods}, {pickup_name} → {drop_name}, "
               f"pickup {_fmt(pickup)}, deadline {_fmt(deadline)}")
    action, already = store_proposal(db, session, "create_shipment", payload, summary)
    return _proposal_response(action, already, **({"estimate_inr": estimate} if estimate is not None else {}))


# --------------------------------------------------------------------------
# Porter tools
# --------------------------------------------------------------------------
def list_vehicles(db: Session, profile: Profile) -> dict[str, Any]:
    from app.api.routes.vehicles import list_vehicles as route_list

    _require_role(profile, "transporter")
    rows = route_list(db=db, current_profile=profile, limit=20, offset=0)
    out = []
    for row in rows:
        v = VehicleResponse.model_validate(row).model_dump(mode="json")
        out.append({k: v.get(k) for k in ("id", "vehicle_name", "vehicle_type", "capacity_kg", "status",
                                          "current_location_name")})
    return {"ok": True, "count": len(out), "vehicles": out}


def list_available_loads(
    db: Session, profile: Profile, *, pickup: str | None, destination: str | None,
    max_weight_kg: float | None, vehicle_id: UUID | None, limit: int,
    requested_ids: set[str] | None = None,
) -> dict[str, Any]:
    from app.api.routes.shipments import list_shipments

    _require_role(profile, "transporter")
    pickup_loc = destination_loc = None
    if pickup:
        pickup_loc = locations.resolve(pickup)["match"]
        if pickup_loc is None:
            return fail("unknown_location", "Pickup place not recognised; call resolve_location.")
    if destination:
        destination_loc = locations.resolve(destination)["match"]
        if destination_loc is None:
            return fail("unknown_location", "Destination place not recognised; call resolve_location.")
    capacity = None
    if vehicle_id is not None:
        vehicle = db.scalar(select(Vehicle).where(Vehicle.id == vehicle_id))
        if vehicle is None or vehicle.transporter_id != profile.id:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
        capacity = _kg(vehicle.capacity_kg)

    rows = list_shipments(db=db, current_profile=profile, status_filter=None, goods_type=None,
                          urgency=None, limit=50, offset=0)
    items: list[tuple[datetime, dict[str, Any]]] = []
    for row in rows:
        if pickup_loc and not locations.label_matches(row.pickup_location, pickup_loc):
            continue
        if destination_loc and not locations.label_matches(row.destination, destination_loc):
            continue
        weight = _kg(row.quantity_kg)
        if max_weight_kg is not None and weight > max_weight_kg:
            continue
        item = _shipment_view(row)
        if capacity is not None:
            item["fits_vehicle"] = weight <= capacity
        a, b = locations.find_by_label(row.pickup_location), locations.find_by_label(row.destination)
        item["estimated_price_inr"] = (
            pricing.estimate(a.id, b.id, weight, pooled=True)["total_inr"] if a and b and a.id != b.id else None
        )
        items.append((_aware(row.pickup_time), item))
    requested = requested_ids or set()
    items.sort(key=lambda pair: (pair[1]["id"] not in requested, pair[0]))
    requested_count = sum(item["id"] in requested for _, item in items)
    count = max(requested_count, max(1, min(limit, MAX_RESULTS)))
    top = [item for _, item in items[:count]]
    return {"ok": True, "count": len(top), "total_matching": len(items), "loads": top,
            "note": "Prices are illustrative estimates, not guaranteed earnings."}


def list_my_trips(db: Session, profile: Profile, status_filter: str | None, limit: int) -> dict[str, Any]:
    from app.api.routes.trips import list_my_trips as route_list
    from app.models.enums import TripStatus

    _require_role(profile, "transporter")
    wanted = None
    if status_filter:
        try:
            wanted = TripStatus(status_filter)
        except ValueError:
            return fail("bad_status", f"status must be one of {[s.value for s in TripStatus]}")
    rows = route_list(db=db, current_profile=profile, limit=max(1, min(limit, 10)), offset=0, status_filter=wanted)
    trips = []
    for row in rows:
        data = TripResponse.model_validate(row).model_dump(mode="json")
        trips.append({
            "id": data["id"], "status": data.get("status"), "total_cargo_kg": data.get("total_cargo_kg"),
            "vehicle": (data.get("vehicle") or {}).get("vehicle_name") or (data.get("vehicle") or {}).get("vehicle_type"),
            "stops": [
                {"sequence": s["stop_sequence"], "type": s["stop_type"], "location": s["location_name"],
                 "completed": bool(s.get("completed"))}
                for s in sorted(data.get("trip_stops") or [], key=lambda s: s["stop_sequence"])
            ],
        })
    return {"ok": True, "count": len(trips), "trips": trips}


def _agent_load_summary(row: dict[str, Any]) -> dict[str, Any]:
    summary = {key: row[key] for key in ("id", "goods_type", "quantity_kg", "status")}
    summary["goods_type"] = _clean(summary["goods_type"], 80)
    for field in ("pickup_location", "destination"):
        label = row.get(field) or ""
        place = locations.find_by_label(label)
        if place:
            summary[field] = place.town
        elif re.fullmatch(r"[A-Za-z]{1,5}-[0-9]{1,12}", label):
            summary[field] = label
    return summary


def recent_app_records(db: Session, profile: Profile, message: str = "") -> dict[str, Any]:
    """Give the agent visible record IDs and short labels for resolving requests."""
    if profile.role.value == "shipper":
        owned = list_my_shipments(db, profile, None, MAX_RESULTS)["shipments"]
        return {"my_shipments": [_agent_load_summary(row) for row in owned]}

    requested = set(_UUID.findall(message.lower()))
    vehicles = list_vehicles(db, profile)["vehicles"]
    vehicles.sort(key=lambda row: row["id"] not in requested)
    vehicle_count = max(MAX_RESULTS, sum(row["id"] in requested for row in vehicles))
    trips = list_my_trips(db, profile, None, MAX_RESULTS)["trips"]
    loads = list_available_loads(
        db, profile, pickup=None, destination=None,
        max_weight_kg=None, vehicle_id=None, limit=MAX_RESULTS, requested_ids=requested,
    )["loads"]
    return {
        "my_vehicles": [{
            "id": row["id"], "vehicle_name": _clean(row["vehicle_name"], 80),
            "capacity_kg": row["capacity_kg"], "status": row["status"],
        } for row in vehicles[:vehicle_count]],
        "my_trips": [{
            "id": row["id"], "vehicle": _clean(row["vehicle"], 80),
            "status": row["status"], "total_cargo_kg": row["total_cargo_kg"],
        } for row in trips],
        "available_loads": [_agent_load_summary(row) for row in loads],
    }


class ProposeClaimLoad(BaseModel):
    model_config = ConfigDict(extra="ignore")

    vehicle_id: UUID
    shipment_ids: list[UUID] = Field(min_length=1, max_length=MAX_RESULTS)


def propose_claim_load(
    db: Session, session: AssistantSession, profile: Profile, body: ProposeClaimLoad
) -> dict[str, Any]:
    _require_role(profile, "transporter")
    if len(set(body.shipment_ids)) != len(body.shipment_ids):
        return fail("duplicate_loads", "Each load can be listed only once.")
    vehicle = db.scalar(select(Vehicle).where(Vehicle.id == body.vehicle_id))
    if vehicle is None or vehicle.transporter_id != profile.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    if vehicle.status != VehicleStatus.available:
        return fail("vehicle_unavailable", "That vehicle is not available right now.")
    shipments = list(db.scalars(select(Shipment).where(Shipment.id.in_(body.shipment_ids))).all())
    if len(shipments) != len(body.shipment_ids):
        return fail("load_not_found", "One or more loads were not found.")
    if any(s.status != ShipmentStatus.pending for s in shipments):
        return fail("load_unavailable", "One or more loads are no longer available.")
    taken = select(TripOrder.id).where(
        TripOrder.shipment_id.in_(body.shipment_ids), TripOrder.assignment_status.in_(_ACTIVE)
    ).limit(1)
    if db.scalar(taken) is not None:
        return fail("load_unavailable", "One or more loads already have a porter.")
    total = sum(_kg(s.quantity_kg) for s in shipments)
    capacity = _kg(vehicle.capacity_kg)
    if total > capacity:
        return fail("over_capacity", f"Total {total:g} kg is more than the vehicle capacity of {capacity:g} kg.",
                    total_kg=total, capacity_kg=capacity)

    ordered = sorted(shipments, key=lambda s: [str(i) for i in body.shipment_ids].index(str(s.id)))
    legs = [f"{s.pickup_location} → {s.destination} ({_kg(s.quantity_kg):g} kg {s.goods_type})" for s in ordered]
    vehicle_name = vehicle.vehicle_name or vehicle.vehicle_type
    payload = {
        "vehicle_id": str(vehicle.id),
        "shipment_ids": [str(i) for i in body.shipment_ids],
        "_display": {
            "Vehicle": f"{vehicle_name} ({capacity:g} kg)",
            "Loads": "; ".join(legs),
            "Total weight": f"{total:g} kg",
        },
    }
    summary = f"Claim {len(ordered)} load(s), {total:g} kg total, with {vehicle_name}: " + "; ".join(legs)
    action, already = store_proposal(db, session, "claim_load", payload, summary)
    return _proposal_response(action, already)


# --------------------------------------------------------------------------
# Escalation
# --------------------------------------------------------------------------
ESCALATION_CATEGORIES = ("accident", "dispute", "payment", "harassment", "emergency", "other")


def escalate_to_human(db: Session, session: AssistantSession, profile: Profile, category: str) -> dict[str, Any]:
    category = category if category in ESCALATION_CATEGORIES else "other"
    # The free-text note is deliberately NOT stored: it may contain personal data.
    audit(db, "escalation", user_id=profile.id, session_id=session.id, category=category)
    contact = settings.assistant_support_contact
    return {
        "ok": True, "category": category, "support_contact": contact,
        "message": ("Tell the user a person from RaahSetu support will help"
                    + (f" and share this contact: {contact}." if contact else ". Ask them to use the Help option in the app.")
                    + " If anyone is in danger, tell them to call the emergency number 112 now."),
    }


# --------------------------------------------------------------------------
def _proposal_response(action: Any, already: bool, **extra: Any) -> dict[str, Any]:
    if already:
        return {"ok": True, "already_done": True, "status": action.status, "summary": action.summary,
                "message": "This exact request was already submitted. Do not propose it again."}
    return {
        "ok": True,
        "action_id": str(action.id),
        "kind": action.kind,
        "summary": action.summary,
        "expires_at": action.expires_at.isoformat(),
        "confirmation_required": True,
        "message": ("NOTHING has been created yet. Read the summary back to the user and tell them to review "
                    "and tap Confirm in the app. Never say it is done until they confirm."),
        **extra,
    }
