import uuid
from datetime import datetime
from decimal import Decimal
from typing import Optional

from sqlalchemy import Boolean, DateTime, ForeignKey, Numeric, Text, func
from sqlalchemy.dialects.postgresql import ENUM as PGEnum
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.database import Base
from app.models.enums import ShipmentStatus


class Shipment(Base):
    __tablename__ = "shipments"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    shipper_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("shipper_profiles.id"), nullable=False
    )
    pickup_location: Mapped[str] = mapped_column(Text, nullable=False)
    pickup_latitude: Mapped[float] = mapped_column(nullable=False)
    pickup_longitude: Mapped[float] = mapped_column(nullable=False)
    destination: Mapped[str] = mapped_column(Text, nullable=False)
    destination_latitude: Mapped[float] = mapped_column(nullable=False)
    destination_longitude: Mapped[float] = mapped_column(nullable=False)
    goods_type: Mapped[str] = mapped_column(Text, nullable=False)
    quantity_kg: Mapped[Decimal] = mapped_column(Numeric, nullable=False)
    is_perishable: Mapped[Optional[bool]] = mapped_column(Boolean, nullable=True, server_default="false")
    urgency: Mapped[Optional[str]] = mapped_column(Text, nullable=True, server_default="normal")
    pickup_time: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    pickup_window_end: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    delivery_deadline: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    vehicle_preference: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    additional_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    status: Mapped[Optional[ShipmentStatus]] = mapped_column(
        PGEnum(ShipmentStatus, name="shipment_status", create_type=False),
        nullable=True,
        server_default="pending",
    )
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )
    updated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=True
    )

    shipper: Mapped["ShipperProfile"] = relationship("ShipperProfile", back_populates="shipments")
    trip_orders: Mapped[list["TripOrder"]] = relationship("TripOrder", back_populates="shipment")
    trip_stops: Mapped[list["TripStop"]] = relationship("TripStop", back_populates="shipment")
    cancellation_records: Mapped[list["CancellationRecord"]] = relationship(
        "CancellationRecord", back_populates="shipment"
    )
