import uuid
from datetime import datetime
from typing import Optional

from sqlalchemy import DateTime, Float, ForeignKey, String, Text, func
from sqlalchemy.dialects.postgresql import ENUM as PGEnum
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.database import Base
from app.models.enums import UserRole


class Profile(Base):
    __tablename__ = "profiles"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True)
    full_name: Mapped[str] = mapped_column(Text, nullable=False)
    business_name: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    category: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    base_location_name: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    base_latitude: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    base_longitude: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    phone: Mapped[Optional[str]] = mapped_column(Text, nullable=True, unique=True)
    role: Mapped[UserRole] = mapped_column(
        PGEnum(UserRole, name="user_role", create_type=False), nullable=False
    )
    village: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    district: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    state: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )
    updated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=True
    )

    shipper_profile: Mapped[Optional["ShipperProfile"]] = relationship(
        "ShipperProfile", back_populates="profile", uselist=False
    )
    transporter_profile: Mapped[Optional["TransporterProfile"]] = relationship(
        "TransporterProfile", back_populates="profile", uselist=False
    )
    optimization_runs_requested: Mapped[list["OptimizationRun"]] = relationship(
        "OptimizationRun", back_populates="requested_by_profile"
    )
    trip_status_changes: Mapped[list["TripStatusHistory"]] = relationship(
        "TripStatusHistory", back_populates="changed_by_profile"
    )
    cancellations_made: Mapped[list["CancellationRecord"]] = relationship(
        "CancellationRecord", back_populates="cancelled_by_profile"
    )


class ShipperProfile(Base):
    __tablename__ = "shipper_profiles"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("profiles.id"), primary_key=True
    )
    preferred_pickup_location: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )

    profile: Mapped["Profile"] = relationship("Profile", back_populates="shipper_profile")
    shipments: Mapped[list["Shipment"]] = relationship("Shipment", back_populates="shipper")
    bookings: Mapped[list["Booking"]] = relationship("Booking", back_populates="shipper")


class TransporterProfile(Base):
    __tablename__ = "transporter_profiles"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("profiles.id"), primary_key=True
    )
    operating_area: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    accepts_return_loads: Mapped[Optional[bool]] = mapped_column(nullable=True, server_default="true")
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )

    profile: Mapped["Profile"] = relationship("Profile", back_populates="transporter_profile")
    vehicles: Mapped[list["Vehicle"]] = relationship("Vehicle", back_populates="transporter")
