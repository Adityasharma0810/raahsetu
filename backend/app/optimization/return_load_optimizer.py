"""Return-load matching: proposals for a vehicle's otherwise-empty return journey.

Given a solution with assigned trips, each trip defines a RETURN CORRIDOR from
its last delivery stop back to the vehicle's start position (base). Pending
shipments whose pickup lies near the trip's destination or the corridor, and
whose delivery lies near the trip's origin or the corridor, are candidates for
the empty return leg.

Corridor deviation is measured with the configured DistanceProvider against
linearly-interpolated sample points along the corridor (endpoint included) —
never straight-line-only proximity, so a road-like provider yields road-like
deviations.

FEASIBILITY: a candidate only becomes a proposal if extending the trip with it
passes the FULL Phase 2 feasibility oracle via the Phase 5 RouteOptimizer
(capacity at every stop, cargo compatibility, restrictions, availability
windows, pickup/delivery windows, deadlines, max trip duration, precedence).
Rejected candidates carry structured reasons.

PROPOSALS ONLY: nothing is assigned, confirmed or mutated. Every proposal
carries status "proposed", requires explicit transporter acceptance, and is
invalidated automatically when the original trip or the candidate shipment's
state changes (stale-projection detection via a state fingerprint).

Modeling assumption (documented): a return load EXTENDS THE SAME TRIP — the
vehicle serves the original shipments, then pickups and delivers the return
load along its way back. This keeps the one-trip-per-vehicle invariant and
makes the returned route directly persistable.

Pure Python: no FastAPI, no SQLAlchemy, no database access.
"""

from __future__ import annotations

from dataclasses import dataclass, field, replace
from datetime import datetime
from decimal import Decimal

from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.constraints import ConstraintChecker
from app.optimization.cost_allocator import CostAllocator
from app.optimization.data_models import GeoPoint, Problem, Shipment, Solution, Vehicle
from app.optimization.distance_matrix import CachedDistanceMatrix, DistanceProvider, HaversineProvider
from app.optimization.route_optimizer import RouteOptimizer, TripRoutePlan


@dataclass(frozen=True)
class ReturnLoadScore:
    """Deterministic, configurable scoring breakdown (lower total = better)."""

    total: float
    components: dict[str, float] = field(default_factory=dict)


@dataclass(frozen=True)
class ReturnLoadProposal:
    """A PROPOSED return load. Never an assignment; never confirmed."""

    proposal_id: str
    vehicle_id: str
    shipment_id: str
    original_trip_shipment_ids: tuple[str, ...]
    status: str = "proposed"  # proposals are born proposed and stay proposed
    requires_transporter_acceptance: bool = True
    corridor_deviation_km: float = 0.0
    pickup_deviation_km: float = 0.0
    delivery_deviation_km: float = 0.0
    additional_distance_km: float = 0.0
    additional_duration_hours: float = 0.0
    capacity_utilization_before: float = 0.0
    capacity_utilization_after: float = 0.0
    estimated_additional_cost: Decimal = Decimal("0")  # marginal: rate x additional distance
    estimated_revenue: Decimal = Decimal("0")  # allocated share under the rate card
    score: ReturnLoadScore = field(default_factory=lambda: ReturnLoadScore(total=0.0))
    state_fingerprint: tuple = ()

    def is_stale(self, problem: Problem, solution: Solution) -> tuple[bool, str]:
        """True when the original trip or the candidate shipment changed since
        the proposal was generated."""
        shipment = problem.shipment_map.get(self.shipment_id)
        if shipment is None:
            return True, f"shipment {self.shipment_id} no longer exists"
        if shipment.status != "pending":
            return True, f"shipment {self.shipment_id} is no longer pending (status {shipment.status})"
        if self.shipment_id in solution.assigned_shipment_ids():
            return True, f"shipment {self.shipment_id} has been assigned to a trip"
        assignment = solution.trips.get(self.vehicle_id)
        if assignment is None:
            return True, f"original trip on vehicle {self.vehicle_id} no longer exists"
        if tuple(sorted(assignment.shipment_ids)) != tuple(sorted(self.original_trip_shipment_ids)):
            return True, f"original trip on vehicle {self.vehicle_id} changed composition"
        return False, ""

    def as_dict(self) -> dict:
        return {
            "proposal_id": self.proposal_id,
            "vehicle_id": self.vehicle_id,
            "shipment_id": self.shipment_id,
            "original_trip_shipment_ids": list(self.original_trip_shipment_ids),
            "status": self.status,
            "requires_transporter_acceptance": self.requires_transporter_acceptance,
            "corridor_deviation_km": self.corridor_deviation_km,
            "pickup_deviation_km": self.pickup_deviation_km,
            "delivery_deviation_km": self.delivery_deviation_km,
            "additional_distance_km": self.additional_distance_km,
            "additional_duration_hours": self.additional_duration_hours,
            "capacity_utilization_before": self.capacity_utilization_before,
            "capacity_utilization_after": self.capacity_utilization_after,
            "estimated_additional_cost": str(self.estimated_additional_cost),
            "estimated_revenue": str(self.estimated_revenue),
            "score": {"total": self.score.total, "components": dict(self.score.components)},
        }


