from pydantic_settings import BaseSettings, SettingsConfigDict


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


settings = Settings()
