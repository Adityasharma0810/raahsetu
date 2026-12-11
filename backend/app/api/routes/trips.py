from datetime import datetime, timezone
from decimal import Decimal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, joinedload, selectinload

from app.api.deps import get_current_profile
from app.db.database import get_db
from app.models.enums import AssignmentStatus, ShipmentStatus, StopType, TripStatus, VehicleStatus
from app.models.profile import Profile
from app.models.shipment import Shipment
from app.models.trip import Trip, TripOrder, TripStatusHistory, TripStop
from app.models.vehicle import Vehicle
from app.schemas.trip import TripCreate, TripRerouteRequest, TripResponse

router = APIRouter(prefix="/api/trips", tags=["trips"])

_TRIP_LIST_RELATIONSHIPS = (
    joinedload(Trip.vehicle),
    selectinload(Trip.trip_orders),
    selectinload(Trip.trip_stops),
)


@router.post("", response_model=TripResponse, status_code=status.HTTP_201_CREATED)
def create_trip(
    payload: TripCreate,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    if current_profile.role.value != "transporter":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only transporters can create trips.")
    vehicle = db.scalar(select(Vehicle).where(Vehicle.id == payload.vehicle_id).with_for_update())
    if vehicle is None or vehicle.transporter_id != current_profile.id:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Available vehicle not found.")
    if vehicle.status != VehicleStatus.available:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Vehicle is not available.")
    if len(set(payload.shipment_ids)) != len(payload.shipment_ids):
        raise HTTPException(status_code=422, detail="Shipment IDs must be unique.")

    shipments = list(db.scalars(
        select(Shipment)
        .where(Shipment.id.in_(payload.shipment_ids))
        .order_by(Shipment.id)
        .with_for_update()
    ).all())
    if len(shipments) != len(payload.shipment_ids):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="One or more shipments were not found.")
    if any(s.status != ShipmentStatus.pending for s in shipments):
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="One or more shipments are no longer available.")
    active_order = select(TripOrder.id).where(
        TripOrder.shipment_id.in_(payload.shipment_ids),
        TripOrder.assignment_status.in_({AssignmentStatus.proposed, AssignmentStatus.accepted, AssignmentStatus.in_transit}),
    ).limit(1)
    if db.scalar(active_order):
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="A shipment already has an active trip.")
    total_weight = sum((s.quantity_kg for s in shipments), start=0)
    if total_weight > vehicle.capacity_kg:
        raise HTTPException(status_code=422, detail="Shipment weight exceeds vehicle capacity.")

    trip = Trip(
        vehicle_id=vehicle.id,
        status=TripStatus.proposed,
        total_distance_km=payload.total_distance_km,
        estimated_duration_hours=payload.estimated_duration_hours,
        estimated_total_cost=payload.estimated_total_cost,
        total_cargo_kg=total_weight,
    )
    db.add(trip)
    db.flush()
    sequence = 1
    for shipment in shipments:
        db.add(TripOrder(trip_id=trip.id, shipment_id=shipment.id, assignment_status=AssignmentStatus.proposed))
        db.add(TripStop(trip_id=trip.id, shipment_id=shipment.id, stop_type=StopType.pickup,
                        stop_sequence=sequence, location_name=shipment.pickup_location,
                        latitude=shipment.pickup_latitude, longitude=shipment.pickup_longitude))
        sequence += 1
        db.add(TripStop(trip_id=trip.id, shipment_id=shipment.id, stop_type=StopType.delivery,
                        stop_sequence=sequence, location_name=shipment.destination,
                        latitude=shipment.destination_latitude, longitude=shipment.destination_longitude))
        sequence += 1
        shipment.status = ShipmentStatus.proposed
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="A shipment or vehicle was assigned concurrently.") from exc
    except Exception:
        db.rollback()
        raise
    db.refresh(trip)
    return trip


@router.patch("/{trip_id}/reroute", response_model=TripResponse)
def reroute_trip(
    trip_id: UUID,
    payload: TripRerouteRequest,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    trip = _get_trip_or_404(db, trip_id, lock=True)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status not in {TripStatus.accepted, TripStatus.in_transit}:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Only accepted or in_transit trips can be rerouted.",
        )
    base_km = (
        Decimal(str(trip.total_distance_km))
        if trip.total_distance_km is not None
        else Decimal("0")
    )
    base_hours = (
        Decimal(str(trip.estimated_duration_hours))
        if trip.estimated_duration_hours is not None
        else Decimal("0")
    )
    extra_hours = Decimal(payload.additional_minutes) / Decimal(60)
    trip.total_distance_km = base_km + payload.additional_km
    trip.estimated_duration_hours = (base_hours + extra_hours).quantize(Decimal("0.01"))
    trip.updated_at = datetime.now(timezone.utc)
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(trip)
    return trip


