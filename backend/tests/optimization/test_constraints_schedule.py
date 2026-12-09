"""Constraint oracle tests: timeline, capacity, deadlines, duration, boundaries.

All timings use the DeterministicTestProvider: 1 degree (lat or lon) of
separation = 111.195 km at 40 km/h => 1 degree of travel = 2.779875 hours.
Loading/unloading service is 30 minutes per stop (default config).
"""

from __future__ import annotations

from dataclasses import replace
from datetime import timedelta
from decimal import Decimal

import pytest

from app.optimization.constraints import (
    ConstraintChecker,
    CONSTRAINT_AVAILABILITY_WINDOW,
    CONSTRAINT_CAPACITY_AT_STOP,
    CONSTRAINT_CAPACITY_TOTAL,
    CONSTRAINT_DELIVERY_AFTER_DEADLINE,
    CONSTRAINT_EXPIRED_DEADLINE,
    CONSTRAINT_MAX_TRIP_SHIPMENTS,
    CONSTRAINT_MAX_TRIP_STOPS,
    CONSTRAINT_PICKUP_AFTER_WINDOW,
    CONSTRAINT_ROUTE_CORRIDOR,
    CONSTRAINT_ROUTE_DIRECTION,
    CONSTRAINT_TRIP_DURATION,
    simulate_route,
)
from app.optimization.configuration import EngineConfig
from app.optimization.data_models import GeoPoint, Problem, Solution, StopKind
from app.optimization.distance_matrix import HaversineProvider
from app.optimization.initial_solution import build_initial_solution
from fixtures import T0, make_assignment, make_checker, make_shipment, make_vehicle

TRAVEL_PER_DEGREE_H = 111.195 / 40.0  # 2.779875 h


class TestCapacity:
    def test_exact_capacity_is_feasible(self):
        s1 = make_shipment("s1", quantity_kg="600", deadline_hours=48)
        s2 = make_shipment("s2", quantity_kg="400", deadline_hours=48)
        checker = make_checker(s1, s2, vehicles=[make_vehicle(capacity_kg="1000", max_trip_duration_hours=None)])
        assert checker.check_assignment("v1", make_assignment("v1", s1, s2)) == ()

    def test_capacity_exceeded_by_one_kg(self):
        s1 = make_shipment("s1", quantity_kg="600", deadline_hours=48)
        s2 = make_shipment("s2", quantity_kg="400.001", deadline_hours=48)
        checker = make_checker(s1, s2, vehicles=[make_vehicle(capacity_kg="1000")])
        violations = checker.check_assignment("v1", make_assignment("v1", s1, s2))
        assert any(v.constraint == CONSTRAINT_CAPACITY_TOTAL for v in violations)

    def test_interleaved_stops_pass_at_stop_but_fail_total(self):
        # P1(600) D1 P2(600) D2: peak load 600 <= 1000 but total 1200 > 1000.
        s1 = make_shipment("s1", quantity_kg="600")
        s2 = make_shipment("s2", quantity_kg="600")
        checker = make_checker(s1, s2, vehicles=[make_vehicle(capacity_kg="1000")])
        violations = checker.check_assignment("v1", make_assignment("v1", s1, s2))
        assert any(v.constraint == CONSTRAINT_CAPACITY_TOTAL for v in violations)
        assert not any(v.constraint == CONSTRAINT_CAPACITY_AT_STOP for v in violations)

    def test_load_at_stop_exceeded(self):
        # P1(500) P2(600) D1 D2: peak load 1100 > 1000.
        s1 = make_shipment("s1", quantity_kg="500")
        s2 = make_shipment("s2", quantity_kg="600")
        order = [("s1", StopKind.pickup), ("s2", StopKind.pickup),
                 ("s1", StopKind.delivery), ("s2", StopKind.delivery)]
        checker = make_checker(s1, s2, vehicles=[make_vehicle(capacity_kg="1000")])
        violations = checker.check_assignment("v1", make_assignment("v1", s1, s2, order=order))
        assert any(v.constraint == CONSTRAINT_CAPACITY_AT_STOP for v in violations)


