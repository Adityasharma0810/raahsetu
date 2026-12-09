from datetime import datetime, timezone
from uuid import UUID

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_profile
from app.db.database import get_db
from app.models.enums import AssignmentStatus, ShipmentStatus
from app.models.profile import Profile, ShipperProfile
from app.models.supporting import CancellationRecord
from app.models.shipment import Shipment
from app.models.trip import TripOrder
from app.optimization import service as optimization_service
from app.schemas.shipment import ShipmentCreate, ShipmentResponse, ShipmentUpdate

router = APIRouter(prefix="/api/shipments", tags=["shipments"])

# The Flutter UI exposes Standard/Priority/Critical, while the database check
# constraint accepts only normal/urgent. Normalize at the API boundary so both
# vocabularies work without changing the stored canonical values.
_URGENCY_ALIASES = {
    "standard": "normal",
    "priority": "urgent",
    "critical": "urgent",
}


def _normalize_urgency(value: str | None) -> str | None:
    if value is None:
        return None
    normalized = _URGENCY_ALIASES.get(value.strip().lower(), value.strip().lower())
    if normalized not in {"normal", "urgent"}:
        raise HTTPException(
            status_code=422,
            detail=(
                "Urgency must be normal or urgent. "
                "Standard, priority and critical are accepted as aliases."
            ),
        )
    return normalized


def _commit(db: Session) -> None:
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise


def _validate_schedule(pickup: datetime | None, window_end: datetime | None, deadline: datetime | None) -> None:
    if pickup is None or deadline is None:
        raise HTTPException(status_code=422, detail="pickup_time and delivery_deadline are required.")
    pickup = pickup.replace(tzinfo=pickup.tzinfo or timezone.utc)
    deadline = deadline.replace(tzinfo=deadline.tzinfo or timezone.utc)
    if deadline <= pickup:
        raise HTTPException(status_code=422, detail="delivery_deadline must be after pickup_time.")
    if deadline <= datetime.now(timezone.utc):
        raise HTTPException(status_code=422, detail="delivery_deadline must be in the future.")
    if window_end is not None:
        window_end = window_end.replace(tzinfo=window_end.tzinfo or timezone.utc)
        if not pickup <= window_end <= deadline:
            raise HTTPException(status_code=422, detail="pickup_window_end must be between pickup_time and delivery_deadline.")


def _require_shipper_profile(db: Session, profile: Profile) -> ShipperProfile:
    if profile.role.value != "shipper":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only shippers can perform this action.")
    sp = db.get(ShipperProfile, profile.id)
    if not sp:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Shipper profile not found. Complete shipper setup first.",
        )
    return sp


def _get_shipment_or_404(db: Session, shipment_id: UUID, *, lock: bool = False) -> Shipment:
    stmt = select(Shipment).where(Shipment.id == shipment_id)
    if lock:
        stmt = stmt.with_for_update()
    shipment = db.scalar(stmt)
    if not shipment:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Shipment not found.")
    return shipment


def _has_active_trip_assignment(db: Session, shipment_id: UUID) -> bool:
    active_statuses = {AssignmentStatus.proposed, AssignmentStatus.accepted, AssignmentStatus.in_transit}
    stmt = select(TripOrder.id).where(
        TripOrder.shipment_id == shipment_id,
        TripOrder.assignment_status.in_(active_statuses),
    ).limit(1)
    return db.scalar(stmt) is not None


@router.post("", response_model=ShipmentResponse, status_code=status.HTTP_201_CREATED)
def create_shipment(
    payload: ShipmentCreate,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
    background_tasks: BackgroundTasks = None,
):
    _require_shipper_profile(db, current_profile)

    _validate_schedule(payload.pickup_time, payload.pickup_window_end, payload.delivery_deadline)

    shipment = Shipment(
        shipper_id=current_profile.id,
        pickup_location=payload.pickup_location,
        pickup_latitude=payload.pickup_latitude,
        pickup_longitude=payload.pickup_longitude,
        destination=payload.destination,
        destination_latitude=payload.destination_latitude,
        destination_longitude=payload.destination_longitude,
        goods_type=payload.goods_type,
        quantity_kg=payload.quantity_kg,
        is_perishable=payload.is_perishable if payload.is_perishable is not None else False,
        urgency=_normalize_urgency(payload.urgency) or "normal",
        pickup_time=payload.pickup_time,
        pickup_window_end=payload.pickup_window_end,
        delivery_deadline=payload.delivery_deadline,
        vehicle_preference=payload.vehicle_preference,
        additional_notes=payload.additional_notes,
    )
    db.add(shipment)
    _commit(db)
    db.refresh(shipment)
    if background_tasks is None:
        optimization_service.auto_optimize_after_shipment(current_profile.id)
    else:
        background_tasks.add_task(
            optimization_service.auto_optimize_after_shipment,
            current_profile.id,
        )
    return shipment


