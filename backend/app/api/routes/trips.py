from datetime import datetime, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_profile
from app.db.database import get_db
from app.models.enums import TripStatus, VehicleStatus
from app.models.profile import Profile
from app.models.trip import Trip, TripOrder, TripStatusHistory
from app.models.vehicle import Vehicle
from app.schemas.trip import TripResponse

router = APIRouter(prefix="/api/trips", tags=["trips"])


def _get_trip_or_404(db: Session, trip_id: UUID) -> Trip:
    trip = db.get(Trip, trip_id)
    if not trip:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Trip not found.")
    return trip


def _transporter_owns_trip(db: Session, profile: Profile, trip: Trip) -> bool:
    if profile.role.value != "transporter":
        return False
    vehicle = db.get(Vehicle, trip.vehicle_id)
    return vehicle is not None and vehicle.transporter_id == profile.id


def _shipper_has_shipment_in_trip(db: Session, profile: Profile, trip_id: UUID) -> bool:
    if profile.role.value != "shipper":
        return False
    stmt = (
        select(TripOrder.id)
        .join(TripOrder.shipment)
        .where(TripOrder.trip_id == trip_id, TripOrder.shipment.has(shipper_id=profile.id))
        .limit(1)
    )
    return db.scalar(stmt) is not None


def _require_trip_manage_permission(db: Session, profile: Profile, trip: Trip):
    if not _transporter_owns_trip(db, profile, trip):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only the owning transporter can manage this trip.")


@router.get("", response_model=list[TripResponse])
def list_trips(
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
):
    stmt = select(Trip)
    if current_profile.role.value == "admin":
        pass
    elif current_profile.role.value == "transporter":
        stmt = stmt.join(Vehicle, Vehicle.id == Trip.vehicle_id).where(Vehicle.transporter_id == current_profile.id)
    elif current_profile.role.value == "shipper":
        stmt = (
            stmt.join(TripOrder, TripOrder.trip_id == Trip.id)
            .join(TripOrder.shipment)
            .where(TripOrder.shipment.has(shipper_id=current_profile.id))
            .distinct()
        )
    else:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed.")
    stmt = stmt.order_by(Trip.created_at.desc()).offset(offset).limit(limit)
    return list(db.scalars(stmt).all())


@router.get("/my", response_model=list[TripResponse])
def list_my_trips(
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
):
    stmt = select(Trip)
    if current_profile.role.value == "transporter":
        stmt = stmt.join(Vehicle, Vehicle.id == Trip.vehicle_id).where(Vehicle.transporter_id == current_profile.id)
    elif current_profile.role.value == "shipper":
        stmt = (
            stmt.join(TripOrder, TripOrder.trip_id == Trip.id)
            .join(TripOrder.shipment)
            .where(TripOrder.shipment.has(shipper_id=current_profile.id))
            .distinct()
        )
    else:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only transporters or shippers have 'my trips'.")
    stmt = stmt.order_by(Trip.created_at.desc()).offset(offset).limit(limit)
    return list(db.scalars(stmt).all())


@router.get("/{trip_id}", response_model=TripResponse)
def get_trip(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    trip = _get_trip_or_404(db, trip_id)
    if current_profile.role.value == "admin":
        return trip
    if _transporter_owns_trip(db, current_profile, trip):
        return trip
    if _shipper_has_shipment_in_trip(db, current_profile, trip_id):
        return trip
    raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to view this trip.")


@router.patch("/{trip_id}/accept", response_model=TripResponse)
def accept_trip(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    trip = _get_trip_or_404(db, trip_id)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status != TripStatus.proposed:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only proposed trips can be accepted.")
    old_status = trip.status
    trip.status = TripStatus.accepted
    trip.accepted_at = datetime.now(timezone.utc)
    db.add(TripStatusHistory(trip_id=trip.id, old_status=old_status, new_status=TripStatus.accepted, changed_by=current_profile.id))
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(trip)
    return trip


@router.patch("/{trip_id}/reject", response_model=TripResponse)
def reject_trip(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    trip = _get_trip_or_404(db, trip_id)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status != TripStatus.proposed:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only proposed trips can be rejected.")
    old_status = trip.status
    trip.status = TripStatus.rejected
    db.add(TripStatusHistory(trip_id=trip.id, old_status=old_status, new_status=TripStatus.rejected, changed_by=current_profile.id))
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(trip)
    return trip


@router.patch("/{trip_id}/start", response_model=TripResponse)
def start_trip(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    trip = _get_trip_or_404(db, trip_id)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status != TripStatus.accepted:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only accepted trips can be started.")
    vehicle = db.get(Vehicle, trip.vehicle_id)
    if not vehicle:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Trip vehicle not found.")
    old_status = trip.status
    trip.status = TripStatus.in_transit
    trip.started_at = datetime.now(timezone.utc)
    vehicle.status = VehicleStatus.on_trip
    db.add(TripStatusHistory(trip_id=trip.id, old_status=old_status, new_status=TripStatus.in_transit, changed_by=current_profile.id))
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(trip)
    return trip


@router.patch("/{trip_id}/complete", response_model=TripResponse)
def complete_trip(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    trip = _get_trip_or_404(db, trip_id)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status != TripStatus.in_transit:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only in_transit trips can be completed.")
    vehicle = db.get(Vehicle, trip.vehicle_id)
    if not vehicle:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Trip vehicle not found.")
    old_status = trip.status
    trip.status = TripStatus.completed
    trip.completed_at = datetime.now(timezone.utc)
    vehicle.status = VehicleStatus.available
    db.add(TripStatusHistory(trip_id=trip.id, old_status=old_status, new_status=TripStatus.completed, changed_by=current_profile.id))
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(trip)
    return trip