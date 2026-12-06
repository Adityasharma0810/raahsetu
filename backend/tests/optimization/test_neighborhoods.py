"""Tests for the seven QISA neighborhood operators."""

from __future__ import annotations

import random

import pytest

from app.optimization.neighborhoods import (
    OPERATOR_NAMES,
    MoveContext,
    op_insert_unassigned,
    op_merge,
    op_remove,
    op_relocate,
    op_resequence,
    op_split,
    op_swap,
    random_move,
)
from app.optimization.data_models import Solution, StopKind
from fixtures import make_assignment, make_checker, make_shipment, make_vehicle

LONG = 48


def ctx_for(*shipments, vehicles=(), solution=None, seed=42):
    checker = make_checker(*shipments, vehicles=list(vehicles))
    if solution is None:
        from app.optimization.initial_solution import build_initial_solution

        solution = build_initial_solution(checker.problem, checker=checker, seed=seed).solution
    return MoveContext(
        problem=checker.problem,
        checker=checker,
        rng=random.Random(seed),
        current=solution,
    )


def two_trip_solution(*shipments, vehicles=()):
    """Build a feasible two-trip solution manually."""
    checker = make_checker(*shipments, vehicles=list(vehicles))
    solution = Solution()
    for vehicle, shipment in zip(sorted(v.id for v in vehicles), shipments):
        solution = solution.with_trip(make_assignment(vehicle, shipment))
    return solution, checker


