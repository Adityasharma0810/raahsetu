"""The assistant <-> app contract and the validator that enforces it.

Lyzr returns text that *should* be JSON matching ``RaahSetuAssistantResponse``.
We never forward it. ``normalize_reply`` parses it defensively and rebuilds a
small, safe envelope: unknown or unsafe UI actions are dropped, form values are
coerced to the exact types the Flutter form expects, and the fields the agent
must never set (``terms.accepted``) are removed. ``confirm_action`` and
``pending_action`` are produced by the backend only - a model-supplied
``action_id`` is never trusted.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from datetime import date, datetime
from typing import Any, Callable

from app.assistant.locations import BY_ID, resolve

MAX_REPLY_CHARS = 1200
MAX_ACTIONS = 5
FALLBACK_REPLY = "Sorry, I could not understand that. Please try again or use the form."

# --------------------------------------------------------------------------
# Form field registry (post_request). Mirrors ``post_request_screen.dart``.
#   persisted: sent to POST /api/shipments today.
#   helper:    display-only but needed so the patched form stays consistent.
# v1 (plan section 9.1, option A): the agent may only set persisted + helper
# fields. Other UI-only fields (budget, volume, shelf life...) are ignored so
# the agent can never imply they are saved.
# --------------------------------------------------------------------------
CARGO_CATEGORIES = (
    "agricultural", "rawMaterial", "industrial", "fertiliser",
    "construction", "packaged", "consumer", "other",
)
WEIGHT_UNITS = ("kilograms", "quintals", "tonnes", "packages", "cubicMetres")
URGENCIES = ("standard", "priority", "critical")
VEHICLES = (
    "Any available vehicle", "Mini truck", "Pickup", "Tempo",
    "5-tonne truck", "Closed container", "Tractor + trailer",
)
MAX_WEIGHT_KG = 15000  # same demo limit as the form validator


def _text(limit: int) -> Callable[[Any], str]:
    def convert(value: Any) -> str:
        if not isinstance(value, (str, int, float)) or isinstance(value, bool):
            raise ValueError("expected text")
        cleaned = re.sub(r"[\x00-\x08\x0b-\x1f\x7f]", "", str(value)).strip()
        if not cleaned:
            raise ValueError("empty")
        return cleaned[:limit]
    return convert


def _number(low: float, high: float) -> Callable[[Any], float]:
    def convert(value: Any) -> float:
        if isinstance(value, bool):
            raise ValueError("expected number")
        number = float(value)
        if not (low < number <= high):
            raise ValueError("out of range")
        return round(number, 2)
    return convert


def _enum(options: tuple[str, ...]) -> Callable[[Any], str]:
    lowered = {o.lower(): o for o in options}

    def convert(value: Any) -> str:
        found = lowered.get(str(value).strip().lower())
        if found is None:
            raise ValueError("not an allowed option")
        return found
    return convert


def _bool(value: Any) -> bool:
    if isinstance(value, bool):
        return value
    if isinstance(value, str) and value.strip().lower() in {"true", "false"}:
        return value.strip().lower() == "true"
    raise ValueError("expected boolean")


def _location(value: Any) -> str:
    text = str(value).strip()
    if text in BY_ID:
        return text
    match = resolve(text)["match"]
    if match is None:
        raise ValueError("unknown location")
    return match.id


def _date_only(value: Any) -> str:
    return date.fromisoformat(str(value).strip()[:10]).isoformat()


def _datetime_local(value: Any) -> str:
    text = str(value).strip().replace("Z", "")
    parsed = datetime.fromisoformat(text)
    return parsed.replace(tzinfo=None, microsecond=0).isoformat(timespec="minutes")


FORM_FIELDS: dict[str, dict[str, Callable[[Any], Any]]] = {
    "post_request": {
        "cargo.name": _text(80),
        "cargo.category": _enum(CARGO_CATEGORIES),
        "cargo.quantity": _number(0, 1_000_000),
        "cargo.unit": _enum(WEIGHT_UNITS),
        "cargo.weight_kg": _number(0, MAX_WEIGHT_KG),
        "cargo.instructions": _text(500),
        "cargo.perishable": _bool,
        "cargo.urgency": _enum(URGENCIES),
        "route.pickup": _location,
        "route.delivery": _location,
        "route.pickup_date": _date_only,
        "route.deadline": _datetime_local,
        "prefs.vehicle": _enum(VEHICLES),
    }
}
# Never settable by the agent, even if the model asks.
FORBIDDEN_FIELDS = {"terms.accepted"}

# --------------------------------------------------------------------------
# Navigation allowlist (also enforced again inside the app).
# --------------------------------------------------------------------------
_UUID = r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
_ROUTES: dict[str, tuple[str, ...]] = {
    "shipper": (
        r"/requester/(home|requests|explore|alerts|profile|post)",
        rf"/requester/(request|tracking|price|matches)/{_UUID}",
        r"/notifications",
    ),
    "transporter": (
        r"/porter/(home|find|trips|earnings|profile|return-loads|journey-setup|optimiser)",
        rf"/porter/trips/{_UUID}",
        r"/notifications",
    ),
}
REFRESH_PROVIDERS = {"shipments", "requester_home", "trips", "porter_home", "vehicles"}
TONES = {"info", "warning", "success"}
LANGUAGE_RE = re.compile(r"^[a-z]{2,3}(-[A-Za-z]{2,4})?$")


def route_allowed(role: str, route: str) -> bool:
    return any(re.fullmatch(p, route) for p in _ROUTES.get(role, ()))


# --------------------------------------------------------------------------
# Parsing
# --------------------------------------------------------------------------
_FENCE = re.compile(r"^```(?:json)?\s*|\s*```$", re.IGNORECASE)


def parse_model_text(raw: Any) -> dict[str, Any] | None:
    """Return the JSON object in the model output, or None if it isn't JSON."""
    if isinstance(raw, dict):
        return raw
    if not isinstance(raw, str):
        return None
    text = _FENCE.sub("", raw.strip()).strip()
    for candidate in (text, text[text.find("{"): text.rfind("}") + 1]):
        if not candidate.startswith("{"):
            continue
        try:
            parsed = json.loads(candidate)
        except ValueError:
            continue
        if isinstance(parsed, dict):
            return parsed
    return None


