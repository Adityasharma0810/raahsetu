from app.models import (
    Profile,
    ShipperProfile,
    TransporterProfile,
    Vehicle,
    Shipment,
    OptimizationRun,
    Trip,
    TripOrder,
    TripStop,
    Booking,
    CostAllocation,
    CancellationRecord,
    TripStatusHistory,
)

models = [
    Profile,
    ShipperProfile,
    TransporterProfile,
    Vehicle,
    Shipment,
    OptimizationRun,
    Trip,
    TripOrder,
    TripStop,
    Booking,
    CostAllocation,
    CancellationRecord,
    TripStatusHistory,
]

expected = {
    "Profile": "profiles",
    "ShipperProfile": "shipper_profiles",
    "TransporterProfile": "transporter_profiles",
    "Vehicle": "vehicles",
    "Shipment": "shipments",
    "OptimizationRun": "optimization_runs",
    "Trip": "trips",
    "TripOrder": "trip_orders",
    "TripStop": "trip_stops",
    "Booking": "bookings",
    "CostAllocation": "cost_allocations",
    "CancellationRecord": "cancellation_records",
    "TripStatusHistory": "trip_status_history",
}

for m in models:
    name = m.__name__
    print(f"{name}: __tablename__={m.__tablename__} (expected {expected[name]}) -> {'OK' if m.__tablename__ == expected[name] else 'MISMATCH'}")

# basic FK presence check (just print count)
for m in models:
    fks = list(m.__table__.foreign_keys)
    print(f"{m.__name__}: FKs={len(fks)}")
