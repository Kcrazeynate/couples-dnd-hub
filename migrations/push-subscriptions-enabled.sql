-- Push device toggles (v187): an enabled flag so a device can be
-- paused from the Notifications device list without unsubscribing.
-- Single chunk. Existing rows default to enabled, so nothing
-- changes until someone flips a toggle.
begin;
alter table public.push_subscriptions add column if not exists enabled boolean not null default true;
commit;
