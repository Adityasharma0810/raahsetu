"""Neighborhood operators for the QISA optimizer.

Seven stochastic exploration operators over solution states:

  relocate          move one shipment (both stops) to another vehicle's trip
  swap              exchange two shipments between two trips
  merge             append one trip's shipments to another vehicle's trip
  split             split a trip into two (second group to a free vehicle)
  insert_unassigned place an unassigned shipment onto a trip / new trip
  remove            eject a shipment into the unassigned pool
  resequence        reorder a trip's stops (precedence-preserving)

Operators PROPOSE candidate states; they never accept them. Every candidate
is validated by the Phase 2 feasibility oracle inside ``propose_move`` before
any energy is evaluated. Operators return ``None`` when they cannot produce a
feasible proposal (the step is then simply wasted).

Pure Python: no FastAPI, no SQLAlchemy, no database access.
"""

from __future__ import annotations

import random
from dataclasses import dataclass
from typing import Callable

from app.optimization.constraints import ConstraintChecker
from app.optimization.data_models import (
    Problem,
    RouteStop,
    Shipment,
    Solution,
    StopKind,
    Vehicle,
    VehicleAssignment,
)
from app.optimization.insertion import iter_insertion_positions, shipment_stops

MoveName = str


@dataclass
class MoveContext:
    """Everything an operator needs to propose a candidate state."""

    problem: Problem
    checker: ConstraintChecker
    rng: random.Random
    current: Solution


def _without_shipment(assignment: VehicleAssignment, shipment_id: str) -> VehicleAssignment | None:
    """Assignment minus one shipment; None when the trip would become empty."""
    remaining_ids = tuple(i for i in assignment.shipment_ids if i != shipment_id)
    if not remaining_ids:
        return None
    stops = tuple(s for s in assignment.stop_sequence if s.shipment_id != shipment_id)
    return VehicleAssignment(assignment.vehicle_id, remaining_ids, stops)


def _reordered_stops(assignment: VehicleAssignment, shipment_order: list[str]) -> tuple[RouteStop, ...]:
    """Stops rebuilt so shipments appear in the requested order, each pickup
    before its delivery (used by merge/split to derive sub-sequences)."""
    by_shipment: dict[str, dict[str, RouteStop]] = {}
    for stop in assignment.stop_sequence:
        kind = "pickup" if stop.kind is StopKind.pickup else "delivery"
        by_shipment.setdefault(stop.shipment_id, {})[kind] = stop
    pickups = [by_shipment[sid]["pickup"] for sid in shipment_order]
    deliveries = [by_shipment[sid]["delivery"] for sid in shipment_order]
    return tuple(pickups + deliveries)


def _try_with_trips(
    ctx: MoveContext, trips: dict[str, VehicleAssignment], unassigned: tuple[str, ...]
) -> Solution | None:
    """Build a candidate from explicit trips and validate with the oracle."""
    candidate = Solution(trips=trips, unassigned=unassigned, unassigned_reasons={})
    if ctx.checker.check_solution(candidate).is_feasible:
        return candidate
    return None


def _insert_random_feasible(
    ctx: MoveContext,
    shipment: Shipment,
    vehicle: Vehicle,
    base: VehicleAssignment | None,
) -> VehicleAssignment | None:
    """Insert ``shipment`` into ``vehicle``'s plan at a random feasible position."""
    pickup_stop, delivery_stop = shipment_stops(shipment)
    if base is None:
        fresh = VehicleAssignment(
            vehicle.id, (shipment.id,), (pickup_stop, delivery_stop)
        )
        return fresh if ctx.checker.check_assignment(vehicle.id, fresh) == () else None

    positions = list(iter_insertion_positions(len(base.stop_sequence)))
    ctx.rng.shuffle(positions)
    for pickup_index, delivery_index in positions:
        modified = _build_modified(base, shipment, pickup_stop, delivery_stop, pickup_index, delivery_index)
        if ctx.checker.check_assignment(vehicle.id, modified) == ():
            return modified
    return None


def _build_modified(
    base: VehicleAssignment,
    shipment: Shipment,
    pickup_stop: RouteStop,
    delivery_stop: RouteStop,
    pickup_index: int,
    delivery_index: int,
) -> VehicleAssignment:
    stops = list(base.stop_sequence)
    new_stops = (
        stops[:pickup_index]
        + [pickup_stop]
        + stops[pickup_index:delivery_index]
        + [delivery_stop]
        + stops[delivery_index:]
    )
    return VehicleAssignment(
        vehicle_id=base.vehicle_id,
        shipment_ids=tuple([*base.shipment_ids, shipment.id]),
        stop_sequence=tuple(new_stops),
    )


