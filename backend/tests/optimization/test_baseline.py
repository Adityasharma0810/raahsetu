"""Tests for the greedy baseline (app.optimization.baseline)."""

from __future__ import annotations

from datetime import timedelta

import pytest

from app.optimization.baseline import greedy_shipment_order, run_greedy_baseline
from app.optimization.data_models import Solution
from fixtures import T0, make_assignment, make_checker, make_shipment, make_vehicle


def run(*shipments, vehicles=()):
    checker = make_checker(*shipments, vehicles=list(vehicles))
    return run_greedy_baseline(checker.problem, checker=checker)


class TestEmptyInputs:
    def test_no_shipments(self):
        result = run(vehicles=[make_vehicle()])
        assert result.assigned_count == 0
        assert result.solution.trips == {}
        assert result.solution.unassigned == ()
        assert result.solution.unassigned_reasons == {}

    def test_no_vehicles(self):
        shipment = make_shipment()
        result = run(shipment)
        assert result.assigned_count == 0
        assert result.unassigned_count == 1
        assert "no vehicles" in result.unassigned_reasons["s1"]

    def test_completely_empty_problem(self):
        result = run()
        assert result.assigned_count == 0 and result.unassigned_count == 0


class TestSingleShipment:
    def test_one_shipment_one_vehicle(self):
        result = run(make_shipment(), vehicles=[make_vehicle()])
        assert result.assigned_count == 1
        assert result.solution.trips["v1"].shipment_ids == ("s1",)

    def test_one_shipment_no_feasible_vehicle(self):
        # Deadline impossible: 2-degree travel needs ~6.06h, deadline 2h.
        result = run(make_shipment(deadline_hours=2), vehicles=[make_vehicle(position=None)])
        assert result.assigned_count == 0
        assert "deadline" in result.unassigned_reasons["s1"].lower()


class TestVehicleSelection:
    def test_nearest_vehicle_chosen(self):
        shipment = make_shipment(deadline_hours=48)
        far = make_vehicle("v_far", position=(20.0, 80.0), max_trip_duration_hours=None)
        near = make_vehicle("v_near", position=(12.0, 77.0), max_trip_duration_hours=None)
        result = run(shipment, vehicles=[far, near])
        # The near vehicle starts at the pickup point -> less added distance.
        assert set(result.solution.trips) == {"v_near"}

    def test_multiple_vehicles_split_load(self):
        s1 = make_shipment("s1", quantity_kg="700", deadline_hours=48)
        s2 = make_shipment("s2", quantity_kg="700", deadline_hours=48)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        result = run(s1, s2, vehicles=[v1, v2])
        assert result.assigned_count == 2
        assert len(result.solution.trips) == 2  # no vehicle can carry both


