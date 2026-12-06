"""Re-optimization workflows for operational disruptions.

Handles shipment cancellations, transporter rejections, vehicle/transporter
unavailability, shipment ineligibility and constraint changes, and produces
REVISED TRIP PROPOSALS — never confirmed bookings, never automatic
assignments.

Workflow per disruption batch:
  1. Deduplicate disruption events (idempotent application).
  2. Apply status mutations to a WORKING COPY of the problem (cancelled
     shipments, unavailable vehicles/transporters).
  3. Identify affected proposed trips; accepted/in_transit/completed trips
     are PROTECTED — touching them yields a manual-conflict record instead
     of a modification.
  4. Dissolve affected proposed trips; their shipments move to the
     unassigned pool with reasons. Cancellation/rejection history is only
     ever appended to, never rewritten.
  5. Revalidate every remaining proposed trip with the Phase 2 oracle;
     trips that became infeasible dissolve too.
  6. Replacement search: eligible unassigned shipments are inserted into
     other available vehicles' proposed trips or fresh trips (deterministic
     priority order, feasibility-gated).
  7. When shipments remain unassigned and free vehicles exist, the Phase 4
     QISA optimizer regroups them (sub-problem run).
  8. Every final trip is re-routed (Phase 5) and re-costed (Phase 6) and
     emitted as a proposal requiring explicit transporter acceptance.

Stale-state detection: the result stores a fingerprint of the input state
(trip compositions + statuses + shipment/vehicle statuses); compare against
the live state with ``is_stale``.

Persistence, transactions and confirmation flows live OUTSIDE this package.

Pure Python: no FastAPI, no SQLAlchemy, no database access.
"""

from __future__ import annotations

import time
from dataclasses import dataclass, field
from decimal import Decimal
from typing import Mapping

from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.constraints import ConstraintChecker
from app.optimization.cost_allocator import CostAllocator
from app.optimization.data_models import Problem, Shipment, Solution, Vehicle
from app.optimization.distance_matrix import CachedDistanceMatrix, DistanceProvider, HaversineProvider
from app.optimization.initial_solution import initial_solution_shipment_order
from app.optimization.insertion import best_insertion_for_vehicle
from app.optimization.route_optimizer import RouteOptimizer, TripRoutePlan
from app.optimization.simulated_annealing import quantum_inspired_anneal

PROTECTED_TRIP_STATUSES = frozenset({"accepted", "in_transit", "completed"})

DISRUPTION_SHIPMENT_CANCELLED = "shipment_cancelled"
DISRUPTION_SHIPMENT_UNAVAILABLE = "shipment_unavailable"
DISRUPTION_TRIP_REJECTED = "trip_rejected"
DISRUPTION_VEHICLE_UNAVAILABLE = "vehicle_unavailable"
DISRUPTION_TRANSPORTER_UNAVAILABLE = "transporter_unavailable"
DISRUPTION_CONSTRAINTS_CHANGED = "constraints_changed"

DISRUPTION_KINDS = frozenset(
    {
        DISRUPTION_SHIPMENT_CANCELLED,
        DISRUPTION_SHIPMENT_UNAVAILABLE,
        DISRUPTION_TRIP_REJECTED,
        DISRUPTION_VEHICLE_UNAVAILABLE,
        DISRUPTION_TRANSPORTER_UNAVAILABLE,
        DISRUPTION_CONSTRAINTS_CHANGED,
    }
)

_REMOVAL_REASON = {
    DISRUPTION_SHIPMENT_CANCELLED: "shipment cancelled by shipper",
    DISRUPTION_SHIPMENT_UNAVAILABLE: "shipment became unavailable",
    DISRUPTION_TRIP_REJECTED: "trip rejected by transporter",
    DISRUPTION_VEHICLE_UNAVAILABLE: "vehicle became unavailable",
    DISRUPTION_TRANSPORTER_UNAVAILABLE: "transporter became unavailable",
}


