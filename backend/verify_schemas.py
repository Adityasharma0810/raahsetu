from datetime import datetime, timezone
from decimal import Decimal

from app.schemas import (
    ProfileCreate,
    ProfileResponse,
    VehicleCreate,
    VehicleResponse,
    ShipmentCreate,
    ShipmentResponse,
    TripResponse,
    BookingCreate,
    BookingResponse,
    MessageResponse,
    ErrorResponse,
)
from app.models.enums import UserRole

# 1) imports done if we got here
print("Imports OK")

# 2) ShipmentCreate valid
try:
    s = ShipmentCreate(
        pickup_location="Village A",
        pickup_latitude=12.34,
        pickup_longitude=56.78,
        destination="Market B",
        destination_latitude=12.9,
        destination_longitude=57.1,
        goods_type="wheat",
        quantity_kg=Decimal("100.5"),
        is_perishable=False,
        urgency="normal",
        pickup_time=datetime.now(timezone.utc),
        delivery_deadline=datetime.now(timezone.utc),
        vehicle_preference=None,
        additional_notes="handle carefully",
    )
    print("ShipmentCreate valid: OK")
except Exception as e:
    print("ShipmentCreate valid FAILED:", e)

# 3) ShipmentCreate invalid (negative quantity)
try:
    ShipmentCreate(
        pickup_location="Village A",
        pickup_latitude=12.34,
        pickup_longitude=56.78,
        destination="Market B",
        destination_latitude=12.9,
        destination_longitude=57.1,
        goods_type="wheat",
        quantity_kg=Decimal("-1"),
        pickup_time=datetime.now(timezone.utc),
        delivery_deadline=datetime.now(timezone.utc),
    )
    print("ShipmentCreate negative qty: SHOULD FAIL but passed")
except Exception as e:
    print("ShipmentCreate negative qty: correctly failed")

# 4) VehicleCreate valid
try:
    v = VehicleCreate(
        vehicle_name="Truck 1",
        vehicle_type="mini_truck",
        capacity_kg=Decimal("1000"),
        current_location_name="Depot",
        current_latitude=10.0,
        current_longitude=20.0,
    )
    print("VehicleCreate valid: OK")
except Exception as e:
    print("VehicleCreate valid FAILED:", e)

# 5) VehicleCreate invalid (zero capacity)
try:
    VehicleCreate(vehicle_type="mini_truck", capacity_kg=Decimal("0"))
    print("VehicleCreate zero capacity: SHOULD FAIL but passed")
except Exception as e:
    print("VehicleCreate zero capacity: correctly failed")

print("Done")
