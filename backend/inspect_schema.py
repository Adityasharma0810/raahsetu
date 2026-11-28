"""Read-only schema inspection for existing Supabase/Postgres tables.
Run from backend/: python inspect_schema.py
"""
import json
from sqlalchemy import create_engine, text
from app.core.config import settings

TABLES = [
    "profiles",
    "shipper_profiles",
    "transporter_profiles",
    "vehicles",
    "shipments",
    "optimization_runs",
    "trips",
    "trip_orders",
    "trip_stops",
    "bookings",
    "cost_allocations",
    "cancellation_records",
    "trip_status_history",
]

def main():
    engine = create_engine(settings.database_url, pool_pre_ping=True)
    out = {"tables": {}, "enums": {}}

    with engine.connect() as conn:
        # enums
        enum_rows = conn.execute(text(
            """
            SELECT t.typname AS enum_name, e.enumlabel AS enum_value
            FROM pg_type t
            JOIN pg_enum e ON t.oid = e.enumtypid
            JOIN pg_catalog.pg_namespace n ON n.oid = t.typnamespace
            ORDER BY t.typname, e.enumsortorder
            """
        )).mappings().all()
        for r in enum_rows:
            out["enums"].setdefault(r["enum_name"], []).append(r["enum_value"])

        for table in TABLES:
            tinfo = {
                "columns": [],
                "primary_key": [],
                "foreign_keys": [],
                "unique_constraints": [],
                "indexes": [],
            }
            # columns
            cols = conn.execute(text(
                """
                SELECT column_name, data_type, udt_name, is_nullable, column_default
                FROM information_schema.columns
                WHERE table_schema='public' AND table_name=:t
                ORDER BY ordinal_position
                """
            ), {"t": table}).mappings().all()
            tinfo["columns"] = [dict(c) for c in cols]

            # pk
            pk = conn.execute(text(
                """
                SELECT kcu.column_name
                FROM information_schema.table_constraints tc
                JOIN information_schema.key_column_usage kcu
                  ON tc.constraint_name = kcu.constraint_name
                 AND tc.table_schema = kcu.table_schema
                WHERE tc.constraint_type='PRIMARY KEY'
                  AND tc.table_schema='public' AND tc.table_name=:t
                ORDER BY kcu.ordinal_position
                """
            ), {"t": table}).fetchall()
            tinfo["primary_key"] = [r[0] for r in pk]

            # fks
            fks = conn.execute(text(
                """
                SELECT
                  tc.constraint_name,
                  kcu.column_name,
                  ccu.table_name AS foreign_table_name,
                  ccu.column_name AS foreign_column_name
                FROM information_schema.table_constraints tc
                JOIN information_schema.key_column_usage kcu
                  ON tc.constraint_name = kcu.constraint_name
                 AND tc.table_schema = kcu.table_schema
                JOIN information_schema.constraint_column_usage ccu
                  ON ccu.constraint_name = tc.constraint_name
                 AND ccu.table_schema = tc.table_schema
                WHERE tc.constraint_type='FOREIGN KEY'
                  AND tc.table_schema='public' AND tc.table_name=:t
                ORDER BY tc.constraint_name, kcu.ordinal_position
                """
            ), {"t": table}).mappings().all()
            tinfo["foreign_keys"] = [dict(r) for r in fks]

            # unique constraints
            uqs = conn.execute(text(
                """
                SELECT tc.constraint_name, kcu.column_name
                FROM information_schema.table_constraints tc
                JOIN information_schema.key_column_usage kcu
                  ON tc.constraint_name = kcu.constraint_name
                 AND tc.table_schema = kcu.table_schema
                WHERE tc.constraint_type='UNIQUE'
                  AND tc.table_schema='public' AND tc.table_name=:t
                ORDER BY tc.constraint_name, kcu.ordinal_position
                """
            ), {"t": table}).mappings().all()
            tinfo["unique_constraints"] = [dict(r) for r in uqs]

            # indexes (including partial)
            idxs = conn.execute(text(
                """
                SELECT indexname, indexdef
                FROM pg_indexes
                WHERE schemaname='public' AND tablename=:t
                ORDER BY indexname
                """
            ), {"t": table}).mappings().all()
            tinfo["indexes"] = [dict(r) for r in idxs]

            out["tables"][table] = tinfo

    print(json.dumps(out, indent=2, default=str))

if __name__ == "__main__":
    main()
