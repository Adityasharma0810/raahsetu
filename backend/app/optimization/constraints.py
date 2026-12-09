"""Hard-constraint feasibility oracle for the optimization engine.

Design rules (binding, from the PRD and docs/optimization/PHASE0_AUDIT.md):

- Hard constraints are checked EXPLICITLY here. They are never encoded as
  weighted penalties in the objective; an infeasible candidate state is
  rejected by this oracle BEFORE objective-energy evaluation. (The objective
  may still carry soft penalties for things that are legal but undesirable,
  e.g. waiting time.)
- The module is pure Python: no FastAPI, no SQLAlchemy, no database access.
- Every violation is returned as a structured, actionable record naming the
  constraint, the affected vehicle/shipment and a human-readable reason.

Constraints enforced (all hard):

  C1  unknown references        - assignment references unknown vehicle/shipment
  C2  vehicle availability      - only 'available' vehicles may be allocated
  C3  availability window       - trip must fit [available_from, available_until]
  C4  capacity                  - total load <= capacity_kg AND load at every
                                  stop <= capacity_kg (exact capacity is legal)
  C5  cargo compatibility       - no incompatible cargo pair shares a vehicle
  C6  vehicle cargo restriction - vehicles.cargo_restrictions tokens respected
  C7  vehicle preference        - shipment.vehicle_preference must match
  C8  pickup precedence         - pickup strictly before delivery in sequence
                                  (structural, re-checked defensively)
  C9  time windows              - pickup not before pickup_time (waiting is
                                  legal); delivery arrival <= delivery_deadline
  C10 expired deadlines         - delivery_deadline earlier than reference time
  C11 max trip duration         - duration (travel + service + waiting) <=
                                  vehicle.max_trip_duration_hours
  C12 single assignment         - a shipment appears in at most one trip and
                                  never both assigned and unassigned
  C13 unassignable status       - only 'pending' shipments may be assigned;
                                  cancelled/booked/in_transit/delivered/
                                  proposed shipments are never reassigned
  C14 non-empty trips           - an assignment must carry at least one shipment
  C15 stop consistency          - stop coordinates must match the shipment's
                                  recorded pickup/destination coordinates

The route schedule evaluator ``simulate_route`` is deterministic and shared
with the Phase 5 route optimizer so timing semantics can never diverge.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timedelta
from decimal import Decimal
from typing import Iterable, Mapping

from app.optimization.compatibility import check_shipment_pair, check_vehicle_restriction
from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.data_models import (
    GeoPoint,
    Problem,
    RouteStop,
    Shipment,
    Solution,
    StopKind,
    Vehicle,
    VehicleAssignment,
)
from app.optimization.distance_matrix import CachedDistanceMatrix, DistanceProvider, HaversineProvider

ASSIGNABLE_SHIPMENT_STATUSES = frozenset({"pending"})

CONSTRAINT_CAPACITY_TOTAL = "capacity_exceeded"
CONSTRAINT_CAPACITY_AT_STOP = "load_exceeded_at_stop"
CONSTRAINT_VEHICLE_UNAVAILABLE = "vehicle_unavailable"
CONSTRAINT_AVAILABILITY_WINDOW = "vehicle_availability_window"
CONSTRAINT_CARGO_PAIR = "cargo_incompatible_pair"
CONSTRAINT_VEHICLE_RESTRICTION = "vehicle_cargo_restriction"
CONSTRAINT_VEHICLE_PREFERENCE = "vehicle_preference_unmet"
CONSTRAINT_DUPLICATE_ASSIGNMENT = "duplicate_assignment"
CONSTRAINT_STATE_INCONSISTENT = "state_inconsistent"
CONSTRAINT_UNASSIGNABLE_STATUS = "unassignable_status"
CONSTRAINT_EXPIRED_DEADLINE = "expired_deadline"
CONSTRAINT_DELIVERY_AFTER_DEADLINE = "delivery_after_deadline"
CONSTRAINT_PICKUP_AFTER_WINDOW = "pickup_after_window"
CONSTRAINT_TRIP_DURATION = "trip_duration_exceeded"
CONSTRAINT_MAX_EN_ROUTE_STOPS = "max_en_route_stops_exceeded"
CONSTRAINT_MAX_TRIP_STOPS = "max_trip_stops_exceeded"
CONSTRAINT_MAX_TRIP_SHIPMENTS = "max_trip_shipments_exceeded"
CONSTRAINT_ROUTE_CORRIDOR = "route_corridor_exceeded"
CONSTRAINT_ROUTE_DIRECTION = "route_direction_reversed"
CONSTRAINT_UNKNOWN_REFERENCE = "unknown_reference"
CONSTRAINT_EMPTY_TRIP = "empty_trip"
CONSTRAINT_STOP_MISMATCH = "stop_location_mismatch"


@dataclass(frozen=True)
class Violation:
    """One hard-constraint violation with actionable context."""

    constraint: str  # machine-readable name, e.g. 'capacity_exceeded'
    message: str  # human-readable reason
    vehicle_id: str | None = None
    shipment_id: str | None = None


@dataclass(frozen=True)
class ConstraintResult:
    """Outcome of a feasibility check over a whole solution."""

    violations: tuple[Violation, ...] = ()

    @property
    def is_feasible(self) -> bool:
        return not self.violations

    def by_constraint(self) -> dict[str, tuple[Violation, ...]]:
        grouped: dict[str, list[Violation]] = {}
        for violation in self.violations:
            grouped.setdefault(violation.constraint, []).append(violation)
        return {name: tuple(items) for name, items in grouped.items()}

    def summary(self) -> str:
        if self.is_feasible:
            return "feasible"
        parts = [f"{name} x{len(items)}" for name, items in sorted(self.by_constraint().items())]
        return "infeasible: " + ", ".join(parts)


@dataclass(frozen=True)
class RouteSchedule:
    """Deterministic timeline of one vehicle's route.

    arrival maps (shipment_id, kind) -> arrival datetime at that stop (before
    service). max_load is the largest load carried at any point (after each
    pickup). duration covers travel + waiting + one handling service per
    consecutive physical stop location.
    """

    vehicle_id: str
    start_time: datetime
    arrival: Mapping[tuple[str, StopKind], datetime]
    end_time: datetime
    total_distance_km: float
    waiting_total: timedelta
    max_load: Decimal
    loads_after_stops: tuple[Decimal, ...] = ()  # load remaining after each stop, same order as stop_sequence


def simulate_route(
    *,
    assignment: VehicleAssignment,
    vehicle: Vehicle,
    shipments: Mapping[str, Shipment],
    provider: DistanceProvider,
    config: EngineConfig,
    start_time: datetime,
) -> RouteSchedule:
    """Deterministically simulate one route.

    Semantics: the vehicle departs ``start_time`` from ``vehicle.current_position``
    (or from the first stop if no position is known), drives stop to stop,
    waits at pickup stops until the shipment's pickup_time (waiting is legal,
    penalized later by the objective), performs handling once per consecutive
    physical stop location, and picks up / drops off load. Co-located shipment
    actions share one visit. Delivery arrival is recorded BEFORE service.
    """
    service = timedelta(minutes=config.operations.loading_unloading_minutes)
    position = vehicle.current_position or assignment.stop_sequence[0].location
    current_time = start_time
    load = Decimal(0)
    max_load = Decimal(0)
    total_distance = 0.0
    waiting_total = timedelta(0)
    arrival: dict[tuple[str, StopKind], datetime] = {}
    loads_after_stops: list[Decimal] = []

    stops = assignment.stop_sequence
    for index, stop in enumerate(stops):
        leg_distance = provider.distance_km(position, stop.location)
        total_distance += leg_distance
        current_time += timedelta(hours=provider.travel_time_hours(position, stop.location))
        shipment = shipments[stop.shipment_id]
        if stop.kind is StopKind.pickup:
            if current_time < shipment.pickup_time:
                waiting_total += shipment.pickup_time - current_time
                current_time = shipment.pickup_time
            load += shipment.quantity_kg
            if load > max_load:
                max_load = load
        else:
            load -= shipment.quantity_kg
        arrival[stop.key] = current_time
        loads_after_stops.append(load)
        if index + 1 == len(stops) or stop.location != stops[index + 1].location:
            current_time += service
        position = stop.location

    if vehicle.route_destination is not None:
        total_distance += provider.distance_km(position, vehicle.route_destination)
        current_time += timedelta(
            hours=provider.travel_time_hours(position, vehicle.route_destination)
        )

    return RouteSchedule(
        vehicle_id=vehicle.id,
        start_time=start_time,
        arrival=arrival,
        end_time=current_time,
        total_distance_km=total_distance,
        waiting_total=waiting_total,
        max_load=max_load,
        loads_after_stops=tuple(loads_after_stops),
    )


def _physical_visit_locations(assignment: VehicleAssignment) -> list[GeoPoint]:
    stops = assignment.stop_sequence
    return [
        stop.location
        for index, stop in enumerate(stops)
        if index + 1 == len(stops) or stop.location != stops[index + 1].location
    ]


def service_visit_count(assignment: VehicleAssignment) -> int:
    """Count consecutive groups of actions at the same physical location."""
    return len(_physical_visit_locations(assignment))


def en_route_visit_count(assignment: VehicleAssignment, vehicle: Vehicle) -> int:
    """Count physical service visits other than the saved route endpoints."""
    locations = _physical_visit_locations(assignment)
    if vehicle.current_position is None or vehicle.route_destination is None:
        return max(0, len(locations) - 2)
    endpoints = {vehicle.current_position, vehicle.route_destination}
    return sum(location not in endpoints for location in locations)


def route_origin_service_visit_count(
    assignment: VehicleAssignment, vehicle: Vehicle
) -> int:
    """Count service visits at the saved origin, which are not en-route stops."""
    if vehicle.current_position is None or vehicle.route_destination is None:
        return 0
    return sum(
        location == vehicle.current_position
        for location in _physical_visit_locations(assignment)
    )


class ConstraintChecker:
    """Feasibility oracle. The QISA optimizer calls this before any energy evaluation."""

    def __init__(
        self,
        problem: Problem,
        config: EngineConfig | None = None,
        distance_provider: DistanceProvider | None = None,
    ) -> None:
        self.problem = problem
        self.config = config or DEFAULT_CONFIG
        self.config.validate()
        self.provider = CachedDistanceMatrix(distance_provider or HaversineProvider(
            circuity_factor=self.config.operations.road_circuity_factor,
            average_speed_kmh=self.config.operations.average_speed_kmh,
        ))

    # ------------------------------------------------------------------ helpers

    def _shipment_eligibility_violations(self, shipment: Shipment) -> tuple[Violation, ...]:
        violations: list[Violation] = []
        if shipment.status not in ASSIGNABLE_SHIPMENT_STATUSES:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_UNASSIGNABLE_STATUS,
                    message=(
                        f"Shipment {shipment.id} has status '{shipment.status}'; only "
                        f"{sorted(ASSIGNABLE_SHIPMENT_STATUSES)} shipments may be assigned."
                    ),
                    shipment_id=shipment.id,
                )
            )
        if shipment.delivery_deadline < self.problem.reference_time:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_EXPIRED_DEADLINE,
                    message=(
                        f"Shipment {shipment.id} delivery deadline "
                        f"({shipment.delivery_deadline.isoformat()}) is before the reference time "
                        f"({self.problem.reference_time.isoformat()})."
                    ),
                    shipment_id=shipment.id,
                )
            )
        return tuple(violations)

    def check_shipment_eligibility(self, shipment: Shipment) -> tuple[Violation, ...]:
        """Shipments that are cancelled, confirmed or past their deadline can never be assigned."""
        return self._shipment_eligibility_violations(shipment)

    def trip_start_time(self, vehicle: Vehicle) -> datetime:
        """Earliest time this vehicle may depart (reference time vs availability)."""
        return self._trip_start_time(vehicle)

    def window_overlaps_shipment(self, vehicle: Vehicle, shipment: Shipment) -> bool:
        """Could this vehicle ever serve this shipment, given its availability window?"""
        return self._window_overlaps_shipment(vehicle, shipment)

    def eligible_vehicles(self, shipment: Shipment) -> list[str]:
        """Quick filter of vehicles that could carry one shipment in isolation.

        Used by the optimizer's insertion heuristics; the full route is still
        validated with check_assignment afterwards.
        """
        eligible: list[str] = []
        for vehicle in self.problem.vehicles:
            if vehicle.status != "available":
                continue
            if vehicle.capacity_kg < shipment.quantity_kg:
                continue
            if not check_vehicle_restriction(shipment, vehicle).ok:
                continue
            if not self._window_overlaps_shipment(vehicle, shipment):
                continue
            eligible.append(vehicle.id)
        return eligible

    def _window_overlaps_shipment(self, vehicle: Vehicle, shipment: Shipment) -> bool:
        latest_start = shipment.pickup_window_end or shipment.delivery_deadline
        earliest_end = max(self.problem.reference_time, shipment.pickup_time)
        if earliest_end > latest_start:
            return False
        if vehicle.available_from is not None and vehicle.available_from > latest_start:
            return False
        if vehicle.available_until is not None and vehicle.available_until < earliest_end:
            return False
        return True

    # ------------------------------------------------------------ single trips

    def check_assignment(self, vehicle_id: str, assignment: VehicleAssignment) -> tuple[Violation, ...]:
        """All hard constraints for one vehicle assignment."""
        violations: list[Violation] = []
        vehicle = self.problem.vehicle_map.get(vehicle_id)
        if vehicle is None:
            return (
                Violation(
                    constraint=CONSTRAINT_UNKNOWN_REFERENCE,
                    message=f"Assignment references unknown vehicle {vehicle_id}.",
                    vehicle_id=vehicle_id,
                ),
            )
        if not assignment.shipment_ids:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_EMPTY_TRIP,
                    message=f"Vehicle {vehicle_id} has an empty assignment.",
                    vehicle_id=vehicle_id,
                )
            )
            return tuple(violations)
        if len(assignment.shipment_ids) > self.config.max_shipments_per_trip:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_MAX_TRIP_SHIPMENTS,
                    message=(
                        f"Trip has {len(assignment.shipment_ids)} shipments; the maximum is "
                        f"{self.config.max_shipments_per_trip}."
                    ),
                    vehicle_id=vehicle_id,
                )
            )
        if len(assignment.stop_sequence) > self.config.max_stops_per_trip:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_MAX_TRIP_STOPS,
                    message=(
                        f"Trip has {len(assignment.stop_sequence)} shipment stops; the maximum is "
                        f"{self.config.max_stops_per_trip}."
                    ),
                    vehicle_id=vehicle_id,
                )
            )

        shipments: dict[str, Shipment] = {}
        for shipment_id in assignment.shipment_ids:
            shipment = self.problem.shipment_map.get(shipment_id)
            if shipment is None:
                violations.append(
                    Violation(
                        constraint=CONSTRAINT_UNKNOWN_REFERENCE,
                        message=f"Assignment references unknown shipment {shipment_id}.",
                        vehicle_id=vehicle_id,
                        shipment_id=shipment_id,
                    )
                )
            else:
                shipments[shipment_id] = shipment
                for eligibility_violation in self._shipment_eligibility_violations(shipment):
                    # Trip-context eligibility violations name the vehicle too.
                    violations.append(
                        Violation(
                            constraint=eligibility_violation.constraint,
                            message=eligibility_violation.message,
                            vehicle_id=vehicle_id,
                            shipment_id=eligibility_violation.shipment_id,
                        )
                    )
        if len(shipments) != len(assignment.shipment_ids):
            return tuple(violations)

        # C2: vehicle must be available.
        if vehicle.status != "available":
            violations.append(
                Violation(
                    constraint=CONSTRAINT_VEHICLE_UNAVAILABLE,
                    message=f"Vehicle {vehicle_id} status is '{vehicle.status}', not 'available'.",
                    vehicle_id=vehicle_id,
                )
            )

        # C4 (total): sum of quantities must fit the vehicle.
        total_load = sum((s.quantity_kg for s in shipments.values()), start=Decimal(0))
        if total_load > vehicle.capacity_kg:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_CAPACITY_TOTAL,
                    message=(
                        f"Vehicle {vehicle_id} capacity {vehicle.capacity_kg} kg exceeded by "
                        f"total load {total_load} kg."
                    ),
                    vehicle_id=vehicle_id,
                )
            )

        # C5: pairwise cargo compatibility inside the trip.
        shipment_list = list(shipments.values())
        for i, a in enumerate(shipment_list):
            for b in shipment_list[i + 1:]:
                result = check_shipment_pair(a, b)
                if not result.ok:
                    violations.append(
                        Violation(
                            constraint=CONSTRAINT_CARGO_PAIR,
                            message=result.reason or "incompatible cargo pair",
                            vehicle_id=vehicle_id,
                            shipment_id=a.id,
                        )
                    )

        # C6 + C7: vehicle-level cargo rules and preference.
        for shipment in shipment_list:
            result = check_vehicle_restriction(shipment, vehicle)
            if not result.ok:
                constraint = (
                    CONSTRAINT_VEHICLE_PREFERENCE if "requires vehicle type" in (result.reason or "")
                    else CONSTRAINT_VEHICLE_RESTRICTION
                )
                violations.append(
                    Violation(
                        constraint=constraint,
                        message=result.reason or "vehicle cargo rule violated",
                        vehicle_id=vehicle_id,
                        shipment_id=shipment.id,
                    )
                )

        # C15: stop coordinates must match the shipment records.
        for stop in assignment.stop_sequence:
            shipment = shipments.get(stop.shipment_id)
            if shipment is None:
                continue
            expected = (
                shipment.pickup if stop.kind is StopKind.pickup else shipment.destination
            )
            if stop.location != expected:
                violations.append(
                    Violation(
                        constraint=CONSTRAINT_STOP_MISMATCH,
                        message=(
                            f"Stop {stop.kind.value} of shipment {stop.shipment_id} in trip "
                            f"{vehicle_id} has coordinates {stop.location}, expected {expected}."
                        ),
                        vehicle_id=vehicle_id,
                        shipment_id=stop.shipment_id,
                    )
                )

        if vehicle.current_position is not None and vehicle.route_destination is not None:
            from app.optimization.route_corridor import (
                corridor_deviation_km,
                corridor_samples,
                route_progress,
            )

            samples = corridor_samples(
                vehicle.current_position,
                vehicle.route_destination,
                self.config.operations.route_corridor_samples,
            )
            previous_progress = float("-inf")
            for stop in assignment.stop_sequence:
                deviation = corridor_deviation_km(stop.location, samples, self.provider)
                if deviation > self.config.operations.max_route_deviation_km:
                    violations.append(
                        Violation(
                            constraint=CONSTRAINT_ROUTE_CORRIDOR,
                            message=(
                                f"Shipment {stop.shipment_id} {stop.kind.value} is "
                                f"{deviation:.1f} km from the saved route corridor "
                                f"(maximum {self.config.operations.max_route_deviation_km:.1f} km)."
                            ),
                            vehicle_id=vehicle_id,
                            shipment_id=stop.shipment_id,
                        )
                    )
                progress = route_progress(
                    stop.location, vehicle.current_position, vehicle.route_destination
                )
                if progress + 1e-9 < previous_progress:
                    violations.append(
                        Violation(
                            constraint=CONSTRAINT_ROUTE_DIRECTION,
                            message=(
                                f"Trip stops reverse the saved route direction at "
                                f"shipment {stop.shipment_id}."
                            ),
                            vehicle_id=vehicle_id,
                            shipment_id=stop.shipment_id,
                        )
                    )
                previous_progress = max(previous_progress, progress)

        # C3/C4(per-stop)/C9/C11: the timeline simulation.
        violations.extend(self._check_schedule(vehicle, assignment, shipments))
        return tuple(violations)

    def _trip_start_time(self, vehicle: Vehicle) -> datetime:
        start = self.problem.reference_time
        if vehicle.available_from is not None and vehicle.available_from > start:
            start = vehicle.available_from
        return start

    def _check_schedule(
        self,
        vehicle: Vehicle,
        assignment: VehicleAssignment,
        shipments: Mapping[str, Shipment],
    ) -> tuple[Violation, ...]:
        violations: list[Violation] = []
        # C8 defensive re-check (VehicleAssignment also enforces structurally).
        seen_pickups: set[str] = set()
        for stop in assignment.stop_sequence:
            if stop.kind is StopKind.pickup:
                seen_pickups.add(stop.shipment_id)
            elif stop.shipment_id not in seen_pickups:
                violations.append(
                    Violation(
                        constraint=CONSTRAINT_DUPLICATE_ASSIGNMENT,
                        message=(
                            f"Delivery of shipment {stop.shipment_id} precedes its pickup in "
                            f"trip {vehicle.id}."
                        ),
                        vehicle_id=vehicle.id,
                        shipment_id=stop.shipment_id,
                    )
                )
        if violations:
            return tuple(violations)

        schedule = simulate_route(
            assignment=assignment,
            vehicle=vehicle,
            shipments=shipments,
            provider=self.provider,
            config=self.config,
            start_time=self._trip_start_time(vehicle),
        )

        # C4 (per stop): load at every point must not exceed capacity.
        if schedule.max_load > vehicle.capacity_kg:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_CAPACITY_AT_STOP,
                    message=(
                        f"Vehicle {vehicle.id} carries {schedule.max_load} kg at some stop, "
                        f"exceeding capacity {vehicle.capacity_kg} kg."
                    ),
                    vehicle_id=vehicle.id,
                )
            )

        en_route_stops = en_route_visit_count(assignment, vehicle)
        if en_route_stops > self.config.operations.max_en_route_stops:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_MAX_EN_ROUTE_STOPS,
                    message=(
                        f"Trip has {en_route_stops} additional physical stops beyond its "
                        f"route endpoints; the maximum is "
                        f"{self.config.operations.max_en_route_stops}."
                    ),
                    vehicle_id=vehicle.id,
                )
            )

        # C9: scheduled pickup and delivery must respect their deadlines.
        for (shipment_id, kind), arrival_time in schedule.arrival.items():
            shipment = shipments[shipment_id]
            is_pickup = kind is StopKind.pickup
            deadline = shipment.pickup_window_end if is_pickup else shipment.delivery_deadline
            if deadline is not None and arrival_time > deadline:
                violations.append(
                    Violation(
                        constraint=CONSTRAINT_PICKUP_AFTER_WINDOW if is_pickup else CONSTRAINT_DELIVERY_AFTER_DEADLINE,
                        message=(
                            f"Shipment {shipment_id} {kind.value} arrives at {arrival_time.isoformat()}, after "
                            f"its deadline {deadline.isoformat()}."
                        ),
                        vehicle_id=vehicle.id,
                        shipment_id=shipment_id,
                    )
                )

        # C3: trip must end within the vehicle availability window.
        if vehicle.available_until is not None and schedule.end_time > vehicle.available_until:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_AVAILABILITY_WINDOW,
                    message=(
                        f"Vehicle {vehicle.id} trip ends {schedule.end_time.isoformat()}, after its "
                        f"availability ends {vehicle.available_until.isoformat()}."
                    ),
                    vehicle_id=vehicle.id,
                )
            )

        # C11: maximum trip duration (travel + waiting + service).
        if vehicle.max_trip_duration_hours is not None:
            duration_hours = Decimal(str((schedule.end_time - schedule.start_time).total_seconds() / 3600.0))
            extra_duration_minutes = min(
                en_route_stops
                * self.config.operations.en_route_stop_extension_minutes,
                self.config.operations.max_en_route_extension_minutes,
            )
            # The saved-route duration limit covers driving slack, not handling
            # at the origin; origin service is separate from en-route allowance.
            origin_service_minutes = (
                route_origin_service_visit_count(assignment, vehicle)
                * self.config.operations.loading_unloading_minutes
            )
            maximum_duration_hours = vehicle.max_trip_duration_hours + (
                Decimal(extra_duration_minutes + origin_service_minutes)
                / Decimal(60)
            )
            if duration_hours > maximum_duration_hours:
                violations.append(
                    Violation(
                        constraint=CONSTRAINT_TRIP_DURATION,
                        message=(
                            f"Vehicle {vehicle.id} trip duration {duration_hours:.2f} h exceeds its "
                            f"maximum {maximum_duration_hours} h including en-route stop allowance."
                        ),
                        vehicle_id=vehicle.id,
                    )
                )
        return tuple(violations)

    # --------------------------------------------------------------- solutions

    def check_solution(self, solution: Solution) -> ConstraintResult:
        """Check an entire candidate state. Returns ALL violations found."""
        violations: list[Violation] = []

        # C12: the Solution constructor enforces these too; re-check defensively
        # so the oracle never trusts its caller.
        seen: dict[str, str] = {}
        for vehicle_id, assignment in solution.trips.items():
            for shipment_id in assignment.shipment_ids:
                if shipment_id in seen:
                    violations.append(
                        Violation(
                            constraint=CONSTRAINT_DUPLICATE_ASSIGNMENT,
                            message=(
                                f"Shipment {shipment_id} is assigned to both trip "
                                f"{seen[shipment_id]} and trip {vehicle_id}."
                            ),
                            vehicle_id=vehicle_id,
                            shipment_id=shipment_id,
                        )
                    )
                seen[shipment_id] = vehicle_id
        overlap = seen.keys() & set(solution.unassigned)
        for shipment_id in sorted(overlap):
            violations.append(
                Violation(
                    constraint=CONSTRAINT_STATE_INCONSISTENT,
                    message=f"Shipment {shipment_id} is both assigned and unassigned.",
                    shipment_id=shipment_id,
                )
            )
        unknown_unassigned = [s for s in solution.unassigned if s not in self.problem.shipment_map]
        for shipment_id in unknown_unassigned:
            violations.append(
                Violation(
                    constraint=CONSTRAINT_UNKNOWN_REFERENCE,
                    message=f"Unassigned pool references unknown shipment {shipment_id}.",
                    shipment_id=shipment_id,
                )
            )

        for vehicle_id, assignment in solution.trips.items():
            violations.extend(self.check_assignment(vehicle_id, assignment))

        return ConstraintResult(violations=tuple(violations))

    def is_feasible(self, solution: Solution) -> bool:
        return self.check_solution(solution).is_feasible
