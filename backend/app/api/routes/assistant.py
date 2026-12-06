"""Public assistant endpoints, called by the Flutter app with the user's JWT.

None of these expose the Lyzr API key, agent ids or tool secret.
"""

from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.orm import Session

from app.api.deps import get_current_profile
from app.assistant import copy, service
from app.core.config import settings
from app.db.database import get_db
from app.models.profile import Profile

router = APIRouter(prefix="/api/assistant", tags=["assistant"])


class SessionRequest(BaseModel):
    model_config = ConfigDict(extra="ignore")  # a client-supplied role is ignored on purpose
    locale: str | None = Field(default=None, max_length=12)


class ChatContext(BaseModel):
    model_config = ConfigDict(extra="ignore")
    screen: str | None = Field(default=None, max_length=80)
    form: dict[str, Any] | None = None


class ChatRequest(BaseModel):
    model_config = ConfigDict(extra="ignore")
    session_id: UUID
    message: str = Field(max_length=4000)  # real cap (ASSISTANT_MAX_MESSAGE_CHARS) is enforced in the service
    locale: str | None = Field(default=None, max_length=12)
    context: ChatContext | None = None


@router.get("/health")
def health(profile: Profile = Depends(get_current_profile)):
    """Tells the app whether to show the assistant. Always 200 for signed-in users."""
    if profile.role.value not in service.ASSISTANT_ROLES:
        return {"enabled": False, "writes_enabled": False}
    return service.flags_for(profile.role.value)


@router.post("/session")
def create_session(
    body: SessionRequest,
    db: Session = Depends(get_db),
    profile: Profile = Depends(get_current_profile),
):
    session = service.create_or_resume_session(db, profile, body.locale)
    return {
        "session_id": str(session.id),
        "role": session.role,
        "greeting": copy.greeting(body.locale or session.locale),
        "suggested_prompts": copy.suggested_prompts(session.role, body.locale or session.locale),
        "writes_enabled": settings.assistant_writes_enabled,
    }


@router.post("/chat")
def chat(
    body: ChatRequest,
    db: Session = Depends(get_db),
    profile: Profile = Depends(get_current_profile),
):
    session = service.get_user_session(db, body.session_id, profile)
    context = body.context.model_dump() if body.context else None
    return service.run_chat_turn(
        db, profile, session, message=body.message, locale=body.locale, context=context
    )


@router.get("/actions/{action_id}")
def read_action(
    action_id: UUID,
    db: Session = Depends(get_db),
    profile: Profile = Depends(get_current_profile),
):
    return service.get_action(db, profile, action_id)


@router.post("/actions/{action_id}/confirm")
def confirm_action(
    action_id: UUID,
    db: Session = Depends(get_db),
    profile: Profile = Depends(get_current_profile),
):
    return service.confirm_action(db, profile, action_id)


@router.post("/actions/{action_id}/cancel")
def cancel_action(
    action_id: UUID,
    db: Session = Depends(get_db),
    profile: Profile = Depends(get_current_profile),
):
    return service.cancel_action(db, profile, action_id)
