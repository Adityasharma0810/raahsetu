"""Shared feasible-insertion machinery for the greedy baseline and the QISA
initial-solution constructor.

Given a shipment and a vehicle (with or without an existing trip), this module
enumerates every pickup/delivery insertion position, validates each candidate
with the Phase 2 ConstraintChecker, and ranks the feasible ones. It never
returns an infeasible assignment.

Ranking modes:
  - "min_distance"        -> minimize added route distance (greedy baseline)
  - "earliest_completion" -> minimize the trip's completion time (initial
                             solution: keeps slack for later shipments)
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from typing import Iterator, Literal

from app.optimization.constraints import ConstraintChecker, simulate_route
from app.optimization.data_models import (
    RouteStop,
    Shipment,
    StopKind,
    Vehicle,
    VehicleAssignment,
)

InsertionMode = Literal["min_distance", "earliest_completion"]


def shipment_stops(shipment: Shipment) -> tuple[RouteStop, RouteStop]:
    """The canonical pickup/delivery stop pair for a shipment."""
    return (
        RouteStop(shipment.id, StopKind.pickup, shipment.pickup, shipment.pickup_location_name),
        RouteStop(shipment.id, StopKind.delivery, shipment.destination, shipment.destination_location_name),
    )


def iter_insertion_positions(stop_count: int) -> Iterator[tuple[int, int]]:
    """All (pickup_index, delivery_index) pairs keeping pickup before delivery.

    Indices refer to the ORIGINAL stop list; the delivery is inserted after
    the pickup and the retained middle segment.
    """
    for i in range(stop_count + 1):
        for j in range(i, stop_count + 1):
            yield i, j


def build_modified_assignment(
    assignment: VehicleAssignment,
    shipment: Shipment,
    pickup_index: int,
    delivery_index: int,
) -> VehicleAssignment:
    """Copy of ``assignment`` with the shipment's stops inserted at the given
    positions (indices into the original sequence; j >= i)."""
    stops = list(assignment.stop_sequence)
    pickup_stop, delivery_stop = shipment_stops(shipment)
    new_stops = stops[:pickup_index] + [pickup_stop] + stops[pickup_index:delivery_index] + [delivery_stop] + stops[delivery_index:]
    return VehicleAssignment(
        vehicle_id=assignment.vehicle_id,
        shipment_ids=tuple([*assignment.shipment_ids, shipment.id]),
        stop_sequence=tuple(new_stops),
    )


@dataclass(frozen=True)
class InsertionCandidate:
    """One feasible way to add a shipment to a vehicle's plan."""

    vehicle_id: str
    assignment: VehicleAssignment
    is_new_trip: bool
    added_distance_km: float
    completion_time: datetime
    pickup_index: int
    delivery_index: int

    def rank_key(self, mode: InsertionMode) -> tuple:
        if mode == "min_distance":
            return (
                round(self.added_distance_km, 6),
                0 if not self.is_new_trip else 1,  # prefer extending existing trips on ties
                self.vehicle_id,
                self.pickup_index,
                self.delivery_index,
            )
        return (
            self.completion_time,
            round(self.added_distance_km, 6),
            self.vehicle_id,
            self.pickup_index,
            self.delivery_index,
        )


def _evaluate(
    checker: ConstraintChecker,
    vehicle: Vehicle,
    assignment: VehicleAssignment,
    is_new_trip: bool,
    pickup_index: int,
    delivery_index: int,
) -> InsertionCandidate | None:
    """Validate one candidate insertion; None when infeasible."""
    if not assignment.shipment_ids:
        return None
    violations = checker.check_assignment(vehicle.id, assignment)
    if violations:
        return None
    schedule = simulate_route(
        assignment=assignment,
        vehicle=vehicle,
        shipments=checker.problem.shipment_map,
        provider=checker.provider,
        config=checker.config,
        start_time=checker.trip_start_time(vehicle),
    )
    return InsertionCandidate(
        vehicle_id=vehicle.id,
        assignment=assignment,
        is_new_trip=is_new_trip,
        added_distance_km=schedule.total_distance_km,
        completion_time=schedule.end_time,
        pickup_index=pickup_index,
        delivery_index=delivery_index,
    )


def best_insertion_for_vehicle(
    checker: ConstraintChecker,
    vehicle: Vehicle,
    current: VehicleAssignment | None,
    shipment: Shipment,
    mode: InsertionMode,
) -> InsertionCandidate | None:
    """Best feasible insertion of ``shipment`` into ``vehicle``'s plan.

    ``current`` is the vehicle's existing assignment or None (no trip yet).
    Returns None when no feasible insertion exists for this vehicle.
    """
    best: InsertionCandidate | None = None

    if current is None:
        pickup_stop, delivery_stop = shipment_stops(shipment)
        fresh = VehicleAssignment(
            vehicle_id=vehicle.id,
            shipment_ids=(shipment.id,),
            stop_sequence=(pickup_stop, delivery_stop),
        )
        best = _evaluate(checker, vehicle, fresh, is_new_trip=True, pickup_index=0, delivery_index=1)
        if best is None:
            return None
        return best

    for pickup_index, delivery_index in iter_insertion_positions(len(current.stop_sequence)):
        modified = build_modified_assignment(current, shipment, pickup_index, delivery_index)
        candidate = _evaluate(
            checker, vehicle, modified, is_new_trip=False,
            pickup_index=pickup_index, delivery_index=delivery_index,
        )
        if candidate is not None and (best is None or candidate.rank_key(mode) < best.rank_key(mode)):
            best = candidate
    return best
