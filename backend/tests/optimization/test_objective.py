"""Tests for the objective function (energy Hamiltonian)."""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.optimization.configuration import EngineConfig, NormalizationScales, ObjectiveWeights
from app.optimization.data_models import Solution, StopKind
from app.optimization.objective import ENERGY_COMPONENTS, ObjectiveFunction
from fixtures import T0, make_assignment, make_checker, make_shipment, make_vehicle

LONG_DEADLINE = 48


def make_objective(*shipments, vehicles=(), config=None):
    checker = make_checker(*shipments, vehicles=list(vehicles))
    return ObjectiveFunction(
        checker.problem, config=config, distance_provider=checker.provider.provider
    ), checker


class TestEmptyAndTrivial:
    def test_empty_solution_has_zero_energy(self):
        objective, _ = make_objective(vehicles=[make_vehicle()])
        breakdown = objective.evaluate(Solution())
        assert breakdown.total_energy == 0.0
        assert all(c.raw == 0.0 for c in breakdown.components)

    def test_unassigned_only_counts_unassigned(self):
        shipment = make_shipment()
        objective, _ = make_objective(shipment)
        breakdown = objective.evaluate(Solution(unassigned=("s1",)))
        raws = breakdown.raw_map()
        assert raws["unassigned_count"] == 1.0
        assert raws["distance_km"] == 0.0
        assert raws["vehicle_count"] == 0.0


class TestComponents:
    def test_single_trip_distance_and_vehicle_count(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        objective, checker = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        raws = objective.evaluate(solution).raw_map()
        # 2-degree manhattan travel at 111.195 km/degree.
        assert raws["distance_km"] == pytest.approx(2 * 111.195)
        assert raws["vehicle_count"] == 1.0
        assert raws["deadline_penalty_hours"] == 0.0  # feasible state

    def test_waiting_time_counted(self):
        shipment = make_shipment(pickup_offset_hours=2, deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        raws = objective.evaluate(solution).raw_map()
        assert raws["waiting_hours"] == pytest.approx(2.0)

    def test_underutilization_for_half_full_vehicle(self):
        shipment = make_shipment(quantity_kg="500", deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        raws = objective.evaluate(solution).raw_map()
        assert raws["underutilization"] == pytest.approx(0.5)

    def test_empty_return_for_vehicle_with_base(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment,
            vehicles=[make_vehicle(position=(11.0, 77.0), max_trip_duration_hours=None)],
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        raws = objective.evaluate(solution).raw_map()
        # base -> pickup = 1 degree; last delivery (13,78) -> base (11,77) = 3 degrees.
        assert raws["empty_return_km"] == pytest.approx(3 * 111.195)

    def test_no_base_means_zero_empty_return(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        assert objective.evaluate(solution).raw_map()["empty_return_km"] == 0.0

    def test_detour_non_negative_and_zero_for_direct_trip(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        raws = objective.evaluate(solution).raw_map()
        # Single-shipment route: loaded distance == direct distance -> detour 0.
        assert raws["detour_km"] == pytest.approx(0.0, abs=1e-9)

    def test_estimated_profit_increases_when_shipment_is_pooled(self):
        first = make_shipment(
            "first",
            pickup=(12.0, 77.0),
            destination=(12.0, 77.2),
            quantity_kg="100",
            deadline_hours=24,
        )
        second = make_shipment(
            "second",
            pickup=(12.0, 77.0),
            destination=(12.0, 77.2),
            quantity_kg="100",
            deadline_hours=24,
        )
        vehicle = make_vehicle(
            capacity_kg="1000", position=None, max_trip_duration_hours=None
        )
        objective, _ = make_objective(first, second, vehicles=[vehicle])
        single = Solution(trips={"v1": make_assignment("v1", first)})
        pooled = Solution(
            trips={
                "v1": make_assignment(
                    "v1",
                    first,
                    second,
                    order=[
                        ("first", StopKind.pickup),
                        ("second", StopKind.pickup),
                        ("first", StopKind.delivery),
                        ("second", StopKind.delivery),
                    ],
                )
            }
        )
        single_profit = objective.evaluate(single).raw_map()["estimated_profit"]
        pooled_profit = objective.evaluate(pooled).raw_map()["estimated_profit"]
        assert pooled_profit > single_profit
        assert (
            objective.evaluate(pooled).contribution_map()["estimated_profit"] < 0
        )


class TestWeightingAndNormalization:
    def test_contribution_equals_weight_times_raw_over_scale(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        for component in objective.evaluate(solution).components:
            direction = -1.0 if component.name == "estimated_profit" else 1.0
            expected = direction * component.weight * component.raw / component.scale
            assert component.contribution == pytest.approx(expected)

    def test_total_is_sum_of_contributions(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        breakdown = objective.evaluate(solution)
        assert breakdown.total_energy == pytest.approx(
            sum(c.contribution for c in breakdown.components)
        )

    def test_higher_weight_raises_energy(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        base, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        heavy = EngineConfig(weights=ObjectiveWeights(distance_km=10.0))
        heavy_objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)], config=heavy
        )
        assert heavy_objective.evaluate(solution).total_energy > base.evaluate(solution).total_energy

    def test_doubling_scale_halves_contribution(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        config_a = EngineConfig(scales=NormalizationScales(distance_km=100.0))
        config_b = EngineConfig(scales=NormalizationScales(distance_km=200.0))
        obj_a, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)], config=config_a
        )
        obj_b, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)], config=config_b
        )
        a = obj_a.evaluate(solution).contribution_map()["distance_km"]
        b = obj_b.evaluate(solution).contribution_map()["distance_km"]
        assert a == pytest.approx(2 * b)

    def test_vehicle_fixed_cost_has_no_energy_weight(self):
        # "Number of vehicles used" is the energy component; fixed cost is
        # informational for cost allocation and must not double count.
        names = [name for name, _w, _s in ENERGY_COMPONENTS]
        assert "vehicle_fixed_cost" not in names
        assert "vehicle_count" in names


class TestDeterminismAndSafety:
    def test_deterministic_evaluation(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", shipment)})
        first = objective.evaluate(solution).total_energy
        second = objective.evaluate(solution).total_energy
        assert first == second

    def test_capacity_violation_is_not_an_energy_penalty(self):
        # The objective has NO capacity component: hard constraints live in the
        # oracle, never in energy. Evaluating a capacity-violating state must
        # not raise and must not contain any penalty-like component.
        s1 = make_shipment("s1", quantity_kg="900", deadline_hours=LONG_DEADLINE)
        s2 = make_shipment("s2", quantity_kg="900", deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        solution = Solution(trips={"v1": make_assignment("v1", s1, s2)})
        breakdown = objective.evaluate(solution)
        component_names = {c.name for c in breakdown.components}
        assert not any("capacity" in name or "constraint" in name for name in component_names)

    def test_breakdown_as_dict_roundtrip_shape(self):
        shipment = make_shipment(deadline_hours=LONG_DEADLINE)
        objective, _ = make_objective(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        data = objective.evaluate(Solution()).as_dict()
        assert "total_energy" in data and "components" in data
        assert all(
            {"name", "raw", "scale", "weight", "contribution"} == set(c) for c in data["components"]
        )