class TestDeadlines:
    def _single_trip_arrival(self, shipment):
        checker = make_checker(shipment, vehicles=[make_vehicle(position=None)])
        schedule = simulate_route(
            assignment=make_assignment("v1", shipment),
            vehicle=make_vehicle(position=None),
            shipments={"s1": shipment},
            provider=checker.provider,
            config=checker.config,
            start_time=T0,
        )
        return schedule.arrival[(shipment.id, StopKind.delivery)]

    def test_delivery_within_deadline_feasible(self):
        shipment = make_shipment(deadline_hours=24)
        checker = make_checker(shipment, vehicles=[make_vehicle(position=None)])
        assert checker.check_assignment("v1", make_assignment("v1", shipment)) == ()

    def test_delivery_after_deadline_rejected(self):
        shipment = make_shipment(deadline_hours=2)  # travel alone needs ~5.56 h
        checker = make_checker(shipment, vehicles=[make_vehicle(position=None)])
        violations = checker.check_assignment("v1", make_assignment("v1", shipment))
        assert any(v.constraint == CONSTRAINT_DELIVERY_AFTER_DEADLINE for v in violations)

    def test_deadline_boundary_exact_arrival_is_feasible(self):
        shipment = make_shipment(deadline_hours=24)
        arrival = self._single_trip_arrival(shipment)
        tight = make_shipment("s1", pickup_offset_hours=0, deadline_hours=1)
        # Rebuild the shipment with deadline == arrival exactly.
        from app.optimization.data_models import Shipment
        boundary_shipment = Shipment(
            id="s1", shipper_id="shipper-1", pickup=tight.pickup,
            pickup_location_name=tight.pickup_location_name,
            destination=tight.destination,
            destination_location_name=tight.destination_location_name,
            goods_type=tight.goods_type, quantity_kg=tight.quantity_kg,
            pickup_time=tight.pickup_time, delivery_deadline=arrival,
        )
        checker = make_checker(boundary_shipment, vehicles=[make_vehicle(position=None)])
        assert checker.check_assignment("v1", make_assignment("v1", boundary_shipment)) == ()
        # One second earlier must fail.
        almost = boundary_shipment.delivery_deadline - timedelta(seconds=1)
        early = Shipment(
            id="s1", shipper_id="shipper-1", pickup=tight.pickup,
            pickup_location_name=tight.pickup_location_name,
            destination=tight.destination,
            destination_location_name=tight.destination_location_name,
            goods_type=tight.goods_type, quantity_kg=tight.quantity_kg,
            pickup_time=tight.pickup_time, delivery_deadline=almost,
        )
        checker2 = make_checker(early, vehicles=[make_vehicle(position=None)])
        violations = checker2.check_assignment("v1", make_assignment("v1", early))
        assert any(v.constraint == CONSTRAINT_DELIVERY_AFTER_DEADLINE for v in violations)

    def test_expired_deadline_rejected(self):
        # pickup 5h ago, deadline 2h ago: after pickup_time, before reference time.
        shipment = make_shipment(pickup_offset_hours=-5, deadline_hours=-2)
        checker = make_checker(shipment, vehicles=[make_vehicle()])
        violations = checker.check_assignment("v1", make_assignment("v1", shipment))
        assert any(v.constraint == CONSTRAINT_EXPIRED_DEADLINE for v in violations)


