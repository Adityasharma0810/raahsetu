import json

import httpx
import pytest

from app.assistant import superflow_client
from app.assistant.lyzr_client import LyzrError


def _chat(client, role, **variables):
    return client.chat(
        user_id="test-user", agent_id="test-agent", session_id="test-session",
        message="Test transcript", variables={"role": role, "locale": "kn-IN", **variables},
    )


def test_runs_the_live_workflow_and_reads_the_selected_role_reply(monkeypatch):
    calls = []
    expected = {"reply": "ಸಿದ್ಧವಾಗಿದೆ", "language": "kn-IN", "task": {"name": "register_vehicle"}}

    def handle(request):
        calls.append(request)
        if request.method == "POST":
            return httpx.Response(202, json={"execution_id": "run-1"})
        if len(calls) == 2:
            return httpx.Response(200, json={"status": "running"})
        return httpx.Response(200, json={"status": "success", "node_outputs": {
            "RaahSetu Driver Reply": {"0": [{"output": expected}]},
        }})

    real_client = httpx.Client
    monkeypatch.setattr(httpx, "Client", lambda **options: real_client(transport=httpx.MockTransport(handle), **options))
    monkeypatch.setattr(superflow_client, "sleep", lambda _: None)

    assert _chat(superflow_client.SuperFlowClient("server-key", "flow-1"), "transporter", tool_ticket="test-ticket") == expected
    assert [call.url.path for call in calls] == ["/api/workflows/execute", "/api/executions/run-1", "/api/executions/run-1"]
    body = json.loads(calls[0].content)
    assert body["workflow_id"] == "flow-1" and body["environment"] == "live"
    assert body["input"][0]["raahsetu_role"] == "transporter"
    assert body["input"][0]["user_message"] == "Test transcript"
    assert body["input"][0]["raahsetu_session_id"] == "test-session"
    assert body["input"][0]["raahsetu_tool_ticket"] == "test-ticket"
    assert "test-ticket" not in body["input"][0]["raahsetu_context"]
    assert "server-key" not in calls[0].content.decode()


def test_ignores_outputs_from_another_role_or_the_original_workflow_branch(monkeypatch):
    def handle(request):
        if request.method == "POST":
            return httpx.Response(202, json={"execution_id": "run-1"})
        return httpx.Response(200, json={"status": "success", "node_outputs": {
            "RaahSetu Sender Reply": {"0": [{"output": {"reply": "Wrong role"}}]},
            "Task Response": {"0": [{"output": {"reply": "Original branch"}}]},
        }})

    real_client = httpx.Client
    monkeypatch.setattr(httpx, "Client", lambda **options: real_client(transport=httpx.MockTransport(handle), **options))

    with pytest.raises(LyzrError, match="selected role node"):
        _chat(superflow_client.SuperFlowClient("server-key", "flow-1"), "transporter")