def op_relocate(ctx: MoveContext) -> tuple[Solution, MoveName] | None:
    """Move one assigned shipment to a different vehicle."""
    if not ctx.current.trips:
        return None
    source_vehicle, source_assignment = ctx.rng.choice(sorted(ctx.current.trips.items()))
    shipment_id = ctx.rng.choice(source_assignment.shipment_ids)
    shipment = ctx.problem.shipment_map[shipment_id]
    source_removed = _without_shipment(source_assignment, shipment_id)

    others = [v for v in ctx.problem.vehicles if v.id != source_vehicle]
    if not others:
        return None
    ctx.rng.shuffle(others)
    for target in others:
        new_trips = {
            vid: a for vid, a in ctx.current.trips.items() if vid != source_vehicle
        }
        if source_removed is not None:
            new_trips[source_vehicle] = source_removed
        target_assignment = _insert_random_feasible(
            ctx, shipment, target, new_trips.get(target.id)
        )
        if target_assignment is None:
            continue
        new_trips[target.id] = target_assignment
        candidate = _try_with_trips(ctx, new_trips, ctx.current.unassigned)
        if candidate is not None:
            return candidate, "relocate"
    return None


def op_swap(ctx: MoveContext) -> tuple[Solution, MoveName] | None:
    """Exchange one shipment of each of two different trips."""
    if len(ctx.current.trips) < 2:
        return None
    vehicle_a, vehicle_b = ctx.rng.sample(sorted(ctx.current.trips), 2)
    assignment_a = ctx.current.trips[vehicle_a]
    assignment_b = ctx.current.trips[vehicle_b]
    shipment_a_id = ctx.rng.choice(assignment_a.shipment_ids)
    shipment_b_id = ctx.rng.choice(assignment_b.shipment_ids)
    shipment_a = ctx.problem.shipment_map[shipment_a_id]
    shipment_b = ctx.problem.shipment_map[shipment_b_id]

    a_minus = _without_shipment(assignment_a, shipment_a_id)
    b_minus = _without_shipment(assignment_b, shipment_b_id)
    b_with_a = _insert_random_feasible(ctx, shipment_a, ctx.problem.vehicle_map[vehicle_b], b_minus)
    if b_with_a is None:
        return None
    a_with_b = _insert_random_feasible(ctx, shipment_b, ctx.problem.vehicle_map[vehicle_a], a_minus)
    if a_with_b is None:
        return None

    new_trips = dict(ctx.current.trips)
    if a_with_b.shipment_ids:
        new_trips[vehicle_a] = a_with_b
    else:
        new_trips.pop(vehicle_a, None)
    if b_with_a.shipment_ids:
        new_trips[vehicle_b] = b_with_a
    else:
        new_trips.pop(vehicle_b, None)
    candidate = _try_with_trips(ctx, new_trips, ctx.current.unassigned)
    if candidate is not None:
        return candidate, "swap"
    return None


def op_merge(ctx: MoveContext) -> tuple[Solution, MoveName] | None:
    """Merge two trips: one vehicle absorbs the other trip's shipments."""
    if len(ctx.current.trips) < 2:
        return None
    absorber_id, donor_id = ctx.rng.sample(sorted(ctx.current.trips), 2)
    absorber = ctx.current.trips[absorber_id]
    donor = ctx.current.trips[donor_id]
    absorber_vehicle = ctx.problem.vehicle_map[absorber_id]

    merged_stops = tuple(absorber.stop_sequence) + tuple(donor.stop_sequence)
    merged = VehicleAssignment(
        vehicle_id=absorber_id,
        shipment_ids=tuple([*absorber.shipment_ids, *donor.shipment_ids]),
        stop_sequence=merged_stops,
    )
    if ctx.checker.check_assignment(absorber_id, merged) != ():
        return None
    new_trips = {vid: a for vid, a in ctx.current.trips.items() if vid != donor_id}
    new_trips[absorber_id] = merged
    candidate = _try_with_trips(ctx, new_trips, ctx.current.unassigned)
    if candidate is not None:
        return candidate, "merge"
    return None


def op_split(ctx: MoveContext) -> tuple[Solution, MoveName] | None:
    """Split one trip in two; the second group moves to a free vehicle."""
    splittable = [
        (vid, a) for vid, a in ctx.current.trips.items() if len(a.shipment_ids) >= 2
    ]
    free_vehicles = [v for v in ctx.problem.vehicles if v.id not in ctx.current.trips]
    if not splittable or not free_vehicles:
        return None
    source_vehicle, source_assignment = ctx.rng.choice(sorted(splittable))
    ctx.rng.shuffle(free_vehicles)

    order = list(source_assignment.shipment_ids)
    cut_points = list(range(1, len(order)))
    ctx.rng.shuffle(cut_points)
    for cut in cut_points:
        keep_ids, moved_ids = tuple(order[:cut]), tuple(order[cut:])
        moved_stops = _reordered_stops(source_assignment, list(moved_ids))
        kept_stops = _reordered_stops(source_assignment, list(keep_ids))
        for target in free_vehicles:
            new_trips = {vid: a for vid, a in ctx.current.trips.items() if vid != source_vehicle}
            if keep_ids:
                new_trips[source_vehicle] = VehicleAssignment(
                    source_vehicle, keep_ids, kept_stops
                )
            new_trips[target.id] = VehicleAssignment(target.id, moved_ids, moved_stops)
            candidate = _try_with_trips(ctx, new_trips, ctx.current.unassigned)
            if candidate is not None:
                return candidate, "split"
    return None


