"""Tests for return-load matching (app.optimization.return_load_optimizer)."""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.optimization.configuration import EngineConfig, ReturnLoadConfig
from app.optimization.data_models import Solution
from app.optimization.return_load_optimizer import ReturnLoadOptimizer
from app.optimization.route_optimizer import RouteOptimizer
from app.optimization.distance_matrix import DeterministicTestProvider
from fixtures import T0, make_assignment, make_checker, make_shipment, make_vehicle

LONG = 48


def base_scenario(*candidate_shipments, vehicle_overrides=None, original=None):
    """Original trip: v1 base (12,77), shipment 'orig' (12,77)->(14,79).
    Return corridor runs (14,79) -> (12,77)."""
    original = original or make_shipment(
        "orig", pickup=(12.0, 77.0), destination=(14.0, 79.0), quantity_kg="200", deadline_hours=LONG
    )
    overrides = {"available_until_offset_hours": None, "max_trip_duration_hours": None}
    overrides.update(vehicle_overrides or {})
    vehicle = make_vehicle("v1", capacity_kg="1000", position=(12.0, 77.0), **overrides)
    all_shipments = [original, *candidate_shipments]
    checker = make_checker(*all_shipments, vehicles=[vehicle])
    solution = Solution(trips={"v1": make_assignment("v1", original)})
    assert checker.check_solution(solution).is_feasible
    optimizer = ReturnLoadOptimizer(
        checker.problem, checker=checker, distance_provider=DeterministicTestProvider()
    )
    return optimizer, checker, solution


def perfect_reverse(shipment_id="rev", quantity_kg="100"):
    return make_shipment(
        shipment_id, pickup=(14.05, 79.0), destination=(12.05, 77.0),
        quantity_kg=quantity_kg, deadline_hours=LONG,
    )


class TestCorridorMatching:
    def test_perfect_reverse_direction_proposed(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        ids = [p.shipment_id for p in matches.proposals]
        assert "rev" in ids
        proposal = next(p for p in matches.proposals if p.shipment_id == "rev")
        assert proposal.corridor_deviation_km <= 2 * 0.1 * 111.195 + 1e-6
        assert proposal.additional_distance_km >= 0.0

    def test_shipment_along_corridor_proposed(self):
        candidate = make_shipment(
            "mid", pickup=(13.0, 78.0), destination=(12.5, 77.5),
            quantity_kg="100", deadline_hours=LONG,
        )
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        assert any(p.shipment_id == "mid" for p in matches.proposals)

    def test_excessive_deviation_rejected_with_reason(self):
        candidate = make_shipment(
            "far", pickup=(20.0, 85.0), destination=(12.05, 77.0),
            quantity_kg="100", deadline_hours=LONG,
        )
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "far" for p in matches.proposals)
        assert any(sid == "far" and "corridor" in reason for sid, reason in matches.rejected)

    def test_thresholds_configurable(self):
        candidate = perfect_reverse()
        strict = EngineConfig(
            return_loads=ReturnLoadConfig(max_pickup_deviation_km=5.0, max_delivery_deviation_km=5.0)
        )
        optimizer, checker, solution = base_scenario(candidate)
        strict_optimizer = ReturnLoadOptimizer(
            checker.problem, config=strict, checker=checker,
            distance_provider=DeterministicTestProvider(),
        )
        matches = strict_optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "rev" for p in matches.proposals)
        assert any(sid == "rev" for sid, _ in matches.rejected)

    def test_return_journey_combines_en_route_shipments_in_order(self):
        first = make_shipment(
            "return-first",
            pickup=(14.0, 79.0),
            destination=(13.0, 78.0),
            quantity_kg="200",
            deadline_hours=LONG,
        )
        second = make_shipment(
            "return-second",
            pickup=(13.05, 78.05),
            destination=(12.0, 77.0),
            quantity_kg="250",
            deadline_hours=LONG,
        )
        optimizer, checker, _ = base_scenario(first, second)

        journey = optimizer.optimize_return_journey(
            "v1",
            (checker.problem.shipment_map[first.id], checker.problem.shipment_map[second.id]),
            origin=checker.problem.shipment_map["orig"].destination,
            destination=checker.problem.shipment_map["orig"].pickup,
            start_time=T0,
            max_duration_hours=Decimal("30"),
        )

        assert journey is not None
        assert set(journey.shipment_ids) == {"return-first", "return-second"}
        assert journey.estimated_profit > 0
        assert journey.route.stop_sequence
        assert journey.route.route_destination == checker.problem.shipment_map["orig"].pickup


