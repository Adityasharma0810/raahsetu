ALTER TABLE public.vehicles
    ADD COLUMN IF NOT EXISTS route_destination_name text,
    ADD COLUMN IF NOT EXISTS route_destination_latitude double precision,
    ADD COLUMN IF NOT EXISTS route_destination_longitude double precision;

NOTIFY pgrst, 'reload schema';