@dataclass(frozen=True)
class HistoryEvent:
    """One immutable cancellation/rejection/unavailability record."""

    event_type: str
    shipment_id: str | None = None
    vehicle_id: str | None = None
    reason: str = ""

    def matches(self, other: "HistoryEvent") -> bool:
        return (
            self.event_type == other.event_type
            and self.shipment_id == other.shipment_id
            and self.vehicle_id == other.vehicle_id
            and self.reason == other.reason
        )


@dataclass(frozen=True)
class Disruption:
    """One operational disruption event."""

    kind: str
    shipment_ids: tuple[str, ...] = ()
    vehicle_ids: tuple[str, ...] = ()
    transporter_ids: tuple[str, ...] = ()
    reason: str = ""

    def __post_init__(self) -> None:
        if self.kind not in DISRUPTION_KINDS:
            raise ValueError(f"Unknown disruption kind {self.kind!r}.")

    def dedupe_key(self) -> tuple:
        return (
            self.kind,
            tuple(sorted(self.shipment_ids)),
            tuple(sorted(self.vehicle_ids)),
            tuple(sorted(self.transporter_ids)),
            self.reason,
        )

    def history_event(self) -> HistoryEvent:
        return HistoryEvent(
            event_type=self.kind,
            shipment_id=self.shipment_ids[0] if len(self.shipment_ids) == 1 else None,
            vehicle_id=self.vehicle_ids[0] if len(self.vehicle_ids) == 1 else None,
            reason=self.reason or self.kind,
        )


@dataclass(frozen=True)
class ReoptimizationRequest:
    """Input state for one re-optimization run."""

    problem: Problem
    solution: Solution
    trip_statuses: Mapping[str, str]  # vehicle_id -> TripStatus value
    disruptions: tuple[Disruption, ...] = ()
    existing_history: tuple[HistoryEvent, ...] = ()
    use_qisa: bool = True

    def state_fingerprint(self) -> tuple:
        return state_fingerprint(self.problem, self.solution, self.trip_statuses)


def state_fingerprint(problem: Problem, solution: Solution, trip_statuses: Mapping[str, str]) -> tuple:
    """Comparable fingerprint of the operational state (for stale detection)."""
    trips = tuple(
        sorted(
            (vehicle_id, tuple(sorted(a.shipment_ids)), trip_statuses.get(vehicle_id, "proposed"))
            for vehicle_id, a in solution.trips.items()
        )
    )
    shipments = tuple(sorted((s.id, s.status) for s in problem.shipments))
    vehicles = tuple(sorted((v.id, v.status) for v in problem.vehicles))
    return (trips, shipments, vehicles)


@dataclass(frozen=True)
class RevisedTripProposal:
    """A re-optimized trip PROPOSAL. Never a confirmed booking."""

    vehicle_id: str
    shipment_ids: tuple[str, ...]
    basis: str  # 'revised' (existed before) | 'new' | 'protected_unchanged'
    status: str = "proposed"
    requires_transporter_acceptance: bool = True
    plan: TripRoutePlan | None = None
    estimated_total_cost: Decimal | None = None
    allocated_costs: Mapping[str, str] = field(default_factory=dict)  # shipment_id -> amount string

    def as_dict(self) -> dict:
        return {
            "vehicle_id": self.vehicle_id,
            "shipment_ids": list(self.shipment_ids),
            "basis": self.basis,
            "status": self.status,
            "requires_transporter_acceptance": self.requires_transporter_acceptance,
            "route": self.plan.metrics_dict() if self.plan else None,
            "estimated_total_cost": str(self.estimated_total_cost) if self.estimated_total_cost is not None else None,
            "allocated_costs": dict(self.allocated_costs),
        }


@dataclass(frozen=True)
class TripBeforeAfter:
    """Before/after comparison for one affected trip."""

    vehicle_id: str
    before_shipment_ids: tuple[str, ...]
    after_shipment_ids: tuple[str, ...]
    before_distance_km: float | None
    after_distance_km: float | None
    action: str  # dissolved | revised | unchanged


