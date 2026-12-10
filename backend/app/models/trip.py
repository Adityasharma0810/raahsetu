import uuid
from datetime import datetime
from decimal import Decimal
from typing import Optional

from sqlalchemy import Boolean, DateTime, ForeignKey, Integer, Numeric, Text, func
from sqlalchemy.dialects.postgresql import ENUM as PGEnum
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.database import Base
from app.models.enums import AssignmentStatus, StopType, TripStatus


class Trip(Base):
    __tablename__ = "trips"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    vehicle_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("vehicles.id"), nullable=False
    )
    optimization_run_id: Mapped[Optional[uuid.UUID]] = mapped_column(
        UUID(as_uuid=True), ForeignKey("optimization_runs.id"), nullable=True
    )
    status: Mapped[Optional[TripStatus]] = mapped_column(
        PGEnum(TripStatus, name="trip_status", create_type=False),
        nullable=True,
        server_default="proposed",
    )
    total_distance_km: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    estimated_duration_hours: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    estimated_total_cost: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    actual_total_cost: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    total_cargo_kg: Mapped[Optional[Decimal]] = mapped_column(Numeric, nullable=True)
    proposed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )
    accepted_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    started_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    completed_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )
    updated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=True
    )

    vehicle: Mapped["Vehicle"] = relationship("Vehicle", back_populates="trips")
    optimization_run: Mapped[Optional["OptimizationRun"]] = relationship(
        "OptimizationRun", back_populates="trips"
    )
    trip_orders: Mapped[list["TripOrder"]] = relationship("TripOrder", back_populates="trip")
    trip_stops: Mapped[list["TripStop"]] = relationship("TripStop", back_populates="trip")
    bookings: Mapped[list["Booking"]] = relationship("Booking", back_populates="trip")
    status_history: Mapped[list["TripStatusHistory"]] = relationship(
        "TripStatusHistory", back_populates="trip"
    )
    cancellation_records: Mapped[list["CancellationRecord"]] = relationship(
        "CancellationRecord", back_populates="trip"
    )


class TripOrder(Base):
    __tablename__ = "trip_orders"

    # NOTE: DB has a partial unique index `one_active_trip_per_shipment` on (shipment_id)
    # WHERE assignment_status IN ('proposed','accepted','in_transit').
    # This enforces: a shipment cannot have multiple active trip assignments.
    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    trip_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("trips.id"), nullable=False
    )
    shipment_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("shipments.id"), nullable=False
    )
    assignment_status: Mapped[Optional[AssignmentStatus]] = mapped_column(
        PGEnum(AssignmentStatus, name="assignment_status", create_type=False),
        nullable=True,
        server_default="proposed",
    )
    is_return_leg: Mapped[bool] = mapped_column(Boolean, nullable=False, server_default="false")
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )
    updated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=True
    )

    trip: Mapped["Trip"] = relationship("Trip", back_populates="trip_orders")
    shipment: Mapped["Shipment"] = relationship("Shipment", back_populates="trip_orders")
    cost_allocation: Mapped[Optional["CostAllocation"]] = relationship(
        "CostAllocation", back_populates="trip_order", uselist=False
    )


class TripStop(Base):
    __tablename__ = "trip_stops"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    trip_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("trips.id"), nullable=False
    )
    shipment_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("shipments.id"), nullable=False
    )
    stop_type: Mapped[StopType] = mapped_column(
        PGEnum(StopType, name="stop_type", create_type=False), nullable=False
    )
    stop_sequence: Mapped[int] = mapped_column(Integer, nullable=False)
    location_name: Mapped[str] = mapped_column(Text, nullable=False)
    latitude: Mapped[float] = mapped_column(nullable=False)
    longitude: Mapped[float] = mapped_column(nullable=False)
    planned_arrival: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    actual_arrival: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True), nullable=True)
    completed: Mapped[Optional[bool]] = mapped_column(Boolean, nullable=True, server_default="false")
    is_return_leg: Mapped[bool] = mapped_column(Boolean, nullable=False, server_default="false")
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )

    trip: Mapped["Trip"] = relationship("Trip", back_populates="trip_stops")
    shipment: Mapped["Shipment"] = relationship("Shipment", back_populates="trip_stops")


class TripStatusHistory(Base):
    __tablename__ = "trip_status_history"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=func.gen_random_uuid()
    )
    trip_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("trips.id"), nullable=False
    )
    old_status: Mapped[Optional[TripStatus]] = mapped_column(
        PGEnum(TripStatus, name="trip_status", create_type=False), nullable=True
    )
    new_status: Mapped[TripStatus] = mapped_column(
        PGEnum(TripStatus, name="trip_status", create_type=False), nullable=False
    )
    changed_by: Mapped[Optional[uuid.UUID]] = mapped_column(
        UUID(as_uuid=True), ForeignKey("profiles.id"), nullable=True
    )
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=True
    )

    trip: Mapped["Trip"] = relationship("Trip", back_populates="status_history")
    changed_by_profile: Mapped[Optional["Profile"]] = relationship(
        "Profile", back_populates="trip_status_changes"
    )
