-- Run once in the Supabase SQL editor AFTER `python manage_db.py` has created the tables.
--
-- Supabase exposes every table in the `public` schema through its REST API to
-- anyone holding the anon key unless Row Level Security is on. These three
-- tables hold chat sessions, pending actions and an audit trail. With RLS on and
-- NO policies, the REST API can read/write nothing; the RaahSetu backend
-- connects with the database owner role, which bypasses RLS, so it is unaffected.
ALTER TABLE public.assistant_sessions         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assistant_pending_actions  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assistant_audit            ENABLE ROW LEVEL SECURITY;
