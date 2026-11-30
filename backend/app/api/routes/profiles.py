from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import get_current_profile, get_current_user_id
from app.db.database import get_db
from app.models.profile import Profile, ShipperProfile, TransporterProfile
from app.schemas.profile import ProfileCreate, ProfileResponse, ProfileUpdate

router = APIRouter(prefix="/api/profiles", tags=["profiles"])


def _get_profile_for_update(db: Session, profile_id: UUID) -> Profile:
    profile = db.scalar(select(Profile).where(Profile.id == profile_id).with_for_update())
    if not profile:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Authenticated user has no profile.")
    return profile


@router.get("/me", response_model=ProfileResponse)
def get_my_profile(current_profile: Profile = Depends(get_current_profile)):
    """Get the currently authenticated profile."""
    return current_profile


@router.patch("/me", response_model=ProfileResponse)
def update_my_profile(
    payload: ProfileUpdate,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    profile = _get_profile_for_update(db, current_profile.id)
    changes = payload.model_dump(exclude_unset=True)
    for field, value in changes.items():
        setattr(profile, field, value)
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Phone number is already in use.") from exc
    db.refresh(profile)
    return profile


@router.get("/{profile_id}", response_model=ProfileResponse)
def get_profile(
    profile_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    if current_profile.id != profile_id and current_profile.role.value != "admin":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to view this profile.")
    profile = db.get(Profile, profile_id)
    if not profile:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Profile not found.")
    return profile


@router.post("", response_model=ProfileResponse, status_code=status.HTTP_201_CREATED)
def create_profile(
    payload: ProfileCreate,
    db: Session = Depends(get_db),
    user_id: UUID = Depends(get_current_user_id),
):
    """
    Create a profile for the authenticated user (JWT sub / dev id).
    Uses the authenticated user's UUID as the profile ID.
    """
    existing = db.get(Profile, user_id)
    if existing:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Profile already exists for this user.",
        )

    profile = Profile(
        id=user_id,
        full_name=payload.full_name,
        business_name=payload.business_name,
        category=payload.category,
        base_location_name=payload.base_location_name,
        base_latitude=payload.base_latitude,
        base_longitude=payload.base_longitude,
        phone=payload.phone,
        role=payload.role,
        village=payload.village,
        district=payload.district,
        state=payload.state,
    )
    db.add(profile)
    if payload.role.value == "shipper":
        db.add(ShipperProfile(id=user_id))
    elif payload.role.value == "transporter":
        db.add(TransporterProfile(id=user_id))
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Could not create profile (duplicate or invalid data, e.g. phone already in use).",
        ) from exc
    db.refresh(profile)
    return profile
