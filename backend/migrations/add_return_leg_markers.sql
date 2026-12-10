ALTER TABLE public.trip_orders
    ADD COLUMN IF NOT EXISTS is_return_leg boolean NOT NULL DEFAULT false;

ALTER TABLE public.trip_stops
    ADD COLUMN IF NOT EXISTS is_return_leg boolean NOT NULL DEFAULT false;

NOTIFY pgrst, 'reload schema';