@dataclass
class ReoptimizationResult:
    """Structured outcome of a re-optimization run."""

    status: str  # completed | no_op
    affected_trips: tuple[str, ...]
    protected_trips: tuple[str, ...]
    manual_conflicts: tuple[tuple[str, str], ...]
    removed_shipments: tuple[str, ...]
    replacements: tuple[tuple[str, str], ...]  # (shipment_id, vehicle_id)
    revised_proposals: tuple[RevisedTripProposal, ...]
    unassigned_reasons: dict[str, str]
    history: tuple[HistoryEvent, ...]  # preserved history + appended events
    before_after: tuple[TripBeforeAfter, ...]
    qisa_used: bool
    metrics: dict
    final_solution: Solution
    fingerprint: tuple

    def is_stale(self, problem: Problem, solution: Solution, trip_statuses: Mapping[str, str]) -> bool:
        return state_fingerprint(problem, solution, trip_statuses) != self.fingerprint


class ReoptimizationEngine:
    """Stateless disruption handler: identical inputs give identical results."""

    def __init__(
        self,
        config: EngineConfig | None = None,
        distance_provider: DistanceProvider | None = None,
    ) -> None:
        self.config = config or DEFAULT_CONFIG
        self.config.validate()
        self.provider = CachedDistanceMatrix(
            distance_provider
            or HaversineProvider(
                circuity_factor=self.config.operations.road_circuity_factor,
                average_speed_kmh=self.config.operations.average_speed_kmh,
            )
        )

    # ------------------------------------------------------------------- run

    def handle(self, request: ReoptimizationRequest) -> ReoptimizationResult:
        started = time.monotonic()
        problem = request.problem

        # 1. Deduplicate disruptions (idempotent application).
        seen_keys: set[tuple] = set()
        disruptions: list[Disruption] = []
        for disruption in request.disruptions:
            key = disruption.dedupe_key()
            if key not in seen_keys:
                seen_keys.add(key)
                disruptions.append(disruption)

        if not disruptions:
            return self._no_op_result(request, started)

        # 2. Working copy of the problem with disruption-induced mutations.
        shipments: dict[str, Shipment] = {s.id: s for s in problem.shipments}
        vehicles: dict[str, Vehicle] = {v.id: v for v in problem.vehicles}
        excluded_shipments: set[str] = set()
        new_events: list[HistoryEvent] = []

        for disruption in disruptions:
            if disruption.kind == DISRUPTION_SHIPMENT_CANCELLED:
                for shipment_id in disruption.shipment_ids:
                    if shipment_id in shipments and shipments[shipment_id].status != "cancelled":
                        shipments[shipment_id] = shipments[shipment_id].with_status("cancelled")
            elif disruption.kind == DISRUPTION_SHIPMENT_UNAVAILABLE:
                excluded_shipments.update(disruption.shipment_ids)
            elif disruption.kind == DISRUPTION_VEHICLE_UNAVAILABLE:
                for vehicle_id in disruption.vehicle_ids:
                    if vehicle_id in vehicles and vehicles[vehicle_id].status == "available":
                        vehicles[vehicle_id] = _mark_unavailable(vehicles[vehicle_id])
            elif disruption.kind == DISRUPTION_TRANSPORTER_UNAVAILABLE:
                for vehicle in vehicles.values():
                    if vehicle.transporter_id in disruption.transporter_ids and vehicle.status == "available":
                        vehicles[vehicle.id] = _mark_unavailable(vehicle)
            new_events.append(disruption.history_event())

        working_problem = Problem(
            shipments=tuple(shipments.values()),
            vehicles=tuple(vehicles.values()),
            reference_time=problem.reference_time,
        )
        checker = ConstraintChecker(working_problem, config=self.config, distance_provider=self.provider)
        route_optimizer = RouteOptimizer(
            working_problem, config=self.config, checker=checker, distance_provider=self.provider
        )
        allocator = CostAllocator(config=self.config, distance_provider=self.provider)

        # 3. Classify trips: affected (dissolve) vs protected (manual conflict).
        affected_trips: set[str] = set()
        protected_trips = {
            vehicle_id
            for vehicle_id, status in request.trip_statuses.items()
            if status in PROTECTED_TRIP_STATUSES
        }
        manual_conflicts: list[tuple[str, str]] = []
        removed_shipments: set[str] = set()
        unassigned_reasons: dict[str, str] = dict(request.solution.unassigned_reasons)
        working_trips: dict[str, object] = dict(request.solution.trips)
        # Vehicles whose trip a transporter REJECTED are blocked from automatic
        # replacement: that transporter said no to this work.
        blocked_vehicles: set[str] = set()

        for vehicle_id, assignment in sorted(request.solution.trips.items()):
            status = request.trip_statuses.get(vehicle_id, "proposed")
            touching = [
                d for d in disruptions if self._trip_touches(d, vehicle_id, assignment, problem)
            ]
            if not touching:
                continue
            if status in PROTECTED_TRIP_STATUSES:
                protected_trips.add(vehicle_id)
                for disruption in touching:
                    manual_conflicts.append(
                        (
                            vehicle_id,
                            f"{status} trip on vehicle {vehicle_id} cannot be modified "
                            f"automatically (disruption: {disruption.kind}); manual action required.",
                        )
                    )
                continue
            affected_trips.add(vehicle_id)
            if any(d.kind == DISRUPTION_TRIP_REJECTED for d in touching):
                blocked_vehicles.add(vehicle_id)
            reason = next(
                (_REMOVAL_REASON[d.kind] for d in touching if d.kind in _REMOVAL_REASON),
                "trip dissolved by re-optimization",
            )
            for shipment_id in assignment.shipment_ids:
                removed_shipments.add(shipment_id)
                unassigned_reasons.setdefault(shipment_id, reason)
            working_trips.pop(vehicle_id, None)

        # 3b. Drop ineligible shipments from any remaining proposed trip.
        for vehicle_id, assignment in list(working_trips.items()):
            if request.trip_statuses.get(vehicle_id, "proposed") in PROTECTED_TRIP_STATUSES:
                continue
            drop = [
                sid
                for sid in assignment.shipment_ids
                if sid in excluded_shipments or shipments[sid].status == "cancelled"
            ]
            if not drop:
                continue
            remaining_ids = tuple(sid for sid in assignment.shipment_ids if sid not in drop)
            for shipment_id in drop:
                removed_shipments.add(shipment_id)
                unassigned_reasons.setdefault(
                    shipment_id,
                    "shipment cancelled or unavailable" if shipment_id not in excluded_shipments
                    else "shipment became unavailable",
                )
            if remaining_ids:
                stops = tuple(
                    stop for stop in assignment.stop_sequence if stop.shipment_id not in drop
                )
                from app.optimization.data_models import VehicleAssignment

                working_trips[vehicle_id] = VehicleAssignment(vehicle_id, remaining_ids, stops)
            else:
                working_trips.pop(vehicle_id, None)

        # 4. Revalidate every remaining proposed trip; dissolve infeasible ones.
        working_trips = self._revalidate_trips(
            working_trips, checker, request.trip_statuses, protected_trips,
            affected_trips, removed_shipments, unassigned_reasons,
        )

        return self._finish(
            request=request,
            working_problem=working_problem,
            checker=checker,
            route_optimizer=route_optimizer,
            allocator=allocator,
            working_trips=working_trips,
            affected_trips=affected_trips,
            protected_trips=protected_trips,
            blocked_vehicles=blocked_vehicles,
            manual_conflicts=manual_conflicts,
            removed_shipments=removed_shipments,
            unassigned_reasons=unassigned_reasons,
            new_events=new_events,
            excluded_shipments=excluded_shipments,
            started=started,
        )

    # ------------------------------------------------------------- helpers

    def _trip_touches(
        self, disruption: Disruption, vehicle_id: str, assignment, problem: Problem
    ) -> bool:
        if disruption.kind == DISRUPTION_TRIP_REJECTED and vehicle_id in disruption.vehicle_ids:
            return True
        if disruption.kind == DISRUPTION_VEHICLE_UNAVAILABLE and vehicle_id in disruption.vehicle_ids:
            return True
        if disruption.kind == DISRUPTION_TRANSPORTER_UNAVAILABLE:
            vehicle = problem.vehicle_map.get(vehicle_id)
            if vehicle is not None and vehicle.transporter_id in disruption.transporter_ids:
                return True
        if disruption.kind in (DISRUPTION_SHIPMENT_CANCELLED, DISRUPTION_SHIPMENT_UNAVAILABLE):
            if set(disruption.shipment_ids) & set(assignment.shipment_ids):
                return True
        if disruption.kind == DISRUPTION_CONSTRAINTS_CHANGED:
            return True
        return False

    def _no_op_result(self, request: ReoptimizationRequest, started: float) -> ReoptimizationResult:
        return ReoptimizationResult(
            status="no_op",
            affected_trips=(),
            protected_trips=tuple(
                vid for vid, status in request.trip_statuses.items() if status in PROTECTED_TRIP_STATUSES
            ),
            manual_conflicts=(),
            removed_shipments=(),
            replacements=(),
            revised_proposals=(),
            unassigned_reasons=dict(request.solution.unassigned_reasons),
            history=request.existing_history,
            before_after=(),
            qisa_used=False,
            metrics={"runtime_seconds": round(time.monotonic() - started, 6)},
            final_solution=request.solution,
            fingerprint=request.state_fingerprint(),
        )

    def _revalidate_trips(
        self,
        working_trips: dict,
        checker: ConstraintChecker,
        trip_statuses: Mapping[str, str],
        protected_trips: set[str],
        affected_trips: set[str],
        removed_shipments: set[str],
        unassigned_reasons: dict[str, str],
    ) -> dict:
        from app.optimization.data_models import VehicleAssignment

        for vehicle_id, assignment in list(working_trips.items()):
            if trip_statuses.get(vehicle_id, "proposed") in PROTECTED_TRIP_STATUSES:
                continue
            violations = checker.check_assignment(vehicle_id, assignment)
            if not violations:
                continue
            affected_trips.add(vehicle_id)
            reason = "trip infeasible after revalidation: " + violations[0].message
            for shipment_id in assignment.shipment_ids:
                removed_shipments.add(shipment_id)
                unassigned_reasons.setdefault(shipment_id, reason)
            working_trips.pop(vehicle_id, None)
        return working_trips

    def _finish(
        self,
        *,
        request: ReoptimizationRequest,
        working_problem: Problem,
        checker: ConstraintChecker,
        route_optimizer: RouteOptimizer,
        allocator: CostAllocator,
        working_trips: dict,
        affected_trips: set[str],
        protected_trips: set[str],
        blocked_vehicles: set[str],
        manual_conflicts: list[tuple[str, str]],
        removed_shipments: set[str],
        unassigned_reasons: dict[str, str],
        new_events: list[HistoryEvent],
        excluded_shipments: set[str],
        started: float,
    ) -> ReoptimizationResult:
        # 5. Replacement search: eligible unassigned shipments onto other
        # available vehicles (proposed trips or fresh trips). Protected trips
        # are never touched; committed shipments are never reassigned.
        assigned_now: set[str] = set()
        for assignment in working_trips.values():
            assigned_now.update(assignment.shipment_ids)
        unassigned_ids = [
            sid for sid in removed_shipments if sid not in assigned_now
        ]
        ordered = initial_solution_shipment_order(
            Problem(
                shipments=tuple(working_problem.shipment_map[sid] for sid in unassigned_ids),
                vehicles=working_problem.vehicles,
                reference_time=working_problem.reference_time,
            )
        ) if unassigned_ids else []

        replacements: list[tuple[str, str]] = []
        for shipment in ordered:
            if shipment.id in excluded_shipments:
                unassigned_reasons.setdefault(shipment.id, "shipment became unavailable")
                continue
            eligibility = checker.check_shipment_eligibility(shipment)
            if eligibility:
                unassigned_reasons.setdefault(shipment.id, "; ".join(v.message for v in eligibility))
                continue
            candidate_vehicles = [
                v for v in working_problem.vehicles
                if v.status == "available"
                and v.id not in protected_trips
                and v.id not in blocked_vehicles
            ]
            placed = False
            for vehicle in sorted(candidate_vehicles, key=lambda v: v.id):
                candidate = best_insertion_for_vehicle(
                    checker, vehicle, working_trips.get(vehicle.id), shipment, "min_distance"
                )
                if candidate is None:
                    continue
                working_trips[vehicle.id] = candidate.assignment
                replacements.append((shipment.id, vehicle.id))
                unassigned_reasons.pop(shipment.id, None)
                assigned_now.add(shipment.id)
                placed = True
                break
            if not placed:
                unassigned_reasons.setdefault(
                    shipment.id,
                    "no feasible replacement vehicle or trip found after the disruption",
                )

        # 6. QISA re-optimization of still-unassigned shipments onto free vehicles.
        qisa_used = False
        qisa_metrics: dict = {}
        assigned_now = set()
        for assignment in working_trips.values():
            assigned_now.update(assignment.shipment_ids)
        still_unassigned = [
            sid for sid in removed_shipments
            if sid not in assigned_now and sid not in excluded_shipments
            and not checker.check_shipment_eligibility(working_problem.shipment_map[sid])
        ]
        free_vehicles = [
            v for v in working_problem.vehicles
            if v.status == "available"
            and v.id not in working_trips
            and v.id not in protected_trips
            and v.id not in blocked_vehicles
        ]
        if request.use_qisa and still_unassigned and free_vehicles:
            sub_problem = Problem(
                shipments=tuple(working_problem.shipment_map[sid] for sid in still_unassigned),
                vehicles=tuple(free_vehicles),
                reference_time=working_problem.reference_time,
            )
            qisa_result = quantum_inspired_anneal(
                sub_problem,
                config=self.config,
                checker=ConstraintChecker(
                    sub_problem, config=self.config, distance_provider=self.provider
                ),
            )
            qisa_used = qisa_result.stats.iterations > 0
            qisa_metrics = {
                "iterations": qisa_result.stats.iterations,
                "accepted_moves": qisa_result.stats.accepted_moves,
                "best_energy": qisa_result.best_energy,
                "initial_energy": qisa_result.initial_energy,
            }
            for vehicle_id, assignment in sorted(qisa_result.best_solution.trips.items()):
                working_trips[vehicle_id] = assignment
                for shipment_id in assignment.shipment_ids:
                    unassigned_reasons.pop(shipment_id, None)
                    assigned_now.add(shipment_id)
            for shipment_id in qisa_result.best_solution.unassigned:
                if shipment_id in still_unassigned:
                    unassigned_reasons.setdefault(
                        shipment_id,
                        "no feasible assignment found by QISA re-optimization",
                    )
        elif still_unassigned:
            for shipment_id in still_unassigned:
                unassigned_reasons.setdefault(
                    shipment_id,
                    "no free vehicle available for re-optimization"
                    if not free_vehicles
                    else "QISA re-optimization disabled",
                )

        # 7. Final solution + oracle validation (protected violations become
        # manual conflicts; anything else is an internal error).
        # Shipments that are cancelled/unavailable are OUT of scope (reported
        # via removed_shipments and history), never in the unassigned pool.
        ineligable = {
            sid
            for sid in removed_shipments
            if sid in excluded_shipments
            or checker.check_shipment_eligibility(working_problem.shipment_map[sid])
        }
        final_unassigned = tuple(
            sorted(
                set(unassigned_reasons)
                - ineligable
                - {
                    sid
                    for assignment in working_trips.values()
                    for sid in assignment.shipment_ids
                }
            )
        )
        final_solution = Solution(
            trips=working_trips,
            unassigned=final_unassigned,
            unassigned_reasons={sid: unassigned_reasons[sid] for sid in final_unassigned},
        )
        validation = checker.check_solution(final_solution)
        for violation in validation.violations:
            if violation.vehicle_id in protected_trips:
                manual_conflicts.append((violation.vehicle_id, violation.message))
            else:
                raise RuntimeError(
                    f"Re-optimization produced an infeasible state: {validation.summary()}"
                )

        # 8. Route + cost recalculation; emit proposals (never confirmations).
        proposals: list[RevisedTripProposal] = []
        before_after: list[TripBeforeAfter] = []
        for vehicle_id in sorted(final_solution.trips):
            if vehicle_id in protected_trips:
                continue
            assignment = final_solution.trips[vehicle_id]
            plan = route_optimizer.optimize_trip(vehicle_id, assignment.shipment_ids)
            allocation = allocator.allocate_for_plan(plan, working_problem)
            basis = "revised" if vehicle_id in request.solution.trips else "new"
            proposals.append(
                RevisedTripProposal(
                    vehicle_id=vehicle_id,
                    shipment_ids=tuple(sorted(assignment.shipment_ids)),
                    basis=basis,
                    plan=plan,
                    estimated_total_cost=allocation.trip_cost,
                    allocated_costs={
                        b.shipment_id: str(b.allocated_cost) for b in allocation.breakdowns
                    },
                )
            )

        original_plans = {
            vehicle_id: self._original_distance(request, vehicle_id)
            for vehicle_id in affected_trips
        }
        for vehicle_id in sorted(affected_trips):
            after_assignment = final_solution.trips.get(vehicle_id)
            before_after.append(
                TripBeforeAfter(
                    vehicle_id=vehicle_id,
                    before_shipment_ids=tuple(
                        sorted(request.solution.trips[vehicle_id].shipment_ids)
                    )
                    if vehicle_id in request.solution.trips
                    else (),
                    after_shipment_ids=tuple(sorted(after_assignment.shipment_ids))
                    if after_assignment is not None
                    else (),
                    before_distance_km=original_plans.get(vehicle_id),
                    after_distance_km=(
                        next(
                            (
                                p.plan.total_route_distance_km
                                for p in proposals
                                if p.vehicle_id == vehicle_id
                            ),
                            None,
                        )
                    ),
                    action="dissolved" if after_assignment is None else "revised",
                )
            )

        # 9. History: preserved events + appended ones (never rewritten).
        history = list(request.existing_history)
        for event in new_events:
            if not any(event.matches(existing) for existing in history):
                history.append(event)

        changed_state = bool(affected_trips or removed_shipments or replacements or qisa_used)
        status = "completed" if changed_state else "no_op"
        return ReoptimizationResult(
            status=status,
            affected_trips=tuple(sorted(affected_trips)),
            protected_trips=tuple(sorted(protected_trips)),
            manual_conflicts=tuple(manual_conflicts),
            removed_shipments=tuple(sorted(removed_shipments)),
            replacements=tuple(replacements),
            revised_proposals=tuple(proposals),
            unassigned_reasons=dict(unassigned_reasons),
            history=tuple(history),
            before_after=tuple(before_after),
            qisa_used=qisa_used,
            metrics={
                "runtime_seconds": round(time.monotonic() - started, 6),
                **qisa_metrics,
            },
            final_solution=final_solution,
            fingerprint=state_fingerprint(
                request.problem, request.solution, request.trip_statuses
            ),
        )

    def _original_distance(self, request: ReoptimizationRequest, vehicle_id: str) -> float | None:
        assignment = request.solution.trips.get(vehicle_id)
        if assignment is None:
            return None
        try:
            checker = ConstraintChecker(
                request.problem, config=self.config, distance_provider=self.provider
            )
            optimizer = RouteOptimizer(
                request.problem, config=self.config, checker=checker, distance_provider=self.provider
            )
            return optimizer.optimize_trip(vehicle_id, assignment.shipment_ids).total_route_distance_km
        except Exception:
            return None


def _mark_unavailable(vehicle: Vehicle) -> Vehicle:
    from dataclasses import replace

    return replace(vehicle, status="unavailable")