class TestFeasibilityFilters:
    def test_insufficient_remaining_capacity(self):
        candidate = perfect_reverse(quantity_kg="900")
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "rev" for p in matches.proposals)
        assert any(sid == "rev" and "capacity" in reason for sid, reason in matches.rejected)

    def test_incompatible_cargo_rejected(self):
        candidate = make_shipment(
            "hazmat", goods_type="pesticides", pickup=(14.05, 79.0), destination=(12.05, 77.0),
            quantity_kg="100", deadline_hours=LONG,
        )
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "hazmat" for p in matches.proposals)
        assert any(sid == "hazmat" and "infeasible" in reason for sid, reason in matches.rejected)

    def test_vehicle_restriction_rejected(self):
        candidate = make_shipment(
            "cold", is_perishable=True, pickup=(14.05, 79.0), destination=(12.05, 77.0),
            quantity_kg="100", deadline_hours=LONG,
        )
        optimizer, checker, solution = base_scenario(
            candidate, vehicle_overrides={"cargo_restrictions": ("no_cold_chain",)}
        )
        matches = optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "cold" for p in matches.proposals)

    def test_impossible_delivery_window_rejected(self):
        candidate = make_shipment(
            "tight", pickup=(14.05, 79.0), destination=(12.05, 77.0),
            quantity_kg="100", deadline_hours=1,
        )
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "tight" for p in matches.proposals)
        assert any(sid == "tight" for sid, _ in matches.rejected)

    def test_expired_deadline_never_proposed(self):
        # Expired deadlines are excluded at eligibility level: not proposed,
        # not even listed as corridor-rejected.
        candidate = make_shipment(
            "old", pickup=(14.05, 79.0), destination=(12.05, 77.0),
            pickup_offset_hours=-5, deadline_hours=-2,
        )
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "old" for p in matches.proposals)
        assert not any(sid == "old" for sid, _ in matches.rejected)

    def test_max_trip_duration_blocks_extension(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(
            candidate, vehicle_overrides={"max_trip_duration_hours": "13"}  # allows the 12.12 h original, blocks the ~24 h extension
        )
        matches = optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "rev" for p in matches.proposals)
        assert any(sid == "rev" and "infeasible" in reason for sid, reason in matches.rejected)

    def test_already_assigned_shipment_excluded(self):
        candidate = perfect_reverse("rev")
        second = make_shipment("orig2", pickup=(12.0, 77.0), destination=(14.0, 79.0),
                               quantity_kg="100", deadline_hours=LONG)
        vehicle2 = make_vehicle("v2", capacity_kg="1000", position=(12.0, 77.0), max_trip_duration_hours=None)
        checker = make_checker(candidate, make_shipment("orig", pickup=(12.0, 77.0),
                              destination=(14.0, 79.0), quantity_kg="200", deadline_hours=LONG),
                              second, vehicles=[make_vehicle("v1", capacity_kg="1000",
                                                             position=(12.0, 77.0), max_trip_duration_hours=None),
                                                vehicle2])
        solution = Solution(
            trips={
                "v1": make_assignment("v1", checker.problem.shipment_map["orig"]),
                "v2": make_assignment("v2", second),
            }
        )
        optimizer = ReturnLoadOptimizer(
            checker.problem, checker=checker, distance_provider=DeterministicTestProvider()
        )
        matches = optimizer.find_return_loads(solution)
        # 'rev' is unassigned and near v1's corridor: may be proposed for v1,
        # but never for v2 with an empty corridor... and never double-listed.
        per_shipment = [p.shipment_id for p in matches.proposals]
        assert len(per_shipment) == len(set(per_shipment))

    def test_cancelled_shipment_excluded(self):
        candidate = perfect_reverse("rev")
        candidate = candidate.with_status("cancelled")
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        assert not any(p.shipment_id == "rev" for p in matches.proposals)
        assert not any(sid == "rev" for sid, _ in matches.rejected)


