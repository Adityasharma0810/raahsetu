from datetime import datetime
from decimal import Decimal
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict

from app.models.enums import AssignmentStatus, StopType, TripStatus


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
    created_at: Optional[datetime] = None


class TripOrderResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    trip_id: UUID
    shipment_id: UUID
    assignment_status: Optional[AssignmentStatus] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None


class TripResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    vehicle_id: UUID
    optimization_run_id: Optional[UUID] = None
    status: Optional[TripStatus] = None
    total_distance_km: Optional[Decimal] = None
    estimated_duration_hours: Optional[Decimal] = None
    estimated_total_cost: Optional[Decimal] = None
    actual_total_cost: Optional[Decimal] = None
    total_cargo_kg: Optional[Decimal] = None
    proposed_at: Optional[datetime] = None
    accepted_at: Optional[datetime] = None
    started_at: Optional[datetime] = None
    completed_at: Optional[datetime] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None
