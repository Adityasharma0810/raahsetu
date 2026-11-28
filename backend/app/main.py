from fastapi import FastAPI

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

app.include_router(health_router)
app.include_router(profiles_router)
app.include_router(vehicles_router)
app.include_router(shipments_router)
app.include_router(trips_router)
app.include_router(bookings_router)


@app.get("/")
def root():
    return {"message": "RaahSetu backend is running", "docs": "/docs"}
