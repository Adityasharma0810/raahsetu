from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings, settings
from app.db.database import get_db
from app.main import create_app, validate_runtime_settings


def test_cors_origins_accept_comma_separated_setting():
    configured = Settings(
        database_url="postgresql+psycopg://user:pass@localhost/db",
        cors_allowed_origins="https://one.example, https://two.example",
    )
    assert configured.cors_allowed_origins == [
        "https://one.example",
        "https://two.example",
    ]


def test_configured_origin_is_allowed_and_other_origins_are_rejected(monkeypatch):
    monkeypatch.setattr(settings, "cors_allowed_origins", ["https://app.example"])
    monkeypatch.setattr(settings, "app_env", "development")
    with TestClient(create_app()) as client:
        allowed = client.options(
            "/health",
            headers={
                "Origin": "https://app.example",
                "Access-Control-Request-Method": "GET",
            },
        )
        denied = client.options(
            "/health",
            headers={
                "Origin": "https://evil.example",
                "Access-Control-Request-Method": "GET",
            },
        )
    assert allowed.headers["access-control-allow-origin"] == "https://app.example"
    assert "access-control-allow-origin" not in denied.headers


def test_production_rejects_dev_auth_at_startup(monkeypatch):
    monkeypatch.setattr(settings, "app_env", "production")
    monkeypatch.setattr(settings, "auth_dev_mode", True)
    with pytest.raises(RuntimeError, match="AUTH_DEV_MODE"):
        with TestClient(create_app()):
            pass


def test_production_rejects_wildcard_cors_at_startup(monkeypatch):
    monkeypatch.setattr(settings, "app_env", "production")
    monkeypatch.setattr(settings, "auth_dev_mode", False)
    monkeypatch.setattr(settings, "cors_allowed_origins", ["*"])
    with pytest.raises(RuntimeError, match="Wildcard CORS"):
        validate_runtime_settings()


def test_get_db_rolls_back_and_closes_on_error(monkeypatch):
    session = MagicMock()
    monkeypatch.setattr("app.db.database.SessionLocal", lambda: session)
    db = get_db()
    next(db)
    with pytest.raises(ValueError, match="boom"):
        db.throw(ValueError("boom"))
    session.rollback.assert_called_once_with()
    session.close.assert_called_once_with()
