"""Tool gateway called by the Lyzr agents (``/internal/agent/tools/*``).

Authentication is the shared ``X-Agent-Key`` secret. The *user* is never taken
from the request: ``lyzr_session_id`` is resolved to the user it was issued to
(see ``AssistantSession``). This router is hidden from the app's public
OpenAPI; the spec given to Lyzr lives in ``docs/lyzr/openapi/agent_tools.yaml``.
"""

import hmac
import time
from typing import Callable
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.assistant import service, tools
from app.core.config import settings
from app.db.database import get_db


def require_agent_key(x_agent_key: str | None = Header(default=None, alias="X-Agent-Key")) -> None:
    expected = settings.lyzr_agent_tool_key
    if not expected:  # closed unless a key is configured
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Tool gateway is not configured.")
    if not x_agent_key or not hmac.compare_digest(x_agent_key.encode(), expected.encode()):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid agent key.")


router = APIRouter(
    prefix="/internal/agent/tools",
    tags=["agent-tools"],
    dependencies=[Depends(require_agent_key)],
)


def _run(db: Session, lyzr_session_id: str, name: str, fn: Callable):
    """Resolve the session, run one tool, and audit it (name + outcome only)."""
    session, profile = service.resolve_agent_session(db, lyzr_session_id)
    started = time.monotonic()
    outcome = "ok"
    try:
        result = fn(session, profile)
        if isinstance(result, dict) and result.get("ok") is False:
            outcome = result.get("error", "rejected")
        return result
    except HTTPException as exc:
        outcome = f"http_{exc.status_code}"
        raise
    finally:
        service.audit(db, "tool", user_id=profile.id, session_id=session.id, tool=name, outcome=outcome,
                      ms=int((time.monotonic() - started) * 1000))
        db.commit()


SessionId = Query(..., min_length=8, max_length=64, description="Value of the lyzr_session_id prompt variable.")


@router.get("/get_profile")
def get_profile(lyzr_session_id: str = SessionId, db: Session = Depends(get_db)):
    return _run(db, lyzr_session_id, "get_profile", lambda s, p: tools.get_profile(db, s, p))


@router.get("/resolve_location")
def resolve_location(q: str = Query(..., min_length=1, max_length=80), lyzr_session_id: str = SessionId,
                     db: Session = Depends(get_db)):
    return _run(db, lyzr_session_id, "resolve_location", lambda s, p: tools.resolve_location(q))


@router.get("/get_price_estimate")
def get_price_estimate(
    pickup: str = Query(..., max_length=80), delivery: str = Query(..., max_length=80),
    weight_kg: float = Query(..., gt=0, le=1_000_000), pooled: bool = True,
    lyzr_session_id: str = SessionId, db: Session = Depends(get_db),
):
    return _run(db, lyzr_session_id, "get_price_estimate",
                lambda s, p: tools.get_price_estimate(pickup, delivery, weight_kg, pooled))


@router.get("/list_my_shipments")
def list_my_shipments(
    status_filter: str | None = Query(default=None, alias="status", max_length=20),
    limit: int = Query(default=5, ge=1, le=10),
    lyzr_session_id: str = SessionId, db: Session = Depends(get_db),
):
    return _run(db, lyzr_session_id, "list_my_shipments",
                lambda s, p: tools.list_my_shipments(db, p, status_filter, limit))


@router.get("/get_shipment")
def get_shipment(shipment_id: UUID, lyzr_session_id: str = SessionId, db: Session = Depends(get_db)):
    return _run(db, lyzr_session_id, "get_shipment", lambda s, p: tools.get_shipment(db, p, shipment_id))


@router.post("/propose_create_shipment")
def propose_create_shipment(body: tools.ProposeCreateShipment, lyzr_session_id: str = SessionId,
                            db: Session = Depends(get_db)):
    return _run(db, lyzr_session_id, "propose_create_shipment",
                lambda s, p: tools.propose_create_shipment(db, s, p, body))


@router.get("/list_vehicles")
def list_vehicles(lyzr_session_id: str = SessionId, db: Session = Depends(get_db)):
    return _run(db, lyzr_session_id, "list_vehicles", lambda s, p: tools.list_vehicles(db, p))


@router.get("/list_available_loads")
def list_available_loads(
    pickup: str | None = Query(default=None, max_length=80),
    destination: str | None = Query(default=None, max_length=80),
    max_weight_kg: float | None = Query(default=None, gt=0, le=1_000_000),
    vehicle_id: UUID | None = None,
    limit: int = Query(default=3, ge=1, le=5),
    lyzr_session_id: str = SessionId, db: Session = Depends(get_db),
):
    return _run(db, lyzr_session_id, "list_available_loads",
                lambda s, p: tools.list_available_loads(db, p, pickup=pickup, destination=destination,
                                                        max_weight_kg=max_weight_kg, vehicle_id=vehicle_id,
                                                        limit=limit))


@router.get("/list_my_trips")
def list_my_trips(
    status_filter: str | None = Query(default=None, alias="status", max_length=20),
    limit: int = Query(default=5, ge=1, le=10),
    lyzr_session_id: str = SessionId, db: Session = Depends(get_db),
):
    return _run(db, lyzr_session_id, "list_my_trips",
                lambda s, p: tools.list_my_trips(db, p, status_filter, limit))


@router.post("/propose_claim_load")
def propose_claim_load(body: tools.ProposeClaimLoad, lyzr_session_id: str = SessionId,
                       db: Session = Depends(get_db)):
    return _run(db, lyzr_session_id, "propose_claim_load",
                lambda s, p: tools.propose_claim_load(db, s, p, body))


@router.post("/escalate_to_human")
def escalate_to_human(category: str = Query(default="other", max_length=20), lyzr_session_id: str = SessionId,
                      db: Session = Depends(get_db)):
    return _run(db, lyzr_session_id, "escalate_to_human",
                lambda s, p: tools.escalate_to_human(db, s, p, category))