class TestWaitingAndWindows:
    def test_pickup_is_planned_after_waiting_and_rejected_after_window(self):
        shipment = replace(make_shipment(pickup_offset_hours=2, deadline_hours=24), pickup_window_end=T0 + timedelta(hours=3))
        vehicle = make_vehicle(position=None)
        checker = make_checker(shipment, vehicles=[vehicle])
        assignment = make_assignment("v1", shipment)
        schedule = simulate_route(
            assignment=assignment, vehicle=vehicle, shipments={shipment.id: shipment},
            provider=checker.provider, config=checker.config, start_time=T0,
        )
        assert schedule.arrival[(shipment.id, StopKind.pickup)] == shipment.pickup_time
        late = make_vehicle(position=None, available_from_offset_hours=4)
        violations = make_checker(shipment, vehicles=[late]).check_assignment("v1", assignment)
        assert any(v.constraint == CONSTRAINT_PICKUP_AFTER_WINDOW for v in violations)

    def test_waiting_for_pickup_time_is_legal(self):
        # Vehicle ready at T0, pickup opens at T0+2h, generous deadline.
        shipment = make_shipment(pickup_offset_hours=2, deadline_hours=24)
        checker = make_checker(shipment, vehicles=[make_vehicle(position=None)])
        assert checker.check_assignment("v1", make_assignment("v1", shipment)) == ()

    def test_waiting_counts_towards_duration(self):
        # Wait 2h + ~6.06h service/travel -> duration ~8.56h > 8h cap.
        shipment = make_shipment(pickup_offset_hours=2, deadline_hours=24)
        vehicle = make_vehicle(position=None, max_trip_duration_hours="8")
        checker = make_checker(shipment, vehicles=[vehicle])
        violations = checker.check_assignment("v1", make_assignment("v1", shipment))
        assert any(v.constraint == CONSTRAINT_TRIP_DURATION for v in violations)

    def test_available_until_boundary(self):
        checker = make_checker(make_shipment("s1", deadline_hours=24), vehicles=[make_vehicle("v1", position=None)])
        schedule = simulate_route(
            assignment=make_assignment("v1", make_shipment("s1", deadline_hours=24)),
            vehicle=make_vehicle("v1", position=None),
            shipments={"s1": make_shipment("s1", deadline_hours=24)},
            provider=checker.provider,
            config=checker.config,
            start_time=T0,
        )
        # Exactly at end time: feasible.
        from app.optimization.data_models import Vehicle
        vehicle = Vehicle(
            id="v1", transporter_id="transporter-1", vehicle_type="truck",
            capacity_kg=Decimal("1000"), current_position=None,
            available_until=schedule.end_time,
        )
        checker2 = make_checker(make_shipment("s1", deadline_hours=24), vehicles=[vehicle])
        assert checker2.check_assignment("v1", make_assignment("v1", make_shipment("s1", deadline_hours=24))) == ()
        # One second earlier: violation.
        tight_vehicle = Vehicle(
            id="v1", transporter_id="transporter-1", vehicle_type="truck",
            capacity_kg=Decimal("1000"), current_position=None,
            available_until=schedule.end_time - timedelta(seconds=1),
        )
        checker3 = make_checker(make_shipment("s1", deadline_hours=24), vehicles=[tight_vehicle])
        violations = checker3.check_assignment("v1", make_assignment("v1", make_shipment("s1", deadline_hours=24)))
        assert any(v.constraint == CONSTRAINT_AVAILABILITY_WINDOW for v in violations)

    def test_trip_start_delayed_until_available_from(self):
        # available_from T0+10h: trip starts then; feasible with generous deadline.
        shipment = make_shipment(deadline_hours=48)
        vehicle = make_vehicle(position=None, available_from_offset_hours=10)
        checker = make_checker(shipment, vehicles=[vehicle])
        assert checker.check_assignment("v1", make_assignment("v1", shipment)) == ()


class TestTripDuration:
    def test_max_duration_boundary_exact_is_feasible(self):
        shipment = make_shipment(deadline_hours=48)
        checker = make_checker(shipment, vehicles=[make_vehicle("v1", position=None)])
        schedule = simulate_route(
            assignment=make_assignment("v1", shipment),
            vehicle=make_vehicle("v1", position=None),
            shipments={"s1": shipment},
            provider=checker.provider,
            config=checker.config,
            start_time=T0,
        )
        duration = schedule.end_time - schedule.start_time
        from app.optimization.data_models import Vehicle
        exact_vehicle = Vehicle(
            id="v1", transporter_id="transporter-1", vehicle_type="truck",
            capacity_kg=Decimal("1000"), current_position=None,
            max_trip_duration_hours=Decimal(str(duration.total_seconds() / 3600.0)),
        )
        checker2 = make_checker(shipment, vehicles=[exact_vehicle])
        assert checker2.check_assignment("v1", make_assignment("v1", shipment)) == ()
        # Slightly lower cap must fail.
        tight_vehicle = Vehicle(
            id="v1", transporter_id="transporter-1", vehicle_type="truck",
            capacity_kg=Decimal("1000"), current_position=None,
            max_trip_duration_hours=Decimal(str(duration.total_seconds() / 3600.0 - 0.001)),
        )
        checker3 = make_checker(shipment, vehicles=[tight_vehicle])
        violations = checker3.check_assignment("v1", make_assignment("v1", shipment))
        assert any(v.constraint == CONSTRAINT_TRIP_DURATION for v in violations)

    def test_no_max_duration_means_unbounded(self):
        shipment = make_shipment(deadline_hours=48)
        vehicle = make_vehicle(position=None, max_trip_duration_hours=None)
        checker = make_checker(shipment, vehicles=[vehicle])
        assert checker.check_assignment("v1", make_assignment("v1", shipment)) == ()