def op_insert_unassigned(ctx: MoveContext) -> tuple[Solution, MoveName] | None:
    """Insert an unassigned shipment into a trip or a fresh trip."""
    if not ctx.current.unassigned:
        return None
    shipment_id = ctx.rng.choice(ctx.current.unassigned)
    shipment = ctx.problem.shipment_map[shipment_id]
    vehicles = list(ctx.problem.vehicles)
    ctx.rng.shuffle(vehicles)
    for vehicle in vehicles:
        base = ctx.current.trips.get(vehicle.id)
        target_assignment = _insert_random_feasible(ctx, shipment, vehicle, base)
        if target_assignment is None:
            continue
        new_trips = dict(ctx.current.trips)
        new_trips[vehicle.id] = target_assignment
        remaining = tuple(u for u in ctx.current.unassigned if u != shipment_id)
        candidate = Solution(
            trips=new_trips, unassigned=remaining, unassigned_reasons={}
        )
        if ctx.checker.check_solution(candidate).is_feasible:
            return candidate, "insert_unassigned"
    return None


def op_remove(ctx: MoveContext) -> tuple[Solution, MoveName] | None:
    """Eject an assigned shipment into the unassigned pool."""
    if not ctx.current.trips:
        return None
    vehicle_id, assignment = ctx.rng.choice(sorted(ctx.current.trips.items()))
    shipment_id = ctx.rng.choice(assignment.shipment_ids)
    remaining_assignment = _without_shipment(assignment, shipment_id)
    new_trips = dict(ctx.current.trips)
    if remaining_assignment is None:
        new_trips.pop(vehicle_id)
    else:
        new_trips[vehicle_id] = remaining_assignment
    remaining_unassigned = tuple(u for u in ctx.current.unassigned if u != shipment_id)
    candidate = Solution(
        trips=new_trips,
        unassigned=tuple([*remaining_unassigned, shipment_id]),
        unassigned_reasons={},
    )
    if ctx.checker.check_solution(candidate).is_feasible:
        return candidate, "remove"
    return None


def op_resequence(ctx: MoveContext) -> tuple[Solution, MoveName] | None:
    """Reorder one trip's stops with a random precedence-respecting sequence."""
    if not ctx.current.trips:
        return None
    vehicle_id, assignment = ctx.rng.choice(sorted(ctx.current.trips.items()))
    if len(assignment.shipment_ids) < 2:
        return None
    shipment_map = ctx.problem.shipment_map

    for _ in range(5):  # a few stochastic attempts
        phases = {sid: "pickup" for sid in assignment.shipment_ids}
        sequence: list[RouteStop] = []
        pending = list(assignment.shipment_ids)
        ctx.rng.shuffle(pending)
        while pending or any(p == "delivery" for p in phases.values()):
            actions: list[tuple[str, str]] = [
                (sid, "pickup") for sid in pending if phases[sid] == "pickup"
            ]
            actions += [
                (sid, "delivery")
                for sid in assignment.shipment_ids
                if phases[sid] == "delivery"
            ]
            if not actions:
                break
            sid, kind = ctx.rng.choice(actions)
            shipment = shipment_map[sid]
            if kind == "pickup":
                sequence.append(RouteStop(sid, StopKind.pickup, shipment.pickup, shipment.pickup_location_name))
                phases[sid] = "delivery"
                pending.remove(sid)
            else:
                sequence.append(RouteStop(sid, StopKind.delivery, shipment.destination, shipment.destination_location_name))
                phases[sid] = "done"
        reordered = VehicleAssignment(
            vehicle_id, assignment.shipment_ids, tuple(sequence)
        )
        new_trips = dict(ctx.current.trips)
        new_trips[vehicle_id] = reordered
        candidate = _try_with_trips(ctx, new_trips, ctx.current.unassigned)
        if candidate is not None:
            return candidate, "resequence"
    return None


OPERATORS: tuple[Callable[[MoveContext], tuple[Solution, MoveName] | None], ...] = (
    op_relocate,
    op_swap,
    op_merge,
    op_split,
    op_insert_unassigned,
    op_remove,
    op_resequence,
)

OPERATOR_NAMES: tuple[str, ...] = (
    "relocate",
    "swap",
    "merge",
    "split",
    "insert_unassigned",
    "remove",
    "resequence",
)


def random_move(ctx: MoveContext) -> tuple[Solution, MoveName] | None:
    """Draw one operator uniformly at random and propose a candidate."""
    operator = ctx.rng.choice(OPERATORS)
    return operator(ctx)
