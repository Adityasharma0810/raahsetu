"""Optimization API routes.

All endpoints require authentication (Supabase JWT / existing dependency
chain). Role rules mirror the existing trips/bookings patterns:

- POST /api/optimization/runs                 transporter or admin
- GET  /api/optimization/runs/{run_id}        any authenticated (own run or admin)
- GET  /api/optimization/proposals           transporter (own) / shipper (in trip) / admin
- GET  /api/optimization/proposals/{trip_id} same visibility rule
- PATCH /api/optimization/proposals/{trip_id}/accept   owning transporter only
- PATCH /api/optimization/proposals/{trip_id}/reject   owning transporter only
- POST /api/optimization/reoptimize           transporter or admin
- GET  /api/optimization/return-loads         owning transporter (proposals only)
- PATCH /api/optimization/return-loads/{trip_id}/{shipment_id}/accept  owning transporter
- PATCH /api/optimization/return-loads/{trip_id}/{shipment_id}/reject  owning transporter

Nothing in this file confirms a booking or mutates confirmed costs. Shipper
acceptance continues to flow through the existing /api/bookings endpoints.
"""

from __future__ import annotations

import logging
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.api.deps import get_current_profile
from app.db.database import get_db
from app.models.enums import TripStatus
from app.models.profile import Profile
from app.optimization import service
from app.optimization.service import (
    OptimizationConflictError,
    StaleProposalError,
)
from app.schemas.optimization import (
    OptimizationPreviewRequest,
    OptimizationRunRequest,
    ReoptimizeRequest,
    ReturnJourneyAcceptance,
    ReturnLoadDecision,
)

logger = logging.getLogger("raahsetu")

router = APIRouter(prefix="/api/optimization", tags=["optimization"])


def _require_roles(profile: Profile, *roles: str) -> None:
    if profile.role.value not in roles:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Insufficient role.")


def _conflict(exc: Exception) -> HTTPException:
    return HTTPException(status_code=status.HTTP_409_CONFLICT, detail=str(exc))


@router.post("/runs", status_code=status.HTTP_201_CREATED)
def start_optimization_run(
    payload: OptimizationRunRequest | None = None,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter", "admin")
    overrides = payload.model_dump(exclude={"shipment_ids", "vehicle_ids"}, exclude_none=True) if payload else None
    try:
        run, response = service.run_optimization(
            db, requested_by=current_profile.id, overrides=overrides,
            transporter_id=current_profile.id if current_profile.role.value == "transporter" else None,
            shipment_ids=payload.shipment_ids if payload else None,
            vehicle_ids=payload.vehicle_ids if payload else None,
        )
        db.commit()
    except OptimizationConflictError as exc:
        db.rollback()
        raise _conflict(exc)
    except IntegrityError:
        db.rollback()
        raise _conflict("A shipment or vehicle was assigned concurrently; retry.")
    except Exception:
        db.rollback()
        logger.exception("Optimization run failed")  # details in logs only
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Optimization run failed. The incident was logged.",
        )
    return response


@router.post("/preview")
def preview_optimization(
    payload: OptimizationPreviewRequest,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter", "admin")
    try:
        return service.preview_optimization(db, current_profile, payload.shipment_ids, payload.vehicle_ids, payload.seed)
    except OptimizationConflictError as exc:
        raise _conflict(exc) from exc


@router.get("/runs/{run_id}")
def get_optimization_run(
    run_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    run = db.get(service.OptimizationRun, run_id)
    if run is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Optimization run not found.")
    if current_profile.role.value != "admin" and run.requested_by != current_profile.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to view this run.")
    return service._run_response(
        run, trips_created=0, assigned=0, unassigned=0, reasons={}
    ) | {"output_snapshot": run.output_snapshot}


@router.get("/proposals")
def list_proposals(
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
    status_filter: TripStatus | None = Query(default=TripStatus.proposed, alias="status"),
):
    from app.api.routes.trips import list_trips

    return list_trips(
        db=db,
        current_profile=current_profile,
        limit=50,
        offset=0,
        status_filter=status_filter,
    )


@router.get("/proposals/{trip_id}")
def get_proposal_detail(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    trip = _trip_with_access(db, trip_id, current_profile)
    return service.build_proposal_detail(db, trip)


def _trip_with_access(db: Session, trip_id: UUID, profile: Profile):
    trip = db.get(service.Trip, trip_id)
    if trip is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Trip not found.")
    if profile.role.value == "admin":
        return trip
    vehicle = db.get(service.ORMVehicle, trip.vehicle_id)
    if profile.role.value == "transporter" and vehicle is not None and vehicle.transporter_id == profile.id:
        return trip
    if profile.role.value == "shipper":
        has_shipment = any(
            order.shipment.shipper_id == profile.id for order in trip.trip_orders
        )
        if has_shipment:
            return trip
    raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not allowed to view this trip.")


@router.patch("/proposals/{trip_id}/accept")
def accept_proposal(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter")
    try:
        trip = service.get_trip_or_404(db, trip_id)
        service.accept_trip_proposal(db, trip, current_profile)
        response = {
            "trip_id": str(trip.id), "status": trip.status.value,
            "accepted_at": str(trip.accepted_at),
        }
        db.commit()
    except StaleProposalError as exc:
        db.rollback()
        raise _conflict(exc)
    except LookupError as exc:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc))
    except IntegrityError:
        db.rollback()
        raise _conflict("The trip state changed concurrently; retry.")
    except Exception:
        db.rollback()
        logger.exception("Proposal acceptance failed")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Acceptance failed. The incident was logged.",
        )
    return response


@router.patch("/proposals/{trip_id}/reject")
def reject_proposal(
    trip_id: UUID,
    payload: ReturnLoadDecision | None = None,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter")
    try:
        trip = service.get_trip_or_404(db, trip_id)
        released = service.reject_trip_proposal(
            db, trip, current_profile, reason=payload.reason if payload else None
        )
        db.commit()
    except StaleProposalError as exc:
        db.rollback()
        raise _conflict(exc)
    except LookupError as exc:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc))
    except Exception:
        db.rollback()
        logger.exception("Proposal rejection failed")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Rejection failed. The incident was logged.",
        )
    return {
        "trip_id": str(trip.id),
        "status": trip.status.value,
        "released_shipments": [str(row.id) for row in released],
    }


