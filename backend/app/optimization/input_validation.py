"""Strict input validation for optimization requests.

Converts raw dict payloads (from the API layer) into engine data models,
collecting ALL problems into one error instead of failing on the first.
Rules enforced here (per the spec's hard-constraint list):

- required fields present and correctly typed
- coordinates finite and within WGS84 ranges — never silently coerced
- quantities strictly positive, finite, no NaN/inf
- datetimes timezone-aware (naive timestamps rejected)
- delivery_deadline strictly after pickup_time
- duplicate shipment/vehicle ids rejected
- shipment status vocabulary respected (cancelled/booked shipments may be
  supplied but are flagged; constraints.py refuses to assign them)
"""

from __future__ import annotations

import math
from datetime import datetime, timezone
from decimal import Decimal, InvalidOperation
from typing import Any, Mapping

from app.optimization.data_models import GeoPoint, Problem, Shipment, Vehicle

VALID_SHIPMENT_STATUSES = {"pending", "proposed", "booked", "in_transit", "delivered", "cancelled"}
VALID_URGENCY = {"normal", "urgent"}


class InputValidationError(ValueError):
    """Aggregated validation failure; ``errors`` lists every problem found."""

    def __init__(self, errors: list[str]) -> None:
        self.errors = list(errors)
        super().__init__("; ".join(self.errors))


def _err(errors: list[str], message: str) -> None:
    errors.append(message)


def parse_coordinate(value: Any, field_name: str, errors: list[str]) -> float | None:
    if value is None:
        _err(errors, f"{field_name} is required.")
        return None
    if isinstance(value, bool) or not isinstance(value, (int, float, str, Decimal)):
        _err(errors, f"{field_name} must be a number, got {type(value).__name__}.")
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        _err(errors, f"{field_name} must be a valid number, got {value!r}.")
        return None
    if not math.isfinite(number):
        _err(errors, f"{field_name} must be finite, got {value!r}.")
        return None
    return number


def parse_latitude_longitude(lat: Any, lon: Any, prefix: str, errors: list[str]) -> GeoPoint | None:
    latitude = parse_coordinate(lat, f"{prefix}_latitude", errors)
    longitude = parse_coordinate(lon, f"{prefix}_longitude", errors)
    if latitude is None or longitude is None:
        return None
    if not -90.0 <= latitude <= 90.0:
        _err(errors, f"{prefix}_latitude must be in [-90, 90], got {latitude}.")
        return None
    if not -180.0 <= longitude <= 180.0:
        _err(errors, f"{prefix}_longitude must be in [-180, 180], got {longitude}.")
        return None
    return GeoPoint(latitude=latitude, longitude=longitude)


def parse_datetime(value: Any, field_name: str, errors: list[str]) -> datetime | None:
    if isinstance(value, datetime):
        dt = value
    elif isinstance(value, str) and value.strip():
        try:
            dt = datetime.fromisoformat(value.replace("Z", "+00:00"))
        except ValueError:
            _err(errors, f"{field_name} must be an ISO-8601 datetime, got {value!r}.")
            return None
    else:
        _err(errors, f"{field_name} is required and must be a datetime.")
        return None
    if dt.tzinfo is None or dt.tzinfo.utcoffset(dt) is None:
        _err(errors, f"{field_name} must be timezone-aware (naive datetimes are rejected).")
        return None
    return dt


def parse_positive_decimal(value: Any, field_name: str, errors: list[str]) -> Decimal | None:
    if value is None:
        _err(errors, f"{field_name} is required.")
        return None
    try:
        number = Decimal(str(value))
    except (InvalidOperation, ValueError):
        _err(errors, f"{field_name} must be a valid decimal number, got {value!r}.")
        return None
    if not number.is_finite():
        _err(errors, f"{field_name} must be finite, got {value!r}.")
        return None
    if number <= 0:
        _err(errors, f"{field_name} must be > 0, got {number}.")
        return None
    return number


