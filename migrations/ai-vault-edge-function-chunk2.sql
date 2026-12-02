-- ==================== CHUNK 2 ====================
-- Run AFTER the app deploy (see the header). Locks the plaintext
-- column away from the browser: no read, no write. The Edge
-- Function (service role) is not affected. Do NOT run this chunk
-- before the app deploy: the old app reads api_key on load and
-- drafting would fall back to paste until the new app lands.
--
-- A column-only revoke does NOT do this job. The Stage 2
-- migration granted select, insert, update, delete on the whole
-- table to authenticated, and a table-level grant permits every
-- column, so revoking api_key alone changes nothing. Revoke the
-- table grant entirely, then grant back only what the browser
-- uses. The browser reads enabled and filters on owner_id, and
-- updates enabled (the on/off toggle); updated_at is maintained
-- by the set_updated_at trigger, so the browser no longer sends
-- it. Save and Clear go through the Edge Function. After this,
-- select * from the browser fails with permission denied, and
-- the app must name columns, which the shipped app already does
-- (select("enabled")).
--
-- The revoke removes grants to authenticated, anon, and PUBLIC;
-- the checks below verify effective access for both browser
-- roles. A table-level revoke also removes the corresponding
-- column privileges for the named grantees, so no separate
-- column revoke is needed. Privileges inherited through another
-- role are not removed by this statement; the checks below
-- would show them.
--
-- Before running: confirm the Edge Function keeps its access.
-- Revoking PUBLIC removes only grants made to PUBLIC, not direct
-- grants, but if service_role reached this table only through
-- PUBLIC, the function would lose its row reads. Check first:
-- select grantee, privilege_type from information_schema.role_table_grants
--   where table_schema = 'public' and table_name = 'ai_connections'
--   and grantee in ('service_role', 'PUBLIC');
-- service_role must show its own SELECT rows (and INSERT, UPDATE,
-- DELETE). If it only appears through PUBLIC, stop and fix the
-- grant before running this chunk.

begin;

revoke all privileges on table public.ai_connections
  from authenticated, anon, public;

grant select (owner_id, enabled)
  on public.ai_connections to authenticated;
grant update (enabled)
  on public.ai_connections to authenticated;

commit;
-- Sanity checks (run after chunk 2 commits, which is after the
-- app deploy). All rows should show false for sensitive access;
-- only authenticated should show true for the two enabled
-- columns, assuming signed-out clients do not need connection
-- status. RLS still applies on top of these grants: the "owner
-- all" policy lets a user read and update only their own row.
-- select role_name, column_name,
--        has_column_privilege(role_name, 'public.ai_connections', column_name, 'SELECT') as can_read,
--        has_column_privilege(role_name, 'public.ai_connections', column_name, 'INSERT') as can_insert,
--        has_column_privilege(role_name, 'public.ai_connections', column_name, 'UPDATE') as can_update
-- from (values ('anon'), ('authenticated')) as roles(role_name)
-- cross join (values ('api_key'), ('vault_secret_id'), ('enabled'), ('owner_id')) as cols(column_name);
-- For api_key and vault_secret_id expect all three false for
-- both roles. For enabled expect can_insert false for both;
-- can_read and can_update true only for authenticated. For
-- owner_id expect can_read true only for authenticated, and
-- can_insert and can_update false for both.
