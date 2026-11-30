"""Test configuration and fixtures.

The backend models use PostgreSQL-specific types (PGEnum, UUID dialect type)
which are not compatible with SQLite. Instead of trying to run a real DB in
tests, we mock the database session so tests can verify HTTP behaviour without
any database dependency.

AUTH_DEV_MODE is set to False for most tests so the standard 401 path is
exercised.  Individual tests that need dev-mode auth can override via the
`enable_dev_auth` fixture.
"""

from unittest.mock import MagicMock, patch

import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.db.database import get_db
from app.core.config import settings
from fakes import FakeSession


# ---------------------------------------------------------------------------
# DB override: replace get_db with a MagicMock session so no real DB is needed
# ---------------------------------------------------------------------------

def _mock_db_session():
    """Yield a MagicMock that satisfies SQLAlchemy Session duck-typing."""
    mock_session = MagicMock()
    try:
        yield mock_session
    finally:
        pass


def override_get_db():
    """FastAPI dependency override for get_db."""
    yield from _mock_db_session()


# Apply DB override globally for all tests
app.dependency_overrides[get_db] = override_get_db


# ---------------------------------------------------------------------------
# Auth settings override: disable dev-mode auth so real 401 paths are tested
# ---------------------------------------------------------------------------

@pytest.fixture(autouse=True)
def disable_dev_auth(monkeypatch):
    """Ensure AUTH_DEV_MODE is False by default for every test."""
    monkeypatch.setattr(settings, "auth_dev_mode", False)
    yield


@pytest.fixture
def enable_dev_auth(monkeypatch):
    """Opt-in fixture for tests that need AUTH_DEV_MODE=True."""
    monkeypatch.setattr(settings, "auth_dev_mode", True)
    yield


# ---------------------------------------------------------------------------
# TestClient fixture
# ---------------------------------------------------------------------------

@pytest.fixture
def db_session():
    """Replace the default MagicMock with an observable per-test session."""
    session = FakeSession()

    def override_db():
        yield session

    previous = app.dependency_overrides.get(get_db)
    app.dependency_overrides[get_db] = override_db
    yield session
    if previous is None:
        app.dependency_overrides.pop(get_db, None)
    else:
        app.dependency_overrides[get_db] = previous


@pytest.fixture
def client(disable_dev_auth):
    """Return a TestClient for the FastAPI app.

    Declares ``disable_dev_auth`` as a parameter so pytest guarantees the
    monkeypatch fires before ``TestClient(app)`` is constructed.  This ensures
    authenticated-route tests always see ``AUTH_DEV_MODE=False`` by default.
    """
    with TestClient(app) as c:
        yield c


# ---------------------------------------------------------------------------
# Mock check_db_connection for health/db tests
# ---------------------------------------------------------------------------

@pytest.fixture
def mock_db_connected():
    """Patch check_db_connection to return True (simulates healthy DB)."""
    with patch("app.api.routes.health.check_db_connection", return_value=True) as mock_fn:
        yield mock_fn


@pytest.fixture
def mock_db_disconnected():
    """Patch check_db_connection to raise an exception (simulates DB failure)."""
    with patch(
        "app.api.routes.health.check_db_connection",
        side_effect=Exception("Connection refused"),
    ) as mock_fn:
        yield mock_fn
