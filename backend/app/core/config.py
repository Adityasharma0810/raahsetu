import json
from typing import Annotated

from pydantic import field_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict

CorsOriginList = Annotated[list[str], NoDecode]


class Settings(BaseSettings):
    """Application settings loaded from environment variables."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    app_name: str = "RaahSetu Backend"
    app_env: str = "development"
    app_debug: bool = False

    # CORS
    # Accepts either JSON (``["https://a.example"]``) or a comma-separated
    # string (``https://a.example,https://b.example``) via CORS_ALLOWED_ORIGINS.
    # An empty list means: localhost in development, no cross-origin access in
    # production.
    cors_allowed_origins: CorsOriginList = []
    cors_allow_credentials: bool = True

    # Database
    database_url: str

    # Authentication (Supabase JWT)
    # Supabase project URL, e.g. https://<project-ref>.supabase.co (used to derive JWKS URL if not set)
    supabase_url: str | None = None
    # Explicit JWKS URL (overrides derived). Example: https://<project-ref>.supabase.co/auth/v1/.well-known/jwks.json
    supabase_jwks_url: str | None = None
    # For legacy HS256, set JWT secret (only if AUTH_ALLOW_LEGACY_HS256=true)
    supabase_jwt_secret: str | None = None
    supabase_jwt_audience: str = "authenticated"
    # Example: https://<project-ref>.supabase.co/auth/v1
    supabase_jwt_issuer: str | None = None
    # Allow legacy HS256 verification (migration only). Default false.
    auth_allow_legacy_hs256: bool = False
    # TEMP dev auth: disabled by default. Only enable in local dev with explicit flag.
    auth_dev_mode: bool = False

    # AI assistant (Lyzr). Everything is off until ASSISTANT_ENABLED=true.
    # The Lyzr API key and agent ids live ONLY here, never in the Flutter app.
    assistant_enabled: bool = False
    assistant_requester_enabled: bool = True
    assistant_porter_enabled: bool = True
    # False = read-only help: agents can look things up but cannot propose writes.
    assistant_writes_enabled: bool = True
    lyzr_api_key: str | None = None
    lyzr_base_url: str = "https://agent-prod.studio.lyzr.ai"
    lyzr_superflow_id: str | None = None
    lyzr_superflow_tools_enabled: bool = False
    lyzr_requester_agent_id: str | None = None
    lyzr_porter_agent_id: str | None = None
    lyzr_timeout_seconds: float = 25.0
    # Shared secret Lyzr sends as X-Agent-Key when it calls the tool gateway.
    lyzr_agent_tool_key: str | None = None
    assistant_daily_message_limit: int = 200
    assistant_max_message_chars: int = 1000
    assistant_pending_ttl_minutes: int = 15
    # Tool calls are only honoured for a session seen this recently.
    assistant_session_max_idle_minutes: int = 360
    assistant_support_contact: str | None = None

    @field_validator("cors_allowed_origins", mode="before")
    @classmethod
    def _parse_cors_origins(cls, value):
        if not isinstance(value, str):
            return value
        stripped = value.strip()
        if not stripped:
            return []
        if stripped.startswith("["):
            return [str(item).strip() for item in json.loads(stripped)]
        return [origin.strip() for origin in stripped.split(",") if origin.strip()]


settings = Settings()