class TestSavedRouteCorridor:
    def test_intermediate_load_along_saved_route_is_feasible(self):
        shipment = make_shipment(
            "middle",
            pickup=(12.0, 77.2),
            destination=(12.0, 77.4),
            deadline_hours=12,
        )
        vehicle = make_vehicle(
            position=(12.0, 77.0),
            route_destination=(12.0, 77.4),
            max_trip_duration_hours=None,
        )
        checker = make_checker(shipment, vehicles=[vehicle])
        assert checker.check_assignment("v1", make_assignment("v1", shipment)) == ()

    def test_load_outside_saved_route_corridor_is_rejected(self):
        shipment = make_shipment(
            "off-route",
            pickup=(13.0, 77.2),
            destination=(12.0, 77.4),
            deadline_hours=24,
        )
        vehicle = make_vehicle(
            position=(12.0, 77.0),
            route_destination=(12.0, 77.4),
            max_trip_duration_hours=None,
        )
        checker = make_checker(shipment, vehicles=[vehicle])
        violations = checker.check_assignment("v1", make_assignment("v1", shipment))
        assert any(v.constraint == CONSTRAINT_ROUTE_CORRIDOR for v in violations)

    def test_stops_cannot_reverse_saved_route_direction(self):
        first = make_shipment(
            "first", pickup=(12.0, 77.0), destination=(12.0, 77.4), deadline_hours=24
        )
        second = make_shipment(
            "second", pickup=(12.0, 77.2), destination=(12.0, 77.4), deadline_hours=24
        )
        vehicle = make_vehicle(
            position=(12.0, 77.0),
            route_destination=(12.0, 77.4),
            max_trip_duration_hours=None,
        )
        checker = make_checker(first, second, vehicles=[vehicle])
        assignment = make_assignment(
            "v1",
            first,
            second,
            order=[
                ("first", StopKind.pickup),
                ("first", StopKind.delivery),
                ("second", StopKind.pickup),
                ("second", StopKind.delivery),
            ],
        )
        violations = checker.check_assignment("v1", assignment)
        assert any(v.constraint == CONSTRAINT_ROUTE_DIRECTION for v in violations)

    def test_route_origin_and_en_route_loads_fit_stop_time_allowance(self):
        origin = (13.1, 77.82)
        en_route = (13.1931, 77.719)
        destination = (13.3, 77.5)
        first = make_shipment(
            "origin-load",
            pickup=origin,
            destination=destination,
            quantity_kg="1200",
            deadline_hours=24,
        )
        second = make_shipment(
            "en-route-load",
            pickup=en_route,
            destination=destination,
            quantity_kg="800",
            deadline_hours=24,
        )
        vehicle = make_vehicle(
            position=origin,
            route_destination=destination,
            capacity_kg="5000",
            max_trip_duration_hours="2.025",
            available_until_offset_hours=5,
        )
        problem = Problem(
            shipments=(first, second),
            vehicles=(vehicle,),
            reference_time=T0,
        )
        checker = ConstraintChecker(problem, distance_provider=HaversineProvider())
        assignment = make_assignment(
            "v1",
            first,
            second,
            order=[
                ("origin-load", StopKind.pickup),
                ("en-route-load", StopKind.pickup),
                ("origin-load", StopKind.delivery),
                ("en-route-load", StopKind.delivery),
            ],
        )

        assert checker.check_assignment("v1", assignment) == ()
        initial = build_initial_solution(problem, checker=checker)
        assert initial.assigned_count == 2
        assert set(initial.solution.assigned_shipment_ids()) == {
            "origin-load",
            "en-route-load",
        }

    def test_saved_destination_is_included_in_trip_schedule(self):
        shipment = make_shipment(
            "middle",
            pickup=(12.0, 77.2),
            destination=(12.0, 77.3),
            deadline_hours=24,
        )
        vehicle = make_vehicle(
            position=(12.0, 77.0),
            route_destination=(12.0, 77.4),
            max_trip_duration_hours=None,
        )
        checker = make_checker(shipment, vehicles=[vehicle])
        plan = make_assignment("v1", shipment)
        schedule = simulate_route(
            assignment=plan,
            vehicle=vehicle,
            shipments={shipment.id: shipment},
            provider=checker.provider,
            config=checker.config,
            start_time=T0,
        )
        assert schedule.total_distance_km == pytest.approx(
            0.4 * 111.195, abs=1e-6
        )


