"""Constraint oracle tests: structure, availability, status, duplicates, cargo."""

from __future__ import annotations

import pytest

from app.optimization.constraints import (
    CONSTRAINT_CARGO_PAIR,
    CONSTRAINT_EMPTY_TRIP,
    CONSTRAINT_UNASSIGNABLE_STATUS,
    CONSTRAINT_UNKNOWN_REFERENCE,
    CONSTRAINT_VEHICLE_PREFERENCE,
    CONSTRAINT_VEHICLE_RESTRICTION,
    CONSTRAINT_VEHICLE_UNAVAILABLE,
    ConstraintResult,
)
from app.optimization.data_models import Solution, StopKind
from fixtures import make_assignment, make_checker, make_shipment, make_vehicle


class TestVehicleAvailability:
    def test_available_vehicle_ok(self):
        shipment = make_shipment()
        vehicle = make_vehicle()
        checker = make_checker(shipment, vehicles=[vehicle])
        assert checker.check_assignment("v1", make_assignment("v1", shipment)) == ()

    @pytest.mark.parametrize("status", ["unavailable", "on_trip", "maintenance"])
    def test_unavailable_vehicle_rejected(self, status):
        shipment = make_shipment()
        vehicle = make_vehicle(status=status)
        checker = make_checker(shipment, vehicles=[vehicle])
        violations = checker.check_assignment("v1", make_assignment("v1", shipment))
        assert any(v.constraint == CONSTRAINT_VEHICLE_UNAVAILABLE for v in violations)


class TestEligibility:
    def test_pending_shipment_assignable(self):
        checker = make_checker(make_shipment())
        assert checker.check_shipment_eligibility(make_shipment()) == ()

    @pytest.mark.parametrize(
        "status",
        ["proposed", "booked", "in_transit", "delivered", "cancelled"],
    )
    def test_non_pending_shipments_rejected(self, status):
        shipment = make_shipment(status=status)
        checker = make_checker(shipment)
        violations = checker.check_shipment_eligibility(shipment)
        assert any(v.constraint == CONSTRAINT_UNASSIGNABLE_STATUS for v in violations)

    def test_cancelled_shipment_not_assigned_via_solution(self):
        cancelled = make_shipment("s1", status="cancelled")
        checker = make_checker(cancelled, vehicles=[make_vehicle()])
        solution = Solution(trips={"v1": make_assignment("v1", cancelled)})
        result = checker.check_solution(solution)
        assert not result.is_feasible
        assert any(v.constraint == CONSTRAINT_UNASSIGNABLE_STATUS for v in result.violations)


class TestUnknownReferences:
    def test_unknown_shipment_in_assignment(self):
        checker = make_checker(make_shipment("s1"), vehicles=[make_vehicle()])
        bogus = make_assignment("v1", make_shipment("s2"))  # s2 not in the problem
        violations = checker.check_assignment("v1", bogus)
        assert any(v.constraint == CONSTRAINT_UNKNOWN_REFERENCE for v in violations)

    def test_unknown_vehicle_in_solution(self):
        checker = make_checker(make_shipment(), vehicles=[make_vehicle()])
        solution = Solution(trips={"ghost": make_assignment("ghost", make_shipment())})
        result = checker.check_solution(solution)
        assert any(v.constraint == CONSTRAINT_UNKNOWN_REFERENCE for v in result.violations)

    def test_unknown_unassigned_reference(self):
        checker = make_checker(make_shipment(), vehicles=[make_vehicle()])
        solution = Solution(unassigned=("nope",))
        result = checker.check_solution(solution)
        assert any(v.constraint == CONSTRAINT_UNKNOWN_REFERENCE for v in result.violations)


class TestDuplicates:
    def test_shipment_in_two_trips_rejected(self):
        shipment = make_shipment()
        checker = make_checker(shipment, vehicles=[make_vehicle("v1"), make_vehicle("v2")])
        # Solution's constructor refuses duplicates; bypass it to exercise the
        # oracle's own defensive duplicate detection.
        solution = Solution.__new__(Solution)
        solution.trips = {
            "v1": make_assignment("v1", shipment),
            "v2": make_assignment("v2", shipment),
        }
        solution.unassigned = ()
        solution.unassigned_reasons = {}
        result = checker.check_solution(solution)
        assert any(v.constraint == "duplicate_assignment" for v in result.violations)

    def test_assigned_and_unassigned_rejected(self):
        shipment = make_shipment()
        checker = make_checker(shipment, vehicles=[make_vehicle()])
        # The Solution constructor refuses this state; build one bypassing it to
        # exercise the oracle's own defensive re-check.
        solution = Solution.__new__(Solution)
        solution.trips = {"v1": make_assignment("v1", shipment)}
        solution.unassigned = ("s1",)
        solution.unassigned_reasons = {}
        result = checker.check_solution(solution)
        assert not result.is_feasible
        assert any(v.constraint == "state_inconsistent" for v in result.violations)