@dataclass(frozen=True)
class ReturnLoadMatches:
    """All proposals for a run, plus every rejected candidate with a reason."""

    proposals: tuple[ReturnLoadProposal, ...]
    rejected: tuple[tuple[str, str], ...] = ()  # (shipment_id, reason)


@dataclass(frozen=True)
class ReturnJourneyPlan:
    """Best feasible multi-shipment route from the outbound destination home."""

    shipment_ids: tuple[str, ...]
    route: TripRoutePlan
    estimated_revenue: Decimal
    estimated_operating_cost: Decimal
    estimated_profit: Decimal
    corridor_deviation_km: float


class ReturnLoadOptimizer:
    """Stateless matcher: call again whenever trips, shipments or routes change."""

    def __init__(
        self,
        problem: Problem,
        config: EngineConfig | None = None,
        checker: ConstraintChecker | None = None,
        distance_provider: DistanceProvider | None = None,
        route_optimizer: RouteOptimizer | None = None,
        cost_allocator: CostAllocator | None = None,
    ) -> None:
        self.problem = problem
        self.config = config or DEFAULT_CONFIG
        self.config.validate()
        self.return_config = self.config.return_loads
        self.checker = checker or ConstraintChecker(problem, config=self.config)
        self.provider = CachedDistanceMatrix(
            distance_provider or self.checker.provider
            or HaversineProvider(
                circuity_factor=self.config.operations.road_circuity_factor,
                average_speed_kmh=self.config.operations.average_speed_kmh,
            )
        )
        self.route_optimizer = route_optimizer or RouteOptimizer(
            problem, config=self.config, checker=self.checker, distance_provider=self.provider
        )
        self.cost_allocator = cost_allocator or CostAllocator(
            config=self.config, distance_provider=self.provider
        )

    # ------------------------------------------------------------------ public

    def find_return_loads(self, solution: Solution) -> ReturnLoadMatches:
        """Generate return-load proposals for every assigned trip. Proposals
        only — the solution is never modified."""
        if not self.return_config.enabled or not solution.trips:
            return ReturnLoadMatches(proposals=())

        proposals: list[ReturnLoadProposal] = []
        rejected: list[tuple[str, str]] = []
        for vehicle_id in sorted(solution.trips):
            vehicle_proposals, vehicle_rejections = self._match_vehicle(
                vehicle_id, solution.trips[vehicle_id], solution
            )
            proposals.extend(vehicle_proposals)
            rejected.extend(vehicle_rejections)
        proposals.sort(key=lambda p: (p.score.total, p.vehicle_id, p.shipment_id))
        return ReturnLoadMatches(proposals=tuple(proposals), rejected=tuple(rejected))

    def optimize_return_journey(
        self,
        vehicle_id: str,
        candidates: tuple[Shipment, ...],
        *,
        origin: GeoPoint,
        destination: GeoPoint,
        start_time: datetime,
        max_duration_hours: Decimal | None,
    ) -> ReturnJourneyPlan | None:
        """Find a profitable bundle of pending shipments for a distinct return leg.

        A bounded beam search evaluates full route plans through the normal
        route optimizer and feasibility oracle. The vehicle's return leg starts
        at the outbound destination and ends at its saved home position.
        """
        base_vehicle = self.problem.vehicle_map.get(vehicle_id)
        if base_vehicle is None:
            raise ValueError(f"Unknown vehicle {vehicle_id}.")
        return_vehicle = replace(
            base_vehicle,
            current_position=origin,
            route_destination=destination,
            available_from=start_time,
            max_trip_duration_hours=max_duration_hours,
        )
        return_problem = replace(
            self.problem,
            vehicles=tuple(
                return_vehicle if vehicle.id == vehicle_id else vehicle
                for vehicle in self.problem.vehicles
            ),
        )
        checker = ConstraintChecker(
            return_problem,
            config=self.config,
            distance_provider=self.provider,
        )
        optimizer = RouteOptimizer(
            return_problem,
            config=self.config,
            checker=checker,
            distance_provider=self.provider,
            max_improvement_rounds=4,
        )
        samples = self._corridor_samples(destination, origin)
        eligible: list[tuple[float, Shipment]] = []
        for shipment in candidates:
            if shipment.status != "pending" or checker.check_shipment_eligibility(shipment):
                continue
            pickup_deviation = self._deviation_km(shipment.pickup, samples)
            delivery_deviation = self._deviation_km(shipment.destination, samples)
            if (
                pickup_deviation > self.return_config.max_pickup_deviation_km
                or delivery_deviation > self.return_config.max_delivery_deviation_km
                or self._corridor_progress(shipment.pickup, origin, destination)
                > self._corridor_progress(shipment.destination, origin, destination)
            ):
                continue
            eligible.append((pickup_deviation + delivery_deviation, shipment))

        eligible.sort(key=lambda item: (item[0], item[1].id))
        # A bounded candidate set keeps request-time route optimization predictable.
        eligible = eligible[:32]
        if not eligible:
            return None

        vehicle = return_problem.vehicle_map[vehicle_id]
        rate = self.config.per_km_rate(vehicle.vehicle_type)
        beam: list[tuple[tuple[int, ...], TripRoutePlan, Decimal, Decimal, Decimal, float]] = []
        best: tuple[tuple[str, ...], TripRoutePlan, Decimal, Decimal, Decimal, float] | None = None
        beam_width = 12
        max_loads = min(self.config.max_shipments_per_trip, 8)

        for _depth in range(max_loads):
            expanded: dict[tuple[int, ...], tuple[tuple[int, ...], TripRoutePlan, Decimal, Decimal, Decimal, float]] = {}
            parents = beam or [((), None, Decimal(0), Decimal(0), Decimal(0), 0.0)]
            for indices, *_ in parents:
                first_candidate = indices[-1] + 1 if indices else 0
                for index in range(first_candidate, len(eligible)):
                    next_indices = (*indices, index)
                    shipment_ids = tuple(eligible[i][1].id for i in next_indices)
                    route = optimizer.optimize_trip(vehicle_id, shipment_ids)
                    if not route.feasible:
                        continue
                    revenue = sum(
                        (
                            self.config.costs.fixed_cost_per_trip
                            + rate * Decimal(str(
                                self.provider.distance_km(
                                    return_problem.shipment_map[sid].pickup,
                                    return_problem.shipment_map[sid].destination,
                                )
                            ))
                        )
                        * self.config.costs.standalone_estimate_multiplier
                        for sid in shipment_ids
                    )
                    operating_cost = (
                        self.config.costs.fixed_cost_per_trip
                        + rate * Decimal(str(route.total_route_distance_km))
                    )
                    profit = revenue - operating_cost
                    deviation = sum(eligible[i][0] for i in next_indices)
                    state = (
                        next_indices,
                        route,
                        revenue,
                        operating_cost,
                        profit,
                        deviation,
                    )
                    expanded[next_indices] = state
                    if profit > 0 and (
                        best is None
                        or (profit, len(shipment_ids), -route.total_route_distance_km, shipment_ids)
                        > (best[4], len(best[0]), -best[1].total_route_distance_km, best[0])
                    ):
                        best = (
                            shipment_ids,
                            route,
                            revenue,
                            operating_cost,
                            profit,
                            deviation,
                        )
            if not expanded:
                break
            beam = sorted(
                expanded.values(),
                key=lambda state: (
                    -state[4],
                    -len(state[0]),
                    state[1].total_route_distance_km,
                    tuple(eligible[i][1].id for i in state[0]),
                ),
            )[:beam_width]

        if best is None:
            return None
        return ReturnJourneyPlan(
            shipment_ids=best[0],
            route=best[1],
            estimated_revenue=best[2].quantize(Decimal("0.01")),
            estimated_operating_cost=best[3].quantize(Decimal("0.01")),
            estimated_profit=best[4].quantize(Decimal("0.01")),
            corridor_deviation_km=round(best[5], 3),
        )

    # --------------------------------------------------------------- internals

    @staticmethod
    def _corridor_progress(point: GeoPoint, start: GeoPoint, end: GeoPoint) -> float:
        latitude_delta = end.latitude - start.latitude
        longitude_delta = end.longitude - start.longitude
        length_squared = latitude_delta**2 + longitude_delta**2
        if length_squared == 0:
            return 0.0
        return (
            (point.latitude - start.latitude) * latitude_delta
            + (point.longitude - start.longitude) * longitude_delta
        ) / length_squared

    def _corridor_samples(self, start: GeoPoint, end: GeoPoint) -> list[GeoPoint]:
        """Linearly interpolated points from end (t=0) to start (t=1)."""
        count = self.return_config.corridor_samples
        samples = []
        for i in range(count + 1):
            t = i / count
            samples.append(
                GeoPoint(
                    latitude=end.latitude + t * (start.latitude - end.latitude),
                    longitude=end.longitude + t * (start.longitude - end.longitude),
                )
            )
        return samples

    def _deviation_km(self, point: GeoPoint, samples: list[GeoPoint]) -> float:
        return min(self.provider.distance_km(point, sample) for sample in samples)

    def _match_vehicle(self, vehicle_id, assignment, solution):
        vehicle = self.problem.vehicle_map[vehicle_id]
        original_plan = self.route_optimizer.optimize_trip(vehicle_id, assignment.shipment_ids)
        if not original_plan.feasible:
            return [], [
                (sid, f"original trip on {vehicle_id} is infeasible; no return loads proposed")
                for sid in self._candidate_ids(solution)
            ]

        trip_end = original_plan.stop_sequence[-1].location
        trip_start = vehicle.current_position or original_plan.stop_sequence[0].location
        samples = self._corridor_samples(trip_start, trip_end)

        existing_load = sum(
            (self.problem.shipment_map[sid].quantity_kg for sid in assignment.shipment_ids),
            Decimal(0),
        )
        utilization_before = float(existing_load) / float(vehicle.capacity_kg)
        original_distance = original_plan.total_route_distance_km
        original_duration = original_plan.total_duration_hours

        proposals: list[ReturnLoadProposal] = []
        rejected: list[tuple[str, str]] = []

        candidates = [
            self.problem.shipment_map[sid]
            for sid in self._candidate_ids(solution)
        ]
        scored: list[tuple[float, dict, ReturnLoadProposal]] = []

        for shipment in sorted(candidates, key=lambda s: s.id):
            # Cheap pre-filters with actionable reasons.
            if vehicle.capacity_kg < existing_load + shipment.quantity_kg:
                rejected.append(
                    (
                        shipment.id,
                        f"insufficient remaining capacity on {vehicle_id} "
                        f"({vehicle.capacity_kg - existing_load} kg free, needs {shipment.quantity_kg} kg)",
                    )
                )
                continue
            pickup_dev = self._deviation_km(shipment.pickup, samples)
            delivery_dev = self._deviation_km(shipment.destination, samples)
            if pickup_dev > self.return_config.max_pickup_deviation_km:
                rejected.append(
                    (shipment.id, f"pickup {pickup_dev:.1f} km from return corridor (max "
                     f"{self.return_config.max_pickup_deviation_km})")
                )
                continue
            if delivery_dev > self.return_config.max_delivery_deviation_km:
                rejected.append(
                    (shipment.id, f"delivery {delivery_dev:.1f} km from return corridor (max "
                     f"{self.return_config.max_delivery_deviation_km})")
                )
                continue

            # Full feasibility via Phase 5 route optimization (oracle inside).
            extended_ids = tuple([*assignment.shipment_ids, shipment.id])
            extended_plan = self.route_optimizer.optimize_trip(vehicle_id, extended_ids)
            if not extended_plan.feasible:
                reasons = "; ".join(v.message for v in extended_plan.violations[:2])
                rejected.append((shipment.id, f"extended trip infeasible: {reasons}"))
                continue

            additional_distance = max(0.0, extended_plan.total_route_distance_km - original_distance)
            additional_duration = max(0.0, extended_plan.total_duration_hours - original_duration)
            utilization_after = float(existing_load + shipment.quantity_kg) / float(vehicle.capacity_kg)
            slack = extended_plan.deadline_slack_hours.get(shipment.id, 0.0)

            allocation = self.cost_allocator.allocate_for_plan(extended_plan, self.problem)
            revenue = next(
                (b.allocated_cost for b in allocation.breakdowns if b.shipment_id == shipment.id),
                Decimal("0"),
            )
            marginal_cost = self.config.per_km_rate(vehicle.vehicle_type) * Decimal(
                str(round(additional_distance, 6))
            )

            components = {
                "extra_distance": self.return_config.weight_extra_distance
                * additional_distance
                / self.return_config.scale_extra_distance_km,
                "deviation": self.return_config.weight_deviation
                * (pickup_dev + delivery_dev)
                / self.return_config.scale_deviation_km,
                "extra_duration": self.return_config.weight_extra_duration
                * additional_duration
                / self.return_config.scale_extra_duration_hours,
                "utilization_gain": -self.return_config.weight_utilization_gain
                * (utilization_after - utilization_before),
                "deadline_slack": -self.return_config.weight_deadline_slack
                * max(0.0, slack)
                / self.return_config.scale_deadline_slack_hours,
                "estimated_revenue": -self.return_config.weight_estimated_revenue
                * float(revenue)
                / self.return_config.scale_estimated_revenue,
            }
            score = round(sum(components.values()), 9)

            fingerprint = (
                vehicle_id,
                tuple(sorted(assignment.shipment_ids)),
                shipment.id,
                shipment.status,
            )
            proposal = ReturnLoadProposal(
                proposal_id=f"return-load:{vehicle_id}:{shipment.id}",
                vehicle_id=vehicle_id,
                shipment_id=shipment.id,
                original_trip_shipment_ids=tuple(sorted(assignment.shipment_ids)),
                pickup_deviation_km=round(pickup_dev, 6),
                delivery_deviation_km=round(delivery_dev, 6),
                corridor_deviation_km=round(pickup_dev + delivery_dev, 6),
                additional_distance_km=round(additional_distance, 6),
                additional_duration_hours=round(additional_duration, 6),
                capacity_utilization_before=round(utilization_before, 6),
                capacity_utilization_after=round(utilization_after, 6),
                estimated_additional_cost=marginal_cost.quantize(Decimal("0.01")),
                estimated_revenue=revenue,
                score=ReturnLoadScore(total=score, components={k: round(v, 9) for k, v in components.items()}),
                state_fingerprint=fingerprint,
            )
            scored.append((score, components, proposal))

        scored.sort(key=lambda item: (item[0], item[2].vehicle_id, item[2].shipment_id))
        proposals = [item[2] for item in scored[: self.return_config.max_proposals_per_vehicle]]
        return proposals, rejected

    def _candidate_ids(self, solution: Solution) -> list[str]:
        """Pending shipments not assigned in the solution (candidates)."""
        assigned = solution.assigned_shipment_ids()
        candidates = []
        for shipment in self.problem.shipments:
            if shipment.id in assigned:
                continue
            if self.checker.check_shipment_eligibility(shipment):
                continue  # cancelled/non-pending/expired: silently not a candidate
            candidates.append(shipment.id)
        return candidates
