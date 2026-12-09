"""Objective function (energy Hamiltonian) for the QISA optimizer.

Implements H(sigma) = sum_k w_k * (component_k / scale_k):

  distance_km             total loaded route distance (km), incl. repositioning
  vehicle_count           number of vehicle trips used (count)
  deadline_penalty_hours  total predicted lateness (hours) — structurally 0.0
                          for feasible states; hard constraints are NEVER
                          converted into energy penalties, the Phase 2 oracle
                          rejects infeasible states before this runs
  empty_return_km         distance from each trip's last stop back to the
                          vehicle's start position (km); 0 when no base known
  unassigned_count        shipments left unassigned (count)
  underutilization        mean unused peak-capacity fraction over used
                          vehicles (0..1)
  waiting_hours           vehicle waiting at pickup stops (hours)
  detour_km               max(0, loaded route distance - initial
                          repositioning - sum of direct shipment distances)
  estimated_profit        rate-card estimated revenue minus trip operating
                          cost (currency units; a proxy, not a quoted fare)

``vehicle_fixed_cost`` is reported as raw information for cost allocation
(Phase 6) but deliberately carries no energy weight: "number of vehicles
used" is the energy component.

evaluate() does NOT check feasibility — callers must run the Phase 2
ConstraintChecker first. Deterministic for a fixed input.
"""

from __future__ import annotations

from dataclasses import dataclass
from decimal import Decimal

from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.constraints import simulate_route
from app.optimization.data_models import ObjectiveComponents, Problem, Solution, StopKind
from app.optimization.distance_matrix import CachedDistanceMatrix, DistanceProvider, HaversineProvider

# Energy components in canonical order: (raw attr, weight attr, scale attr).
ENERGY_COMPONENTS: tuple[tuple[str, str, str], ...] = (
    ("distance_km", "distance_km", "distance_km"),
    ("vehicle_count", "vehicle_cost", "vehicle_count"),
    ("deadline_penalty_hours", "deadline_penalty", "deadline_hours"),
    ("empty_return_km", "empty_return_km", "empty_return_km"),
    ("unassigned_count", "unassigned", "unassigned_count"),
    ("underutilization", "underutilization", "underutilization"),
    ("waiting_hours", "waiting_hours", "waiting_hours"),
    ("detour_km", "detour_km", "detour_km"),
    ("estimated_profit", "estimated_profit", "estimated_profit"),
)


@dataclass(frozen=True)
class NormalizedComponent:
    """One objective component with its normalization and contribution."""

    name: str
    raw: float
    scale: float
    weight: float
    contribution: float


@dataclass(frozen=True)
class ObjectiveBreakdown:
    """Total energy plus the full component breakdown."""

    total_energy: float
    components: tuple[NormalizedComponent, ...]

    def contribution_map(self) -> dict[str, float]:
        return {c.name: c.contribution for c in self.components}

    def raw_map(self) -> dict[str, float]:
        return {c.name: c.raw for c in self.components}

    def as_dict(self) -> dict:
        return {
            "total_energy": self.total_energy,
            "components": [
                {
                    "name": c.name,
                    "raw": c.raw,
                    "scale": c.scale,
                    "weight": c.weight,
                    "contribution": c.contribution,
                }
                for c in self.components
            ],
        }


