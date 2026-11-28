from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_profiles_me_requires_auth():
    r = client.get("/api/profiles/me")
    assert r.status_code == 401
