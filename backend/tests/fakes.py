"""Small in-memory stand-ins for the SQLAlchemy session and ORM rows.

The production models use PostgreSQL-specific column types, so the tests do
not attempt to run a real database. These fakes let route tests drive every
branch while still observing commits, rollbacks and row locks.
"""

import re
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from uuid import UUID, uuid4

from app.models.booking import Booking
from app.models.enums import (
    AssignmentStatus,
    BookingStatus,
    ShipmentStatus,
    TripStatus,
    UserRole,
    VehicleStatus,
)
from app.models.profile import Profile, ShipperProfile, TransporterProfile
from app.models.shipment import Shipment
from app.models.trip import Trip, TripOrder, TripStop
from app.models.vehicle import Vehicle


class ScalarResult:
    def __init__(self, rows):
        self._rows = list(rows)

    def all(self):
        return list(self._rows)

    def scalar(self):
        return self._rows[0] if self._rows else None

    def first(self):
        return self._rows[0] if self._rows else None


class FakeSession:
    def __init__(self):
        self.execute_results = []
        self.rows = {}
        self.get_results = {}
        self.scalar_results = []
        self.scalar_by_table = {}
        self.scalars_results = {}
        self.lock_queries = []
        self.queries = []
        self.added = []
        self.deleted = []
        self.commits = 0
        self.rollbacks = 0
        self.commit_error = None

    def set(self, model, row):
        self.rows[model] = row
        return row

    def set_get(self, model, ident, row):
        self.get_results[(model, ident)] = row
        return row

    def set_scalars(self, table_name, rows):
        self.scalars_results[table_name] = list(rows)

    def set_scalar(self, row):
        self.scalar_results.append(row)
        return row

    def set_scalar_for(self, table_name, *rows):
        self.scalar_by_table[table_name] = list(rows)

    def set_execute_result(self, value):
        self.execute_results.append(value)

    def fail_commit(self, error):
        self.commit_error = error

    @staticmethod
    def _table(statement):
        # Use the first FROM: correlated EXISTS clauses contain other tables.
        match = re.search(r"\bFROM\s+([a-z_]+)", str(statement), re.IGNORECASE)
        return match.group(1).lower() if match else None

    def get(self, model, ident):
        if (model, ident) in self.get_results:
            return self.get_results[(model, ident)]
        return self.rows.get(model)

    def scalar(self, statement):
        sql = str(statement)
        self.queries.append(sql)
        if "FOR UPDATE" in sql:
            self.lock_queries.append(sql)
        table = self._table(statement)
        queued = self.scalar_by_table.get(table)
        if queued:
            return queued.pop(0)
        if self.scalar_results:
            return self.scalar_results.pop(0)
        return self.rows.get(_TABLE_MODELS.get(table))

    def scalars(self, statement):
        sql = str(statement)
        self.queries.append(sql)
        if "FOR UPDATE" in sql:
            self.lock_queries.append(sql)
        table = self._table(statement)
        return ScalarResult(self.scalars_results.get(table, []))

    def add(self, row):
        if getattr(row, "id", None) is None:
            row.id = uuid4()
        self.added.append(row)

    def execute(self, statement, params=None):
        # Minimal stand-in for advisory-lock statements: pops a queued scalar
        # result if one was set (e.g. False for lock contention), else None
        # (treated as acquired).
        self.queries.append(str(statement))
        if self.execute_results:
            return ScalarResult([self.execute_results.pop(0)])
        return ScalarResult([])

    def flush(self):
        pass

    def refresh(self, row, *, with_for_update=False):
        pass

    def delete(self, row):
        self.deleted.append(row)

    def commit(self):
        if self.commit_error is not None:
            error, self.commit_error = self.commit_error, None
            raise error
        self.commits += 1

    def rollback(self):
        self.rollbacks += 1


_TABLE_MODELS = {
    "profiles": Profile,
    "shipper_profiles": ShipperProfile,
    "transporter_profiles": TransporterProfile,
    "vehicles": Vehicle,
    "shipments": Shipment,
    "trips": Trip,
    "trip_orders": TripOrder,
    "trip_stops": TripStop,
    "bookings": Booking,
}


def profile(role: UserRole, ident: UUID | None = None, phone: str | None = None) -> Profile:
    return Profile(id=ident or uuid4(), full_name="Test User", role=role, phone=phone)


def shipper_profile(ident: UUID) -> ShipperProfile:
    return ShipperProfile(id=ident)


def transporter_profile(ident: UUID) -> TransporterProfile:
    return TransporterProfile(id=ident)


def vehicle(
    transporter_id: UUID,
    ident: UUID | None = None,
    status: VehicleStatus = VehicleStatus.available,
    capacity_kg: Decimal = Decimal("1000"),
) -> Vehicle:
    return Vehicle(
        id=ident or uuid4(),
        transporter_id=transporter_id,
        vehicle_type="mini_truck",
        capacity_kg=capacity_kg,
        status=status,
    )


def shipment(
    shipper_id: UUID,
    ident: UUID | None = None,
    status: ShipmentStatus = ShipmentStatus.pending,
    quantity_kg: Decimal = Decimal("100"),
) -> Shipment:
    now = datetime.now(timezone.utc)
    return Shipment(
        id=ident or uuid4(),
        shipper_id=shipper_id,
        pickup_location="Village",
        pickup_latitude=12.0,
        pickup_longitude=77.0,
        destination="Market",
        destination_latitude=13.0,
        destination_longitude=78.0,
        goods_type="grain",
        quantity_kg=quantity_kg,
        pickup_time=now,
        delivery_deadline=now + timedelta(days=1),
        status=status,
    )


def trip(
    vehicle_id: UUID,
    ident: UUID | None = None,
    status: TripStatus = TripStatus.proposed,
) -> Trip:
    return Trip(id=ident or uuid4(), vehicle_id=vehicle_id, status=status)


def trip_order(
    trip_id: UUID,
    shipment_id: UUID,
    status: AssignmentStatus = AssignmentStatus.proposed,
    shipment: Shipment | None = None,
) -> TripOrder:
    order = TripOrder(
        id=uuid4(),
        trip_id=trip_id,
        shipment_id=shipment_id,
        assignment_status=status,
        is_return_leg=False,
    )
    if shipment is not None:
        order.shipment = shipment
    return order


def trip_stop(trip_id: UUID, shipment_id: UUID, stop_type, sequence: int) -> TripStop:
    return TripStop(
        id=uuid4(),
        trip_id=trip_id,
        shipment_id=shipment_id,
        stop_type=stop_type,
        stop_sequence=sequence,
        location_name="Stop",
        is_return_leg=False,
        latitude=12.0,
        longitude=77.0,
    )


def booking(
    trip_id: UUID,
    shipper_id: UUID,
    ident: UUID | None = None,
    status: BookingStatus = BookingStatus.pending,
) -> Booking:
    return Booking(id=ident or uuid4(), trip_id=trip_id, shipper_id=shipper_id, status=status)
