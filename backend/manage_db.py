"""Initialize an empty PostgreSQL database with the ORM schema.

Run from backend/: ``python manage_db.py``. This only creates missing objects;
it does not alter or delete existing data. Existing installations should be
backed up and migrated deliberately before running application changes.
"""
from pathlib import Path

from sqlalchemy import text

from app.db.database import Base, engine
from app.core.config import settings
from app import models  # noqa: F401 - registers every mapped model on Base


ENUMS = {
    "user_role": ("shipper", "transporter", "admin"),
    "vehicle_status": ("available", "unavailable", "on_trip", "maintenance"),
    "shipment_status": ("pending", "proposed", "booked", "in_transit", "delivered", "cancelled"),
    "assignment_status": ("proposed", "accepted", "in_transit", "completed", "released", "cancelled"),
    "trip_status": ("proposed", "accepted", "in_transit", "completed", "cancelled", "rejected"),
    "booking_status": ("pending", "accepted", "rejected", "cancelled", "completed"),
    "stop_type": ("pickup", "delivery"),
}


def main() -> None:
    with engine.begin() as connection:
        for name, values in ENUMS.items():
            enum_values = ", ".join("'" + value + "'" for value in values)
            connection.execute(text(
                f"DO $$ BEGIN CREATE TYPE {name} AS ENUM ({enum_values}); "
                f"EXCEPTION WHEN duplicate_object THEN NULL; END $$;"
            ))
    Base.metadata.create_all(engine)
    with engine.begin() as connection:
        connection.execute(text(
            "INSERT INTO shipper_profiles (id) "
            "SELECT id FROM profiles WHERE role = 'shipper' "
            "ON CONFLICT (id) DO NOTHING"
        ))
        connection.execute(text(
            "INSERT INTO transporter_profiles (id) "
            "SELECT id FROM profiles WHERE role = 'transporter' "
            "ON CONFLICT (id) DO NOTHING"
        ))
        for column, sql_type in (
            ("business_name", "TEXT"), ("category", "TEXT"),
            ("base_location_name", "TEXT"), ("base_latitude", "DOUBLE PRECISION"),
            ("base_longitude", "DOUBLE PRECISION"),
        ):
            connection.execute(text(
                f"ALTER TABLE profiles ADD COLUMN IF NOT EXISTS {column} {sql_type}"
            ))
        for column, sql_type in (
            ("capacity_m3", "NUMERIC"), ("fuel_type", "TEXT"), ("dimensions", "TEXT"),
        ):
            connection.execute(text(
                f"ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS {column} {sql_type}"
            ))
        connection.execute(text(
            "ALTER TABLE shipments ADD COLUMN IF NOT EXISTS pickup_window_end TIMESTAMPTZ"
        ))
        connection.execute(text(
            "CREATE UNIQUE INDEX IF NOT EXISTS one_active_trip_per_shipment "
            "ON trip_orders (shipment_id) "
            "WHERE assignment_status IN ('proposed', 'accepted', 'in_transit')"
        ))
        connection.execute(text(
            "CREATE UNIQUE INDEX IF NOT EXISTS uq_bookings_trip_shipper "
            "ON bookings (trip_id, shipper_id)"
        ))
        if settings.lyzr_superflow_tools_enabled:
            migration = Path(__file__).parent / "migrations" / "superflow_tools.sql"
            connection.exec_driver_sql(
                migration.read_text(encoding="utf-8"), execution_options={"no_parameters": True}
            )
    print("Database schema created/verified. Existing rows were not modified.")


if __name__ == "__main__":
    main()
