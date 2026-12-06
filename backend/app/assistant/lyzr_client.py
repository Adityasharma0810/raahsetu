"""Thin client for the Lyzr agent chat API (inference v3).

POST {base}/v3/inference/chat/   header: x-api-key
Body: user_id, agent_id, session_id, message, system_prompt_variables.

Never logs the API key, the user's message or the model's reply.
"""

from __future__ import annotations

import json
import logging
from typing import Any

import httpx

logger = logging.getLogger("raahsetu.assistant.lyzr")


class LyzrError(Exception):
    """Lyzr was unreachable, slow, or returned something unusable."""

    def __init__(self, message: str, *, status_code: int | None = None, timeout: bool = False):
        super().__init__(message)
        self.status_code = status_code
        self.timeout = timeout


class LyzrClient:
    def __init__(self, api_key: str, base_url: str, timeout: float = 25.0):
        self._api_key = api_key
        self._url = base_url.rstrip("/") + "/v3/inference/chat/"
        self._timeout = timeout

    def chat(
        self,
        *,
        user_id: str,
        agent_id: str,
        session_id: str,
        message: str,
        variables: dict[str, Any],
    ) -> Any:
        """Return the agent's raw answer (usually a JSON string)."""
        body = {
            "user_id": user_id,
            "agent_id": agent_id,
            "session_id": session_id,
            "message": message,
            "system_prompt_variables": variables,
        }
        headers = {"x-api-key": self._api_key, "Content-Type": "application/json"}
        last: LyzrError | None = None
        # One retry for timeouts / 5xx / connection errors. Safe because the
        # agent only reads or *proposes* (proposals are de-duplicated).
        for attempt in (1, 2):
            try:
                response = httpx.post(self._url, json=body, headers=headers, timeout=self._timeout)
            except httpx.TimeoutException:
                last = LyzrError("Lyzr request timed out", timeout=True)
            except httpx.HTTPError as exc:
                last = LyzrError(f"Lyzr connection error ({type(exc).__name__})")
            else:
                if response.status_code >= 500:
                    last = LyzrError("Lyzr server error", status_code=response.status_code)
                elif response.status_code in (401, 403):
                    # Misconfiguration; retrying will not help.
                    raise LyzrError("Lyzr rejected the API key", status_code=response.status_code)
                elif response.status_code >= 400:
                    raise LyzrError("Lyzr rejected the request", status_code=response.status_code)
                else:
                    return self._extract(response)
            logger.warning("Lyzr call failed (attempt %s): %s", attempt, last)
        assert last is not None
        raise last

    @staticmethod
    def _extract(response: httpx.Response) -> Any:
        try:
            data = response.json()
        except ValueError:
            text = response.text.strip()
            if text:
                return text
            raise LyzrError("Lyzr returned an empty response") from None
        if isinstance(data, dict):
            for key in ("response", "message", "output", "text"):
                if key in data and data[key] not in (None, ""):
                    value = data[key]
                    return value if isinstance(value, (str, dict)) else json.dumps(value)
        if isinstance(data, str) and data.strip():
            return data
        raise LyzrError("Lyzr response had no usable content")
