from datetime import datetime
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, field_validator

from app.models.enums import UserRole


class ProfileCreate(BaseModel):
    full_name: str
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


class ProfileResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    full_name: str
    phone: Optional[str] = None
    role: UserRole
    village: Optional[str] = None
    district: Optional[str] = None
    state: Optional[str] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None
