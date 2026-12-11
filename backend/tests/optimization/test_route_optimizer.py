"""Tests for the per-trip route optimizer (app.optimization.route_optimizer)."""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.optimization.data_models import Solution, StopKind
from app.optimization.route_optimizer import RouteOptimizer
from fixtures import T0, make_assignment, make_checker, make_shipment, make_vehicle

LONG = 48
DEG_KM = 111.195


def optimizer_for(*shipments, vehicles=(), **kwargs):
    checker = make_checker(*shipments, vehicles=list(vehicles))
    return RouteOptimizer(checker.problem, checker=checker, **kwargs), checker


class TestBasicSequencing:
    def test_single_shipment_route(self):
        shipment = make_shipment(deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        plan = optimizer.optimize_trip("v1", ("s1",))
        assert plan.feasible
        assert [s.kind for s in plan.stop_sequence] == [StopKind.pickup, StopKind.delivery]
        assert plan.total_route_distance_km == pytest.approx(2 * DEG_KM)
        assert plan.repositioning_km == 0.0
        assert plan.loaded_travel_km == pytest.approx(2 * DEG_KM)
        assert plan.empty_travel_km == 0.0
        assert plan.peak_load_kg == Decimal("100")
        assert plan.capacity_utilization == pytest.approx(0.1)

    def test_multiple_shipments_all_stops_present(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        plan = optimizer.optimize_trip("v1", ("s1", "s2"))
        assert plan.feasible
        stops = plan.stop_sequence
        assert len(stops) == 4
        assert {s.shipment_id for s in stops} == {"s1", "s2"}
        kinds = sorted(s.kind.value for s in stops)
        assert kinds == ["delivery", "delivery", "pickup", "pickup"]

    def test_precedence_always_held(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            s1, s2, vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)]
        )
        for seed in range(3):  # multiple runs, deterministic
            plan = optimizer.optimize_trip("v1", ("s1", "s2"))
            seen: set[str] = set()
            for stop in plan.stop_sequence:
                if stop.kind is StopKind.pickup:
                    seen.add(stop.shipment_id)
                else:
                    assert stop.shipment_id in seen


class TestCapacity:
    def test_capacity_at_every_stop_respected(self):
        s1 = make_shipment("s1", quantity_kg="500", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="500", deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            s1, s2,
            vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)],
        )
        plan = optimizer.optimize_trip("v1", ("s1", "s2"))
        assert plan.feasible
        assert plan.peak_load_kg <= Decimal("1000")

    def test_infeasible_capacity_reported_not_raised(self):
        s1 = make_shipment("s1", quantity_kg="700", deadline_hours=LONG)
        s2 = make_shipment("s2", quantity_kg="700", deadline_hours=LONG)
        optimizer, checker = optimizer_for(
            s1, s2,
            vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)],
        )
        plan = optimizer.optimize_trip("v1", ("s1", "s2"))
        assert not plan.feasible
        assert any(v.constraint == "capacity_exceeded" for v in plan.violations)