def parse_shipment(data: Mapping[str, Any], errors: list[str]) -> Shipment | None:
    """Parse one shipment dict. Returns None (with errors appended) if broken."""
    prefix = f"shipment[{data.get('id', '?')}]"
    ok = True
    shipment_id = data.get("id")
    if not isinstance(shipment_id, str) or not shipment_id:
        _err(errors, f"{prefix}: id must be a non-empty string.")
        ok = False
    shipper_id = data.get("shipper_id")
    if not isinstance(shipper_id, str) or not shipper_id:
        _err(errors, f"{prefix}: shipper_id must be a non-empty string.")
        ok = False
    goods_type = data.get("goods_type")
    if not isinstance(goods_type, str) or not goods_type.strip():
        _err(errors, f"{prefix}: goods_type must be a non-empty string.")
        ok = False
    pickup = parse_latitude_longitude(
        data.get("pickup_latitude"), data.get("pickup_longitude"), f"{prefix}.pickup", errors
    )
    destination = parse_latitude_longitude(
        data.get("destination_latitude"), data.get("destination_longitude"), f"{prefix}.destination", errors
    )
    quantity = parse_positive_decimal(data.get("quantity_kg"), f"{prefix}.quantity_kg", errors)
    pickup_time = parse_datetime(data.get("pickup_time"), f"{prefix}.pickup_time", errors)
    deadline = parse_datetime(data.get("delivery_deadline"), f"{prefix}.delivery_deadline", errors)
    raw_window_end = data.get("pickup_window_end")
    window_end = None
    if raw_window_end is not None:
        window_end = parse_datetime(raw_window_end, f"{prefix}.pickup_window_end", errors)
        if window_end is None:
            ok = False
        elif pickup_time and deadline and not pickup_time <= window_end <= deadline:
            _err(errors, f"{prefix}: pickup_window_end must be between pickup_time and delivery_deadline.")
            ok = False
    if pickup_time and deadline and deadline <= pickup_time:
        _err(errors, f"{prefix}: delivery_deadline must be after pickup_time.")
        ok = False

    urgency = data.get("urgency") or "normal"
    if urgency not in VALID_URGENCY:
        _err(errors, f"{prefix}: urgency must be one of {sorted(VALID_URGENCY)}, got {urgency!r}.")
        ok = False
    status = data.get("status") or "pending"
    if status not in VALID_SHIPMENT_STATUSES:
        _err(errors, f"{prefix}: unknown status {status!r}.")
        ok = False

    if not ok or pickup is None or destination is None or quantity is None or pickup_time is None or deadline is None:
        return None
    return Shipment(
        id=shipment_id,
        shipper_id=shipper_id,
        pickup=pickup,
        pickup_location_name=str(data.get("pickup_location") or pickup),
        destination=destination,
        destination_location_name=str(data.get("destination") or destination),
        goods_type=goods_type.strip(),
        quantity_kg=quantity,
        pickup_time=pickup_time,
        delivery_deadline=deadline,
        pickup_window_end=window_end,
        is_perishable=bool(data.get("is_perishable") or False),
        urgency=urgency,
        vehicle_preference=(str(data["vehicle_preference"]) if data.get("vehicle_preference") else None),
        status=status,
    )


