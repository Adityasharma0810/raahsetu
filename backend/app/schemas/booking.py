from datetime import datetime
from decimal import Decimal
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict

from app.models.enums import BookingStatus
from app.schemas.common import DecimalNumber


class BookingCreate(BaseModel):
    trip_id: UUID


class BookingResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    trip_id: UUID
    shipper_id: UUID
    status: Optional[BookingStatus] = None
    estimated_cost: Optional[DecimalNumber] = None
    confirmed_cost: Optional[DecimalNumber] = None
    accepted_at: Optional[datetime] = None
    cancelled_at: Optional[datetime] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None