class TestCargoCompatibility:
    def test_incompatible_pair_rejected(self):
        pesticides = make_shipment("s1", goods_type="pesticides")
        vegetables = make_shipment("s2", goods_type="vegetables")
        checker = make_checker(pesticides, vegetables, vehicles=[make_vehicle(capacity_kg="2000")])
        violations = checker.check_assignment(
            "v1", make_assignment("v1", pesticides, vegetables)
        )
        assert any(v.constraint == CONSTRAINT_CARGO_PAIR for v in violations)

    def test_compatible_pair_allowed(self):
        grains = make_shipment("s1", goods_type="grains", quantity_kg="500", deadline_hours=48)
        cotton = make_shipment("s2", goods_type="cotton", quantity_kg="500", deadline_hours=48)
        checker = make_checker(grains, cotton, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert checker.check_assignment("v1", make_assignment("v1", grains, cotton)) == ()

    def test_vehicle_restriction_rejected(self):
        perishable = make_shipment("s1", is_perishable=True)
        vehicle = make_vehicle(cargo_restrictions=("no_cold_chain",))
        checker = make_checker(perishable, vehicles=[vehicle])
        violations = checker.check_assignment("v1", make_assignment("v1", perishable))
        assert any(v.constraint == CONSTRAINT_VEHICLE_RESTRICTION for v in violations)

    def test_vehicle_preference_mismatch_rejected(self):
        shipment = make_shipment(vehicle_preference="refrigerated")
        checker = make_checker(shipment, vehicles=[make_vehicle(vehicle_type="truck")])
        violations = checker.check_assignment("v1", make_assignment("v1", shipment))
        assert any(v.constraint == CONSTRAINT_VEHICLE_PREFERENCE for v in violations)

    def test_vehicle_preference_match_allowed(self):
        shipment = make_shipment(vehicle_preference="truck")
        checker = make_checker(shipment, vehicles=[make_vehicle(vehicle_type="truck")])
        assert checker.check_assignment("v1", make_assignment("v1", shipment)) == ()


class TestStructural:
    def test_empty_trip_rejected(self):
        checker = make_checker(make_shipment(), vehicles=[make_vehicle()])
        violations = checker.check_assignment("v1", make_assignment("v1"))
        assert any(v.constraint == CONSTRAINT_EMPTY_TRIP for v in violations)

    def test_stop_location_mismatch_rejected(self):
        from app.optimization.data_models import GeoPoint, RouteStop, VehicleAssignment

        shipment = make_shipment()
        bogus_stop = RouteStop(
            shipment.id, StopKind.pickup, GeoPoint(50.0, 50.0), "elsewhere"
        )
        delivery = RouteStop(shipment.id, StopKind.delivery, shipment.destination, "d")
        assignment = VehicleAssignment("v1", (shipment.id,), (bogus_stop, delivery))
        checker = make_checker(shipment, vehicles=[make_vehicle()])
        violations = checker.check_assignment("v1", assignment)
        assert any(v.constraint == "stop_location_mismatch" for v in violations)


class TestResultStructure:
    def test_result_summary_and_grouping(self):
        pesticides = make_shipment("s1", goods_type="pesticides")
        vegetables = make_shipment("s2", goods_type="vegetables")
        checker = make_checker(pesticides, vegetables, vehicles=[make_vehicle()])
        result = checker.check_assignment("v1", make_assignment("v1", pesticides, vegetables))
        assert isinstance(result, tuple)
        grouped = ConstraintResult(violations=result).by_constraint()
        assert CONSTRAINT_CARGO_PAIR in grouped
        assert "infeasible" in ConstraintResult(violations=result).summary()

    def test_feasible_summary(self):
        assert ConstraintResult().summary() == "feasible"
        assert ConstraintResult().is_feasible

    def test_checker_is_feasible_helper(self):
        shipment = make_shipment()
        vehicle = make_vehicle()
        checker = make_checker(shipment, vehicles=[vehicle])
        assert checker.is_feasible(Solution(trips={"v1": make_assignment("v1", shipment)}))
