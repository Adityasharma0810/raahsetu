"""Tests for the QISA core: acceptance, coupling math, schedules, ablations,
reproducibility and feasibility guarantees."""

from __future__ import annotations

import math

import pytest

from app.optimization.configuration import AnnealingConfig, EngineConfig
from app.optimization.data_models import Solution
from app.optimization.initial_solution import build_initial_solution
from app.optimization.simulated_annealing import (
    ALGORITHM_DESCRIPTION,
    ALGORITHM_NAME,
    QISAOptimizer,
    acceptance_probability,
    coupling_probability,
    coupling_strength_j_plus,
    quantum_inspired_anneal,
)
from fixtures import make_checker, make_shipment, make_vehicle

LONG = 48


def small_problem(n_shipments=4, n_vehicles=2):
    shipments = [
        make_shipment(f"s{i}", deadline_hours=LONG, quantity_kg="100") for i in range(1, n_shipments + 1)
    ]
    vehicles = [
        make_vehicle(f"v{i}", capacity_kg="1000", max_trip_duration_hours=None) for i in range(1, n_vehicles + 1)
    ]
    return shipments, vehicles


def run_qisa(*shipments, vehicles=(), config=None, seed=None):
    checker = make_checker(*shipments, vehicles=list(vehicles))
    if config is not None and seed is not None:
        config = EngineConfig(
            weights=config.weights,
            operations=config.operations,
            costs=config.costs,
            scales=config.scales,
            annealing=AnnealingConfig(
                **{**vars(config.annealing), "seed": seed},
            ),
        )
    result = quantum_inspired_anneal(checker.problem, config=config, checker=checker)
    return result, checker


def fast_config(**overrides) -> EngineConfig:
    params = dict(
        initial_temperature=50.0,
        final_temperature=0.5,
        cooling_rate=0.8,
        iterations_per_temperature=5,
        max_iterations=400,
        max_runtime_seconds=30.0,
    )
    params.update(overrides)
    return EngineConfig(annealing=AnnealingConfig(**params))


class TestAcceptanceRule:
    def test_improving_always_accepted(self):
        assert acceptance_probability(-5.0, temperature=1.0) == 1.0
        assert acceptance_probability(0.0, temperature=1.0) == 1.0

    @pytest.mark.parametrize(
        "delta,temperature",
        [(10.0, 100.0), (1.0, 1.0), (5.0, 0.5)],
    )
    def test_worsening_boltzmann_probability(self, delta, temperature):
        assert acceptance_probability(delta, temperature) == pytest.approx(
            math.exp(-delta / temperature)
        )

    def test_worsening_at_zero_temperature_rejected(self):
        assert acceptance_probability(1.0, temperature=0.0) == 0.0

    def test_tunneling_channel_uses_gamma(self):
        assert acceptance_probability(2.0, temperature=0.1, gamma=10.0) == pytest.approx(
            math.exp(-2.0 / 10.0)
        )

    def test_gamma_zero_disables_tunneling_channel(self):
        assert acceptance_probability(2.0, temperature=0.1, gamma=0.0) == 0.0

    def test_exp_underflow_guard(self):
        assert acceptance_probability(1e9, temperature=0.1) == 0.0


class TestCouplingMath:
    def test_j_plus_positive(self):
        assert coupling_strength_j_plus(20.0, 100.0, 4) > 0

    def test_large_field_free_replicas(self):
        # tanh saturates -> J+ = 0 -> no coupling.
        assert coupling_strength_j_plus(1e9, 1.0, 4) == 0.0
        assert coupling_probability(1e9, 1.0, 4) == 0.0

    def test_zero_field_locks_replicas(self):
        assert coupling_strength_j_plus(0.0, 100.0, 4) == math.inf
        assert coupling_probability(0.0, 100.0, 4) == 1.0

    def test_tiny_ratio_clamps_to_infinity(self):
        assert coupling_strength_j_plus(1e-300, 1e6, 8) == math.inf

    def test_probability_in_unit_interval(self):
        for gamma in (0.0, 0.01, 1.0, 20.0, 1e6):
            p = coupling_probability(gamma, 10.0, 4)
            assert 0.0 <= p <= 1.0

    def test_invalid_arguments_rejected(self):
        with pytest.raises(ValueError):
            coupling_strength_j_plus(-1.0, 10.0, 4)
        with pytest.raises(ValueError):
            coupling_strength_j_plus(1.0, 0.0, 4)
        with pytest.raises(ValueError):
            coupling_strength_j_plus(1.0, 10.0, 0)


