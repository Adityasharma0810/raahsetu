from fastapi.testclient import TestClient
from sqlalchemy.exc import OperationalError

from app.db.database import get_db
from app.main import app


def test_root(client: TestClient):
    r = client.get("/")
    assert r.status_code == 200
    assert "message" in r.json()


def test_health(client: TestClient):
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json().get("status") == "ok"


def test_health_db_connected(client: TestClient, mock_db_connected):
    """GET /health/db returns 200 when DB is reachable (mocked)."""
    r = client.get("/health/db")
    assert r.status_code == 200
    data = r.json()
    assert data.get("status") == "ok"
    assert data.get("database") == "connected"
    mock_db_connected.assert_called_once()


def test_health_db_disconnected(client: TestClient, mock_db_disconnected):
    """GET /health/db returns 503 when DB is unreachable (mocked)."""
    r = client.get("/health/db")
    assert r.status_code == 503
    mock_db_disconnected.assert_called_once()


def test_authenticated_route_reports_database_outage(client, enable_dev_auth, monkeypatch):
    def unavailable():
        raise OperationalError(None, None, OSError("temporary DNS failure"))

    monkeypatch.setitem(app.dependency_overrides, get_db, unavailable)
    response = client.get(
        "/api/profiles/me",
        headers={"X-Dev-User-Id": "00000000-0000-0000-0000-000000000001"},
    )

    assert response.status_code == 503
    assert "temporarily unavailable" in response.json()["detail"]
