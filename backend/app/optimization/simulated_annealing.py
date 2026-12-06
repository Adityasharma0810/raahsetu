"""Quantum-Inspired Simulated Annealing (QISA) — core engine.

A CLASSICAL CPU SIMULATION of a quantum annealing process (path-integral
Monte Carlo style). No quantum hardware is involved and no quantum advantage
is claimed. The three quantum-inspired mechanisms (see
docs/optimization/PHASE0_AUDIT.md section 8):

1. Transverse-field tunneling: a second annealing parameter Gamma, cooled
   geometrically alongside temperature T. Tunneling steps accept worsening
   moves with exp(-dE / Gamma) — a barrier-crossing channel independent of T.
   Gamma = 0 disables the channel entirely (ablation).

2. Path-integral replicas: P coupled replicas (Trotter slices). The
   inter-replica coupling strength follows the path-integral mapping
       J+ = -T * ln(tanh(Gamma / (P * T)))     (J+ >= 0)
   Exchange attempts happen with probability 1 - exp(-J+); an exchange moves
   one shipment between adjacent replicas and is accepted by Metropolis on
   the JOINT energy. P = 1 disables coupling (ablation). Numerical edges:
   Gamma/(P*T) < 1e-12 clamps J+ to +inf (replicas lock — the classical
   limit); tanh saturation at 1 gives J+ = 0 (free replicas).

3. Superposition-inspired candidate sampling: each step samples k candidate
   transitions, keeps the feasible ones, and collapses onto one chosen with
   Boltzmann-weighted probability exp(-(E_i - E_min)/T). k = 1 disables
   multi-candidate sampling (ablation).

Every proposed state passes the Phase 2 feasibility oracle BEFORE energy
evaluation; infeasible candidates are never accepted as current state. The
best feasible solution found is always preserved.

Acceptance rule: feasible improving moves always accepted; worsening moves
accepted with exp(-dE / T) (thermal channel) or exp(-dE / Gamma) (tunneling
channel, chosen with probability tunneling_move_probability).

Determinism: per-replica and per-pair RNG streams are derived from the single
configured seed, so a fixed seed and iteration budget reproduce the run
exactly (wall-clock time limits are the only non-deterministic stop source).

Pure Python: no FastAPI, no SQLAlchemy, no database access.
"""

from __future__ import annotations

import math
import random
import time
from dataclasses import dataclass, field

from app.optimization.configuration import DEFAULT_CONFIG, EngineConfig
from app.optimization.constraints import ConstraintChecker
from app.optimization.data_models import Problem, Solution
from app.optimization.initial_solution import build_initial_solution
from app.optimization.neighborhoods import (
    MoveContext,
    _insert_random_feasible,
    _without_shipment,
    random_move,
)
from app.optimization.objective import ObjectiveBreakdown, ObjectiveFunction

ALGORITHM_NAME = "quantum_inspired_simulated_annealing"
ALGORITHM_VERSION = "qisa-1.0.0"
ALGORITHM_DESCRIPTION = (
    "Classical CPU simulation of quantum annealing (path-integral Monte Carlo "
    "style): Metropolis kernel + transverse-field tunneling channel + coupled "
    "path-integral replicas. No quantum hardware."
)

_TINY = 1e-12
_EXP_UNDERFLOW = -700.0


@dataclass
class QISAStats:
    """Run statistics, including which quantum-inspired mechanisms fired."""

    iterations: int = 0
    accepted_moves: int = 0
    rejected_moves: int = 0
    infeasible_proposals: int = 0
    wasted_steps: int = 0  # operator could not propose a feasible candidate
    tunneling_steps: int = 0
    tunneling_accepted: int = 0
    coupling_attempts: int = 0
    coupling_moves: int = 0
    candidates_sampled: int = 0
    operator_proposals: dict[str, int] = field(default_factory=dict)

    def as_dict(self) -> dict:
        return {
            "iterations": self.iterations,
            "accepted_moves": self.accepted_moves,
            "rejected_moves": self.rejected_moves,
            "infeasible_proposals": self.infeasible_proposals,
            "wasted_steps": self.wasted_steps,
            "tunneling_steps": self.tunneling_steps,
            "tunneling_accepted": self.tunneling_accepted,
            "coupling_attempts": self.coupling_attempts,
            "coupling_moves": self.coupling_moves,
            "candidates_sampled": self.candidates_sampled,
            "operator_proposals": dict(self.operator_proposals),
        }