def parse_vehicle(data: Mapping[str, Any], errors: list[str]) -> Vehicle | None:
    prefix = f"vehicle[{data.get('id', '?')}]"
    ok = True
    vehicle_id = data.get("id")
    if not isinstance(vehicle_id, str) or not vehicle_id:
        _err(errors, f"{prefix}: id must be a non-empty string.")
        ok = False
    transporter_id = data.get("transporter_id")
    if not isinstance(transporter_id, str) or not transporter_id:
        _err(errors, f"{prefix}: transporter_id must be a non-empty string.")
        ok = False
    vehicle_type = data.get("vehicle_type")
    if not isinstance(vehicle_type, str) or not vehicle_type.strip():
        _err(errors, f"{prefix}: vehicle_type must be a non-empty string.")
        ok = False
    capacity = parse_positive_decimal(data.get("capacity_kg"), f"{prefix}.capacity_kg", errors)
    restrictions_raw = data.get("cargo_restrictions") or []
    if not isinstance(restrictions_raw, (list, tuple)) or not all(isinstance(r, str) for r in restrictions_raw):
        _err(errors, f"{prefix}: cargo_restrictions must be a list of strings.")
        ok = False
    available_from = parse_datetime(data["available_from"], f"{prefix}.available_from", errors) \
        if data.get("available_from") is not None else None
    available_until = parse_datetime(data["available_until"], f"{prefix}.available_until", errors) \
        if data.get("available_until") is not None else None
    if available_from and available_until and available_until < available_from:
        _err(errors, f"{prefix}: available_until must not be before available_from.")
        ok = False
    max_duration = None
    if data.get("max_trip_duration_hours") is not None:
        max_duration = parse_positive_decimal(
            data["max_trip_duration_hours"], f"{prefix}.max_trip_duration_hours", errors
        )
    status = data.get("status") or "available"
    current_position = None
    if data.get("current_latitude") is not None or data.get("current_longitude") is not None:
        current_position = parse_latitude_longitude(
            data.get("current_latitude"), data.get("current_longitude"), f"{prefix}.current", errors
        )
        if current_position is None:
            ok = False
    route_destination = None
    if (
        data.get("route_destination_latitude") is not None
        or data.get("route_destination_longitude") is not None
    ):
        route_destination = parse_latitude_longitude(
            data.get("route_destination_latitude"),
            data.get("route_destination_longitude"),
            f"{prefix}.route_destination",
            errors,
        )
        if route_destination is None:
            ok = False
    route_destination_name = data.get("route_destination_name")
    if route_destination_name is not None and (
        not isinstance(route_destination_name, str) or not route_destination_name.strip()
    ):
        _err(errors, f"{prefix}: route_destination_name must be a non-empty string.")
        ok = False
    if route_destination is not None and current_position is None:
        _err(errors, f"{prefix}: route destination requires a current route origin.")
        ok = False

    if not ok or capacity is None or vehicle_id is None:
        return None
    return Vehicle(
        id=vehicle_id,
        transporter_id=transporter_id,
        vehicle_type=vehicle_type.strip(),
        capacity_kg=capacity,
        status=status,
        current_position=current_position,
        route_destination=route_destination,
        route_destination_name=route_destination_name,
        available_from=available_from,
        available_until=available_until,
        max_trip_duration_hours=max_duration,
        cargo_restrictions=tuple(restrictions_raw) if isinstance(restrictions_raw, (list, tuple)) else (),
    )


def parse_problem(payload: Mapping[str, Any]) -> Problem:
    """Parse a full optimization request payload into a Problem.

    Raises InputValidationError listing every problem found.
    """
    errors: list[str] = []
    if not isinstance(payload, Mapping):
        raise InputValidationError(["payload must be a JSON object."])

    shipments_raw = payload.get("shipments")
    vehicles_raw = payload.get("vehicles")
    if not isinstance(shipments_raw, list) or not shipments_raw:
        errors.append("shipments must be a non-empty list.")
        shipments_raw = []
    if not isinstance(vehicles_raw, list):
        errors.append("vehicles must be a list.")
        vehicles_raw = []

    shipments: list[Shipment] = []
    for index, raw in enumerate(shipments_raw):
        if not isinstance(raw, Mapping):
            errors.append(f"shipments[{index}] must be an object.")
            continue
        shipment = parse_shipment(raw, errors)
        if shipment is not None:
            shipments.append(shipment)

    vehicles: list[Vehicle] = []
    for index, raw in enumerate(vehicles_raw):
        if not isinstance(raw, Mapping):
            errors.append(f"vehicles[{index}] must be an object.")
            continue
        vehicle = parse_vehicle(raw, errors)
        if vehicle is not None:
            vehicles.append(vehicle)

    reference_time = parse_datetime(payload.get("reference_time"), "reference_time", errors) \
        if payload.get("reference_time") is not None else datetime.now(timezone.utc)

    if errors:
        raise InputValidationError(errors)
    try:
        return Problem(shipments=tuple(shipments), vehicles=tuple(vehicles), reference_time=reference_time)
    except ValueError as exc:
        # e.g. duplicate ids caught by Problem's own invariant checks.
        raise InputValidationError([str(exc)]) from exc
