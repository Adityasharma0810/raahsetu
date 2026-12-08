"""Assistant orchestration: sessions, chat turns, pending actions, audit.

Safety model (see docs/lyzr/README.md):
  * The backend is the only writer. The agent can only *propose*.
  * Every proposal is stored as an ``AssistantPendingAction`` bound to one user.
  * ``confirm`` re-checks ownership and expiry, then runs the *existing* route
    function with the user's own profile, so all existing business rules apply.
  * ``confirm_action`` / ``pending_action`` in a reply come from the database,
    never from the model.
"""

from __future__ import annotations

import hashlib
import json
import logging
import time
from datetime import datetime, timedelta, timezone
from typing import Any, Callable
from uuid import UUID, uuid4

from fastapi import HTTPException, status
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.assistant import copy, tool_bridge
from app.assistant.lyzr_client import LyzrClient, LyzrError
from app.assistant.protocol import FALLBACK_REPLY, normalize_reply, parse_model_text, route_allowed
from app.assistant.superflow_client import SuperFlowClient
from app.core.config import settings
from app.models.assistant import AssistantAudit, AssistantPendingAction, AssistantSession
from app.models.profile import Profile
from app.schemas.shipment import ShipmentCreate
from app.schemas.trip import TripCreate

logger = logging.getLogger("raahsetu.assistant")

IST = timezone(timedelta(hours=5, minutes=30))
ASSISTANT_ROLES = {"shipper", "transporter"}
MAX_FORM_STATE_CHARS = 2000


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


# ---------------------------------------------------------------------------
# Feature flags / readiness
# ---------------------------------------------------------------------------
def role_of(profile: Profile) -> str:
    role = profile.role.value
    if role not in ASSISTANT_ROLES:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "The assistant is not available for this account.")
    return role


def agent_id_for(role: str) -> str | None:
    return settings.lyzr_requester_agent_id if role == "shipper" else settings.lyzr_porter_agent_id


def flags_for(role: str) -> dict[str, Any]:
    role_on = settings.assistant_requester_enabled if role == "shipper" else settings.assistant_porter_enabled
    configured = bool(settings.lyzr_api_key and agent_id_for(role))
    return {
        "enabled": bool(settings.assistant_enabled and role_on and configured),
        "writes_enabled": bool(settings.assistant_writes_enabled),
    }


def ensure_enabled(role: str) -> None:
    if not flags_for(role)["enabled"]:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "The assistant is not available right now.")


def ensure_writes_enabled() -> None:
    if not settings.assistant_writes_enabled:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Assistant actions are paused. Please use the app screens.")


# ---------------------------------------------------------------------------
# Audit (never put raw messages, phone numbers or addresses in ``detail``)
# ---------------------------------------------------------------------------
def audit(
    db: Session,
    event: str,
    *,
    user_id: UUID | None = None,
    session_id: UUID | None = None,
    message_id: str | None = None,
    **detail: Any,
) -> None:
    db.add(AssistantAudit(
        user_id=user_id, session_id=session_id, message_id=message_id, event=event, detail=detail
    ))


# ---------------------------------------------------------------------------
# Sessions
# ---------------------------------------------------------------------------
def create_or_resume_session(db: Session, profile: Profile, locale: str | None) -> AssistantSession:
    role = role_of(profile)
    ensure_enabled(role)
    agent_id = agent_id_for(role) or ""
    now = utcnow()
    existing = db.scalar(
        select(AssistantSession)
        .where(
            AssistantSession.user_id == profile.id,
            AssistantSession.role == role,
            AssistantSession.last_seen_at >= now - timedelta(hours=2),
        )
        .order_by(AssistantSession.last_seen_at.desc())
        .limit(1)
    )
    if existing is not None and existing.agent_id == agent_id:
        existing.last_seen_at = now
        if locale:
            existing.locale = locale
        audit(db, "session_resumed", user_id=profile.id, session_id=existing.id)
        db.commit()
        return existing
    session = AssistantSession(
        id=uuid4(),
        user_id=profile.id,
        role=role,
        lyzr_session_id=uuid4().hex,
        agent_id=agent_id,
        locale=locale or "hi-IN",
        created_at=now,
        last_seen_at=now,
    )
    db.add(session)
    db.flush()
    audit(db, "session_created", user_id=profile.id, session_id=session.id, role=role)
    db.commit()
    return session