@dataclass
class QISAResult:
    """Complete optimizer output (persistence happens in the service layer)."""

    best_solution: Solution
    best_energy: float
    best_breakdown: ObjectiveBreakdown
    initial_energy: float
    status: str  # completed | iteration_limit | time_limit | no_work
    algorithm_name: str = ALGORITHM_NAME
    algorithm_version: str = ALGORITHM_VERSION
    algorithm_description: str = ALGORITHM_DESCRIPTION
    seed: int = 0
    replicas: int = 1
    iterations: int = 0
    execution_time_seconds: float = 0.0
    final_temperature: float = 0.0
    final_gamma: float = 0.0
    stats: QISAStats = field(default_factory=QISAStats)
    convergence_history: list[float] = field(default_factory=list)

    def as_dict(self) -> dict:
        return {
            "algorithm_name": self.algorithm_name,
            "algorithm_version": self.algorithm_version,
            "algorithm_description": self.algorithm_description,
            "status": self.status,
            "seed": self.seed,
            "replicas": self.replicas,
            "best_energy": self.best_energy,
            "initial_energy": self.initial_energy,
            "iterations": self.iterations,
            "execution_time_seconds": self.execution_time_seconds,
            "final_temperature": self.final_temperature,
            "final_gamma": self.final_gamma,
            "stats": self.stats.as_dict(),
            "convergence_history": list(self.convergence_history),
            "energy_breakdown": self.best_breakdown.as_dict(),
        }


def coupling_strength_j_plus(gamma: float, temperature: float, replicas: int) -> float:
    """Path-integral inter-replica coupling J+ = -T * ln(tanh(Gamma/(P*T))).

    Returns math.inf in the classical limit (Gamma -> 0: slices lock) and 0.0
    when tanh saturates (very large Gamma/(P*T): free replicas). Never negative.
    """
    if replicas < 1 or temperature <= 0 or gamma < 0:
        raise ValueError("gamma >= 0, temperature > 0 and replicas >= 1 required.")
    if gamma == 0.0:
        return math.inf
    x = gamma / (replicas * temperature)
    if x < _TINY:
        return math.inf
    tanh_x = math.tanh(x)
    if tanh_x >= 1.0:
        return 0.0
    return max(0.0, -temperature * math.log(tanh_x))


def coupling_probability(gamma: float, temperature: float, replicas: int) -> float:
    """Probability of attempting an inter-replica exchange: 1 - exp(-J+)."""
    j_plus = coupling_strength_j_plus(gamma, temperature, replicas)
    if math.isinf(j_plus):
        return 1.0
    return 1.0 - math.exp(-j_plus)


def acceptance_probability(delta_energy: float, temperature: float, gamma: float | None = None) -> float:
    """Metropolis acceptance probability.

    delta <= 0 -> 1.0. delta > 0 -> exp(-delta / T), or exp(-delta / Gamma)
    for tunneling steps when Gamma is provided; Gamma == 0 gives 0.0.
    """
    if delta_energy <= 0:
        return 1.0
    scale = gamma if gamma is not None else temperature
    if scale is None or scale <= 0:
        return 0.0
    exponent = -delta_energy / scale
    if exponent < _EXP_UNDERFLOW:
        return 0.0
    return math.exp(exponent)