@dataclass
class NormalizedReply:
    reply: str
    language: str | None
    actions: list[dict[str, Any]]
    missing_fields: list[str]
    confidence: float | None
    dropped: list[str]  # reasons, for the audit log only


def _clean_patch(form: str, fields: Any, dropped: list[str]) -> dict[str, Any]:
    registry = FORM_FIELDS.get(form, {})
    clean: dict[str, Any] = {}
    if not isinstance(fields, dict):
        return clean
    for key, value in fields.items():
        if key in FORBIDDEN_FIELDS:
            dropped.append(f"forbidden_field:{key}")
            continue
        converter = registry.get(key)
        if converter is None:
            dropped.append(f"unknown_field:{str(key)[:40]}")
            continue
        try:
            clean[key] = converter(value)
        except (ValueError, TypeError, OverflowError):
            dropped.append(f"invalid_value:{key}")
    return clean


def _clean_action(action: Any, role: str, dropped: list[str]) -> dict[str, Any] | None:
    if not isinstance(action, dict):
        dropped.append("action_not_object")
        return None
    kind = action.get("type")
    if kind == "navigate":
        route = str(action.get("route", "")).strip()
        if not route_allowed(role, route):
            dropped.append(f"route_not_allowed:{route[:60]}")
            return None
        return {"type": "navigate", "route": route}
    if kind == "form.patch":
        form = str(action.get("form", ""))
        if form not in FORM_FIELDS:
            dropped.append(f"unknown_form:{form[:40]}")
            return None
        if role != "shipper":
            dropped.append("form_not_for_role")
            return None
        fields = _clean_patch(form, action.get("fields"), dropped)
        if not fields:
            return None
        out: dict[str, Any] = {"type": "form.patch", "form": form, "fields": fields, "mode": "merge"}
        step = action.get("step")
        if isinstance(step, int) and not isinstance(step, bool) and 0 <= step <= 3:
            out["step"] = step
        highlight = [h for h in (action.get("highlight") or []) if h in FORM_FIELDS[form] or h in FORBIDDEN_FIELDS]
        if highlight:
            out["highlight"] = highlight[:10]
        return out
    if kind == "show_message":
        message = str(action.get("message", "")).strip()[:300]
        if not message:
            return None
        tone = action.get("tone") if action.get("tone") in TONES else "info"
        return {"type": "show_message", "message": message, "tone": tone}
    if kind == "refresh":
        providers = [p for p in (action.get("providers") or []) if p in REFRESH_PROVIDERS]
        return {"type": "refresh", "providers": providers} if providers else None
    # confirm_action is backend-generated only; open_url is disabled in v1.
    dropped.append(f"action_type_not_allowed:{str(kind)[:30]}")
    return None


def normalize_reply(raw: Any, role: str) -> NormalizedReply:
    """Turn raw Lyzr output into a safe, bounded reply."""
    dropped: list[str] = []
    data = parse_model_text(raw)
    if data is None:
        text = raw.strip() if isinstance(raw, str) else ""
        if text:
            dropped.append("not_json_plain_text")
        return NormalizedReply(text[:MAX_REPLY_CHARS] or FALLBACK_REPLY, None, [], [], None, dropped)

    reply = data.get("reply")
    reply = reply.strip()[:MAX_REPLY_CHARS] if isinstance(reply, str) else ""
    if not reply:
        dropped.append("empty_reply")
        reply = FALLBACK_REPLY

    actions: list[dict[str, Any]] = []
    raw_actions = data.get("actions")
    if isinstance(raw_actions, list):
        if len(raw_actions) > MAX_ACTIONS:
            dropped.append("too_many_actions")
        for item in raw_actions[:MAX_ACTIONS]:
            cleaned = _clean_action(item, role, dropped)
            if cleaned:
                actions.append(cleaned)

    language = data.get("language")
    language = language if isinstance(language, str) and LANGUAGE_RE.match(language) else None

    registry = FORM_FIELDS["post_request"]
    missing = [m for m in (data.get("missing_fields") or []) if isinstance(m, str) and (m in registry or m in FORBIDDEN_FIELDS)]

    confidence = data.get("confidence")
    if isinstance(confidence, (int, float)) and not isinstance(confidence, bool):
        confidence = max(0.0, min(1.0, float(confidence)))
    else:
        confidence = None

    return NormalizedReply(reply, language, actions, missing[:10], confidence, dropped)
