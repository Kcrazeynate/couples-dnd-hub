-- Site-wide settings (fix-batch item 28)
--
-- A key/value table for settings the whole site shares, starting
-- with the AI Chat watcher hours. The hook that wakes Rick to reply
-- runs outside the app, so it cannot read localStorage; it reads
-- this table through the service key instead. The app reads and
-- writes it from Settings (story group, "AI Chat hours" card).
--
-- Keys:
--   ai_chat_start  "HH:MM" in Pacific time, e.g. "09:00"
--   ai_chat_end    "HH:MM" in Pacific time, e.g. "23:30"
-- The hook treats the window as start-inclusive, end-exclusive,
-- and handles an overnight window (start later than end, e.g.
-- 22:00 to 06:00) by wrapping past midnight. If a key is missing
-- or unreadable, the hook falls back to 09:00-23:30.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned".

create table if not exists public.site_settings (
  key text primary key,
  value text not null,
  updated_at timestamptz not null default now()
);

alter table public.site_settings enable row level security;

-- Anyone signed in can read the settings, so the app can show the
-- current hours to whoever opens Settings.
drop policy if exists "Signed-in read site settings" on public.site_settings;
create policy "Signed-in read site settings" on public.site_settings
  for select using (auth.uid() is not null);

-- Only admins can change site settings. Nathan is in the admins
-- table, so he can save the hours; other players cannot.
drop policy if exists "Admins write site settings" on public.site_settings;
create policy "Admins write site settings" on public.site_settings
  for insert with check (public.is_admin());

drop policy if exists "Admins update site settings" on public.site_settings;
create policy "Admins update site settings" on public.site_settings
  for update using (public.is_admin()) with check (public.is_admin());

grant select, insert, update on public.site_settings to authenticated;

-- Seed the current hours (09:00-23:30) so the hook and the app have
-- a value from day one. Existing rows are left alone on re-run.
insert into public.site_settings (key, value)
values ('ai_chat_start', '09:00'), ('ai_chat_end', '23:30')
on conflict (key) do nothing;
