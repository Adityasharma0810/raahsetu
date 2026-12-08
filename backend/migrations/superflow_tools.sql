CREATE SCHEMA IF NOT EXISTS raahsetu_agent_private;
REVOKE ALL ON SCHEMA raahsetu_agent_private FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS raahsetu_agent_private.tool_turns (
    ticket_digest text PRIMARY KEY,
    actor_role text NOT NULL CHECK (actor_role IN ('shipper', 'transporter')),
    expires_at timestamptz NOT NULL,
    task_name text,
    arguments jsonb
);
CREATE INDEX IF NOT EXISTS raahsetu_tool_turns_expiry_idx
    ON raahsetu_agent_private.tool_turns (expires_at);
REVOKE ALL ON TABLE raahsetu_agent_private.tool_turns FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION raahsetu_agent_private.stage_tool(
    p_ticket text, p_arguments jsonb, p_action text, p_role text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog
AS $function$
DECLARE
    ticket_key text;
    accepted boolean;
BEGIN
    IF p_ticket IS NULL OR p_ticket !~ '^[0-9a-f]{64}$'
        OR p_arguments IS NULL OR jsonb_typeof(p_arguments) <> 'object'
        OR octet_length(p_arguments::text) > 16000 THEN
        RETURN jsonb_build_object('accepted', false);
    END IF;

    ticket_key := encode(sha256(convert_to(p_ticket, 'UTF8')), 'hex');
    UPDATE raahsetu_agent_private.tool_turns
       SET task_name = p_action, arguments = p_arguments
     WHERE ticket_digest = ticket_key
       AND actor_role = p_role
       AND expires_at > statement_timestamp()
       AND task_name IS NULL;

    accepted := FOUND;
    IF NOT accepted THEN
        SELECT EXISTS (
            SELECT 1 FROM raahsetu_agent_private.tool_turns
             WHERE ticket_digest = ticket_key AND actor_role = p_role
               AND expires_at > statement_timestamp()
               AND task_name = p_action AND arguments = p_arguments
        ) INTO accepted;
    END IF;
    RETURN jsonb_build_object('accepted', accepted, 'action', p_action);
END;
$function$;
REVOKE ALL ON FUNCTION raahsetu_agent_private.stage_tool(text, jsonb, text, text)
    FROM PUBLIC, anon, authenticated;

-- Each public entry point fixes its action and required role at definition time.
-- The only available operation stages arguments in a live, matching ticket.
DO $install$
DECLARE
    entry record;
    endpoint text;
BEGIN
    FOR entry IN SELECT * FROM (VALUES
        ('create_shipment', 'shipper'), ('cancel_shipment', 'shipper'),
        ('register_vehicle', 'transporter'), ('claim_load', 'transporter'),
        ('optimize_routes', 'transporter'), ('trip_progress', 'transporter')
    ) AS tools(action, actor_role) LOOP
        endpoint := 'raahsetu_prepare_' || entry.action;
        EXECUTE format(
            'CREATE OR REPLACE FUNCTION public.%I(p_ticket text, p_arguments jsonb)
             RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog
             AS $body$ SELECT raahsetu_agent_private.stage_tool(p_ticket, p_arguments, %L, %L) $body$',
            endpoint, entry.action, entry.actor_role
        );
        EXECUTE format('REVOKE ALL ON FUNCTION public.%I(text, jsonb) FROM PUBLIC, anon, authenticated', endpoint);
        EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(text, jsonb) TO anon', endpoint);
    END LOOP;
END;
$install$;

NOTIFY pgrst, 'reload schema';