class TestSharedRoutes:
    def test_compatible_shipments_share_vehicle(self):
        # Same corridor, small quantities, one vehicle: sharing beats a new trip.
        s1 = make_shipment("s1", quantity_kg="100", deadline_hours=48)
        s2 = make_shipment("s2", quantity_kg="100", deadline_hours=48)
        result = run(s1, s2, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.assigned_count == 2
        assert len(result.solution.trips) == 1
        assert result.solution.trips["v1"].shipment_ids == ("s1", "s2")

    def test_vehicle_never_holds_two_trips(self):
        # Even when a second trip would be "cheaper", one vehicle = one trip.
        s1 = make_shipment("s1", quantity_kg="900", deadline_hours=48)
        s2 = make_shipment("s2", quantity_kg="900", deadline_hours=48)
        result = run(s1, s2, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.assigned_count == 1
        assert len(result.solution.trips) == 1


class TestCompatibilityAndCapacity:
    def test_incompatible_cargo_unassigned_with_one_vehicle(self):
        pesticides = make_shipment("s1", goods_type="pesticides", deadline_hours=48)
        vegetables = make_shipment("s2", goods_type="vegetables", deadline_hours=48)
        result = run(pesticides, vegetables, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.assigned_count == 1
        unassigned_id = result.solution.unassigned[0]
        assert "mix" in result.unassigned_reasons[unassigned_id].lower()

    def test_incompatible_cargo_split_across_vehicles(self):
        pesticides = make_shipment("s1", goods_type="pesticides", deadline_hours=48)
        vegetables = make_shipment("s2", goods_type="vegetables", deadline_hours=48)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        result = run(pesticides, vegetables, vehicles=[v1, v2])
        assert result.assigned_count == 2
        assert len(result.solution.trips) == 2

    def test_vehicle_restriction_leaves_unassigned(self):
        perishable = make_shipment("s1", is_perishable=True, deadline_hours=48)
        vehicle = make_vehicle(cargo_restrictions=("no_cold_chain",), max_trip_duration_hours=None)
        result = run(perishable, vehicles=[vehicle])
        assert result.assigned_count == 0
        assert "no_cold_chain" in result.unassigned_reasons["s1"]

    def test_oversized_shipment_unassigned(self):
        shipment = make_shipment(quantity_kg="5000", deadline_hours=48)
        result = run(shipment, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.assigned_count == 0
        assert "capacity" in result.unassigned_reasons["s1"].lower()

    def test_cumulative_capacity_respected(self):
        s1 = make_shipment("s1", quantity_kg="700", deadline_hours=48)
        s2 = make_shipment("s2", quantity_kg="700", deadline_hours=48)
        result = run(s1, s2, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert result.assigned_count == 1
        assert "eligible vehicle" in result.unassigned_reasons["s2"]


class TestStatusesAndWindows:
    def test_cancelled_shipment_never_assigned(self):
        cancelled = make_shipment("s1", status="cancelled", deadline_hours=48)
        result = run(cancelled, vehicles=[make_vehicle(max_trip_duration_hours=None)])
        assert result.assigned_count == 0
        assert "cancelled" in result.unassigned_reasons["s1"]

    def test_unavailable_vehicle_only(self):
        result = run(
            make_shipment(deadline_hours=48),
            vehicles=[make_vehicle(status="maintenance", max_trip_duration_hours=None)],
        )
        assert result.assigned_count == 0
        assert "maintenance" in result.unassigned_reasons["s1"]

    def test_vehicle_window_too_late(self):
        # Vehicle only free 30h from now; 24h deadline cannot be met.
        shipment = make_shipment(deadline_hours=24)
        vehicle = make_vehicle(available_from_offset_hours=30, available_until_offset_hours=None, max_trip_duration_hours=None)
        result = run(shipment, vehicles=[vehicle])
        assert result.assigned_count == 0
        assert "availability window" in result.unassigned_reasons["s1"]


class TestDeterminism:
    def test_same_input_same_result(self):
        shipments = [make_shipment(f"s{i}", deadline_hours=48, quantity_kg="100") for i in range(1, 6)]
        vehicles = [make_vehicle(f"v{i}", capacity_kg="1000", max_trip_duration_hours=None) for i in range(1, 4)]
        first = run(*shipments, vehicles=vehicles)
        second = run(*shipments, vehicles=vehicles)
        assert first.solution == second.solution
        assert first.unassigned_reasons == second.unassigned_reasons

    def test_input_order_does_not_matter(self):
        a = [make_shipment(f"s{i}", deadline_hours=48, quantity_kg="100") for i in range(1, 5)]
        vehicles = [make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)]
        forward = run(*a, vehicles=vehicles)
        backward = run(*reversed(a), vehicles=vehicles)
        assert forward.solution == backward.solution

    def test_edd_ordering(self):
        early = make_shipment("early", deadline_hours=10)
        late = make_shipment("late", deadline_hours=40)
        order = greedy_shipment_order(make_checker(late, early, vehicles=[]).problem)
        assert [s.id for s in order] == ["early", "late"]

    def test_heavy_tiebreak(self):
        heavy = make_shipment("heavy", quantity_kg="900", deadline_hours=48)
        light = make_shipment("light", quantity_kg="100", deadline_hours=48)
        order = greedy_shipment_order(make_checker(light, heavy, vehicles=[]).problem)
        assert [s.id for s in order] == ["heavy", "light"]


class TestOracleValidation:
    def test_every_result_passes_the_oracle(self):
        shipments = [
            make_shipment("s1", deadline_hours=48, quantity_kg="300"),
            make_shipment("s2", goods_type="grains", deadline_hours=48, quantity_kg="300"),
            make_shipment("s3", goods_type="pesticides", deadline_hours=48, quantity_kg="300"),
        ]
        vehicles = [
            make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None),
            make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None),
        ]
        result = run(*shipments, vehicles=vehicles)
        checker = make_checker(*shipments, vehicles=vehicles)
        assert checker.check_solution(result.solution).is_feasible
        # Every unassigned shipment carries a reason.
        for shipment_id in result.solution.unassigned:
            assert result.unassigned_reasons.get(shipment_id)

    def test_baseline_is_not_the_qisa_optimizer(self):
        # Documented separation: baseline exposes no annealing API.
        import app.optimization.baseline as baseline_module

        assert not hasattr(baseline_module, "anneal")
        assert not hasattr(baseline_module, "simulate_annealing")