class ObjectiveFunction:
    """Evaluates the weighted, normalized energy of a feasible solution state."""

    def __init__(
        self,
        problem: Problem,
        config: EngineConfig | None = None,
        distance_provider: DistanceProvider | None = None,
    ) -> None:
        self.problem = problem
        self.config = config or DEFAULT_CONFIG
        self.config.validate()
        self.provider = CachedDistanceMatrix(
            distance_provider
            or HaversineProvider(
                circuity_factor=self.config.operations.road_circuity_factor,
                average_speed_kmh=self.config.operations.average_speed_kmh,
            )
        )

    def evaluate(self, solution: Solution) -> ObjectiveBreakdown:
        raw = self._raw_components(solution)
        components: list[NormalizedComponent] = []
        total = 0.0
        for name, weight_attr, scale_attr in ENERGY_COMPONENTS:
            value = getattr(raw, name)
            weight = getattr(self.config.weights, weight_attr)
            scale = getattr(self.config.scales, scale_attr)
            direction = -1.0 if name == "estimated_profit" else 1.0
            contribution = direction * weight * (value / scale)
            components.append(
                NormalizedComponent(
                    name=name, raw=value, scale=scale, weight=weight, contribution=contribution
                )
            )
            total += contribution
        return ObjectiveBreakdown(total_energy=total, components=tuple(components))

    # ---------------------------------------------------------------- internals

    def _raw_components(self, solution: Solution) -> ObjectiveComponents:
        total_distance = 0.0
        total_waiting_hours = 0.0
        deadline_late_hours = 0.0
        reposition_km = 0.0
        empty_return_km = 0.0
        direct_km = 0.0
        unused_fractions: list[float] = []
        estimated_revenue = 0.0
        estimated_operating_cost = 0.0

        shipments = self.problem.shipment_map
        for vehicle_id, assignment in solution.trips.items():
            vehicle = self.problem.vehicle_map.get(vehicle_id)
            if vehicle is None:
                # Unknown vehicle: the feasibility oracle flags this; the
                # objective simply skips it instead of crashing.
                continue
            schedule = simulate_route(
                assignment=assignment,
                vehicle=vehicle,
                shipments=shipments,
                provider=self.provider,
                config=self.config,
                start_time=self._trip_start(vehicle),
            )
            total_distance += schedule.total_distance_km
            total_waiting_hours += schedule.waiting_total.total_seconds() / 3600.0
            if schedule.max_load > 0:
                unused_fractions.append(
                    1.0 - float(schedule.max_load) / float(vehicle.capacity_kg)
                )
            stops = assignment.stop_sequence
            first_stop, last_stop = stops[0], stops[-1]
            if vehicle.current_position is not None:
                reposition_km += self.provider.distance_km(
                    vehicle.current_position, first_stop.location
                )
                final_position = vehicle.route_destination or vehicle.current_position
                empty_return_km += self.provider.distance_km(
                    last_stop.location, final_position
                )
            for (shipment_id, kind), arrival in schedule.arrival.items():
                if kind is StopKind.delivery:
                    shipment = shipments[shipment_id]
                    if arrival > shipment.delivery_deadline:
                        deadline_late_hours += (
                            arrival - shipment.delivery_deadline
                        ).total_seconds() / 3600.0
            for shipment_id in assignment.shipment_ids:
                shipment = shipments[shipment_id]
                shipment_distance = self.provider.distance_km(
                    shipment.pickup, shipment.destination
                )
                direct_km += shipment_distance
                rate = self.config.per_km_rate(vehicle.vehicle_type)
                standalone_estimate = (
                    self.config.costs.fixed_cost_per_trip
                    + rate * Decimal(str(shipment_distance))
                ) * self.config.costs.standalone_estimate_multiplier
                estimated_revenue += float(standalone_estimate)
            estimated_operating_cost += float(
                self.config.costs.fixed_cost_per_trip
                + self.config.per_km_rate(vehicle.vehicle_type)
                * Decimal(str(schedule.total_distance_km))
            )

        vehicle_count = float(len(solution.trips))
        fixed_cost = float(self.config.costs.fixed_cost_per_trip) * vehicle_count
        detour = max(0.0, total_distance - reposition_km - direct_km)
        underutilization = (
            sum(unused_fractions) / len(unused_fractions) if unused_fractions else 0.0
        )
        return ObjectiveComponents(
            distance_km=total_distance,
            vehicle_count=vehicle_count,
            vehicle_fixed_cost=fixed_cost,
            deadline_penalty_hours=deadline_late_hours,
            empty_return_km=empty_return_km,
            unassigned_count=float(len(solution.unassigned)),
            underutilization=underutilization,
            waiting_hours=total_waiting_hours,
            detour_km=detour,
            estimated_profit=estimated_revenue - estimated_operating_cost,
        )

    def _trip_start(self, vehicle):
        start = self.problem.reference_time
        if vehicle.available_from is not None and vehicle.available_from > start:
            start = vehicle.available_from
        return start