class TestRepositioning:
    def test_repositioning_from_vehicle_position(self):
        shipment = make_shipment(deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            shipment, vehicles=[make_vehicle(position=(11.0, 77.0), max_trip_duration_hours=None)]
        )
        plan = optimizer.optimize_trip("v1", ("s1",))
        assert plan.repositioning_km == pytest.approx(DEG_KM)  # (12-11) degrees
        assert plan.total_route_distance_km == pytest.approx(3 * DEG_KM)
        assert plan.return_to_base_km == pytest.approx(3 * DEG_KM)
        # Repositioning leg is empty travel; the two route legs are loaded.
        assert plan.loaded_travel_km == pytest.approx(2 * DEG_KM)

    def test_no_position_means_zero_repositioning(self):
        shipment = make_shipment(deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        plan = optimizer.optimize_trip("v1", ("s1",))
        assert plan.repositioning_km == 0.0
        assert plan.return_to_base_km == 0.0


class TestTimeBudgets:
    def test_waiting_and_service_durations(self):
        # Pickup opens 2h after start; single 2-degree leg; 2 stops x 0.5h service.
        shipment = make_shipment(pickup_offset_hours=2, deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        plan = optimizer.optimize_trip("v1", ("s1",))
        assert plan.waiting_duration_hours == pytest.approx(2.0)
        assert plan.service_duration_hours == pytest.approx(1.0)
        assert plan.travel_duration_hours == pytest.approx(2 * DEG_KM / 40.0)
        assert plan.total_duration_hours == pytest.approx(2.0 + 1.0 + 2 * DEG_KM / 40.0)

    def test_deadline_slack_exposed(self):
        shipment = make_shipment(deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        plan = optimizer.optimize_trip("v1", ("s1",))
        slack = plan.deadline_slack_hours["s1"]
        expected_arrival = T0 + __import__("datetime").timedelta(hours=0.5 + 2 * DEG_KM / 40.0)
        expected_slack = (shipment.delivery_deadline - expected_arrival).total_seconds() / 3600.0
        assert slack == pytest.approx(expected_slack)
        assert plan.min_deadline_slack_hours == pytest.approx(slack)

    def test_deadline_boundary_respected(self):
        # Deadline exactly at arrival: feasible; a bit earlier: infeasible.
        import datetime as dt

        shipment = make_shipment(deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        plan = optimizer.optimize_trip("v1", ("s1",))
        arrival = plan.planned_arrivals[("s1", StopKind.delivery)]
        assert plan.feasible

        from app.optimization.data_models import Shipment
        tight = Shipment(
            id="s1", shipper_id="shipper-1", pickup=shipment.pickup,
            pickup_location_name="p", destination=shipment.destination,
            destination_location_name="d", goods_type=shipment.goods_type,
            quantity_kg=shipment.quantity_kg, pickup_time=shipment.pickup_time,
            delivery_deadline=arrival - dt.timedelta(seconds=1),
        )
        optimizer2, _ = optimizer_for(
            tight, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        plan2 = optimizer2.optimize_trip("v1", ("s1",))
        assert not plan2.feasible
        assert any(v.constraint == "delivery_after_deadline" for v in plan2.violations)

    def test_max_trip_duration_enforced(self):
        shipment = make_shipment(deadline_hours=LONG)
        vehicle = make_vehicle(position=None, max_trip_duration_hours="1")
        optimizer, _ = optimizer_for(shipment, vehicles=[vehicle])
        plan = optimizer.optimize_trip("v1", ("s1",))
        assert not plan.feasible
        assert any(v.constraint == "trip_duration_exceeded" for v in plan.violations)

    def test_availability_window_enforced(self):
        shipment = make_shipment(deadline_hours=LONG)
        vehicle = make_vehicle(position=None, available_until_offset_hours=1, max_trip_duration_hours=None)
        optimizer, _ = optimizer_for(shipment, vehicles=[vehicle])
        plan = optimizer.optimize_trip("v1", ("s1",))
        assert not plan.feasible
        assert any(v.constraint == "vehicle_availability_window" for v in plan.violations)


class TestLocalSearch:
    def test_refinement_preserves_a_feasible_optimized_stop_order(self):
        s1 = make_shipment("s1", destination=(12.1, 77.0), deadline_hours=2)
        s2 = make_shipment(
            "s2", destination=(12.2, 77.0), pickup_offset_hours=4, deadline_hours=LONG
        )
        vehicle = make_vehicle(position=(12.0, 77.0), max_trip_duration_hours=None)
        optimizer, _ = optimizer_for(s1, s2, vehicles=[vehicle], max_improvement_rounds=0)
        assignment = make_assignment("v1", s1, s2)

        # Both heuristics wait for s2's pickup before delivering time-sensitive s1.
        assert not optimizer.optimize_trip("v1", assignment.shipment_ids).feasible
        plan = optimizer.optimize_solution(Solution(trips={"v1": assignment}))["v1"]

        assert plan.feasible
        assert plan.stop_sequence == assignment.stop_sequence

    def test_improvement_over_block_start(self):
        # A geometry where the block sequence (P1,P2,D1,D2) is clearly worse
        # than the interleaved nearest-neighbour order.
        s1 = make_shipment("s1", pickup=(12.0, 77.0), destination=(12.1, 77.0),
                           quantity_kg="100", deadline_hours=LONG)
        s2 = make_shipment("s2", pickup=(13.0, 77.0), destination=(13.1, 77.0),
                           quantity_kg="100", deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            s1, s2,
            vehicles=[make_vehicle(capacity_kg="1000", position=(12.0, 77.0), max_trip_duration_hours=None)],
        )
        plan = optimizer.optimize_trip("v1", ("s1", "s2"))
        assert plan.feasible
        # Nearest-neighbour starting at (12,77) should visit s1 first.
        assert plan.stop_sequence[0].shipment_id == "s1"

    def test_no_improvement_rounds_still_feasible(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            s1, s2,
            vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)],
            max_improvement_rounds=0,
        )
        plan = optimizer.optimize_trip("v1", ("s1", "s2"))
        assert plan.feasible  # initial sequences are feasible here

    def test_optimize_solution_covers_all_trips(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", max_trip_duration_hours=None)
        optimizer, _ = optimizer_for(s1, s2, vehicles=[v1, v2])
        solution = Solution(
            trips={"v1": make_assignment("v1", s1), "v2": make_assignment("v2", s2)}
        )
        plans = optimizer.optimize_solution(solution)
        assert set(plans) == {"v1", "v2"}
        assert all(plan.feasible for plan in plans.values())


class TestDeterminismAndSafety:
    def test_deterministic_output(self):
        s1 = make_shipment("s1", deadline_hours=LONG)
        s2 = make_shipment("s2", deadline_hours=LONG)
        s3 = make_shipment("s3", deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            s1, s2, s3,
            vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)],
        )
        plan_a = optimizer.optimize_trip("v1", ("s1", "s2", "s3"))
        plan_b = optimizer.optimize_trip("v1", ("s1", "s2", "s3"))
        assert plan_a.stop_sequence == plan_b.stop_sequence
        assert plan_a.metrics_dict() == plan_b.metrics_dict()

    def test_unknown_vehicle_or_shipment_raises(self):
        shipment = make_shipment()
        optimizer, _ = optimizer_for(shipment, vehicles=[make_vehicle()])
        with pytest.raises(ValueError, match="Unknown vehicle"):
            optimizer.optimize_trip("ghost", ("s1",))
        with pytest.raises(ValueError, match="Unknown shipment"):
            optimizer.optimize_trip("v1", ("ghost",))
        with pytest.raises(ValueError, match="at least one shipment"):
            optimizer.optimize_trip("v1", ())

    def test_invalid_round_cap_rejected(self):
        shipment = make_shipment()
        with pytest.raises(ValueError, match="max_improvement_rounds"):
            optimizer_for(shipment, vehicles=[make_vehicle()], max_improvement_rounds=-1)

    def test_oracle_validation_of_every_plan(self):
        s1 = make_shipment("s1", deadline_hours=LONG, quantity_kg="300")
        s2 = make_shipment("s2", goods_type="grains", deadline_hours=LONG, quantity_kg="300")
        optimizer, checker = optimizer_for(
            s1, s2,
            vehicles=[make_vehicle(capacity_kg="1000", position=None, max_trip_duration_hours=None)],
        )
        plan = optimizer.optimize_trip("v1", ("s1", "s2"))
        assignment = make_assignment("v1", s1, s2, order=[
            (stop.shipment_id, stop.kind) for stop in plan.stop_sequence
        ])
        assert checker.check_assignment("v1", assignment) == ()


class TestPersistenceMapping:
    def test_trip_stop_rows_match_existing_model_columns(self):
        shipment = make_shipment(deadline_hours=LONG)
        optimizer, _ = optimizer_for(
            shipment, vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)]
        )
        plan = optimizer.optimize_trip("v1", ("s1",))
        rows = plan.trip_stop_rows(trip_id=None)
        assert len(rows) == 2
        expected_keys = {
            "trip_id", "shipment_id", "stop_type", "stop_sequence", "location_name",
            "latitude", "longitude", "planned_arrival", "actual_arrival", "completed",
        }
        assert set(rows[0]) == expected_keys
        assert rows[0]["stop_type"] == "pickup" and rows[0]["stop_sequence"] == 1
        assert rows[1]["stop_type"] == "delivery" and rows[1]["stop_sequence"] == 2
        assert rows[0]["planned_arrival"] is not None
        assert rows[0]["actual_arrival"] is None and rows[0]["completed"] is False
        # Coordinates match the shipment record exactly.
        assert rows[0]["latitude"] == shipment.pickup.latitude
        assert rows[1]["longitude"] == shipment.destination.longitude
