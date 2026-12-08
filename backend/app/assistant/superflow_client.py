"""Run an authenticated Saathi turn through the deployed Lyzr SuperFlow."""

from __future__ import annotations

import json
import logging
import re
from time import monotonic, sleep
from typing import Any

import httpx

from app.assistant.lyzr_client import LyzrError
from app.assistant.protocol import parse_model_text

logger = logging.getLogger("raahsetu.assistant.superflow")

_API = "https://inference.studio.lyzr.ai/api/"
_REPLY_NODE = {"shipper": "RaahSetu Sender Reply", "transporter": "RaahSetu Driver Reply"}
_IN_PROGRESS = {"queued", "pending", "running"}
_COMPLETED = {"completed", "success"}


class SuperFlowClient:
    def __init__(self, api_key: str, workflow_id: str, timeout: float = 25.0):
        self._api_key = api_key
        self._workflow_id = workflow_id
        self._timeout = timeout

    def chat(
        self,
        *,
        user_id: str,
        agent_id: str,
        session_id: str,
        message: str,
        variables: dict[str, Any],
    ) -> dict[str, Any]:
        role = variables.get("role")
        if not isinstance(role, str) or role not in _REPLY_NODE:
            raise LyzrError("Unsupported RaahSetu workflow role.")
        context = {key: value for key, value in variables.items() if key not in {"lyzr_session_id", "tool_ticket"}}
        flow_input = {
            "user_message": message,
            "raahsetu_source": "raahsetu-app",
            "raahsetu_role": role,
            "raahsetu_session_id": session_id,
            "raahsetu_context": json.dumps(context, ensure_ascii=False),
        }
        if variables.get("tool_ticket"):
            flow_input["raahsetu_tool_ticket"] = variables["tool_ticket"]
        payload = {
            "workflow_id": self._workflow_id,
            "environment": "live",
            "input": [flow_input],
        }
        deadline = monotonic() + self._timeout
        try:
            with httpx.Client(base_url=_API, headers={"x-api-key": self._api_key}, timeout=self._timeout) as client:
                started = self._json(client.post("workflows/execute", json=payload))
                execution_id = started.get("execution_id")
                if not isinstance(execution_id, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", execution_id):
                    raise LyzrError("SuperFlow returned an invalid execution ID.")
                while (remaining := deadline - monotonic()) > 0:
                    state = self._json(client.get(f"executions/{execution_id}", timeout=remaining))
                    status = state.get("status")
                    if not isinstance(status, str):
                        raise LyzrError("SuperFlow returned an invalid execution status.")
                    if status in _COMPLETED:
                        reply = self._reply(state, _REPLY_NODE[role])
                        logger.info("RaahSetu SuperFlow execution completed: %s", execution_id)
                        return reply
                    if status not in _IN_PROGRESS:
                        raise LyzrError("The RaahSetu SuperFlow run stopped before returning a reply.")
                    sleep(min(0.5, max(0, deadline - monotonic())))
        except httpx.TimeoutException as error:
            raise LyzrError("SuperFlow request timed out.", timeout=True) from error
        except httpx.HTTPStatusError as error:
            raise LyzrError("SuperFlow rejected the request.", status_code=error.response.status_code) from error
        except httpx.HTTPError as error:
            raise LyzrError("SuperFlow connection failed.") from error
        raise LyzrError("SuperFlow request timed out.", timeout=True)

    @staticmethod
    def _json(response: httpx.Response) -> dict[str, Any]:
        response.raise_for_status()
        try:
            body = response.json()
        except ValueError as error:
            raise LyzrError("SuperFlow returned invalid JSON.") from error
        if not isinstance(body, dict):
            raise LyzrError("SuperFlow returned an unexpected response.")
        return body

    @staticmethod
    def _reply(state: dict[str, Any], node_name: str) -> dict[str, Any]:
        nodes = state.get("node_outputs")
        node = nodes.get(node_name) if isinstance(nodes, dict) else None
        items = node.get("0") if isinstance(node, dict) else None
        if isinstance(items, list) and len(items) == 1 and isinstance(items[0], dict):
            reply = parse_model_text(items[0].get("output"))
            if reply and isinstance(reply.get("reply"), str) and reply["reply"].strip():
                return reply
        raise LyzrError("SuperFlow did not return a RaahSetu reply from the selected role node.")
