"""Feasible initial-solution constructor for the QISA optimizer.

Separate from the greedy baseline (which is a benchmark). This constructor
builds the starting state that simulated annealing improves upon:

  1. Shipments are ordered by priority: urgent first, then tightest
     delivery deadline, then least time slack, then id.
  2. Each shipment is placed on the vehicle/trip whose route COMPLETES
     EARLIEST (earliest-completion insertion) — preserving schedule slack
     for the shipments that follow. Every candidate is validated by the
     Phase 2 feasibility oracle before it can be chosen.
  3. Shipments that cannot be placed are left unassigned with explicit,
     actionable reasons; they become the QISA unassigned pool that
     neighborhood operators try to insert later.

Determinism: for a fixed input and seed the result is identical. The seed
only breaks exact ties between equal-cost candidates (sorted, then chosen
with a seeded RNG); with seed=None the first candidate in canonical order
wins, which is also deterministic.

Never returns an infeasible solution.
"""

from __future__ import annotations

import random
from dataclasses import dataclass, field

from app.optimization.baseline import explain_unassignable
from app.optimization.constraints import ConstraintChecker
from app.optimization.data_models import Problem, Shipment, Solution
from app.optimization.insertion import InsertionMode, best_insertion_for_vehicle


@dataclass(frozen=True)
class InitialSolutionResult:
    """Outcome of the initial-solution construction."""

    solution: Solution
    assigned_count: int
    vehicles_used: int
    unassigned_reasons: dict[str, str] = field(default_factory=dict)

    @property
    def unassigned_count(self) -> int:
        return len(self.solution.unassigned)


def initial_solution_shipment_order(problem: Problem) -> list[Shipment]:
    """Priority order: urgent first, tight deadline, least slack, then id."""
    def sort_key(shipment: Shipment):
        slack = shipment.delivery_deadline - shipment.pickup_time
        return (
            0 if shipment.is_urgent else 1,
            shipment.delivery_deadline,
            slack,
            shipment.id,
        )

    return sorted(problem.shipments, key=sort_key)


def build_initial_solution(
    problem: Problem,
    checker: ConstraintChecker | None = None,
    seed: int | None = None,
) -> InitialSolutionResult:
    """Construct a feasible starting state for simulated annealing."""
    checker = checker or ConstraintChecker(problem)
    mode: InsertionMode = "earliest_completion"
    rng = random.Random(seed)

    solution = Solution()
    assignments: dict[str, object] = {}
    unassigned_reasons: dict[str, str] = {}
    assigned_count = 0

    for shipment in initial_solution_shipment_order(problem):
        eligibility = checker.check_shipment_eligibility(shipment)
        if eligibility:
            unassigned_reasons[shipment.id] = "; ".join(v.message for v in eligibility)
            continue

        candidates = []
        for vehicle in sorted(problem.vehicles, key=lambda v: v.id):
            candidate = best_insertion_for_vehicle(
                checker, vehicle, assignments.get(vehicle.id), shipment, mode
            )
            if candidate is not None:
                candidates.append(candidate)

        if not candidates:
            assigned = tuple(
                checker.problem.shipment_map[sid]
                for assignment in assignments.values()
                for sid in assignment.shipment_ids  # type: ignore[union-attr]
            )
            unassigned_reasons[shipment.id] = explain_unassignable(shipment, checker, assigned)
            continue

        # Collapse onto one candidate: lowest rank key; seeded tie-break.
        candidates.sort(key=lambda c: c.rank_key(mode))
        best_key = candidates[0].rank_key(mode)
        tied = [c for c in candidates if c.rank_key(mode) == best_key]
        chosen = rng.choice(tied) if len(tied) > 1 else tied[0]

        assignments[chosen.vehicle_id] = chosen.assignment
        solution = solution.with_trip(chosen.assignment)
        assigned_count += 1

    if unassigned_reasons:
        solution = solution.with_unassigned(tuple(unassigned_reasons), unassigned_reasons)

    result = checker.check_solution(solution)
    if not result.is_feasible:  # internal invariant
        raise RuntimeError(f"Initial solution is infeasible: {result.summary()}")

    return InitialSolutionResult(
        solution=solution,
        assigned_count=assigned_count,
        vehicles_used=len(solution.trips),
        unassigned_reasons=dict(unassigned_reasons),
    )