def get_user_session(db: Session, session_id: UUID, profile: Profile) -> AssistantSession:
    session = db.scalar(select(AssistantSession).where(AssistantSession.id == session_id))
    # Same answer for "missing" and "someone else's": do not leak existence.
    if session is None or session.user_id != profile.id or session.role != profile.role.value:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Assistant session not found.")
    return session


def resolve_agent_session(db: Session, lyzr_session_id: str) -> tuple[AssistantSession, Profile]:
    """Used by the tool gateway: lyzr_session_id -> (session, user's profile)."""
    session = db.scalar(
        select(AssistantSession).where(AssistantSession.lyzr_session_id == (lyzr_session_id or "").strip())
    )
    if session is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown session.")
    idle = timedelta(minutes=settings.assistant_session_max_idle_minutes)
    if session.last_seen_at < utcnow() - idle:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown session.")
    profile = db.get(Profile, session.user_id)
    if profile is None or profile.role.value != session.role:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown session.")
    ensure_enabled(session.role)
    return session, profile


# ---------------------------------------------------------------------------
# Chat
# ---------------------------------------------------------------------------
def _compact_form_state(context: dict[str, Any] | None) -> str:
    form = (context or {}).get("form")
    if not isinstance(form, dict):
        return "{}"
    keep = {"id": form.get("id"), "step": form.get("step"), "draft": form.get("draft")}
    text = json.dumps(keep, ensure_ascii=False, default=str)
    return text if len(text) <= MAX_FORM_STATE_CHARS else "{}"


def build_variables(profile: Profile, session: AssistantSession, locale: str | None, context: dict[str, Any] | None) -> dict[str, Any]:
    now_ist = utcnow().astimezone(IST)
    screen = str((context or {}).get("screen") or "")[:80]
    return {
        # First name only: the agent never needs the full name or phone number.
        "user_name": (profile.full_name or "").split(" ")[0][:40],
        "role": session.role,
        "locale": locale or session.locale,
        "current_screen": screen,
        "form_state": _compact_form_state(context),
        "lyzr_session_id": session.lyzr_session_id,
        # The agent cannot know "tomorrow" without today's date.
        "today": now_ist.strftime("%Y-%m-%d"),
        "now_ist": now_ist.strftime("%Y-%m-%d %H:%M"),
        "timezone": "Asia/Kolkata (UTC+05:30)",
    }


def _enforce_daily_limit(db: Session, profile: Profile) -> None:
    start = utcnow().replace(hour=0, minute=0, second=0, microsecond=0)
    used = db.scalar(
        select(func.count(AssistantAudit.id)).where(
            AssistantAudit.user_id == profile.id,
            AssistantAudit.event == "chat",
            AssistantAudit.created_at >= start,
        )
    ) or 0
    if used >= settings.assistant_daily_message_limit:
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, copy.FRIENDLY_ERRORS["limit"])


def get_lyzr_client() -> LyzrClient | SuperFlowClient:
    if settings.lyzr_superflow_id:
        return SuperFlowClient(
            api_key=settings.lyzr_api_key or "",
            workflow_id=settings.lyzr_superflow_id,
            timeout=settings.lyzr_timeout_seconds,
        )
    return LyzrClient(
        api_key=settings.lyzr_api_key or "",
        base_url=settings.lyzr_base_url,
        timeout=settings.lyzr_timeout_seconds,
    )