class TestTripStopLimits:
    def test_trip_stop_limit_is_enforced(self):
        first = make_shipment("first", deadline_hours=24)
        second = make_shipment("second", deadline_hours=24)
        checker = make_checker(
            first,
            second,
            vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)],
        )
        checker.config = EngineConfig(max_stops_per_trip=2)
        violations = checker.check_assignment(
            "v1", make_assignment("v1", first, second)
        )
        assert any(v.constraint == CONSTRAINT_MAX_TRIP_STOPS for v in violations)

    def test_trip_shipment_limit_is_enforced(self):
        first = make_shipment("first", deadline_hours=24)
        second = make_shipment("second", deadline_hours=24)
        checker = make_checker(
            first,
            second,
            vehicles=[make_vehicle(position=None, max_trip_duration_hours=None)],
        )
        checker.config = EngineConfig(max_shipments_per_trip=1)
        violations = checker.check_assignment(
            "v1", make_assignment("v1", first, second)
        )
        assert any(v.constraint == CONSTRAINT_MAX_TRIP_SHIPMENTS for v in violations)


class TestRepositioning:
    def test_vehicle_position_affects_arrival(self):
        shipment = make_shipment(deadline_hours=24)
        far_vehicle = make_vehicle("v_far", position=(20.0, 80.0))
        near_vehicle = make_vehicle("v_near", position=(12.0, 77.0))
        checker = make_checker(shipment, vehicles=[far_vehicle, near_vehicle])
        far_time = simulate_route(
            assignment=make_assignment("v1", shipment),
            vehicle=far_vehicle,
            shipments={"s1": shipment},
            provider=checker.provider,
            config=checker.config,
            start_time=T0,
        ).arrival[(shipment.id, StopKind.delivery)]
        near_time = simulate_route(
            assignment=make_assignment("v1", shipment),
            vehicle=near_vehicle,
            shipments={"s1": shipment},
            provider=checker.provider,
            config=checker.config,
            start_time=T0,
        ).arrival[(shipment.id, StopKind.delivery)]
        assert far_time > near_time

    def test_tight_deadline_feasible_from_near_position_only(self):
        # Deadline tight enough that only the nearby vehicle can make it.
        travel_h = TRAVEL_PER_DEGREE_H  # 1 degree lat pickup->dest
        service_h = 0.5
        near_start_h = 0.0  # vehicle already at pickup
        arrival_h = near_start_h + service_h + travel_h + service_h
        deadline = T0 + timedelta(hours=arrival_h + 0.1)
        from app.optimization.data_models import Shipment
        shipment = Shipment(
            id="s1", shipper_id="shipper-1", pickup=GeoPoint(12.0, 77.0),
            pickup_location_name="p", destination=GeoPoint(13.0, 77.0),
            destination_location_name="d", goods_type="grains",
            quantity_kg=Decimal("100"), pickup_time=T0, delivery_deadline=deadline,
        )
        checker = make_checker(
            shipment, vehicles=[make_vehicle("near", position=(12.0, 77.0), max_trip_duration_hours=None),
                                 make_vehicle("far", position=(20.0, 80.0), max_trip_duration_hours=None)]
        )
        near_ok = checker.check_assignment("near", make_assignment("near", shipment))
        far_violations = checker.check_assignment("far", make_assignment("far", shipment))
        assert near_ok == ()
        assert any(v.constraint == CONSTRAINT_DELIVERY_AFTER_DEADLINE for v in far_violations)


class TestCombinedValidSolution:
    def test_multi_trip_solution_fully_feasible(self):
        s1 = make_shipment("s1", quantity_kg="400", deadline_hours=48)
        s2 = make_shipment("s2", quantity_kg="300", pickup=(13.0, 78.0), destination=(13.5, 78.5), deadline_hours=48)
        s3 = make_shipment("s3", goods_type="grains", quantity_kg="500", deadline_hours=48)
        v1 = make_vehicle("v1", capacity_kg="1000", max_trip_duration_hours=None)
        v2 = make_vehicle("v2", capacity_kg="1000", position=(12.9, 77.9), max_trip_duration_hours=None)
        checker = make_checker(s1, s2, s3, vehicles=[v1, v2])
        solution = Solution(
            trips={
                "v1": make_assignment("v1", s1, s3),
                "v2": make_assignment("v2", s2),
            }
        )
        result = checker.check_solution(solution)
        assert result.is_feasible, result.summary()

    def test_solution_with_unassigned_is_still_feasible(self):
        # Unassigned shipments are a soft (objective) concern, never a violation.
        s1 = make_shipment("s1")
        s2 = make_shipment("s2", goods_type="pesticides")
        checker = make_checker(s1, s2, vehicles=[make_vehicle(capacity_kg="1000")])
        solution = Solution(trips={"v1": make_assignment("v1", s1)}, unassigned=("s2",))
        assert checker.check_solution(solution).is_feasible
