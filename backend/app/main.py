from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.routes.health import router as health_router
from app.api.routes.profiles import router as profiles_router
from app.api.routes.vehicles import router as vehicles_router
from app.api.routes.shipments import router as shipments_router
from app.api.routes.trips import router as trips_router
from app.api.routes.bookings import router as bookings_router

app = FastAPI(
    title="RaahSetu Backend",
    version="0.1.0",
    description="Backend API for Rural Freight Aggregation & Optimization Platform.",
)

# Dev CORS for Flutter Web (Chrome). Restrict in production via env/config if needed.
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health_router)
app.include_router(profiles_router)
app.include_router(vehicles_router)
app.include_router(shipments_router)
app.include_router(trips_router)
app.include_router(bookings_router)


@app.get("/")
def root():
    return {"message": "RaahSetu backend is running", "docs": "/docs"}