@router.post("/reoptimize")
def reoptimize(
    payload: ReoptimizeRequest,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter", "admin")
    try:
        response = service.reoptimize(
            db, current_profile, [item.model_dump(mode="json") for item in payload.disruptions]
        )
        db.commit()
    except OptimizationConflictError as exc:
        db.rollback()
        raise _conflict(exc)
    except IntegrityError:
        db.rollback()
        raise _conflict("A shipment or vehicle was assigned concurrently; retry.")
    except Exception:
        db.rollback()
        logger.exception("Re-optimization failed")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Re-optimization failed. The incident was logged.",
        )
    return response


@router.get("/return-journeys/{trip_id}")
def get_return_journey(
    trip_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter")
    try:
        trip = service.get_trip_or_404(db, trip_id)
        return service.get_return_journey_proposal(db, trip, current_profile)
    except LookupError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc))
    except StaleProposalError as exc:
        raise _conflict(exc)
    except Exception:
        logger.exception("Return journey optimization failed")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Return journey optimization failed. The incident was logged.",
        )


@router.post("/return-journeys/{trip_id}/accept")
def accept_return_journey(
    trip_id: UUID,
    payload: ReturnJourneyAcceptance,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter")
    try:
        trip = service.get_trip_or_404(db, trip_id)
        response = service.accept_return_journey(
            db, trip, current_profile, payload.shipment_ids
        )
        db.commit()
    except StaleProposalError as exc:
        db.rollback()
        raise _conflict(exc)
    except LookupError as exc:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc))
    except IntegrityError:
        db.rollback()
        raise _conflict("A return shipment was assigned concurrently; retry.")
    except Exception:
        db.rollback()
        logger.exception("Return journey acceptance failed")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Return journey acceptance failed. The incident was logged.",
        )
    db.refresh(trip)
    return response


@router.get("/return-loads")
def list_return_loads(
    trip_id: UUID | None = Query(default=None),
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter", "admin")
    try:
        return service.list_return_load_proposals(db, current_profile, trip_id)
    except Exception:
        logger.exception("Return-load matching failed")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Return-load matching failed. The incident was logged.",
        )


@router.patch("/return-loads/{trip_id}/{shipment_id}/accept")
def accept_return_load(
    trip_id: UUID,
    shipment_id: UUID,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter")
    try:
        trip = service.get_trip_or_404(db, trip_id)
        response = service.accept_return_load(db, trip, current_profile, shipment_id)
        db.commit()
    except StaleProposalError as exc:
        db.rollback()
        raise _conflict(exc)
    except LookupError as exc:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc))
    except IntegrityError:
        db.rollback()
        raise _conflict("A shipment was assigned concurrently; retry.")
    except Exception:
        db.rollback()
        logger.exception("Return-load acceptance failed")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Return-load acceptance failed. The incident was logged.",
        )
    db.refresh(trip)
    return response


@router.patch("/return-loads/{trip_id}/{shipment_id}/reject")
def reject_return_load(
    trip_id: UUID,
    shipment_id: UUID,
    payload: ReturnLoadDecision | None = None,
    db: Session = Depends(get_db),
    current_profile: Profile = Depends(get_current_profile),
):
    _require_roles(current_profile, "transporter")
    # Rejecting a return-load proposal is a no-op: proposals are ephemeral and
    # nothing was assigned. Kept explicit so the UI can record the decision.
    return {
        "trip_id": str(trip_id),
        "shipment_id": str(shipment_id),
        "status": "dismissed",
        "reason": payload.reason if payload else None,
    }