def run_chat_turn(
    db: Session,
    profile: Profile,
    session: AssistantSession,
    *,
    message: str,
    locale: str | None,
    context: dict[str, Any] | None,
    client: LyzrClient | SuperFlowClient | None = None,
) -> dict[str, Any]:
    role = role_of(profile)
    ensure_enabled(role)
    message = (message or "").strip()
    if not message:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Message is empty.")
    if len(message) > settings.assistant_max_message_chars:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Message is too long.")
    _enforce_daily_limit(db, profile)

    message_id = f"msg_{uuid4().hex[:12]}"
    # Counted before the Lyzr call so failed calls still consume the daily cap.
    audit(db, "chat", user_id=profile.id, session_id=session.id, message_id=message_id,
          role=role, locale=locale, screen=str((context or {}).get("screen") or "")[:60], chars=len(message))
    db.commit()

    started = time.monotonic()
    variables = build_variables(profile, session, locale, context)
    from app.assistant.tools import recent_app_records

    variables["app_records"] = json.dumps(recent_app_records(db, profile, message), ensure_ascii=False)
    provider = client or get_lyzr_client()
    require_tool = isinstance(provider, SuperFlowClient) and settings.lyzr_superflow_tools_enabled
    tool_ticket = None
    tool_task = None
    if require_tool and settings.assistant_writes_enabled:
        tool_ticket = tool_bridge.open_turn(db, role, settings.lyzr_timeout_seconds)
        variables["tool_ticket"] = tool_ticket
    try:
        raw = provider.chat(
            user_id=str(profile.id),
            agent_id=session.agent_id,
            session_id=session.lyzr_session_id,
            message=message,
            variables=variables,
        )
    except LyzrError as exc:
        audit(db, "chat_error", user_id=profile.id, session_id=session.id, message_id=message_id,
              timeout=exc.timeout, status_code=exc.status_code)
        db.commit()
        if exc.timeout:
            raise HTTPException(status.HTTP_504_GATEWAY_TIMEOUT, copy.FRIENDLY_ERRORS["timeout"]) from exc
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, copy.FRIENDLY_ERRORS["unavailable"]) from exc
    finally:
        if tool_ticket is not None:
            tool_task = tool_bridge.close_turn(db, tool_ticket)

    normalized = normalize_reply(raw, role)
    actions = list(normalized.actions)

    requested_task = (parse_model_text(raw) or {}).get("task")
    notice = None
    if tool_ticket is not None and tool_task != requested_task:
        notice = "The workflow tool did not prepare this action. Please try again or use the app screen."
    elif requested_task is not None:
        from app.assistant.tasks import prepare_task

        notice = prepare_task(db, session, profile, tool_task if tool_ticket is not None else requested_task, message_id)
    if notice:
        actions.append({"type": "show_message", "message": notice, "tone": "warning"})

    pending = None if notice else _latest_pending_for_session(db, session)
    pending_payload = None
    if pending is not None:
        pending_payload = _pending_view(pending)
        actions.append({"type": "confirm_action", **pending_payload})

    latency_ms = int((time.monotonic() - started) * 1000)
    session.last_seen_at = utcnow()
    audit(db, "chat_result", user_id=profile.id, session_id=session.id, message_id=message_id,
          latency_ms=latency_ms, actions=[a["type"] for a in actions],
          dropped=normalized.dropped[:10], pending=pending_payload["action_id"] if pending_payload else None)
    db.commit()

    return {
        "message_id": message_id,
        "reply": normalized.reply or FALLBACK_REPLY,
        "language": normalized.language,
        "actions": actions,
        "pending_action": pending_payload,
        "missing_fields": normalized.missing_fields,
        "confidence": normalized.confidence,
        "usage": {"latency_ms": latency_ms},
    }


# ---------------------------------------------------------------------------
# Pending actions
# ---------------------------------------------------------------------------
def _pending_view(action: AssistantPendingAction) -> dict[str, Any]:
    return {
        "action_id": str(action.id),
        "kind": action.kind,
        "summary": action.summary,
        "expires_at": action.expires_at.isoformat(),
        # Backend-generated key facts for the confirmation sheet (not model prose).
        "details": (action.payload or {}).get("_display"),
    }


def _latest_pending_for_session(db: Session, session: AssistantSession) -> AssistantPendingAction | None:
    now = utcnow()
    return db.scalar(
        select(AssistantPendingAction)
        .where(
            AssistantPendingAction.session_id == session.id,
            AssistantPendingAction.status == "pending",
            AssistantPendingAction.expires_at > now,
        )
        .order_by(AssistantPendingAction.created_at.desc())
        .limit(1)
    )


def _idempotency_key(session: AssistantSession, kind: str, payload: dict[str, Any]) -> str:
    canonical = json.dumps(payload, sort_keys=True, separators=(",", ":"), default=str)
    return hashlib.sha256(f"{session.id}|{kind}|{canonical}".encode()).hexdigest()