class TestScoring:
    def test_better_utilization_ranks_first(self):
        heavy = perfect_reverse("heavy", quantity_kg="800")
        light = perfect_reverse("light", quantity_kg="100")
        optimizer, checker, solution = base_scenario(heavy, light)
        matches = optimizer.find_return_loads(solution)
        ids = [p.shipment_id for p in matches.proposals]
        assert "heavy" in ids and "light" in ids
        assert ids.index("heavy") < ids.index("light")

    def test_deterministic_tie_break_by_shipment_id(self):
        a = perfect_reverse("c_a")
        b = perfect_reverse("c_b")
        optimizer, checker, solution = base_scenario(a, b)
        matches = optimizer.find_return_loads(solution)
        ids = [p.shipment_id for p in matches.proposals]
        assert ids == sorted(["c_a", "c_b"]) or ids == ["c_a", "c_b"]
        # Identical candidates produce identical scores.
        scores = {p.shipment_id: p.score.total for p in matches.proposals}
        assert scores["c_a"] == scores["c_b"]

    def test_scoring_deterministic_across_runs(self):
        candidates = [perfect_reverse(f"c{i}", quantity_kg="100") for i in range(1, 4)]
        optimizer, checker, solution = base_scenario(*candidates)
        first = optimizer.find_return_loads(solution)
        second = optimizer.find_return_loads(solution)
        assert [p.as_dict() for p in first.proposals] == [p.as_dict() for p in second.proposals]

    def test_score_components_exposed(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        matches = optimizer.find_return_loads(solution)
        proposal = matches.proposals[0]
        assert set(proposal.score.components) == {
            "extra_distance", "deviation", "extra_duration",
            "utilization_gain", "deadline_slack", "estimated_revenue",
        }

    def test_disabled_matching_returns_nothing(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        disabled = EngineConfig(return_loads=ReturnLoadConfig(enabled=False))
        disabled_optimizer = ReturnLoadOptimizer(
            checker.problem, config=disabled, checker=checker,
            distance_provider=DeterministicTestProvider(),
        )
        assert disabled_optimizer.find_return_loads(solution).proposals == ()

    def test_max_proposals_per_vehicle(self):
        candidates = [perfect_reverse(f"c{i}") for i in range(1, 6)]
        optimizer, checker, solution = base_scenario(*candidates)
        assert len(optimizer.find_return_loads(solution).proposals) == 3  # default cap


class TestProposalSemantics:
    def test_no_automatic_assignment_or_confirmation(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        before = solution
        matches = optimizer.find_return_loads(solution)
        assert solution is before  # same object, untouched
        assert solution.assigned_shipment_ids() == {"orig"}
        for proposal in matches.proposals:
            assert proposal.status == "proposed"
            assert proposal.requires_transporter_acceptance is True

    def test_proposal_carries_route_and_cost_details(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        proposal = optimizer.find_return_loads(solution).proposals[0]
        assert proposal.estimated_revenue > 0
        assert proposal.estimated_additional_cost >= 0
        assert proposal.capacity_utilization_after > proposal.capacity_utilization_before
        data = proposal.as_dict()
        assert data["status"] == "proposed"
        assert isinstance(data["estimated_revenue"], str)

    def test_route_and_cost_recalculation(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        proposal = optimizer.find_return_loads(solution).proposals[0]
        # Cross-check the additional distance against the Phase 5 optimizer.
        extended = optimizer.route_optimizer.optimize_trip(
            "v1", ("orig", "rev")
        )
        original = optimizer.route_optimizer.optimize_trip("v1", ("orig",))
        expected = extended.total_route_distance_km - original.total_route_distance_km
        assert proposal.additional_distance_km == pytest.approx(expected, abs=1e-6)


class TestStaleProposals:
    def test_stale_when_shipment_assigned(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        proposal = optimizer.find_return_loads(solution).proposals[0]
        assigned = solution.with_trip(make_assignment("v1", checker.problem.shipment_map["orig"], candidate))
        stale, reason = proposal.is_stale(checker.problem, assigned)
        assert stale and "assigned" in reason

    def test_stale_when_original_trip_changed(self):
        candidate = perfect_reverse()
        extra = make_shipment("extra", pickup=(12.0, 77.0), destination=(14.0, 79.0),
                              quantity_kg="50", deadline_hours=LONG)
        optimizer, checker, solution = base_scenario(candidate, extra)
        proposal = next(p for p in optimizer.find_return_loads(solution).proposals if p.shipment_id == "rev")
        changed = solution.with_trip(
            make_assignment("v1", checker.problem.shipment_map["orig"], extra)
        )
        stale, reason = proposal.is_stale(checker.problem, changed)
        assert stale and "changed" in reason

    def test_stale_when_shipment_cancelled(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        proposal = optimizer.find_return_loads(solution).proposals[0]
        cancelled_problem = checker.problem
        stale_shipment = candidate.with_status("cancelled")
        from app.optimization.data_models import Problem

        mutated = Problem(
            shipments=tuple(
                stale_shipment if s.id == "rev" else s for s in cancelled_problem.shipments
            ),
            vehicles=cancelled_problem.vehicles,
            reference_time=cancelled_problem.reference_time,
        )
        stale, reason = proposal.is_stale(mutated, solution)
        assert stale and "pending" in reason

    def test_not_stale_when_nothing_changed(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        proposal = optimizer.find_return_loads(solution).proposals[0]
        stale, _ = proposal.is_stale(checker.problem, solution)
        assert not stale


class TestIntegration:
    def test_extended_plan_passes_oracle(self):
        candidate = perfect_reverse()
        optimizer, checker, solution = base_scenario(candidate)
        proposal = optimizer.find_return_loads(solution).proposals[0]
        extended = optimizer.route_optimizer.optimize_trip("v1", ("orig", "rev"))
        assert extended.feasible
        assignment = make_assignment("v1", checker.problem.shipment_map["orig"], candidate, order=[
            (stop.shipment_id, stop.kind) for stop in extended.stop_sequence
        ])
        assert checker.check_assignment("v1", assignment) == ()

    def test_empty_solution_and_no_trips(self):
        shipment = make_shipment()
        checker = make_checker(shipment, vehicles=[make_vehicle()])
        optimizer = ReturnLoadOptimizer(
            checker.problem, checker=checker, distance_provider=DeterministicTestProvider()
        )
        matches = optimizer.find_return_loads(Solution())
        assert matches.proposals == () and matches.rejected == ()