def _get_trip_or_404(db: Session, trip_id: UUID, *, lock: bool = False) -> Trip:
    stmt = select(Trip).where(Trip.id == trip_id)
    if lock:
        stmt = stmt.with_for_update()
    trip = db.scalar(stmt)
    if not trip:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Trip not found.")
    return trip


def _get_vehicle_for_trip(db: Session, trip: Trip, *, lock: bool = False) -> Vehicle | None:
    stmt = select(Vehicle).where(Vehicle.id == trip.vehicle_id)
    if lock:
        stmt = stmt.with_for_update()
    return db.scalar(stmt)


def _transporter_owns_trip(db: Session, profile: Profile, trip: Trip) -> bool:
    if profile.role.value != "transporter":
        return False
    vehicle = _get_vehicle_for_trip(db, trip)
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
    status_filter: TripStatus | None = Query(default=None, alias="status"),
):
    stmt = select(Trip).options(*_TRIP_LIST_RELATIONSHIPS)
    if status_filter is not None:
        stmt = stmt.where(Trip.status == status_filter)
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
    status_filter: TripStatus | None = Query(default=None, alias="status"),
):
    stmt = select(Trip).options(*_TRIP_LIST_RELATIONSHIPS)
    if status_filter is not None:
        stmt = stmt.where(Trip.status == status_filter)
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
    trip = _get_trip_or_404(db, trip_id, lock=True)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status != TripStatus.proposed:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only proposed trips can be accepted.")
    old_status = trip.status
    trip.status = TripStatus.accepted
    trip.accepted_at = datetime.now(timezone.utc)
    for order in trip.trip_orders:
        order.assignment_status = AssignmentStatus.accepted
        order.shipment.status = ShipmentStatus.booked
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
    trip = _get_trip_or_404(db, trip_id, lock=True)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status != TripStatus.proposed:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only proposed trips can be rejected.")
    old_status = trip.status
    trip.status = TripStatus.rejected
    for order in trip.trip_orders:
        if order.assignment_status not in {
            AssignmentStatus.proposed,
            AssignmentStatus.accepted,
            AssignmentStatus.in_transit,
        }:
            continue
        order.assignment_status = AssignmentStatus.released
        if order.shipment.status not in {ShipmentStatus.delivered, ShipmentStatus.cancelled}:
            order.shipment.status = ShipmentStatus.pending
    db.add(TripStatusHistory(trip_id=trip.id, old_status=old_status, new_status=TripStatus.rejected, changed_by=current_profile.id))
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(trip)
    return trip


@router.patch("/{trip_id}/cancel", response_model=TripResponse)
def cancel_trip(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    trip = _get_trip_or_404(db, trip_id, lock=True)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status in {TripStatus.completed, TripStatus.cancelled}:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Trip cannot be cancelled in its current state.")
    old_status = trip.status
    trip.status = TripStatus.cancelled
    vehicle = _get_vehicle_for_trip(db, trip, lock=True)
    if vehicle and vehicle.status == VehicleStatus.on_trip:
        vehicle.status = VehicleStatus.available
    for order in trip.trip_orders:
        order.assignment_status = AssignmentStatus.released
        if order.shipment.status not in {ShipmentStatus.delivered, ShipmentStatus.cancelled}:
            order.shipment.status = ShipmentStatus.pending
    db.add(TripStatusHistory(trip_id=trip.id, old_status=old_status, new_status=TripStatus.cancelled, changed_by=current_profile.id))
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
    trip = _get_trip_or_404(db, trip_id, lock=True)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status != TripStatus.accepted:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only accepted trips can be started.")
    vehicle = _get_vehicle_for_trip(db, trip, lock=True)
    if not vehicle:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Trip vehicle not found.")
    old_status = trip.status
    trip.status = TripStatus.in_transit
    trip.started_at = datetime.now(timezone.utc)
    vehicle.status = VehicleStatus.on_trip
    for order in trip.trip_orders:
        order.assignment_status = AssignmentStatus.in_transit
        order.shipment.status = ShipmentStatus.in_transit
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
    trip = _get_trip_or_404(db, trip_id, lock=True)
    _require_trip_manage_permission(db, current_profile, trip)
    if trip.status != TripStatus.in_transit:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Only in_transit trips can be completed.")
    vehicle = _get_vehicle_for_trip(db, trip, lock=True)
    if not vehicle:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Trip vehicle not found.")
    old_status = trip.status
    trip.status = TripStatus.completed
    trip.completed_at = datetime.now(timezone.utc)
    vehicle.status = VehicleStatus.available
    for order in trip.trip_orders:
        order.assignment_status = AssignmentStatus.completed
        order.shipment.status = ShipmentStatus.delivered
    db.add(TripStatusHistory(trip_id=trip.id, old_status=old_status, new_status=TripStatus.completed, changed_by=current_profile.id))
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(trip)
    return trip
