"""Tests for the QISA initial-solution constructor (app.optimization.initial_solution)."""

from __future__ import annotations

from datetime import timedelta

import pytest

from app.optimization.initial_solution import build_initial_solution, initial_solution_shipment_order
from app.optimization.route_optimizer import RouteOptimizer
from fixtures import T0, make_checker, make_shipment, make_vehicle


def run(*shipments, vehicles=(), seed=None):
    checker = make_checker(*shipments, vehicles=list(vehicles))
    return build_initial_solution(checker.problem, checker=checker, seed=seed)


class TestPriorityOrdering:
    def test_urgent_first(self):
        normal = make_shipment("normal", deadline_hours=10)
        urgent = make_shipment("urgent", urgency="urgent", deadline_hours=10)
        order = initial_solution_shipment_order(make_checker(normal, urgent, vehicles=[]).problem)
        assert [s.id for s in order] == ["urgent", "normal"]

    def test_tight_deadline_next(self):
        tight = make_shipment("tight", deadline_hours=8)
        loose = make_shipment("loose", deadline_hours=40)
        order = initial_solution_shipment_order(make_checker(loose, tight, vehicles=[]).problem)
        assert [s.id for s in order] == ["tight", "loose"]

    def test_least_slack_breaks_same_deadline(self):
        tight_window = make_shipment("tight", deadline_hours=8)  # slack 8h
        loose_window = make_shipment(
            "loose", pickup_offset_hours=4, deadline_hours=8
        )  # slack 4h, same deadline
        order = initial_solution_shipment_order(
            make_checker(loose_window, tight_window, vehicles=[]).problem
        )
        assert [s.id for s in order] == ["loose", "tight"]


class TestUrgentPrioritization:
    def test_urgent_wins_scarce_capacity(self):
        # One vehicle, one shipment fits: the urgent one must be the one assigned.
        urgent = make_shipment("urgent", quantity_kg="900", urgency="urgent", deadline_hours=48)
        normal = make_shipment("normal", quantity_kg="900", deadline_hours=48)
        result = run(urgent, normal, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.assigned_count == 1
        assert result.solution.trips["v1"].shipment_ids == ("urgent",)
        assert result.solution.unassigned == ("normal",)

    def test_urgent_and_normal_both_fit(self):
        urgent = make_shipment("urgent", quantity_kg="100", urgency="urgent", deadline_hours=48)
        normal = make_shipment("normal", quantity_kg="100", deadline_hours=48)
        result = run(urgent, normal, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.assigned_count == 2


class TestFeasibility:
    def test_intermediate_pickup_is_inserted_on_a_to_b_route(self):
        main_load = make_shipment(
            "main",
            pickup=(12.0, 77.0),
            destination=(12.0, 77.4),
            goods_type="grains",
            quantity_kg="500",
            deadline_hours=12,
        )
        intermediate_load = make_shipment(
            "intermediate",
            pickup=(12.0, 77.2),
            destination=(12.0, 77.4),
            goods_type="fruits",
            quantity_kg="300",
            deadline_hours=12,
        )
        vehicle = make_vehicle(
            capacity_kg="1000",
            position=(12.0, 77.0),
            route_destination=(12.0, 77.4),
            available_until_offset_hours=4.2,
            max_trip_duration_hours="2.2",
        )
        checker = make_checker(main_load, intermediate_load, vehicles=[vehicle])

        result = build_initial_solution(checker.problem, checker=checker)

        assert result.assigned_count == 2
        assert len(result.solution.trips) == 1
        plan = RouteOptimizer(checker.problem, checker=checker).optimize_trip(
            vehicle.id, ("main", "intermediate")
        )
        assert plan.feasible
        assert plan.total_duration_hours > 2.2
        assert plan.total_duration_hours <= 2.7
        first_delivery = next(
            index
            for index, stop in enumerate(plan.stop_sequence)
            if stop.kind.value == "delivery"
        )
        main_pickup = next(
            index
            for index, stop in enumerate(plan.stop_sequence)
            if stop.shipment_id == "main" and stop.kind.value == "pickup"
        )
        intermediate_pickup = next(
            index
            for index, stop in enumerate(plan.stop_sequence)
            if stop.shipment_id == "intermediate" and stop.kind.value == "pickup"
        )
        assert main_pickup < intermediate_pickup < first_delivery

    def test_trip_accepts_at_most_three_en_route_stops(self):
        main_load = make_shipment(
            "a-main",
            pickup=(12.0, 77.0),
            destination=(12.0, 77.4),
            goods_type="grains",
            quantity_kg="100",
            deadline_hours=12,
        )
        intermediate_loads = [
            make_shipment(
                f"b-{index}",
                pickup=(12.0, 77.0 + index * 0.07),
                destination=(12.0, 77.4),
                goods_type="fruits",
                quantity_kg="100",
                deadline_hours=12,
            )
            for index in range(1, 5)
        ]
        vehicle = make_vehicle(
            capacity_kg="1000",
            position=(12.0, 77.0),
            available_until_offset_hours=4.2,
            max_trip_duration_hours="2.2",
        )

        result = run(
            main_load,
            *intermediate_loads,
            vehicles=[vehicle],
        )

        assert result.assigned_count == 4
        assert result.unassigned_count == 1
        assert len(result.solution.trips) == 1

    def test_colocated_milk_and_flower_loads_share_a_single_route(self):
        shipments = [
            make_shipment(
                "milk",
                pickup=(12.0, 77.0),
                destination=(12.0, 77.2),
                goods_type="milk",
                quantity_kg="150",
                deadline_hours=8,
                is_perishable=True,
            ),
            make_shipment(
                "marigold",
                pickup=(12.0, 77.0),
                destination=(12.0, 77.2),
                goods_type="marigold",
                quantity_kg="150",
                deadline_hours=8,
            ),
            make_shipment(
                "roses",
                pickup=(12.0, 77.0),
                destination=(12.0, 77.2),
                goods_type="roses",
                quantity_kg="150",
                deadline_hours=8,
            ),
        ]
        vehicle = make_vehicle(
            capacity_kg="5000",
            position=(12.0, 77.0),
            available_until_offset_hours=3,
            max_trip_duration_hours="1.75",
        )
        checker = make_checker(*shipments, vehicles=[vehicle])

        result = build_initial_solution(checker.problem, checker=checker)

        assert result.assigned_count == 3
        assert len(result.solution.trips) == 1
        plan = RouteOptimizer(checker.problem, checker=checker).optimize_trip(
            vehicle.id, tuple(shipment.id for shipment in shipments)
        )
        assert plan.feasible
        assert plan.service_duration_hours == pytest.approx(1.0)
        assert plan.total_duration_hours <= 1.75

    def test_impossible_shipment_left_unassigned_with_reason(self):
        shipment = make_shipment(deadline_hours=1)  # unreachable
        result = run(shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)])
        assert result.assigned_count == 0
        assert "deadline" in result.unassigned_reasons["s1"].lower()

    def test_no_vehicles(self):
        result = run(make_shipment())
        assert result.unassigned_count == 1
        assert "no vehicles" in result.unassigned_reasons["s1"]

    def test_all_shipments_unassigned_get_reasons(self):
        shipments = [
            make_shipment("s1", quantity_kg="5000", deadline_hours=48),
            make_shipment("s2", status="cancelled", deadline_hours=48),
        ]
        result = run(*shipments, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.assigned_count == 0
        for shipment_id in ("s1", "s2"):
            assert result.unassigned_reasons.get(shipment_id)

    def test_empty_problem(self):
        result = run(vehicles=[make_vehicle()])
        assert result.assigned_count == 0 and result.unassigned_count == 0

    def test_incompatible_cargo_separated_or_unassigned(self):
        pesticides = make_shipment("s1", goods_type="pesticides", deadline_hours=48)
        vegetables = make_shipment("s2", goods_type="vegetables", deadline_hours=48)
        single = run(pesticides, vegetables, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert single.assigned_count == 1
        pair = run(
            pesticides, vegetables,
            vehicles=[make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None),
                       make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)],
        )
        assert pair.assigned_count == 2

    def test_vehicle_availability_respected(self):
        shipment = make_shipment(deadline_hours=24)
        result = run(
            shipment,
            vehicles=[make_vehicle(status="on_trip", max_trip_duration_hours=None)],
        )
        assert result.assigned_count == 0