def store_proposal(
    db: Session,
    session: AssistantSession,
    kind: str,
    payload: dict[str, Any],
    summary: str,
) -> tuple[AssistantPendingAction, bool]:
    """Persist a proposal. Returns (action, already_done).

    * Same proposal again while pending -> the same action (no duplicates).
    * Same proposal already executed -> that action, ``already_done=True``.
    * A different proposal of the same kind supersedes older pending ones.
    """
    ensure_writes_enabled()
    now = utcnow()
    key = _idempotency_key(session, kind, payload)
    existing = db.scalar(select(AssistantPendingAction).where(AssistantPendingAction.idempotency_key == key))
    if existing is not None:
        if existing.status in ("executed", "executing"):
            return existing, True
        if existing.status == "pending" and existing.expires_at > now:
            existing.created_at = now  # surfaces it again in this turn
            return existing, False
        key = f"{key}:{uuid4().hex[:8]}"  # earlier one was cancelled / expired / failed

    for old in db.scalars(
        select(AssistantPendingAction).where(
            AssistantPendingAction.session_id == session.id,
            AssistantPendingAction.kind == kind,
            AssistantPendingAction.status == "pending",
        )
    ).all():
        old.status = "cancelled"
        old.error = "superseded"

    action = AssistantPendingAction(
        id=uuid4(),
        user_id=session.user_id,
        session_id=session.id,
        kind=kind,
        payload=payload,
        summary=summary,
        status="pending",
        idempotency_key=key,
        expires_at=now + timedelta(minutes=settings.assistant_pending_ttl_minutes),
        created_at=now,
    )
    db.add(action)
    audit(db, "action_proposed", user_id=session.user_id, session_id=session.id, kind=kind, action_id=str(action.id))
    db.commit()
    return action, False


# kind -> (role allowed to confirm, executor)
def _exec_create_shipment(db: Session, profile: Profile, payload: dict[str, Any]) -> tuple[dict, list[str]]:
    from app.api.routes.shipments import create_shipment

    shipment = create_shipment(ShipmentCreate(**payload), db=db, current_profile=profile)
    state = getattr(shipment.status, "value", None) or "pending"
    return (
        {"shipment_id": str(shipment.id), "status": state, "open_route": f"/requester/request/{shipment.id}"},
        ["shipments", "requester_home"],
    )


def _exec_claim_load(db: Session, profile: Profile, payload: dict[str, Any]) -> tuple[dict, list[str]]:
    from app.api.routes.trips import create_trip

    trip = create_trip(TripCreate(**payload), db=db, current_profile=profile)
    state = getattr(trip.status, "value", None) or "proposed"
    return (
        {"trip_id": str(trip.id), "status": state, "open_route": f"/porter/trips/{trip.id}"},
        ["trips", "porter_home", "vehicles"],
    )


def _exec_register_vehicle(db: Session, profile: Profile, payload: dict[str, Any]) -> tuple[dict, list[str]]:
    from app.api.routes.vehicles import create_vehicle
    from app.schemas.vehicle import VehicleCreate

    vehicle = create_vehicle(VehicleCreate(**payload), db=db, current_profile=profile)
    return {"vehicle_id": str(vehicle.id), "open_route": "/porter/journey-setup"}, ["vehicles", "porter_home"]


def _exec_optimize_routes(db: Session, profile: Profile, payload: dict[str, Any]) -> tuple[dict, list[str]]:
    from app.optimization.service import OptimizationConflictError, run_optimization

    try:
        shipments = payload.get("shipment_ids")
        vehicles = payload.get("vehicle_ids")
        _, run = run_optimization(
            db, requested_by=profile.id, transporter_id=profile.id,
            shipment_ids={UUID(value) for value in shipments} if shipments else None,
            vehicle_ids={UUID(value) for value in vehicles} if vehicles else None,
        )
    except OptimizationConflictError as error:
        raise HTTPException(status.HTTP_409_CONFLICT, str(error)) from error
    return {**run, "open_route": "/porter/optimiser"}, ["trips", "porter_home"]


def _exec_cancel_shipment(db: Session, profile: Profile, payload: dict[str, Any]) -> tuple[dict, list[str]]:
    from app.api.routes.shipments import cancel_shipment

    shipment = cancel_shipment(UUID(payload["shipment_id"]), db=db, current_profile=profile)
    return {"shipment_id": str(shipment.id), "open_route": "/requester/requests"}, ["shipments", "requester_home"]


def _exec_trip_progress(db: Session, profile: Profile, payload: dict[str, Any]) -> tuple[dict, list[str]]:
    from app.api.routes.trips import complete_trip, start_trip

    update_trip = {"start": start_trip, "complete": complete_trip}[payload["transition"]]
    trip = update_trip(UUID(payload["trip_id"]), db=db, current_profile=profile)
    return {"trip_id": str(trip.id), "open_route": f"/porter/trips/{trip.id}"}, ["trips", "porter_home", "vehicles"]


