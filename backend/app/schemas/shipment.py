from datetime import datetime
from decimal import Decimal
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import ShipmentStatus
from app.schemas.common import DecimalNumber


class ShipmentCreate(BaseModel):
    pickup_location: str
    pickup_latitude: float
    pickup_longitude: float
    destination: str
    destination_latitude: float
    destination_longitude: float
    goods_type: str
    quantity_kg: Decimal = Field(..., gt=0)
    is_perishable: Optional[bool] = False
    urgency: Optional[str] = "normal"
    pickup_time: datetime
    pickup_window_end: Optional[datetime] = None
    delivery_deadline: datetime
    vehicle_preference: Optional[str] = None
    additional_notes: Optional[str] = None


class ShipmentUpdate(BaseModel):
    pickup_location: Optional[str] = None
    pickup_latitude: Optional[float] = None
    pickup_longitude: Optional[float] = None
    destination: Optional[str] = None
    destination_latitude: Optional[float] = None
    destination_longitude: Optional[float] = None
    goods_type: Optional[str] = None
    quantity_kg: Optional[Decimal] = Field(default=None, gt=0)
    is_perishable: Optional[bool] = None
    urgency: Optional[str] = None
    pickup_time: Optional[datetime] = None
    pickup_window_end: Optional[datetime] = None
    delivery_deadline: Optional[datetime] = None
    vehicle_preference: Optional[str] = None
    additional_notes: Optional[str] = None


class ShipmentResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    shipper_id: UUID
    pickup_location: str
    pickup_latitude: float
    pickup_longitude: float
    destination: str
    destination_latitude: float
    destination_longitude: float
    goods_type: str
    quantity_kg: DecimalNumber
    is_perishable: Optional[bool] = None
    urgency: Optional[str] = None
    pickup_time: datetime
    pickup_window_end: Optional[datetime] = None
    delivery_deadline: datetime
    vehicle_preference: Optional[str] = None
    additional_notes: Optional[str] = None
    status: Optional[ShipmentStatus] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None