@router.get("", response_model=list[ShipmentResponse])
def list_shipments(
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
    status_filter: ShipmentStatus | None = Query(default=None, alias="status"),
    goods_type: str | None = Query(default=None),
    urgency: str | None = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
):
    stmt = select(Shipment)
    if current_profile.role.value == "shipper":
        stmt = stmt.where(Shipment.shipper_id == current_profile.id)
    elif current_profile.role.value == "transporter":
        active_assignment = select(TripOrder.id).where(
            TripOrder.shipment_id == Shipment.id,
            TripOrder.assignment_status.in_(
                {AssignmentStatus.proposed, AssignmentStatus.accepted, AssignmentStatus.in_transit}
            ),
        ).exists()
        stmt = stmt.where(Shipment.status == ShipmentStatus.pending, ~active_assignment)
    elif current_profile.role.value != "admin":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to list shipments.")
    if status_filter is not None:
        stmt = stmt.where(Shipment.status == status_filter)
    if goods_type is not None:
        stmt = stmt.where(Shipment.goods_type == goods_type)
    if urgency is not None:
        stmt = stmt.where(Shipment.urgency == _normalize_urgency(urgency))
    stmt = stmt.order_by(Shipment.created_at.desc()).offset(offset).limit(limit)
    return list(db.scalars(stmt).all())


@router.get("/{shipment_id}", response_model=ShipmentResponse)
def get_shipment(
    shipment_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    shipment = _get_shipment_or_404(db, shipment_id)
    if shipment.shipper_id != current_profile.id and current_profile.role.value != "admin":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to view this shipment.")
    return shipment


@router.patch("/{shipment_id}", response_model=ShipmentResponse)
def update_shipment(
    shipment_id: UUID,
    payload: ShipmentUpdate,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_shipper_profile(db, current_profile)
    shipment = _get_shipment_or_404(db, shipment_id, lock=True)
    if shipment.shipper_id != current_profile.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to modify this shipment.")

    if _has_active_trip_assignment(db, shipment_id):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot edit shipment that is assigned to an active trip (proposed/accepted/in_transit).",
        )

    update_data = payload.model_dump(exclude_unset=True)
    if "urgency" in update_data:
        update_data["urgency"] = _normalize_urgency(update_data["urgency"])
    _validate_schedule(
        update_data.get("pickup_time", shipment.pickup_time),
        update_data.get("pickup_window_end", shipment.pickup_window_end),
        update_data.get("delivery_deadline", shipment.delivery_deadline),
    )

    for field, value in update_data.items():
        setattr(shipment, field, value)

    _commit(db)
    db.refresh(shipment)
    return shipment


@router.delete("/{shipment_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_shipment(
    shipment_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_shipper_profile(db, current_profile)
    shipment = _get_shipment_or_404(db, shipment_id, lock=True)
    if shipment.shipper_id != current_profile.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to delete this shipment.")

    if shipment.status in {ShipmentStatus.booked, ShipmentStatus.in_transit}:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot delete shipment with status 'booked' or 'in_transit'.",
        )

    db.delete(shipment)
    _commit(db)
    return None


@router.patch("/{shipment_id}/cancel", response_model=ShipmentResponse)
def cancel_shipment(
    shipment_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_shipper_profile(db, current_profile)
    shipment = _get_shipment_or_404(db, shipment_id, lock=True)
    if shipment.shipper_id != current_profile.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to cancel this shipment.")
    if shipment.status in {ShipmentStatus.cancelled, ShipmentStatus.delivered, ShipmentStatus.in_transit}:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Shipment cannot be cancelled in its current state.")
    if _has_active_trip_assignment(db, shipment.id):
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Reject or cancel its trip before cancelling this shipment.")
    shipment.status = ShipmentStatus.cancelled
    db.add(CancellationRecord(
        shipment_id=shipment.id,
        cancelled_by=current_profile.id,
        cancellation_type="shipment_cancel",
        reason=None,
    ))
    _commit(db)
    db.refresh(shipment)
    return shipment