class TestRelocate:
    def test_moves_shipment_between_trips(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        checker = make_checker(s1, s2, vehicles=[v1, v2])
        solution = Solution(
            trips={"v1": make_assignment("v1", s1), "v2": make_assignment("v2", s2)}
        )
        ctx = ctx_for(s1, s2, vehicles=[v1, v2], solution=solution)
        result = op_relocate(ctx)
        if result is not None:
            candidate, name = result
            assert name == "relocate"
            assert checker.check_solution(candidate).is_feasible

    def test_needs_a_second_vehicle(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        ctx = ctx_for(s1, vehicles=[make_vehicle("v1", max_trip_duration_hours=None)])
        assert op_relocate(ctx) is None


class TestSwap:
    def test_swaps_shipments_between_trips(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        checker = make_checker(s1, s2, vehicles=[v1, v2])
        solution = Solution(
            trips={"v1": make_assignment("v1", s1), "v2": make_assignment("v2", s2)}
        )
        ctx = ctx_for(s1, s2, vehicles=[v1, v2], solution=solution)
        result = op_swap(ctx)
        assert result is not None  # symmetric shipments: always feasible here
        candidate, name = result
        assert name == "swap"
        assert checker.check_solution(candidate).is_feasible
        trips = candidate.trips
        assert trips["v1"].shipment_ids == ("s2",)
        assert trips["v2"].shipment_ids == ("s1",)

    def test_needs_two_trips(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        ctx = ctx_for(s1, vehicles=[make_vehicle("v1", max_trip_duration_hours=None)])
        assert op_swap(ctx) is None


class TestMerge:
    def test_merges_two_trips_into_one(self):
        s1 = make_shipment("s1", quantity_kg="100", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", deadline_hours=LONG)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        checker = make_checker(s1, s2, vehicles=[v1, v2])
        solution = Solution(
            trips={"v1": make_assignment("v1", s1), "v2": make_assignment("v2", s2)}
        )
        ctx = ctx_for(s1, s2, vehicles=[v1, v2], solution=solution)
        result = op_merge(ctx)
        assert result is not None
        candidate, name = result
        assert name == "merge"
        assert checker.check_solution(candidate).is_feasible
        assert len(candidate.trips) == 1
        merged = next(iter(candidate.trips.values()))
        assert set(merged.shipment_ids) == {"s1", "s2"}

    def test_merge_blocked_by_capacity(self):
        s1 = make_shipment("s1", quantity_kg="700", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="700", deadline_hours=LONG)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        checker = make_checker(s1, s2, vehicles=[v1, v2])
        solution = Solution(
            trips={"v1": make_assignment("v1", s1), "v2": make_assignment("v2", s2)}
        )
        ctx = ctx_for(s1, s2, vehicles=[v1, v2], solution=solution)
        assert op_merge(ctx) is None


class TestSplit:
    def test_splits_trip_in_two(self):
        s1 = make_shipment("s1", quantity_kg="100", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", deadline_hours=LONG)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        checker = make_checker(s1, s2, vehicles=[v1, v2])
        solution = Solution(trips={"v1": make_assignment("v1", s1, s2)})
        ctx = ctx_for(s1, s2, vehicles=[v1, v2], solution=solution)
        result = op_split(ctx)
        assert result is not None
        candidate, name = result
        assert name == "split"
        assert checker.check_solution(candidate).is_feasible
        assert len(candidate.trips) == 2

    def test_needs_a_free_vehicle(self):
        s1 = make_shipment("s1", quantity_kg="100", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="100", deadline_hours=LONG)
        solution = Solution(trips={"v1": make_assignment("v1", s1, s2)})
        ctx = ctx_for(s1, s2, vehicles=[make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)], solution=solution)
        assert op_split(ctx) is None


class TestInsertUnassigned:
    def test_inserts_unassigned_shipment(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        vehicle = make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)
        solution = Solution(trips={"v1": make_assignment("v1", s1)}, unassigned=("s2",))
        ctx = ctx_for(s1, s2, vehicles=[vehicle], solution=solution)
        result = op_insert_unassigned(ctx)
        assert result is not None
        candidate, name = result
        assert name == "insert_unassigned"
        assert "s2" in candidate.assigned_shipment_ids()
        assert candidate.unassigned == ()

    def test_no_unassigned_means_no_move(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        solution = Solution(trips={"v1": make_assignment("v1", s1)})
        ctx = ctx_for(s1, vehicles=[make_vehicle(max_trip_duration_hours=None)], solution=solution)
        assert op_insert_unassigned(ctx) is None


class TestRemove:
    def test_removes_shipment_to_unassigned(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        vehicle = make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)
        solution = Solution(trips={"v1": make_assignment("v1", s1, s2)})
        ctx = ctx_for(s1, s2, vehicles=[vehicle], solution=solution)
        result = op_remove(ctx)
        assert result is not None
        candidate, name = result
        assert name == "remove"
        assert len(candidate.unassigned) == 1
        assert len(candidate.assigned_shipment_ids()) == 1

    def test_removing_last_shipment_drops_trip(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        solution = Solution(trips={"v1": make_assignment("v1", s1)})
        ctx = ctx_for(s1, vehicles=[make_vehicle(max_trip_duration_hours=None)], solution=solution)
        result = op_remove(ctx)
        assert result is not None
        candidate, _ = result
        assert candidate.trips == {}
        assert candidate.unassigned == ("s1",)


class TestResequence:
    def test_changes_order_keeps_assignment(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        vehicle = make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)
        solution = Solution(trips={"v1": make_assignment("v1", s1, s2)})
        ctx = ctx_for(s1, s2, vehicles=[vehicle], solution=solution)
        result = op_resequence(ctx)
        assert result is not None
        candidate, name = result
        assert name == "resequence"
        assert set(candidate.assigned_shipment_ids()) == {"s1", "s2"}
        stops = candidate.trips["v1"].stop_sequence
        # Precedence preserved: every delivery after its pickup.
        seen: set[str] = set()
        for stop in stops:
            if stop.kind is StopKind.pickup:
                seen.add(stop.shipment_id)
            else:
                assert stop.shipment_id in seen

    def test_single_shipment_trip_not_resequenced(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        solution = Solution(trips={"v1": make_assignment("v1", s1)})
        ctx = ctx_for(s1, vehicles=[make_vehicle(max_trip_duration_hours=None)], solution=solution)
        assert op_resequence(ctx) is None


class TestRandomMove:
    def test_all_seven_operators_registered(self):
        assert len(OPERATOR_NAMES) == 7
        assert len(set(OPERATOR_NAMES)) == 7

    def test_random_move_returns_feasible_candidates_or_none(self):
        s1 = make_shipment("s1", deadline_hours=LONG, quantity_kg="100")
        s2 = make_shipment("s2", deadline_hours=LONG, quantity_kg="100")
        s3 = make_shipment("s3", goods_type="grains", deadline_hours=LONG, quantity_kg="100")
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        checker = make_checker(s1, s2, s3, vehicles=[v1, v2])
        solution = Solution(
            trips={"v1": make_assignment("v1", s1, s2)}, unassigned=("s3",)
        )
        ctx = MoveContext(
            problem=checker.problem, checker=checker, rng=random.Random(7), current=solution
        )
        proposals = 0
        for _ in range(50):
            drawn = random_move(ctx)
            if drawn is not None:
                candidate, name = drawn
                assert name in OPERATOR_NAMES
                assert checker.check_solution(candidate).is_feasible
                proposals += 1
        assert proposals > 0
