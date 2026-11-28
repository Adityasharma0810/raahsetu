from fastapi import APIRouter, HTTPException
from fastapi.responses import JSONResponse

from app.db.database import check_db_connection

router = APIRouter(tags=["health"])


@router.get("/health")
def health_check():
    """Basic liveness check."""
    return {"status": "ok"}


@router.get("/health/db")
def health_db_check():
    """Check database connectivity by executing a simple query."""
    try:
        check_db_connection()
        return {"status": "ok", "database": "connected"}
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail={
                "status": "error",
                "database": "disconnected",
                "message": "Database connection test failed.",
            },
        ) from exc