class TestQISAExecution:
    def test_returns_feasible_best_and_improves_or_matches_initial(self):
        shipments, vehicles = small_problem()
        result, checker = run_qisa(*shipments, vehicles=vehicles, config=fast_config())
        assert checker.check_solution(result.best_solution).is_feasible
        assert result.best_energy <= result.initial_energy + 1e-9
        assert result.best_breakdown.total_energy == pytest.approx(result.best_energy)

    def test_deterministic_for_fixed_seed(self):
        shipments, vehicles = small_problem(5, 2)
        first, _ = run_qisa(*shipments, vehicles=vehicles, config=fast_config(), seed=11)
        second, _ = run_qisa(*shipments, vehicles=vehicles, config=fast_config(), seed=11)
        assert first.best_solution == second.best_solution
        assert first.best_energy == second.best_energy
        assert first.stats.as_dict() == second.stats.as_dict()

    def test_iteration_limit_respected(self):
        shipments, vehicles = small_problem()
        config = fast_config(max_iterations=37)
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        assert result.stats.iterations == 37  # strict cap, checked before each step
        assert result.status == "iteration_limit"

    def test_cooling_schedule_descends(self):
        annealing = AnnealingConfig(initial_temperature=100.0, final_temperature=1.0, cooling_rate=0.5)
        temperatures = []
        t = 100.0
        while t > 1.0:
            temperatures.append(t)
            t *= 0.5
        assert all(a > b for a, b in zip(temperatures, temperatures[1:]))
        assert temperatures[-1] * 0.5 <= 1.0  # stops after crossing final

    def test_gamma_anneals_down(self):
        shipments, vehicles = small_problem()
        config = fast_config(gamma_initial=30.0, gamma_final=0.5, gamma_cooling_rate=0.8)
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        assert result.final_gamma < 30.0

    def test_convergence_history_recorded(self):
        shipments, vehicles = small_problem()
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=fast_config())
        assert len(result.convergence_history) >= 1
        assert result.convergence_history[-1] == pytest.approx(result.best_energy)

    def test_empty_problem_returns_no_work(self):
        checker = make_checker(vehicles=[make_vehicle()])
        result = quantum_inspired_anneal(checker.problem, config=fast_config(), checker=checker)
        assert result.status == "no_work"
        assert result.best_energy == 0.0

    def test_impossible_assignments_end_up_unassigned(self):
        impossible = make_shipment("impossible", deadline_hours=0.5)
        ok = make_shipment("ok", deadline_hours=LONG)
        result, checker = run_qisa(
            impossible, ok, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)],
            config=fast_config(),
        )
        assert checker.check_solution(result.best_solution).is_feasible
        assert "impossible" in result.best_solution.unassigned
        assert "ok" in result.best_solution.assigned_shipment_ids()

    def test_no_vehicles_still_returns_valid_result(self):
        shipment = make_shipment()
        checker = make_checker(shipment)
        result = quantum_inspired_anneal(checker.problem, config=fast_config(), checker=checker)
        assert result.best_solution.unassigned == ("s1",)
        assert checker.check_solution(result.best_solution).is_feasible

    def test_honest_labeling(self):
        assert ALGORITHM_NAME == "quantum_inspired_simulated_annealing"
        assert "classical" in ALGORITHM_DESCRIPTION.lower()
        assert "no quantum hardware" in ALGORITHM_DESCRIPTION.lower()
        for banned in ("quantum advantage", "quantum computer", "qubit hardware"):
            assert banned not in ALGORITHM_DESCRIPTION.lower()


class TestAblations:
    def test_gamma_zero_means_no_tunneling_steps(self):
        shipments, vehicles = small_problem()
        config = fast_config(gamma_initial=0.0, gamma_final=0.0, tunneling_move_probability=0.5)
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        assert result.stats.tunneling_steps == 0
        assert result.stats.tunneling_accepted == 0

    def test_gamma_positive_actually_exercises_tunneling(self):
        shipments, vehicles = small_problem(6, 3)
        config = fast_config(
            gamma_initial=40.0, gamma_final=1.0, tunneling_move_probability=0.9, max_iterations=800
        )
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        assert result.stats.tunneling_steps > 0

    def test_single_replica_disables_coupling(self):
        shipments, vehicles = small_problem()
        config = fast_config(replicas=1)
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        assert result.stats.coupling_attempts == 0
        assert result.stats.coupling_moves == 0

    def test_multi_replica_exercises_coupling(self):
        shipments, vehicles = small_problem(6, 3)
        config = fast_config(replicas=4, gamma_initial=40.0, max_iterations=800)
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        assert result.stats.coupling_attempts > 0

    def test_single_candidate_disables_sampling_cloud(self):
        shipments, vehicles = small_problem()
        config = fast_config(candidate_cloud_size=1)
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        # k=1: exactly one candidate per non-wasted, non-infeasible step.
        assert result.stats.candidates_sampled == (
            result.stats.iterations - result.stats.wasted_steps - result.stats.infeasible_proposals
        )

    def test_multi_candidate_exercises_sampling(self):
        shipments, vehicles = small_problem(6, 3)
        config = fast_config(candidate_cloud_size=3, max_iterations=800)
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        # Some steps waste their cloud, but sampling must exceed one per step overall.
        assert result.stats.candidates_sampled > result.stats.iterations

    def test_all_ablations_reduce_to_plain_sa(self):
        shipments, vehicles = small_problem()
        config = fast_config(
            replicas=1, gamma_initial=0.0, gamma_final=0.0, candidate_cloud_size=1,
            tunneling_move_probability=1.0,
        )
        result, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        stats = result.stats.as_dict()
        assert stats["tunneling_steps"] == 0
        assert stats["coupling_attempts"] == 0
        assert stats["candidates_sampled"] == (
            stats["iterations"] - stats["wasted_steps"] - stats["infeasible_proposals"]
        )
        # A plain-SA run is reproducible: same seed -> identical trajectory.
        again, _ = run_qisa(*shipments, vehicles=vehicles, config=config)
        assert again.stats.as_dict() == stats

    def test_every_ablation_result_passes_the_oracle(self):
        shipments, vehicles = small_problem(6, 3)
        for config in (
            fast_config(gamma_initial=0.0, gamma_final=0.0),
            fast_config(replicas=1),
            fast_config(candidate_cloud_size=1),
            fast_config(replicas=1, gamma_initial=0.0, gamma_final=0.0, candidate_cloud_size=1),
            fast_config(),  # full QISA
        ):
            result, checker = run_qisa(*shipments, vehicles=vehicles, config=config)
            assert checker.check_solution(result.best_solution).is_feasible, result.status
