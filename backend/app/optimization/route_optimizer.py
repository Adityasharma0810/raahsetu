"""Per-trip pickup-and-delivery route optimization.

Sequences the stops of one vehicle's assigned shipments with deterministic
local search, reusing Phase 2 machinery exclusively:

- ``constraints.simulate_route`` is THE authoritative schedule evaluator
  (timeline, waiting, service times, load tracking). This module never
  re-implements those semantics — it only classifies the legs using the
  load samples simulate_route now exposes.
- ``constraints.ConstraintChecker.check_assignment`` is THE feasibility gate:
  a candidate sequence is only accepted when the full hard-constraint set
  (precedence, capacity at every stop, windows, deadlines, availability,
  duration) passes. Feasibility is preserved after every accepted change.

Sequencing strategy (fully deterministic, no randomness):
  1. Build initial sequences: nearest-neighbour action selection from the
     vehicle's position, plus a deadline-ordered block fallback.
  2. Local search: enumerate stop-move and stop-swap candidates in fixed
     order, evaluate (feasibility, distance, completion), accept the steepest
     improvement, repeat until no improvement or the round cap.
  3. Never return silently: an infeasible trip yields a plan with
     ``feasible=False`` and the oracle's structured violations.

Distance semantics (with the Phase 1 provider abstraction — Haversine is an
estimate, never assumed to be road distance):
  total_route_distance_km = repositioning + shipment legs + final route leg
  when the vehicle has a saved destination.

Output is convertible to the existing ``trip_stops`` persistence structure
without any database-model change (see ``trip_stop_rows``).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime
from decimal import Decimal
from typing import Iterator, Mapping

from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.constraints import (
    ConstraintChecker,
    RouteSchedule,
    Violation,
    service_visit_count,
    simulate_route,
)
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


@dataclass(frozen=True)
class TripRoutePlan:
    """Optimized route for one vehicle trip with full metrics."""

    vehicle_id: str
    shipment_ids: tuple[str, ...]
    stop_sequence: tuple[RouteStop, ...]
    feasible: bool
    violations: tuple[Violation, ...]
    total_route_distance_km: float
    repositioning_km: float
    loaded_travel_km: float
    empty_travel_km: float  # intra-route legs with zero load
    return_to_base_km: float  # last stop -> vehicle base (not in route total)
    travel_duration_hours: float
    waiting_duration_hours: float
    service_duration_hours: float
    total_duration_hours: float
    peak_load_kg: Decimal
    capacity_utilization: float
    deadline_slack_hours: Mapping[str, float]  # per shipment: deadline - arrival
    start_time: datetime
    end_time: datetime
    route_origin: GeoPoint | None = None
    route_destination: GeoPoint | None = None
    planned_arrivals: Mapping[tuple[str, StopKind], datetime] = field(default_factory=dict)

    @property
    def min_deadline_slack_hours(self) -> float | None:
        if not self.deadline_slack_hours:
            return None
        return min(self.deadline_slack_hours.values())

    def trip_stop_rows(self, trip_id=None) -> list[dict]:
        """Rows matching the existing TripStop database model columns."""
        rows = []
        for index, stop in enumerate(self.stop_sequence, start=1):
            arrival = self.planned_arrivals.get((stop.shipment_id, stop.kind))
            rows.append(
                {
                    "trip_id": trip_id,
                    "shipment_id": stop.shipment_id,
                    "stop_type": stop.kind.value,
                    "stop_sequence": index,
                    "location_name": stop.location_name,
                    "latitude": stop.location.latitude,
                    "longitude": stop.location.longitude,
                    "planned_arrival": arrival,
                    "actual_arrival": None,
                    "completed": False,
                }
            )
        return rows

    def metrics_dict(self) -> dict:
        return {
            "vehicle_id": self.vehicle_id,
            "shipment_ids": list(self.shipment_ids),
            "feasible": self.feasible,
            "total_route_distance_km": self.total_route_distance_km,
            "repositioning_km": self.repositioning_km,
            "loaded_travel_km": self.loaded_travel_km,
            "empty_travel_km": self.empty_travel_km,
            "return_to_base_km": self.return_to_base_km,
            "travel_duration_hours": self.travel_duration_hours,
            "waiting_duration_hours": self.waiting_duration_hours,
            "service_duration_hours": self.service_duration_hours,
            "total_duration_hours": self.total_duration_hours,
            "peak_load_kg": str(self.peak_load_kg),
            "capacity_utilization": self.capacity_utilization,
            "min_deadline_slack_hours": self.min_deadline_slack_hours,
            "route_origin": (
                {
                    "latitude": self.route_origin.latitude,
                    "longitude": self.route_origin.longitude,
                }
                if self.route_origin is not None
                else None
            ),
            "route_destination": (
                {
                    "latitude": self.route_destination.latitude,
                    "longitude": self.route_destination.longitude,
                }
                if self.route_destination is not None
                else None
            ),
        }


class RouteOptimizer:
    """Deterministic PDP sequencing for one trip at a time."""

    def __init__(
        self,
        problem: Problem,
        config: EngineConfig | None = None,
        checker: ConstraintChecker | None = None,
        distance_provider: DistanceProvider | None = None,
        max_improvement_rounds: int = 8,
    ) -> None:
        self.problem = problem
        self.config = config or DEFAULT_CONFIG
        self.config.validate()
        self.checker = checker or ConstraintChecker(problem, config=self.config)
        # Reuse the checker's provider by default so feasibility checks and
        # route metrics always see identical distances/times.
        self.provider = CachedDistanceMatrix(
            distance_provider
            or self.checker.provider
            or HaversineProvider(
                circuity_factor=self.config.operations.road_circuity_factor,
                average_speed_kmh=self.config.operations.average_speed_kmh,
            )
        )
        if max_improvement_rounds < 0:
            raise ValueError("max_improvement_rounds must be >= 0.")
        self.max_improvement_rounds = max_improvement_rounds

    # ------------------------------------------------------------------ public

    def optimize_trip(
        self,
        vehicle_id: str,
        shipment_ids: tuple[str, ...],
        *,
        initial_sequence: tuple[RouteStop, ...] | None = None,
    ) -> TripRoutePlan:
        """Optimize the stop sequence for one vehicle's shipments."""
        vehicle = self.problem.vehicle_map.get(vehicle_id)
        if vehicle is None:
            raise ValueError(f"Unknown vehicle {vehicle_id}.")
        shipments: dict[str, Shipment] = {}
        for shipment_id in shipment_ids:
            shipment = self.problem.shipment_map.get(shipment_id)
            if shipment is None:
                raise ValueError(f"Unknown shipment {shipment_id}.")
            shipments[shipment_id] = shipment
        if not shipments:
            raise ValueError("optimize_trip requires at least one shipment.")

        initial_sequences = self._initial_sequences(vehicle, shipments)
        if initial_sequence:
            initial_sequences.append(initial_sequence)
        current = min(initial_sequences, key=lambda seq: self._score(seq, vehicle, shipments))

        for _ in range(self.max_improvement_rounds):
            best_candidate = None
            best_score = self._score(current, vehicle, shipments)
            for candidate in self._candidate_sequences(current):
                score = self._score(candidate, vehicle, shipments)
                if score < best_score:
                    best_score = score
                    best_candidate = candidate
            if best_candidate is None:
                break
            current = best_candidate

        assignment = VehicleAssignment(vehicle_id, shipment_ids, current)
        return self.plan_assignment(assignment)

    def plan_assignment(self, assignment: VehicleAssignment) -> TripRoutePlan:
        """Calculate the schedule and metrics for an existing stop order."""
        vehicle_id = assignment.vehicle_id
        vehicle = self.problem.vehicle_map[vehicle_id]
        shipments = {
            shipment_id: self.problem.shipment_map[shipment_id]
            for shipment_id in assignment.shipment_ids
        }
        violations = self.checker.check_assignment(vehicle_id, assignment)
        metrics = self._metrics(assignment, vehicle, shipments)
        return TripRoutePlan(
            vehicle_id=vehicle_id,
            shipment_ids=assignment.shipment_ids,
            stop_sequence=assignment.stop_sequence,
            feasible=not violations,
            violations=violations,
            **metrics,
        )

    def optimize_assignment(self, vehicle_id: str, assignment: VehicleAssignment) -> TripRoutePlan:
        return self.optimize_trip(
            vehicle_id, assignment.shipment_ids, initial_sequence=assignment.stop_sequence
        )

    def optimize_solution(self, solution: Solution) -> dict[str, TripRoutePlan]:
        """Optimize every trip of a solution independently."""
        return {
            vehicle_id: self.optimize_assignment(vehicle_id, assignment)
            for vehicle_id, assignment in sorted(solution.trips.items())
        }

    # --------------------------------------------------------------- internals

    def _build_assignment(self, vehicle_id: str, stops: tuple[RouteStop, ...]) -> VehicleAssignment:
        shipment_ids = tuple(dict.fromkeys(stop.shipment_id for stop in stops))
        return VehicleAssignment(vehicle_id, shipment_ids, stops)

    def _starts_before_base(self, vehicle: Vehicle) -> GeoPoint | None:
        return vehicle.current_position

    def _nearest_neighbor_sequence(self, vehicle: Vehicle, shipments: Mapping[str, Shipment]) -> tuple[RouteStop, ...]:
        """Deterministic nearest-neighbour over precedence-feasible actions."""
        position = self._starts_before_base(vehicle)
        pending = {sid: "pickup" for sid in shipments}
        picked: set[str] = set()
        sequence: list[RouteStop] = []
        while pending:
            actions = [(sid, kind) for sid, kind in pending.items() if kind == "pickup"]
            actions += [(sid, "delivery") for sid in picked if sid in shipments and pending.get(sid) == "delivery"]
            best = None
            best_key = None
            for sid, kind in actions:
                shipment = shipments[sid]
                location = shipment.pickup if kind == "pickup" else shipment.destination
                distance = self.provider.distance_km(position, location) if position else 0.0
                # Deterministic tie-break: deliveries first, then shipment id.
                key = (round(distance, 9), 0 if kind == "delivery" else 1, sid)
                if best_key is None or key < best_key:
                    best_key, best = key, (sid, kind, location)
            sid, kind, location = best
            shipment = shipments[sid]
            name = shipment.pickup_location_name if kind == "pickup" else shipment.destination_location_name
            sequence.append(
                RouteStop(sid, StopKind(kind), location, name)
            )
            if kind == "pickup":
                pending[sid] = "delivery"
                picked.add(sid)
                position = location
            else:
                del pending[sid]
                position = location
        return tuple(sequence)

    def _block_sequence(self, shipments: Mapping[str, Shipment]) -> tuple[RouteStop, ...]:
        """Fallback: all pickups (deadline order) then all deliveries (same order)."""
        ordered = sorted(shipments.values(), key=lambda s: (s.delivery_deadline, s.id))
        stops: list[RouteStop] = [
            RouteStop(s.id, StopKind.pickup, s.pickup, s.pickup_location_name) for s in ordered
        ]
        stops += [
            RouteStop(s.id, StopKind.delivery, s.destination, s.destination_location_name) for s in ordered
        ]
        return tuple(stops)

    def _initial_sequences(self, vehicle: Vehicle, shipments: Mapping[str, Shipment]) -> list[tuple[RouteStop, ...]]:
        return [self._nearest_neighbor_sequence(vehicle, shipments), self._block_sequence(shipments)]

    def _candidate_sequences(self, stops: tuple[RouteStop, ...]) -> Iterator[tuple[RouteStop, ...]]:
        """Deterministic candidate stream: single-stop moves, then pair swaps."""
        order = list(stops)
        count = len(order)
        for i in range(count):
            for j in range(count):
                if i == j:
                    continue
                candidate = list(order)
                item = candidate.pop(i)
                candidate.insert(j, item)
                yield tuple(candidate)
        for i in range(count):
            for j in range(i + 1, count):
                candidate = list(order)
                candidate[i], candidate[j] = candidate[j], candidate[i]
                yield tuple(candidate)

    def _precedence_ok(self, stops: tuple[RouteStop, ...]) -> bool:
        seen_pickups: set[str] = set()
        for stop in stops:
            if stop.kind is StopKind.pickup:
                seen_pickups.add(stop.shipment_id)
            elif stop.shipment_id not in seen_pickups:
                return False
        return True

    def _score(
        self,
        stops: tuple[RouteStop, ...],
        vehicle: Vehicle,
        shipments: Mapping[str, Shipment],
    ) -> tuple:
        """Lower is better. Buckets: 0 feasible, 1 constraint-infeasible,
        2 precedence-violating. Ties broken deterministically by distance,
        completion time and the stop sequence itself."""
        tie_key = tuple(
            (s.shipment_id, s.kind.value, s.location.latitude, s.location.longitude)
            for s in stops
        )
        if not self._precedence_ok(stops):
            return (2, 0.0, 0.0, 0.0, tie_key)
        assignment = self._build_assignment(vehicle.id, stops)
        violations = self.checker.check_assignment(vehicle.id, assignment)
        feasible = not violations
        schedule = simulate_route(
            assignment=assignment,
            vehicle=vehicle,
            shipments=shipments,
            provider=self.provider,
            config=self.config,
            start_time=self.checker.trip_start_time(vehicle),
        )
        if feasible:
            return (0, schedule.total_distance_km, schedule.end_time.timestamp(), schedule.total_distance_km, tie_key)
        return (1, 0.0, 0.0, 0.0, tie_key)

    def _metrics(
        self,
        assignment: VehicleAssignment,
        vehicle: Vehicle,
        shipments: Mapping[str, Shipment],
    ) -> dict:
        schedule = simulate_route(
            assignment=assignment,
            vehicle=vehicle,
            shipments=shipments,
            provider=self.provider,
            config=self.config,
            start_time=self.checker.trip_start_time(vehicle),
        )
        stops = assignment.stop_sequence
        service_hours = (
            service_visit_count(assignment)
            * self.config.operations.loading_unloading_minutes
            / 60.0
        )

        repositioning_km = 0.0
        return_to_base_km = 0.0
        route_origin = vehicle.current_position
        route_destination = vehicle.route_destination
        if vehicle.current_position is not None:
            repositioning_km = self.provider.distance_km(
                vehicle.current_position, stops[0].location
            )
            final_position = vehicle.route_destination or vehicle.current_position
            return_to_base_km = self.provider.distance_km(
                stops[-1].location, final_position
            )

        loaded_travel_km = 0.0
        empty_travel_km = 0.0
        previous = stops[0].location
        for index in range(1, len(stops)):
            leg_distance = self.provider.distance_km(previous, stops[index].location)
            if schedule.loads_after_stops[index - 1] > 0:
                loaded_travel_km += leg_distance
            else:
                empty_travel_km += leg_distance
            previous = stops[index].location
        if route_destination is not None:
            empty_travel_km += self.provider.distance_km(
                stops[-1].location, route_destination
            )

        travel_hours = (
            repositioning_km / self.config.operations.average_speed_kmh
            + (loaded_travel_km + empty_travel_km) / self.config.operations.average_speed_kmh
        )
        deadline_slack: dict[str, float] = {}
        for (shipment_id, kind), arrival in schedule.arrival.items():
            if kind is StopKind.delivery:
                slack = (
                    shipments[shipment_id].delivery_deadline - arrival
                ).total_seconds() / 3600.0
                deadline_slack[shipment_id] = slack

        utilization = (
            float(schedule.max_load) / float(vehicle.capacity_kg)
            if vehicle.capacity_kg > 0
            else 0.0
        )
        return {
            "total_route_distance_km": schedule.total_distance_km,
            "repositioning_km": repositioning_km,
            "loaded_travel_km": loaded_travel_km,
            "empty_travel_km": empty_travel_km,
            "return_to_base_km": return_to_base_km,
            "travel_duration_hours": travel_hours,
            "waiting_duration_hours": schedule.waiting_total.total_seconds() / 3600.0,
            "service_duration_hours": service_hours,
            "total_duration_hours": (schedule.end_time - schedule.start_time).total_seconds() / 3600.0,
            "peak_load_kg": schedule.max_load,
            "capacity_utilization": utilization,
            "deadline_slack_hours": deadline_slack,
            "start_time": schedule.start_time,
            "end_time": schedule.end_time,
            "route_origin": route_origin,
            "route_destination": route_destination,
            "planned_arrivals": dict(schedule.arrival),
        }