EXECUTORS: dict[str, tuple[str, Callable[[Session, Profile, dict[str, Any]], tuple[dict, list[str]]]]] = {
    "create_shipment": ("shipper", _exec_create_shipment),
    "cancel_shipment": ("shipper", _exec_cancel_shipment),
    "claim_load": ("transporter", _exec_claim_load),
    "register_vehicle": ("transporter", _exec_register_vehicle),
    "optimize_routes": ("transporter", _exec_optimize_routes),
    "trip_progress": ("transporter", _exec_trip_progress),
}


def _load_owned_action(db: Session, profile: Profile, action_id: UUID, *, lock: bool = False) -> AssistantPendingAction:
    stmt = select(AssistantPendingAction).where(AssistantPendingAction.id == action_id)
    if lock:
        stmt = stmt.with_for_update()
    action = db.scalar(stmt)
    if action is None or action.user_id != profile.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Action not found.")
    return action


def _status_body(action: AssistantPendingAction) -> dict[str, Any]:
    return {
        "ok": action.status == "executed",
        "action_id": str(action.id),
        "status": action.status,
        "kind": action.kind,
        "summary": action.summary,
        "result": action.result,
        "error": action.error,
    }


def get_action(db: Session, profile: Profile, action_id: UUID) -> dict[str, Any]:
    return _status_body(_load_owned_action(db, profile, action_id))


def confirm_action(db: Session, profile: Profile, action_id: UUID) -> dict[str, Any]:
    role = role_of(profile)
    ensure_enabled(role)
    action = _load_owned_action(db, profile, action_id, lock=True)

    if action.status == "executed":  # retry after a network error: do not run twice
        body = _status_body(action)
        body["refresh"] = []
        return body
    if action.status == "executing":
        raise HTTPException(status.HTTP_409_CONFLICT, "This action is already being processed.")
    if action.status in ("cancelled", "failed"):
        raise HTTPException(status.HTTP_409_CONFLICT, f"This action was {action.status}.")
    if action.status == "expired" or action.expires_at <= utcnow():
        action.status = "expired"
        db.commit()
        raise HTTPException(status.HTTP_410_GONE, "This action has expired. Please ask the assistant again.")

    ensure_writes_enabled()
    required_role, executor = EXECUTORS.get(action.kind, (None, None))
    if executor is None or required_role != role:
        audit(db, "action_blocked", user_id=profile.id, session_id=action.session_id, kind=action.kind, reason="role_or_kind")
        db.commit()
        raise HTTPException(status.HTTP_403_FORBIDDEN, "You cannot confirm this action.")

    action.status = "executing"
    db.commit()  # committed first so a crash can never double-execute
    try:
        executable = {k: v for k, v in dict(action.payload).items() if not k.startswith("_")}
        result, refresh = executor(db, profile, executable)
    except HTTPException as exc:
        db.rollback()
        action.status = "failed"
        action.error = str(exc.detail)[:300]
        audit(db, "action_failed", user_id=profile.id, session_id=action.session_id,
              kind=action.kind, action_id=str(action.id), http_status=exc.status_code)
        db.commit()
        raise
    except Exception as exc:  # noqa: BLE001 - never leak internals to the app
        db.rollback()
        logger.exception("Assistant action %s crashed", action.id)
        action.status = "failed"
        action.error = "Unexpected error."
        audit(db, "action_failed", user_id=profile.id, session_id=action.session_id,
              kind=action.kind, action_id=str(action.id), error=type(exc).__name__)
        db.commit()
        raise HTTPException(status.HTTP_500_INTERNAL_SERVER_ERROR, "Could not complete the action.") from exc

    action.status = "executed"
    action.executed_at = utcnow()
    action.result = result
    audit(db, "action_executed", user_id=profile.id, session_id=action.session_id,
          kind=action.kind, action_id=str(action.id))
    db.commit()
    body = _status_body(action)
    open_route = result.get("open_route")
    body["navigate"] = open_route if isinstance(open_route, str) and route_allowed(role, open_route) else None
    body["refresh"] = refresh
    return body


def cancel_action(db: Session, profile: Profile, action_id: UUID) -> dict[str, Any]:
    action = _load_owned_action(db, profile, action_id, lock=True)
    if action.status == "pending":
        action.status = "cancelled"
        audit(db, "action_cancelled", user_id=profile.id, session_id=action.session_id,
              kind=action.kind, action_id=str(action.id))
        db.commit()
    elif action.status != "cancelled":
        raise HTTPException(status.HTTP_409_CONFLICT, f"This action is already {action.status}.")
    return _status_body(action)

