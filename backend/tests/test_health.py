from fastapi.testclient import TestClient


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