class TestDeterminism:
    def test_same_seed_same_result(self):
        shipments = [make_shipment(f"s{i}", deadline_hours=48, quantity_kg="100") for i in range(1, 6)]
        vehicles = [make_vehicle(f"v{i}", capacity_kg="1000", max_trip_duration_hours=None) for i in range(1, 4)]
        first = run(*shipments, vehicles=vehicles, seed=7)
        second = run(*shipments, vehicles=vehicles, seed=7)
        assert first.solution == second.solution

    def test_none_seed_also_deterministic(self):
        shipments = [make_shipment(f"s{i}", deadline_hours=48, quantity_kg="100") for i in range(1, 6)]
        vehicles = [make_vehicle(f"v{i}", capacity_kg="1000", max_trip_duration_hours=None) for i in range(1, 4)]
        first = run(*shipments, vehicles=vehicles)
        second = run(*shipments, vehicles=vehicles)
        assert first.solution == second.solution

    def test_unassigned_pool_ready_for_qisa_operators(self):
        # The unassigned set must be a clean tuple the SA insert operator can use.
        big = make_shipment("big", quantity_kg="5000", deadline_hours=48)
        small = make_shipment("small", deadline_hours=48)
        result = run(big, small, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.solution.unassigned == ("big",)
        assert result.solution.assigned_shipment_ids() == {"small"}
        assert set(result.solution.unassigned_reasons) == {"big"}


class TestOracleValidation:
    def test_initial_solution_passes_oracle(self):
        shipments = [
            make_shipment("s1", deadline_hours=48, quantity_kg="300"),
            make_shipment("s2", goods_type="grains", urgency="urgent", deadline_hours=48, quantity_kg="300"),
            make_shipment("s3", goods_type="pesticides", deadline_hours=48, quantity_kg="300"),
        ]
        vehicles = [
            make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None),
            make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None),
        ]
        result = run(*shipments, vehicles=vehicles)
        checker = make_checker(*shipments, vehicles=vehicles)
        assert checker.check_solution(result.solution).is_feasible

    def test_seed_variation_stays_feasible(self):
        shipments = [make_shipment(f"s{i}", deadline_hours=48, quantity_kg="100") for i in range(1, 6)]
        vehicles = [make_vehicle(f"v{i}", capacity_kg="1000", max_trip_duration_hours=None) for i in range(1, 4)]
        for seed in (1, 2, 3, 99):
            result = run(*shipments, vehicles=vehicles, seed=seed)
            checker = make_checker(*shipments, vehicles=vehicles)
            assert checker.check_solution(result.solution).is_feasible
