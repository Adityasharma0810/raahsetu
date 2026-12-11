import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy.exc import OperationalError, TimeoutError as DatabaseTimeoutError

from app.api.routes.health import router as health_router
from app.api.routes.profiles import router as profiles_router
from app.api.routes.vehicles import router as vehicles_router
from app.api.routes.shipments import router as shipments_router
from app.api.routes.trips import router as trips_router
from app.api.routes.bookings import router as bookings_router
from app.api.routes.assistant import router as assistant_router
from app.api.routes.agent_tools import router as agent_tools_router
from app.api.routes.optimization import router as optimization_router
from app.core.config import settings

_DEV_ORIGIN_REGEX = r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$"

logger = logging.getLogger("raahsetu")


def is_production() -> bool:
    return settings.app_env.strip().lower() == "production"


def validate_runtime_settings() -> None:
    """Refuse unsafe settings at startup instead of silently serving them."""
    if is_production() and settings.auth_dev_mode:
        raise RuntimeError("AUTH_DEV_MODE must be disabled when APP_ENV=production.")
    if is_production() and "*" in settings.cors_allowed_origins:
        raise RuntimeError("Wildcard CORS origins are not allowed when APP_ENV=production.")


def auth_configuration_status() -> str:
    """Describe auth mode without exposing any configured value."""
    if settings.auth_dev_mode:
        return "dev mode (X-Dev-User-Id), JWT verification disabled"
    if settings.supabase_jwks_url or settings.supabase_url:
        return "Supabase JWT verification enabled"
    return "not configured (JWT requests will be rejected)"


@asynccontextmanager
async def lifespan(_: FastAPI):
    validate_runtime_settings()
    logger.info("Auth configuration: %s", auth_configuration_status())
    yield


def cors_options() -> dict:
    """Build CORS options from settings, with a localhost-only dev default."""
    allowed_origins = list(settings.cors_allowed_origins)
    origin_regex = None if allowed_origins or is_production() else _DEV_ORIGIN_REGEX
    return {
        "allow_origins": allowed_origins,
        "allow_origin_regex": origin_regex,
        "allow_credentials": settings.cors_allow_credentials,
        "allow_methods": ["*"],
        "allow_headers": ["*"],
    }


def create_app() -> FastAPI:
    application = FastAPI(
        title="RaahSetu Backend",
        version="0.1.0",
        description="Backend API for Rural Freight Aggregation & Optimization Platform.",
        lifespan=lifespan,
    )
    application.add_middleware(CORSMiddleware, **cors_options())
    application.include_router(health_router)
    application.include_router(profiles_router)
    application.include_router(vehicles_router)
    application.include_router(shipments_router)
    application.include_router(trips_router)
    application.include_router(bookings_router)
    application.include_router(assistant_router)
    application.include_router(optimization_router)
    # Called by Lyzr with X-Agent-Key; kept out of the public /docs schema.
    application.include_router(agent_tools_router, include_in_schema=False)

    @application.exception_handler(OperationalError)
    @application.exception_handler(DatabaseTimeoutError)
    async def database_unavailable(_: Request, error: Exception):
        logger.warning("Database operation unavailable", exc_info=error)
        return JSONResponse(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            content={"detail": "The database is temporarily unavailable. Please retry."},
        )

    @application.get("/")
    def root():
        return {"message": "RaahSetu backend is running", "docs": "/docs"}

    return application


app = create_app()
