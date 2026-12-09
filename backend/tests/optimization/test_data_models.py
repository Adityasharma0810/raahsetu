"""Unit tests for app.optimization.data_models."""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal

import pytest

from app.optimization.data_models import (
    GeoPoint,
    ObjectiveComponents,
    RouteStop,
    Shipment,
    Solution,
    StopKind,
    Vehicle,
    VehicleAssignment,
)
from fixtures import T0, make_shipment, make_vehicle


class TestGeoPoint:
    def test_valid_point(self):
        point = GeoPoint(12.9716, 77.5946)
        assert point.latitude == 12.9716 and point.longitude == 77.5946

    @pytest.mark.parametrize(
        "lat,lon",
        [(91, 0), (-91, 0), (0, 181), (0, -181), (float("nan"), 0), (0, float("inf"))],
    )
    def test_invalid_coordinates_rejected(self, lat, lon):
        with pytest.raises(ValueError):
            GeoPoint(lat, lon)


class TestShipment:
    def test_valid_shipment(self):
        shipment = make_shipment()
        assert shipment.quantity_kg == Decimal("100")
        assert not shipment.is_urgent

    def test_zero_and_negative_quantity_rejected(self):
        with pytest.raises(ValueError, match="quantity_kg"):
            make_shipment(quantity_kg="0")
        with pytest.raises(ValueError, match="quantity_kg"):
            make_shipment(quantity_kg="-5")

    def test_non_finite_quantity_rejected(self):
        with pytest.raises(ValueError, match="quantity_kg"):
            make_shipment(quantity_kg="NaN")

    def test_naive_datetime_rejected(self):
        with pytest.raises(ValueError, match="timezone-aware"):
            Shipment(
                id="s1",
                shipper_id="sp",
                pickup=GeoPoint(12, 77),
                pickup_location_name="a",
                destination=GeoPoint(13, 78),
                destination_location_name="b",
                goods_type="rice",
                quantity_kg=Decimal("10"),
                pickup_time=T0.replace(tzinfo=None),
                delivery_deadline=T0 + timedelta(hours=1),
            )

    def test_deadline_not_after_pickup_rejected(self):
        with pytest.raises(ValueError, match="delivery_deadline"):
            make_shipment(pickup_offset_hours=5, deadline_hours=5)

    def test_invalid_urgency_rejected(self):
        with pytest.raises(ValueError, match="urgency"):
            make_shipment(urgency="critical")


class TestVehicle:
    def test_valid_vehicle(self):
        vehicle = make_vehicle()
        assert vehicle.capacity_kg == Decimal("1000")
        assert vehicle.status == "available"

    def test_zero_capacity_rejected(self):
        with pytest.raises(ValueError, match="capacity_kg"):
            make_vehicle(capacity_kg="0")

    def test_unknown_status_rejected(self):
        with pytest.raises(ValueError, match="status"):
            make_vehicle(status="flying")

    def test_availability_window_inverted_rejected(self):
        with pytest.raises(ValueError, match="available_until"):
            make_vehicle(available_from_offset_hours=10, available_until_offset_hours=5)


def stops_for(shipment: Shipment) -> tuple[RouteStop, RouteStop]:
    return (
        RouteStop(shipment.id, StopKind.pickup, shipment.pickup, shipment.pickup_location_name),
        RouteStop(shipment.id, StopKind.delivery, shipment.destination, shipment.destination_location_name),
    )


class TestVehicleAssignment:
    def test_valid_assignment(self):
        s1, s2 = make_shipment("s1"), make_shipment("s2")
        assignment = VehicleAssignment("v1", ("s1", "s2"), (*stops_for(s1), *stops_for(s2)))
        assert assignment.shipment_ids == ("s1", "s2")
        assert assignment.pickup_precedes_delivery("s1")

    def test_duplicate_shipment_rejected(self):
        s1 = make_shipment("s1")
        with pytest.raises(ValueError, match="Duplicate shipment ids"):
            VehicleAssignment("v1", ("s1", "s1"), (*stops_for(s1),))

    def test_delivery_before_pickup_rejected(self):
        s1 = make_shipment("s1")
        pickup, delivery = stops_for(s1)
        with pytest.raises(ValueError, match="precedes its pickup"):
            VehicleAssignment("v1", ("s1",), (delivery, pickup))

    def test_missing_delivery_rejected(self):
        s1 = make_shipment("s1")
        pickup, _ = stops_for(s1)
        with pytest.raises(ValueError, match="exactly one delivery"):
            VehicleAssignment("v1", ("s1",), (pickup,))


class TestSolution:
    def _assignment(self, vehicle_id, *shipment_ids):
        stops = []
        for sid in shipment_ids:
            stops.extend(stops_for(make_shipment(sid)))
        return VehicleAssignment(vehicle_id, tuple(shipment_ids), tuple(stops))

    def test_duplicate_assignment_across_trips_rejected(self):
        with pytest.raises(ValueError, match="multiple trips"):
            Solution(trips={"v1": self._assignment("v1", "s1"), "v2": self._assignment("v2", "s1")})

    def test_assigned_and_unassigned_overlap_rejected(self):
        with pytest.raises(ValueError, match="both assigned and unassigned"):
            Solution(trips={"v1": self._assignment("v1", "s1")}, unassigned=("s1",))

    def test_clone_is_independent(self):
        solution = Solution(trips={"v1": self._assignment("v1", "s1")}, unassigned=("s2",))
        clone = solution.clone()
        clone.trips["v2"] = self._assignment("v2", "s3")
        assert "v2" not in solution.trips
        assert clone.assigned_shipment_ids() == {"s1", "s3"}
        assert solution.assigned_shipment_ids() == {"s1"}

    def test_with_and_without_trip(self):
        solution = Solution()
        solution = solution.with_trip(self._assignment("v1", "s1"))
        assert solution.assigned_shipment_ids() == {"s1"}
        solution = solution.without_trip("v1")
        assert solution.assigned_shipment_ids() == set()


class TestProblem:
    def test_valid_problem(self):
        from app.optimization.data_models import Problem

        problem = Problem(
            shipments=(make_shipment("s1"), make_shipment("s2")),
            vehicles=(make_vehicle("v1"),),
            reference_time=T0,
        )
        assert problem.shipment_map["s1"].id == "s1"
        assert problem.vehicle_map["v1"].id == "v1"

    def test_duplicate_ids_rejected(self):
        from app.optimization.data_models import Problem

        with pytest.raises(ValueError, match="Duplicate shipment"):
            Problem(shipments=(make_shipment("s1"), make_shipment("s1")), vehicles=(), reference_time=T0)


class TestObjectiveComponents:
    def test_as_dict_units(self):
        components = ObjectiveComponents(distance_km=120.5, unassigned_count=2.0)
        data = components.as_dict()
        assert data["distance_km"] == 120.5
        assert data["unassigned_count"] == 2.0
        assert set(data) == {
            "distance_km",
            "vehicle_count",
            "vehicle_fixed_cost",
            "deadline_penalty_hours",
            "empty_return_km",
            "unassigned_count",
            "underutilization",
            "waiting_hours",
            "detour_km",
            "estimated_profit",
        }
