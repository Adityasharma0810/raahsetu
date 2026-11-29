from datetime import datetime
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, field_validator

from app.models.enums import UserRole


class ProfileCreate(BaseModel):
    full_name: str
    business_name: Optional[str] = None
    category: Optional[str] = None
    base_location_name: Optional[str] = None
    base_latitude: Optional[float] = None
    base_longitude: Optional[float] = None
    phone: Optional[str] = None
    role: UserRole
    village: Optional[str] = None
    district: Optional[str] = None
    state: Optional[str] = None

    @field_validator("role")
    @classmethod
    def reject_admin_role(cls, v: UserRole) -> UserRole:
        if v == UserRole.admin:
            raise ValueError("role must be 'shipper' or 'transporter' (admin not allowed)")
        return v


class ProfileUpdate(BaseModel):
    full_name: Optional[str] = None
    business_name: Optional[str] = None
    category: Optional[str] = None
    base_location_name: Optional[str] = None
    base_latitude: Optional[float] = None
    base_longitude: Optional[float] = None
    phone: Optional[str] = None
    village: Optional[str] = None
    district: Optional[str] = None
    state: Optional[str] = None


class ProfileResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    full_name: str
    business_name: Optional[str] = None
    category: Optional[str] = None
    base_location_name: Optional[str] = None
    base_latitude: Optional[float] = None
    base_longitude: Optional[float] = None
    phone: Optional[str] = None
    role: UserRole
    village: Optional[str] = None
    district: Optional[str] = None
    state: Optional[str] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None
