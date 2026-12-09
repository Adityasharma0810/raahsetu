from datetime import datetime
from decimal import Decimal
from typing import Any, Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import VehicleStatus
from app.schemas.common import DecimalNumber


class VehicleCreate(BaseModel):
    vehicle_name: Optional[str] = None
    vehicle_type: str
    capacity_kg: Decimal = Field(..., gt=0)
    capacity_m3: Optional[Decimal] = Field(default=None, gt=0)
    fuel_type: Optional[str] = None
    dimensions: Optional[str] = None
    current_location_name: Optional[str] = None
    current_latitude: Optional[float] = None
    current_longitude: Optional[float] = None
    route_destination_name: Optional[str] = None
    route_destination_latitude: Optional[float] = None
    route_destination_longitude: Optional[float] = None
    available_from: Optional[datetime] = None
    available_until: Optional[datetime] = None
    return_available_from: Optional[datetime] = None
    max_trip_duration_hours: Optional[Decimal] = Field(default=None, gt=0)
    cargo_restrictions: Optional[Any] = None


class VehicleUpdate(BaseModel):
    vehicle_name: Optional[str] = None
    vehicle_type: Optional[str] = None
    capacity_kg: Optional[Decimal] = Field(default=None, gt=0)
    capacity_m3: Optional[Decimal] = Field(default=None, gt=0)
    fuel_type: Optional[str] = None
    dimensions: Optional[str] = None
    current_location_name: Optional[str] = None
    current_latitude: Optional[float] = None
    current_longitude: Optional[float] = None
    route_destination_name: Optional[str] = None
    route_destination_latitude: Optional[float] = None
    route_destination_longitude: Optional[float] = None
    available_from: Optional[datetime] = None
    available_until: Optional[datetime] = None
    return_available_from: Optional[datetime] = None
    max_trip_duration_hours: Optional[Decimal] = Field(default=None, gt=0)
    cargo_restrictions: Optional[Any] = None


class VehicleResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    transporter_id: UUID
    vehicle_name: Optional[str] = None
    vehicle_type: str
    capacity_kg: DecimalNumber
    capacity_m3: Optional[DecimalNumber] = None
    fuel_type: Optional[str] = None
    dimensions: Optional[str] = None
    status: Optional[VehicleStatus] = None
    current_location_name: Optional[str] = None
    current_latitude: Optional[float] = None
    current_longitude: Optional[float] = None
    route_destination_name: Optional[str] = None
    route_destination_latitude: Optional[float] = None
    route_destination_longitude: Optional[float] = None
    available_from: Optional[datetime] = None
    available_until: Optional[datetime] = None
    max_trip_duration_hours: Optional[DecimalNumber] = None
    return_available_from: Optional[datetime] = None
    cargo_restrictions: Optional[Any] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None