class QISAOptimizer:
    """The QISA optimizer. Runs entirely on CPU; deterministic per seed."""

    def __init__(
        self,
        problem: Problem,
        config: EngineConfig | None = None,
        checker: ConstraintChecker | None = None,
        objective: ObjectiveFunction | None = None,
    ) -> None:
        self.problem = problem
        self.config = config or DEFAULT_CONFIG
        self.config.validate()
        self.checker = checker or ConstraintChecker(problem, config=self.config)
        # Share the checker's distance provider so feasibility and energy always
        # evaluate the same geometry.
        self.objective = objective or ObjectiveFunction(
            problem, config=self.config, distance_provider=self.checker.provider
        )

    def run(
        self,
        initial_solution: Solution | None = None,
        initial_energy: float | None = None,
    ) -> QISAResult:
        started = time.monotonic()
        annealing = self.config.annealing

        if initial_solution is None:
            built = build_initial_solution(self.problem, checker=self.checker, seed=annealing.seed)
            initial_solution = built.solution
        if initial_energy is None:
            initial_energy = self.objective.evaluate(initial_solution).total_energy

        if not self.problem.shipments:
            return QISAResult(
                best_solution=initial_solution,
                best_energy=initial_energy,
                best_breakdown=self.objective.evaluate(initial_solution),
                initial_energy=initial_energy,
                status="no_work",
                seed=annealing.seed,
                replicas=max(1, annealing.replicas),
                execution_time_seconds=time.monotonic() - started,
            )

        replicas = max(1, annealing.replicas)
        states: list[Solution] = [initial_solution.clone() for _ in range(replicas)]
        energies: list[float] = [initial_energy] * replicas

        best_solution = initial_solution.clone()
        best_energy = initial_energy
        best_breakdown = self.objective.evaluate(best_solution)

        replica_rngs = [random.Random(annealing.seed + index) for index in range(replicas)]
        coupling_rngs = [
            random.Random(annealing.seed + 7919 * (index + 1))
            for index in range(max(0, replicas - 1))
        ]
        stats = QISAStats()
        history: list[float] = []

        temperature = annealing.initial_temperature
        gamma = annealing.gamma_initial
        status = "completed"
        iteration = 0

        while iteration < annealing.max_iterations and temperature > annealing.final_temperature:
            if time.monotonic() - started > annealing.max_runtime_seconds:
                status = "time_limit"
                break
            stop_requested = False
            for _ in range(annealing.iterations_per_temperature):
                if stop_requested:
                    break
                for replica_index in range(replicas):
                    if iteration >= annealing.max_iterations:
                        stop_requested = True
                        break
                    if time.monotonic() - started > annealing.max_runtime_seconds:
                        # Honor the wall-clock limit at replica-step granularity
                        # so large instances cannot overshoot by a whole
                        # temperature step.
                        stop_requested = True
                        status = "time_limit"
                        break
                    iteration += 1
                    self._metropolis_step(
                        ctx=MoveContext(
                            problem=self.problem,
                            checker=self.checker,
                            rng=replica_rngs[replica_index],
                            current=states[replica_index],
                        ),
                        state_index=replica_index,
                        states=states,
                        energies=energies,
                        temperature=temperature,
                        gamma=gamma,
                        stats=stats,
                    )
                if not stop_requested:
                    self._coupling_phase(
                        states=states,
                        energies=energies,
                        temperature=temperature,
                        gamma=gamma,
                        stats=stats,
                        coupling_rngs=coupling_rngs,
                    )
                for replica_index in range(replicas):
                    if energies[replica_index] < best_energy:
                        best_energy = energies[replica_index]
                        best_solution = states[replica_index].clone()
                        best_breakdown = self.objective.evaluate(best_solution)
                if stop_requested:
                    break
            if iteration >= annealing.max_iterations and status == "completed":
                status = "iteration_limit"
            history.append(best_energy)
            temperature *= annealing.cooling_rate
            gamma *= annealing.gamma_cooling_rate
            if gamma < annealing.gamma_final:
                gamma = 0.0 if annealing.gamma_final == 0.0 else annealing.gamma_final

        return QISAResult(
            best_solution=best_solution,
            best_energy=best_energy,
            best_breakdown=best_breakdown,
            initial_energy=initial_energy,
            status=status,
            seed=annealing.seed,
            replicas=replicas,
            iterations=stats.iterations,
            execution_time_seconds=time.monotonic() - started,
            final_temperature=temperature,
            final_gamma=gamma,
            stats=stats,
            convergence_history=history,
        )

    # ------------------------------------------------------------- internals

    def _metropolis_step(
        self,
        *,
        ctx: MoveContext,
        state_index: int,
        states: list[Solution],
        energies: list[float],
        temperature: float,
        gamma: float,
        stats: QISAStats,
    ) -> None:
        annealing = self.config.annealing
        stats.iterations += 1

        # Superposition-inspired candidate sampling: k candidates, then collapse.
        proposals: list[tuple[Solution, str]] = []
        for _ in range(annealing.candidate_cloud_size):
            drawn = random_move(ctx)
            if drawn is None:
                continue
            candidate, name = drawn
            if not ctx.checker.check_solution(candidate).is_feasible:
                stats.infeasible_proposals += 1
                continue
            proposals.append((candidate, name))
            stats.candidates_sampled += 1
            stats.operator_proposals[name] = stats.operator_proposals.get(name, 0) + 1

        if not proposals:
            stats.wasted_steps += 1
            return

        if len(proposals) == 1:
            chosen = proposals[0][0]
        else:
            candidate_energies = [
                self.objective.evaluate(candidate).total_energy for candidate, _ in proposals
            ]
            e_min = min(candidate_energies)
            weights = [
                math.exp(-(e - e_min) / temperature) if temperature > 0 else 1.0
                for e in candidate_energies
            ]
            total_weight = sum(weights)
            pick = ctx.rng.random() * total_weight
            cumulative = 0.0
            chosen = proposals[-1][0]
            for (candidate, _name), weight in zip(proposals, weights):
                cumulative += weight
                if pick <= cumulative:
                    chosen = candidate
                    break

        chosen_energy = self.objective.evaluate(chosen).total_energy
        delta = chosen_energy - energies[state_index]

        use_tunneling = gamma > 0 and ctx.rng.random() < annealing.tunneling_move_probability
        if use_tunneling:
            stats.tunneling_steps += 1
        accepted = ctx.rng.random() < acceptance_probability(
            delta, temperature, gamma if use_tunneling else None
        )
        if accepted:
            states[state_index] = chosen
            energies[state_index] = chosen_energy
            stats.accepted_moves += 1
            if use_tunneling:
                stats.tunneling_accepted += 1
        else:
            stats.rejected_moves += 1

    def _coupling_phase(
        self,
        *,
        states: list[Solution],
        energies: list[float],
        temperature: float,
        gamma: float,
        stats: QISAStats,
        coupling_rngs: list[random.Random],
    ) -> None:
        if len(states) < 2:
            return
        probability = coupling_probability(gamma, temperature, len(states))
        if probability <= 0:
            return
        for index in range(len(states) - 1):
            if coupling_rngs[index].random() > probability:
                continue
            stats.coupling_attempts += 1
            if self._exchange_shipment(index, index + 1, states, energies, temperature, coupling_rngs[index]):
                stats.coupling_moves += 1

    def _exchange_shipment(
        self,
        index_a: int,
        index_b: int,
        states: list[Solution],
        energies: list[float],
        temperature: float,
        rng: random.Random,
    ) -> bool:
        """Move one assigned shipment from replica A into replica B, where it
        is absent, validating feasibility in BOTH replicas and accepting via
        Metropolis on the joint energy."""
        solution_a, solution_b = states[index_a], states[index_b]
        movable = sorted(
            (vehicle_id, shipment_id)
            for vehicle_id, assignment in solution_a.trips.items()
            for shipment_id in assignment.shipment_ids
        )
        if not movable:
            return False
        vehicle_id, shipment_id = rng.choice(movable)
        if shipment_id in solution_b.assigned_shipment_ids():
            return False
        shipment = self.problem.shipment_map[shipment_id]

        assignment_a = solution_a.trips[vehicle_id]
        a_removed = _without_shipment(assignment_a, shipment_id)
        trips_a = {vid: a for vid, a in solution_a.trips.items() if vid != vehicle_id}
        if a_removed is not None:
            trips_a[vehicle_id] = a_removed
        candidate_a = Solution(
            trips=trips_a,
            unassigned=tuple(u for u in solution_a.unassigned if u != shipment_id),
            unassigned_reasons={},
        )

        insert_ctx = MoveContext(
            problem=self.problem, checker=self.checker, rng=rng, current=solution_b
        )
        inserted: tuple[str, object] | None = None
        vehicle_b = self.problem.vehicle_map.get(vehicle_id)
        candidate_vehicles = (
            [vehicle_b] if vehicle_b is not None and vehicle_b.status == "available"
            else [v for v in self.problem.vehicles if v.status == "available"]
        )
        for vehicle in candidate_vehicles:
            candidate_insert = _insert_random_feasible(
                insert_ctx, shipment, vehicle, solution_b.trips.get(vehicle.id)
            )
            if candidate_insert is not None:
                inserted = (vehicle.id, candidate_insert)
                break
        if inserted is None:
            return False
        target_vehicle_id, b_assignment = inserted
        trips_b = dict(solution_b.trips)
        trips_b[target_vehicle_id] = b_assignment
        candidate_b = Solution(
            trips=trips_b,
            unassigned=tuple(u for u in solution_b.unassigned if u != shipment_id),
            unassigned_reasons={},
        )

        if not (
            self.checker.check_solution(candidate_a).is_feasible
            and self.checker.check_solution(candidate_b).is_feasible
        ):
            return False

        energy_a = self.objective.evaluate(candidate_a).total_energy
        energy_b = self.objective.evaluate(candidate_b).total_energy
        delta = (energy_a + energy_b) - (energies[index_a] + energies[index_b])
        if rng.random() >= acceptance_probability(delta, temperature):
            return False
        states[index_a] = candidate_a
        states[index_b] = candidate_b
        energies[index_a] = energy_a
        energies[index_b] = energy_b
        return True


def quantum_inspired_anneal(
    problem: Problem,
    config: EngineConfig | None = None,
    checker: ConstraintChecker | None = None,
    initial_solution: Solution | None = None,
    initial_energy: float | None = None,
) -> QISAResult:
    """Convenience entry point. Honest labeling: classical CPU simulation."""
    optimizer = QISAOptimizer(problem, config=config, checker=checker)
    return optimizer.run(initial_solution=initial_solution, initial_energy=initial_energy)
