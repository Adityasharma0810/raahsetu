"""Shared fixture builders for optimization-engine tests (imported by tests, not a conftest).

All tests use the DeterministicTestProvider and fixed seeds so results are
reproducible on any machine.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from decimal import Decimal

from app.optimization.data_models import GeoPoint, Problem, RouteStop, Shipment, StopKind, Vehicle

T0 = datetime(2026, 6, 1, 6, 0, 0, tzinfo=timezone.utc)


def make_checker(*shipments, vehicles=(), reference_time=None):
    """Build a ConstraintChecker over the given shipments/vehicles using the
    deterministic test distance provider."""
    from app.optimization.constraints import ConstraintChecker
    from app.optimization.distance_matrix import DeterministicTestProvider

    problem = Problem(
        shipments=tuple(shipments),
        vehicles=tuple(vehicles),
        reference_time=reference_time or T0,
    )
    return ConstraintChecker(problem, distance_provider=DeterministicTestProvider())


def make_assignment(vehicle_id: str, *shipments, order=None) -> "VehicleAssignment":
    """Build a VehicleAssignment. Default stop order is interleaved
    P1,D1,P2,D2,...; pass ``order`` as a list of (shipment_id, StopKind) to
    control the sequence."""
    from app.optimization.data_models import VehicleAssignment

    ship_map = {s.id: s for s in shipments}
    if order is None:
        order = []
        for shipment in shipments:
            order.append((shipment.id, StopKind.pickup))
            order.append((shipment.id, StopKind.delivery))
    stops = tuple(
        RouteStop(
            shipment_id=sid,
            kind=kind,
            location=ship_map[sid].pickup if kind is StopKind.pickup else ship_map[sid].destination,
            location_name=(
                ship_map[sid].pickup_location_name if kind is StopKind.pickup
                else ship_map[sid].destination_location_name
            ),
        )
        for sid, kind in order
    )
    return VehicleAssignment(vehicle_id, tuple(dict.fromkeys(s.id for s in shipments)), stops)


def make_shipment(
    shipment_id: str = "s1",
    *,
    pickup: tuple[float, float] = (12.0, 77.0),
    destination: tuple[float, float] = (13.0, 78.0),
    goods_type: str = "vegetables",
    quantity_kg: str = "100",
    pickup_offset_hours: float = 0.0,
    deadline_hours: float = 8.0,
    is_perishable: bool = False,
    urgency: str = "normal",
    vehicle_preference: str | None = None,
    status: str = "pending",
) -> Shipment:
    return Shipment(
        id=shipment_id,
        shipper_id="shipper-1",
        pickup=GeoPoint(*pickup),
        pickup_location_name=f"pickup-{shipment_id}",
        destination=GeoPoint(*destination),
        destination_location_name=f"dest-{shipment_id}",
        goods_type=goods_type,
        quantity_kg=Decimal(quantity_kg),
        pickup_time=T0 + timedelta(hours=pickup_offset_hours),
        delivery_deadline=T0 + timedelta(hours=deadline_hours),
        is_perishable=is_perishable,
        urgency=urgency,
        vehicle_preference=vehicle_preference,
        status=status,
    )


def make_vehicle(
    vehicle_id: str = "v1",
    *,
    vehicle_type: str = "truck",
    capacity_kg: str = "1000",
    status: str = "available",
    transporter_id: str = "transporter-1",
    position: tuple[float, float] | None = (11.9, 76.9),
    route_destination: tuple[float, float] | None = None,
    available_from_offset_hours: float | None = 0.0,
    available_until_offset_hours: float | None = 24.0,
    max_trip_duration_hours: str | None = "12",
    cargo_restrictions: tuple[str, ...] = (),
) -> Vehicle:
    return Vehicle(
        id=vehicle_id,
        transporter_id=transporter_id,
        vehicle_type=vehicle_type,
        capacity_kg=Decimal(capacity_kg),
        status=status,
        current_position=GeoPoint(*position) if position else None,
        route_destination=GeoPoint(*route_destination) if route_destination else None,
        route_destination_name="route-end" if route_destination else None,
        available_from=T0 + timedelta(hours=available_from_offset_hours) if available_from_offset_hours is not None else None,
        available_until=T0 + timedelta(hours=available_until_offset_hours) if available_until_offset_hours is not None else None,
        max_trip_duration_hours=Decimal(max_trip_duration_hours) if max_trip_duration_hours else None,
        cargo_restrictions=cargo_restrictions,
    )
