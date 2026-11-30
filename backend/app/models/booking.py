import uuid
from datetime import datetime
from decimal import Decimal
from typing import Optional

from sqlalchemy import DateTime, ForeignKey, Numeric, Text, UniqueConstraint, func
from sqlalchemy.dialects.postgresql import ENUM as PGEnum
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.database import Base
from app.models.enums import BookingStatus


class Booking(Base):
    __tablename__ = "bookings"
    __table_args__ = (
        UniqueConstraint("trip_id", "shipper_id", name="uq_bookings_trip_shipper"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    trip_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("trips.id"), nullable=False
    )
    shipper_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("shipper_profiles.id"), nullable=False
    )
    status: Mapped[Optional[BookingStatus]] = mapped_column(
        PGEnum(BookingStatus, name="booking_status", create_type=False),
        nullable=True,
        server_default="pending",
    )
    estimated_cost: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    confirmed_cost: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    accepted_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    cancelled_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )
    updated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=True
    )

    trip: Mapped["Trip"] = relationship("Trip", back_populates="bookings")
    shipper: Mapped["ShipperProfile"] = relationship("ShipperProfile", back_populates="bookings")
    cancellation_records: Mapped[list["CancellationRecord"]] = relationship(
        "CancellationRecord", back_populates="booking"
    )


class CostAllocation(Base):
    __tablename__ = "cost_allocations"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    trip_order_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("trip_orders.id"), nullable=False, unique=True
    )
    estimated_amount: Mapped[Decimal] = mapped_column(Numeric, nullable=False)
    final_amount: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    allocation_method: Mapped[Optional[str]] = mapped_column(
        Text, nullable=True, server_default="quantity_distance"
    )
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )
    updated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=True
    )

    trip_order: Mapped["TripOrder"] = relationship("TripOrder", back_populates="cost_allocation")
