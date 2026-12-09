import uuid
from datetime import datetime
from decimal import Decimal
from typing import Any, Optional

from sqlalchemy import DateTime, ForeignKey, Numeric, String, Text, func
from sqlalchemy.dialects.postgresql import ENUM as PGEnum
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.database import Base
from app.models.enums import VehicleStatus


class Vehicle(Base):
    __tablename__ = "vehicles"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    transporter_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("transporter_profiles.id"), nullable=False
    )
    vehicle_name: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    vehicle_type: Mapped[str] = mapped_column(Text, nullable=False)
    capacity_kg: Mapped[Decimal] = mapped_column(Numeric, nullable=False)
    capacity_m3: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    fuel_type: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    dimensions: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    status: Mapped[Optional[VehicleStatus]] = mapped_column(
        PGEnum(VehicleStatus, name="vehicle_status", create_type=False),
        nullable=True,
        server_default="available",
    )
    current_location_name: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    current_latitude: Mapped[Optional[float]] = mapped_column(nullable=True)
    current_longitude: Mapped[Optional[float]] = mapped_column(nullable=True)
    route_destination_name: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    route_destination_latitude: Mapped[Optional[float]] = mapped_column(nullable=True)
    route_destination_longitude: Mapped[Optional[float]] = mapped_column(nullable=True)
    available_from: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    available_until: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    max_trip_duration_hours: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    return_available_from: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    cargo_restrictions: Mapped[Optional[Any]] = mapped_column(JSONB, nullable=True, server_default="[]")
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )
    updated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=True
    )

    transporter: Mapped["TransporterProfile"] = relationship("TransporterProfile", back_populates="vehicles")
    trips: Mapped[list["Trip"]] = relationship("Trip", back_populates="vehicle")
