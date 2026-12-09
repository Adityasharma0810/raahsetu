"""Unit tests for app.optimization.input_validation."""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal

import pytest

from app.optimization.input_validation import (
    InputValidationError,
    parse_datetime,
    parse_problem,
    parse_shipment,
    parse_vehicle,
)
from fixtures import T0, make_shipment, make_vehicle


def shipment_dict(**overrides):
    data = {
        "id": "s1",
        "shipper_id": "shipper-1",
        "pickup_location": "Farm A",
        "pickup_latitude": 12.0,
        "pickup_longitude": 77.0,
        "destination": "Mandi B",
        "destination_latitude": 13.0,
        "destination_longitude": 78.0,
        "goods_type": "vegetables",
        "quantity_kg": "100",
        "pickup_time": T0.isoformat(),
        "delivery_deadline": (T0 + timedelta(hours=8)).isoformat(),
    }
    data.update(overrides)
    return data


def vehicle_dict(**overrides):
    data = {
        "id": "v1",
        "transporter_id": "transporter-1",
        "vehicle_type": "truck",
        "capacity_kg": "1000",
        "cargo_restrictions": ["no_hazmat"],
    }
    data.update(overrides)
    return data


class TestParseShipment:
    def test_valid_roundtrip(self):
        errors: list[str] = []
        shipment = parse_shipment(shipment_dict(), errors)
        assert errors == []
        assert shipment.quantity_kg == Decimal("100")
        assert shipment.pickup.latitude == 12.0
        assert shipment.status == "pending"

    def test_missing_coordinates_rejected(self):
        errors: list[str] = []
        assert parse_shipment(shipment_dict(pickup_latitude=None), errors) is None
        assert any("pickup_latitude" in e for e in errors)

    def test_out_of_range_coordinates_rejected(self):
        errors: list[str] = []
        parse_shipment(shipment_dict(pickup_latitude=95.0), errors)
        assert any("[-90, 90]" in e for e in errors)

    def test_nan_coordinates_rejected(self):
        errors: list[str] = []
        parse_shipment(shipment_dict(destination_longitude="NaN"), errors)
        assert any("finite" in e for e in errors)

    def test_zero_quantity_rejected(self):
        errors: list[str] = []
        parse_shipment(shipment_dict(quantity_kg="0"), errors)
        assert any("must be > 0" in e for e in errors)

    def test_negative_quantity_rejected(self):
        errors: list[str] = []
        parse_shipment(shipment_dict(quantity_kg="-10"), errors)
        assert any("must be > 0" in e for e in errors)

    def test_naive_datetime_rejected(self):
        errors: list[str] = []
        parse_shipment(shipment_dict(pickup_time="2026-06-01T06:00:00"), errors)
        assert any("timezone-aware" in e for e in errors)

    def test_deadline_before_pickup_rejected(self):
        errors: list[str] = []
        parse_shipment(
            shipment_dict(delivery_deadline=(T0 - timedelta(hours=1)).isoformat()), errors
        )
        assert any("after pickup_time" in e for e in errors)

    def test_unknown_urgency_rejected(self):
        errors: list[str] = []
        parse_shipment(shipment_dict(urgency="priority"), errors)
        assert any("urgency" in e for e in errors)

    def test_z_suffix_datetime_accepted(self):
        errors: list[str] = []
        shipment = parse_shipment(shipment_dict(pickup_time="2026-06-01T06:00:00Z"), errors)
        assert errors == []
        assert shipment.pickup_time.utcoffset() is not None


class TestParseVehicle:
    def test_valid_roundtrip(self):
        errors: list[str] = []
        vehicle = parse_vehicle(
            vehicle_dict(
                current_latitude=12.0,
                current_longitude=77.0,
                route_destination_name="Devanahalli",
                route_destination_latitude=13.0,
                route_destination_longitude=77.7,
            ),
            errors,
        )
        assert errors == []
        assert vehicle.capacity_kg == Decimal("1000")
        assert vehicle.cargo_restrictions == ("no_hazmat",)
        assert vehicle.route_destination.latitude == 13.0
        assert vehicle.route_destination_name == "Devanahalli"

    def test_missing_capacity_rejected(self):
        errors: list[str] = []
        parse_vehicle(vehicle_dict(capacity_kg=None), errors)
        assert any("capacity_kg" in e for e in errors)

    def test_negative_capacity_rejected(self):
        errors: list[str] = []
        parse_vehicle(vehicle_dict(capacity_kg="-500"), errors)
        assert any("must be > 0" in e for e in errors)

    def test_partial_coordinates_rejected(self):
        errors: list[str] = []
        parse_vehicle(vehicle_dict(current_latitude=12.0), errors)
        assert any("current_longitude" in e for e in errors)

    def test_route_destination_requires_route_origin(self):
        errors: list[str] = []
        parse_vehicle(
            vehicle_dict(
                route_destination_latitude=13.0,
                route_destination_longitude=77.7,
            ),
            errors,
        )
        assert any("route destination requires" in error for error in errors)

    def test_partial_route_destination_coordinates_rejected(self):
        errors: list[str] = []
        parse_vehicle(
            vehicle_dict(
                current_latitude=12.0,
                current_longitude=77.0,
                route_destination_latitude=13.0,
            ),
            errors,
        )
        assert any("route_destination_longitude" in error for error in errors)

    def test_invalid_restriction_type_rejected(self):
        errors: list[str] = []
        parse_vehicle(vehicle_dict(cargo_restrictions=[1, 2]), errors)
        assert any("cargo_restrictions" in e for e in errors)


class TestParseProblem:
    def test_valid_problem(self):
        problem = parse_problem(
            {"shipments": [shipment_dict()], "vehicles": [vehicle_dict()], "reference_time": T0.isoformat()}
        )
        assert len(problem.shipments) == 1
        assert len(problem.vehicles) == 1

    def test_empty_shipments_rejected(self):
        with pytest.raises(InputValidationError, match="non-empty"):
            parse_problem({"shipments": [], "vehicles": [vehicle_dict()]})

    def test_duplicate_ids_rejected(self):
        with pytest.raises(InputValidationError, match="Duplicate"):
            parse_problem(
                {"shipments": [shipment_dict(), shipment_dict(id="s1", pickup_longitude=77.5)],
                 "vehicles": [vehicle_dict()]}
            )

    def test_all_errors_aggregated(self):
        with pytest.raises(InputValidationError) as excinfo:
            parse_problem(
                {
                    "shipments": [shipment_dict(quantity_kg="-1", pickup_latitude=999)],
                    "vehicles": [],
                }
            )
        assert len(excinfo.value.errors) >= 2


class TestParseDatetimeHelper:
    def test_accepts_datetime_object(self):
        assert parse_datetime(T0, "x", []) == T0

    def test_rejects_garbage(self):
        errors: list[str] = []
        parse_datetime("not-a-date", "x", errors)
        assert errors
