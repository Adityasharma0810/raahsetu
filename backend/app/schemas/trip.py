from datetime import datetime
from decimal import Decimal
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import AssignmentStatus, StopType, TripStatus
from app.schemas.common import DecimalNumber
from app.schemas.vehicle import VehicleResponse


class TripCreate(BaseModel):
    vehicle_id: UUID
    shipment_ids: list[UUID] = Field(min_length=1, max_length=25)
    total_distance_km: Decimal | None = Field(default=None, ge=0)
    estimated_duration_hours: Decimal | None = Field(default=None, gt=0)
    estimated_total_cost: Decimal | None = Field(default=None, ge=0)


class TripRerouteRequest(BaseModel):
    additional_km: Decimal = Field(default=Decimal("0"), ge=0)
    additional_minutes: int = Field(default=0, ge=0)
    reason: Optional[str] = Field(default=None, max_length=200)


class TripStopResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    trip_id: UUID
    shipment_id: UUID
    stop_type: StopType
    stop_sequence: int
    location_name: str
    latitude: float
    longitude: float
    planned_arrival: Optional[datetime] = None
    actual_arrival: Optional[datetime] = None
    completed: Optional[bool] = None
    is_return_leg: bool = False
    created_at: Optional[datetime] = None


class TripOrderResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    trip_id: UUID
    shipment_id: UUID
    assignment_status: Optional[AssignmentStatus] = None
    is_return_leg: bool = False
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None


class TripResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    vehicle_id: UUID
    optimization_run_id: Optional[UUID] = None
    status: Optional[TripStatus] = None
    total_distance_km: Optional[DecimalNumber] = None
    estimated_duration_hours: Optional[DecimalNumber] = None
    estimated_total_cost: Optional[DecimalNumber] = None
    actual_total_cost: Optional[DecimalNumber] = None
    total_cargo_kg: Optional[DecimalNumber] = None
    proposed_at: Optional[datetime] = None
    accepted_at: Optional[datetime] = None
    started_at: Optional[datetime] = None
    completed_at: Optional[datetime] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None
    trip_orders: list[TripOrderResponse] = []
    trip_stops: list[TripStopResponse] = []
    vehicle: Optional[VehicleResponse] = None
