from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_profile
from app.db.database import get_db
from app.models.profile import Profile, TransporterProfile
from app.models.trip import Trip
from app.models.vehicle import Vehicle
from app.schemas.vehicle import VehicleCreate, VehicleResponse, VehicleUpdate

router = APIRouter(prefix="/api/vehicles", tags=["vehicles"])


def _commit(db: Session) -> None:
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise


def _get_vehicle_or_404(db: Session, vehicle_id: UUID, *, lock: bool = False) -> Vehicle:
    stmt = select(Vehicle).where(Vehicle.id == vehicle_id)
    if lock:
        stmt = stmt.with_for_update()
    vehicle = db.scalar(stmt)
    if not vehicle:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Vehicle not found.")
    return vehicle


def _require_transporter_profile(db: Session, profile: Profile) -> TransporterProfile:
    if profile.role.value != "transporter":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Only transporters can perform this action.")
    tp = db.get(TransporterProfile, profile.id)
    if not tp:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Transporter profile not found. Complete transporter setup first.",
        )
    return tp


@router.post("", response_model=VehicleResponse, status_code=status.HTTP_201_CREATED)
def create_vehicle(
    payload: VehicleCreate,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_transporter_profile(db, current_profile)
    vehicle = Vehicle(
        transporter_id=current_profile.id,
        vehicle_name=payload.vehicle_name,
        vehicle_type=payload.vehicle_type,
        capacity_kg=payload.capacity_kg,
        capacity_m3=payload.capacity_m3,
        fuel_type=payload.fuel_type,
        dimensions=payload.dimensions,
        current_location_name=payload.current_location_name,
        current_latitude=payload.current_latitude,
        current_longitude=payload.current_longitude,
        route_destination_name=payload.route_destination_name,
        route_destination_latitude=payload.route_destination_latitude,
        route_destination_longitude=payload.route_destination_longitude,
        available_from=payload.available_from,
        available_until=payload.available_until,
        return_available_from=payload.return_available_from,
        max_trip_duration_hours=payload.max_trip_duration_hours,
        cargo_restrictions=payload.cargo_restrictions,
    )
    db.add(vehicle)
    _commit(db)
    db.refresh(vehicle)
    return vehicle


@router.get("", response_model=list[VehicleResponse])
def list_vehicles(
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
):
    stmt = select(Vehicle)
    if current_profile.role.value == "transporter":
        stmt = stmt.where(Vehicle.transporter_id == current_profile.id)
    elif current_profile.role.value != "admin":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to list vehicles.")
    stmt = stmt.order_by(Vehicle.created_at.desc()).offset(offset).limit(limit)
    return list(db.scalars(stmt).all())


@router.get("/{vehicle_id}", response_model=VehicleResponse)
def get_vehicle(
    vehicle_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    vehicle = _get_vehicle_or_404(db, vehicle_id)
    if current_profile.role.value != "admin" and vehicle.transporter_id != current_profile.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to view this vehicle.")
    return vehicle


@router.patch("/{vehicle_id}", response_model=VehicleResponse)
def update_vehicle(
    vehicle_id: UUID,
    payload: VehicleUpdate,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_transporter_profile(db, current_profile)
    vehicle = _get_vehicle_or_404(db, vehicle_id, lock=True)
    if vehicle.transporter_id != current_profile.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to modify this vehicle.")

    update_data = payload.model_dump(exclude_unset=True)
    update_data.pop("status", None)
    for field, value in update_data.items():
        setattr(vehicle, field, value)

    _commit(db)
    db.refresh(vehicle)
    return vehicle


@router.delete("/{vehicle_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_vehicle(
    vehicle_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_transporter_profile(db, current_profile)
    vehicle = _get_vehicle_or_404(db, vehicle_id, lock=True)
    if vehicle.transporter_id != current_profile.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to delete this vehicle.")

    has_trips = db.scalar(select(Trip.id).where(Trip.vehicle_id == vehicle_id).limit(1))
    if has_trips:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot delete vehicle because it is associated with existing trips.",
        )

    db.delete(vehicle)
    _commit(db)
    return None
