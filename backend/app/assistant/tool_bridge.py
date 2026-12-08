"""Short-lived handoff from a hosted SuperFlow tool call to the signed-in app."""

from hashlib import sha256
from secrets import token_hex
from typing import Any

from sqlalchemy import text
from sqlalchemy.orm import Session


def open_turn(db: Session, role: str, timeout: float) -> str:
    ticket = token_hex(32)
    db.execute(text("DELETE FROM raahsetu_agent_private.tool_turns WHERE expires_at < statement_timestamp()"))
    db.execute(text(
        "INSERT INTO raahsetu_agent_private.tool_turns (ticket_digest, actor_role, expires_at) "
        "VALUES (:digest, :role, statement_timestamp() + make_interval(secs => :ttl))"
    ), {"digest": sha256(ticket.encode()).hexdigest(), "role": role, "ttl": max(30, timeout + 10)})
    db.commit()
    return ticket


def close_turn(db: Session, ticket: str) -> dict[str, Any] | None:
    row = db.execute(text(
        "DELETE FROM raahsetu_agent_private.tool_turns WHERE ticket_digest = :digest "
        "RETURNING task_name, arguments"
    ), {"digest": sha256(ticket.encode()).hexdigest()}).one_or_none()
    db.commit()
    if row is not None and row.task_name is not None:
        return {"name": row.task_name, "arguments": row.arguments}
    return None
