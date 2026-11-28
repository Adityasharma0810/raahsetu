import uuid
from datetime import datetime
from decimal import Decimal
from typing import Optional

from sqlalchemy import DateTime, ForeignKey, Numeric, Text, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.database import Base


class CancellationRecord(Base):
    __tablename__ = "cancellation_records"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    trip_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        UUID(as_uuid=True), ForeignKey("trips.id"), nullable=True
    )
    booking_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        UUID(as_uuid=True), ForeignKey("bookings.id"), nullable=True
    )
    shipment_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        UUID(as_uuid=True), ForeignKey("shipments.id"), nullable=True
    )
    cancelled_by: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("profiles.id"), nullable=False
    )
    reason: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    cancellation_type: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    penalty_amount: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True, server_default="0")
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )

    trip: Mapped[Optional["Trip"]] = relationship("Trip", back_populates="cancellation_records")
    booking: Mapped[Optional["Booking"]] = relationship("Booking", back_populates="cancellation_records")
    shipment: Mapped[Optional["Shipment"]] = relationship("Shipment", back_populates="cancellation_records")
    cancelled_by_profile: Mapped["Profile"] = relationship(
        "Profile", back_populates="cancellations_made"
    )
