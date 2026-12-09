"""Pure data models for the optimization engine.

This package is deliberately decoupled from FastAPI and SQLAlchemy: nothing
here imports app.models or app.api. Mapping from/to ORM rows happens in
``service.py``. All monetary and quantity values are ``Decimal``; all
datetimes must be timezone-aware (naive datetimes are rejected — an invalid
or missing required value must never be silently treated as valid).
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field, replace
from datetime import datetime
from decimal import Decimal
from enum import Enum
from typing import Iterable, Mapping


class StopKind(str, Enum):
    pickup = "pickup"
    delivery = "delivery"


def _require_aware(dt: datetime, field_name: str) -> datetime:
    if dt.tzinfo is None or dt.tzinfo.utcoffset(dt) is None:
        raise ValueError(f"{field_name} must be timezone-aware, got naive datetime.")
    return dt


def _require_finite_positive(value: Decimal, field_name: str) -> Decimal:
    if not value.is_finite():
        raise ValueError(f"{field_name} must be a finite number, got {value}.")
    if value <= 0:
        raise ValueError(f"{field_name} must be > 0, got {value}.")
    return value


@dataclass(frozen=True)
class GeoPoint:
    """A WGS84 coordinate. latitude in [-90, 90], longitude in [-180, 180]."""

    latitude: float
    longitude: float

    def __post_init__(self) -> None:
        for name, value in (("latitude", self.latitude), ("longitude", self.longitude)):
            if not isinstance(value, (int, float)) or isinstance(value, bool) or not math.isfinite(value):
                raise ValueError(f"{name} must be a finite number, got {value!r}.")
        if not -90.0 <= self.latitude <= 90.0:
            raise ValueError(f"latitude must be in [-90, 90], got {self.latitude}.")
        if not -180.0 <= self.longitude <= 180.0:
            raise ValueError(f"longitude must be in [-180, 180], got {self.longitude}.")


@dataclass(frozen=True)
class Shipment:
    """A pickup/delivery pair to be routed.

    quantity_kg is Decimal (> 0). pickup_time and delivery_deadline are
    timezone-aware. urgency is 'normal' or 'urgent' (the canonical DB values).
    """

    id: str
    shipper_id: str
    pickup: GeoPoint
    pickup_location_name: str
    destination: GeoPoint
    destination_location_name: str
    goods_type: str
    quantity_kg: Decimal
    pickup_time: datetime
    delivery_deadline: datetime
    is_perishable: bool = False
    urgency: str = "normal"
    vehicle_preference: str | None = None
    status: str = "pending"
    pickup_window_end: datetime | None = None

    def __post_init__(self) -> None:
        if not self.id or not self.shipper_id:
            raise ValueError("Shipment id and shipper_id must be non-empty.")
        _require_finite_positive(self.quantity_kg, "quantity_kg")
        _require_aware(self.pickup_time, "pickup_time")
        _require_aware(self.delivery_deadline, "delivery_deadline")
        if self.delivery_deadline <= self.pickup_time:
            raise ValueError("delivery_deadline must be after pickup_time.")
        if self.pickup_window_end is not None:
            _require_aware(self.pickup_window_end, "pickup_window_end")
            if not self.pickup_time <= self.pickup_window_end <= self.delivery_deadline:
                raise ValueError("pickup_window_end must be between pickup_time and delivery_deadline.")
        if not self.goods_type or not self.goods_type.strip():
            raise ValueError("goods_type must be non-empty.")
        if self.urgency not in {"normal", "urgent"}:
            raise ValueError(f"urgency must be 'normal' or 'urgent', got {self.urgency!r}.")

    @property
    def is_urgent(self) -> bool:
        return self.urgency == "urgent"

    def with_status(self, status: str) -> "Shipment":
        return replace(self, status=status)


@dataclass(frozen=True)
class Vehicle:
    """A physical vehicle offered for allocation.

    status is one of the DB VehicleStatus values ('available', 'unavailable',
    'on_trip', 'maintenance'); eligibility is a hard-constraint concern, not a
    modeling one. cargo_restrictions holds prohibition tokens such as
    'no_cold_chain', 'no_hazmat', 'no_livestock', 'dry_only'.
    """

    id: str
    transporter_id: str
    vehicle_type: str
    capacity_kg: Decimal
    status: str = "available"
    current_position: GeoPoint | None = None
    route_destination: GeoPoint | None = None
    route_destination_name: str | None = None
    available_from: datetime | None = None
    available_until: datetime | None = None
    max_trip_duration_hours: Decimal | None = None
    cargo_restrictions: tuple[str, ...] = ()

    def __post_init__(self) -> None:
        if not self.id or not self.transporter_id:
            raise ValueError("Vehicle id and transporter_id must be non-empty.")
        if not self.vehicle_type or not self.vehicle_type.strip():
            raise ValueError("vehicle_type must be non-empty.")
        _require_finite_positive(self.capacity_kg, "capacity_kg")
        if self.status not in {"available", "unavailable", "on_trip", "maintenance"}:
            raise ValueError(f"Unknown vehicle status {self.status!r}.")
        if self.route_destination is not None and self.current_position is None:
            raise ValueError("route_destination requires current_position.")
        if self.route_destination_name is not None and not self.route_destination_name.strip():
            raise ValueError("route_destination_name must be non-empty when provided.")
        if self.available_from is not None:
            _require_aware(self.available_from, "available_from")
        if self.available_until is not None:
            _require_aware(self.available_until, "available_until")
        if self.available_from and self.available_until and self.available_until < self.available_from:
            raise ValueError("available_until must not be before available_from.")
        if self.max_trip_duration_hours is not None:
            _require_finite_positive(self.max_trip_duration_hours, "max_trip_duration_hours")
        for token in self.cargo_restrictions:
            if not isinstance(token, str) or not token.strip():
                raise ValueError("cargo_restrictions entries must be non-empty strings.")


@dataclass(frozen=True)
class RouteStop:
    """One stop in a route sequence."""

    shipment_id: str
    kind: StopKind
    location: GeoPoint
    location_name: str

    @property
    def key(self) -> tuple[str, StopKind]:
        return (self.shipment_id, self.kind)


@dataclass(frozen=True)
class VehicleAssignment:
    """The plan for one vehicle: which shipments it carries and in what stop order.

    Invariants enforced here (cheap structural ones): every listed shipment
    appears exactly once as pickup and once as delivery, and each delivery
    appears after its pickup. Capacity/timing feasibility is the job of
    ``constraints.py`` — structural consistency is a precondition for it.
    """

    vehicle_id: str
    shipment_ids: tuple[str, ...]
    stop_sequence: tuple[RouteStop, ...]

    def __post_init__(self) -> None:
        if not self.vehicle_id:
            raise ValueError("vehicle_id must be non-empty.")
        if len(set(self.shipment_ids)) != len(self.shipment_ids):
            raise ValueError("Duplicate shipment ids in one assignment.")
        pickups = [s for s in self.stop_sequence if s.kind is StopKind.pickup]
        deliveries = [s for s in self.stop_sequence if s.kind is StopKind.delivery]
        if {s.shipment_id for s in pickups} != set(self.shipment_ids):
            raise ValueError("Stop sequence must contain exactly one pickup per assigned shipment.")
        if {s.shipment_id for s in deliveries} != set(self.shipment_ids):
            raise ValueError("Stop sequence must contain exactly one delivery per assigned shipment.")
        seen: set[str] = set()
        for stop in self.stop_sequence:
            if stop.kind is StopKind.pickup:
                if stop.shipment_id in seen:
                    raise ValueError(f"Duplicate pickup for shipment {stop.shipment_id}.")
                seen.add(stop.shipment_id)
            elif stop.shipment_id not in seen:
                raise ValueError(f"Delivery of shipment {stop.shipment_id} precedes its pickup.")

    def pickup_precedes_delivery(self, shipment_id: str) -> bool:
        for stop in self.stop_sequence:
            if stop.shipment_id != shipment_id:
                continue
            if stop.kind is StopKind.pickup:
                return True
            return False
        return False


@dataclass
class Solution:
    """The optimizer's working state: assignments per vehicle plus the unassigned pool.

    ``trips`` maps vehicle_id -> VehicleAssignment. ``unassigned_reasons`` maps
    shipment_id -> human-readable reason. All mutation-friendly helpers return
    new Solutions; tuples make accidental shared mutation impossible.
    """

    trips: Mapping[str, VehicleAssignment] = field(default_factory=dict)
    unassigned: tuple[str, ...] = ()
    unassigned_reasons: Mapping[str, str] = field(default_factory=dict)

    def __post_init__(self) -> None:
        assigned: set[str] = set()
        for assignment in self.trips.values():
            overlap = assigned.intersection(assignment.shipment_ids)
            if overlap:
                raise ValueError(f"Shipments assigned to multiple trips: {sorted(overlap)}.")
            assigned.update(assignment.shipment_ids)
        overlap = assigned.intersection(self.unassigned)
        if overlap:
            raise ValueError(f"Shipments both assigned and unassigned: {sorted(overlap)}.")
        if set(self.unassigned_reasons) - set(self.unassigned):
            raise ValueError("unassigned_reasons contains shipment ids not in unassigned.")

    def assigned_shipment_ids(self) -> set[str]:
        ids: set[str] = set()
        for assignment in self.trips.values():
            ids.update(assignment.shipment_ids)
        return ids

    def clone(self) -> "Solution":
        return Solution(
            trips=dict(self.trips),
            unassigned=tuple(self.unassigned),
            unassigned_reasons=dict(self.unassigned_reasons),
        )

    def with_trip(self, assignment: VehicleAssignment) -> "Solution":
        trips = dict(self.trips)
        trips[assignment.vehicle_id] = assignment
        return Solution(trips=trips, unassigned=self.unassigned, unassigned_reasons=self.unassigned_reasons)

    def without_trip(self, vehicle_id: str) -> "Solution":
        trips = {k: v for k, v in self.trips.items() if k != vehicle_id}
        return Solution(trips=trips, unassigned=self.unassigned, unassigned_reasons=self.unassigned_reasons)

    def with_unassigned(self, shipment_ids: Iterable[str], reasons: Mapping[str, str]) -> "Solution":
        merged = dict(self.unassigned_reasons)
        merged.update(reasons)
        return Solution(
            trips=self.trips,
            unassigned=tuple(dict.fromkeys([*self.unassigned, *shipment_ids])),
            unassigned_reasons=merged,
        )


@dataclass(frozen=True)
class Problem:
    """The complete optimization input: shipments, vehicles, reference time."""

    shipments: tuple[Shipment, ...]
    vehicles: tuple[Vehicle, ...]
    reference_time: datetime

    def __post_init__(self) -> None:
        _require_aware(self.reference_time, "reference_time")
        shipment_ids = [s.id for s in self.shipments]
        if len(set(shipment_ids)) != len(shipment_ids):
            raise ValueError("Duplicate shipment ids in problem input.")
        vehicle_ids = [v.id for v in self.vehicles]
        if len(set(vehicle_ids)) != len(vehicle_ids):
            raise ValueError("Duplicate vehicle ids in problem input.")

    @property
    def shipment_map(self) -> dict[str, Shipment]:
        return {s.id: s for s in self.shipments}

    @property
    def vehicle_map(self) -> dict[str, Vehicle]:
        return {v.id: v for v in self.vehicles}


@dataclass(frozen=True)
class ObjectiveComponents:
    """Raw (un-normalized) objective component values with units documented.

    distance_km:        total loaded route distance, km
    vehicle_count:      number of vehicle trips used, count
    vehicle_fixed_cost: sum of per-trip fixed deployment costs, currency units
    deadline_penalty_hours: total predicted lateness beyond deadlines, hours
    empty_return_km:    empty repositioning + return-to-base distance, km
    unassigned_count:   shipments not assigned to any trip, count
    underutilization:   mean unused capacity fraction over used vehicles, 0..1
    waiting_hours:      vehicle waiting time at stops, hours
    detour_km:          route distance beyond sum of direct shipment distances, km
    """

    distance_km: float = 0.0
    vehicle_count: float = 0.0
    vehicle_fixed_cost: float = 0.0
    deadline_penalty_hours: float = 0.0
    empty_return_km: float = 0.0
    unassigned_count: float = 0.0
    underutilization: float = 0.0
    waiting_hours: float = 0.0
    detour_km: float = 0.0
    estimated_profit: float = 0.0

    def as_dict(self) -> dict[str, float]:
        return {
            "distance_km": self.distance_km,
            "vehicle_count": self.vehicle_count,
            "vehicle_fixed_cost": self.vehicle_fixed_cost,
            "deadline_penalty_hours": self.deadline_penalty_hours,
            "empty_return_km": self.empty_return_km,
            "unassigned_count": self.unassigned_count,
            "underutilization": self.underutilization,
            "waiting_hours": self.waiting_hours,
            "detour_km": self.detour_km,
            "estimated_profit": self.estimated_profit,
        }
