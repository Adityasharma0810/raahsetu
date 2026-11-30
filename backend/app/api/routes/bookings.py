from datetime import datetime, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import get_current_profile
from app.db.database import get_db
from app.models.enums import BookingStatus, TripStatus
from app.models.profile import Profile, ShipperProfile
from app.models.booking import Booking
from app.models.supporting import CancellationRecord
from app.models.trip import Trip, TripOrder
from app.models.vehicle import Vehicle
from app.schemas.booking import BookingCreate, BookingResponse

router = APIRouter(prefix="/api/bookings", tags=["bookings"])


def _get_trip_or_404(db: Session, trip_id: UUID, *, lock: bool = False) -> Trip:
    stmt = select(Trip).where(Trip.id == trip_id)
    if lock:
        stmt = stmt.with_for_update()
    trip = db.scalar(stmt)
    if not trip:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Trip not found.")
    return trip


def _get_booking_or_404(db: Session, booking_id: UUID, *, lock: bool = False) -> Booking:
    stmt = select(Booking).where(Booking.id == booking_id)
    if lock:
        stmt = stmt.with_for_update()
    booking = db.scalar(stmt)
    if not booking:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Booking not found.")
    return booking


def _transporter_owns_trip(db: Session, profile: Profile, trip: Trip) -> bool:
    if profile.role.value != "transporter":
        return False
    vehicle = db.get(Vehicle, trip.vehicle_id)
    return vehicle is not None and vehicle.transporter_id == profile.id


@router.post("", response_model=BookingResponse, status_code=status.HTTP_201_CREATED)
def create_booking(
    payload: BookingCreate,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    if current_profile.role.value != "shipper":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only shippers can create bookings.")
    if not db.get(ShipperProfile, current_profile.id):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Shipper profile not found.")

    trip = _get_trip_or_404(db, payload.trip_id, lock=True)

    if trip.status not in {TripStatus.proposed, TripStatus.accepted}:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Booking not allowed for this trip status.")

    has_shipment = db.scalar(
        select(TripOrder.id)
        .join(TripOrder.shipment)
        .where(TripOrder.trip_id == trip.id, TripOrder.shipment.has(shipper_id=current_profile.id))
        .limit(1)
    )
    if not has_shipment:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="You have no shipment in this trip.")

    booking = Booking(trip_id=trip.id, shipper_id=current_profile.id, status=BookingStatus.pending)
    db.add(booking)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Booking already exists for this trip and shipper.")
    db.refresh(booking)
    return booking


@router.get("", response_model=list[BookingResponse])
def list_bookings(
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    status_filter: BookingStatus | None = Query(default=None, alias="status"),
):
    stmt = select(Booking)
    if current_profile.role.value == "shipper":
        stmt = stmt.where(Booking.shipper_id == current_profile.id)
    elif current_profile.role.value == "transporter":
        stmt = stmt.join(Trip, Trip.id == Booking.trip_id).join(Vehicle, Vehicle.id == Trip.vehicle_id).where(
            Vehicle.transporter_id == current_profile.id
        )
    elif current_profile.role.value == "admin":
        pass
    else:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed.")
    if status_filter is not None:
        stmt = stmt.where(Booking.status == status_filter)
    stmt = stmt.order_by(Booking.created_at.desc()).offset(offset).limit(limit)
    return list(db.scalars(stmt).all())


@router.get("/{booking_id}", response_model=BookingResponse)
def get_booking(
    booking_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    booking = _get_booking_or_404(db, booking_id)
    trip = db.get(Trip, booking.trip_id)
    if current_profile.role.value == "admin":
        return booking
    if current_profile.role.value == "shipper" and booking.shipper_id == current_profile.id:
        return booking
    if current_profile.role.value == "transporter" and trip and _transporter_owns_trip(db, current_profile, trip):
        return booking
    raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to view this booking.")


@router.patch("/{booking_id}/accept", response_model=BookingResponse)
def accept_booking(
    booking_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    booking = _get_booking_or_404(db, booking_id, lock=True)
    trip = db.get(Trip, booking.trip_id)
    if not trip or not _transporter_owns_trip(db, current_profile, trip):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only the owning transporter can accept this booking.")
    if booking.status != BookingStatus.pending:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only pending bookings can be accepted.")
    booking.status = BookingStatus.accepted
    booking.accepted_at = datetime.now(timezone.utc)
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(booking)
    return booking


@router.patch("/{booking_id}/reject", response_model=BookingResponse)
def reject_booking(
    booking_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    booking = _get_booking_or_404(db, booking_id, lock=True)
    trip = db.get(Trip, booking.trip_id)
    if not trip or not _transporter_owns_trip(db, current_profile, trip):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only the owning transporter can reject this booking.")
    if booking.status != BookingStatus.pending:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only pending bookings can be rejected.")
    booking.status = BookingStatus.rejected
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(booking)
    return booking


@router.patch("/{booking_id}/cancel", response_model=BookingResponse)
def cancel_booking(
    booking_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    booking = _get_booking_or_404(db, booking_id, lock=True)
    trip = db.get(Trip, booking.trip_id)
    is_shipper_owner = current_profile.role.value == "shipper" and booking.shipper_id == current_profile.id
    is_transporter_owner = current_profile.role.value == "transporter" and trip and _transporter_owns_trip(db, current_profile, trip)
    is_admin = current_profile.role.value == "admin"
    if not (is_shipper_owner or is_transporter_owner or is_admin):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to cancel this booking.")
    if booking.status in {BookingStatus.cancelled, BookingStatus.completed}:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Booking cannot be cancelled in its current state.")
    booking.status = BookingStatus.cancelled
    booking.cancelled_at = datetime.now(timezone.utc)
    db.add(
        CancellationRecord(
            booking_id=booking.id,
            trip_id=booking.trip_id,
            cancelled_by=current_profile.id,
            cancellation_type="booking_cancel",
            reason=None,
        )
    )
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(booking)
    return booking
