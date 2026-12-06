"""Deterministic greedy baseline for the RaahSetu optimization engine.

THIS IS A BENCHMARK ONLY. It provides an upper-bound reference and a
comparison point for the Quantum-Inspired Simulated Annealing optimizer; it
never feeds trips into persistence when QISA is enabled.

Strategy (fully deterministic — no randomness anywhere):
  1. Order shipments by earliest delivery deadline, then heaviest, then id.
  2. For each shipment, evaluate every eligible vehicle: extend its existing
     trip at the best feasible pickup/delivery position, or open a new trip
     (only for vehicles without one — a vehicle may never hold overlapping
     trips).
  3. Pick the candidate with the least added route distance (ties: prefer
     extending an existing trip, then vehicle id, then position).
  4. Shipments that cannot be feasibly placed anywhere are left unassigned
     with an explicit, actionable reason — never silently discarded.

Every returned solution is validated with the Phase 2 feasibility oracle.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from app.optimization.compatibility import check_shipment_pair, check_vehicle_restriction
from app.optimization.constraints import ConstraintChecker
from app.optimization.data_models import Problem, Shipment, Solution
from app.optimization.insertion import InsertionMode, best_insertion_for_vehicle


@dataclass(frozen=True)
class BaselineResult:
    """Greedy baseline outcome."""

    solution: Solution
    assigned_count: int
    vehicles_used: int
    unassigned_reasons: dict[str, str] = field(default_factory=dict)

    @property
    def unassigned_count(self) -> int:
        return len(self.solution.unassigned)


def greedy_shipment_order(problem: Problem) -> list[Shipment]:
    """Canonical, randomness-free processing order (EDD, heaviest, id)."""
    return sorted(
        problem.shipments,
        key=lambda s: (s.delivery_deadline, -s.quantity_kg, s.id),
    )


def explain_unassignable(
    shipment: Shipment,
    checker: ConstraintChecker,
    assigned_shipments: tuple[Shipment, ...] = (),
) -> str:
    """Build an actionable reason for leaving a shipment unassigned."""
    for assigned in assigned_shipments:
        pair = check_shipment_pair(shipment, assigned)
        if not pair.ok:
            return f"incompatible with already-assigned cargo: {pair.reason}"
    if not checker.problem.vehicles:
        return "no vehicles available in the problem"
    eligibility = checker.check_shipment_eligibility(shipment)
    if eligibility:
        return "; ".join(v.message for v in eligibility)

    reasons: list[str] = []
    for vehicle in checker.problem.vehicles:
        if vehicle.status != "available":
            reasons.append(f"vehicle {vehicle.id} is {vehicle.status}")
            continue
        if vehicle.capacity_kg < shipment.quantity_kg:
            reasons.append(
                f"vehicle {vehicle.id} capacity {vehicle.capacity_kg} kg < "
                f"{shipment.quantity_kg} kg"
            )
            continue
        restriction = check_vehicle_restriction(shipment, vehicle)
        if not restriction.ok:
            reasons.append(restriction.reason or "vehicle cargo rule")
            continue
        if not checker.window_overlaps_shipment(vehicle, shipment):
            reasons.append(
                f"vehicle {vehicle.id} availability window does not cover the shipment window"
            )
    if reasons:
        return "no eligible vehicle: " + "; ".join(reasons)
    return (
        f"no feasible insertion into {len(checker.eligible_vehicles(shipment))} eligible "
        "vehicles (deadline, capacity-at-stop or trip-duration constraints)"
    )


def run_greedy_baseline(
    problem: Problem,
    checker: ConstraintChecker | None = None,
) -> BaselineResult:
    """Run the deterministic greedy baseline. Never returns an infeasible solution."""
    checker = checker or ConstraintChecker(problem)
    mode: InsertionMode = "min_distance"

    solution = Solution()
    assignments: dict[str, object] = {}  # vehicle_id -> VehicleAssignment (mutable working set)
    unassigned_reasons: dict[str, str] = {}
    assigned_count = 0

    for shipment in greedy_shipment_order(problem):
        eligibility = checker.check_shipment_eligibility(shipment)
        if eligibility:
            unassigned_reasons[shipment.id] = "; ".join(v.message for v in eligibility)
            continue

        best_candidate = None
        best_key = None
        for vehicle in sorted(problem.vehicles, key=lambda v: v.id):
            current = assignments.get(vehicle.id)
            candidate = best_insertion_for_vehicle(checker, vehicle, current, shipment, mode)
            if candidate is None:
                continue
            key = candidate.rank_key(mode)
            if best_key is None or key < best_key:
                best_key, best_candidate = key, candidate

        if best_candidate is None:
            assigned = tuple(
                checker.problem.shipment_map[sid]
                for assignment in assignments.values()
                for sid in assignment.shipment_ids  # type: ignore[union-attr]
            )
            unassigned_reasons[shipment.id] = explain_unassignable(shipment, checker, assigned)
            continue

        assignments[best_candidate.vehicle_id] = best_candidate.assignment
        solution = solution.with_trip(best_candidate.assignment)
        assigned_count += 1

    if unassigned_reasons:
        solution = solution.with_unassigned(tuple(unassigned_reasons), unassigned_reasons)

    result = checker.check_solution(solution)
    if not result.is_feasible:  # internal invariant: never emit an infeasible plan
        raise RuntimeError(f"Greedy baseline produced an infeasible solution: {result.summary()}")

    return BaselineResult(
        solution=solution,
        assigned_count=assigned_count,
        vehicles_used=len(solution.trips),
        unassigned_reasons=dict(unassigned_reasons),
    )
