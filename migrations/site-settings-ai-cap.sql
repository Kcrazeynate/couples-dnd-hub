-- AI usage cap and image permission (fix-batch item 28, step 7 part 2)
--
-- The host DM's AI key has a daily allotment (the Edge Function
-- already enforces 500 calls/day, hardcoded). This adds two
-- site-wide settings so the DM has complete control over how much
-- of their key players can use:
--
--   ai_daily_cap    how many AI calls the host's key may serve in
--                   a rolling 24 hours, e.g. "300". Default "500"
--                   (matches the Edge Function's old hardcoded
--                   limit). The DM can lower it so players cannot
--                   burn through the whole allotment.
--   ai_allow_images "true" or "false". The host's AI is chat only
--                   by default: players cannot use the key to
--                   generate pictures. The DM can set this to
--                   "true" to allow image generation. Default
--                   "false". (No image action exists in the Edge
--                   Function yet; the flag gates one when it is
--                   added.)
--
-- Both live in site_settings (public-safe, admin-write) so the
-- Edge Function, which runs outside the app, can read them, and
-- the app reads and writes them from Settings (story group,
-- "AI usage" card). The read-policy allowlist is extended here.
--
-- Also adds ai_usage_today(), a SECURITY DEFINER function the app
-- calls to show "X of Y used in the last 24 hours". It counts the
-- caller's own ai_usage_log rows in the rolling 24-hour window
-- the Edge Function enforces, so the number matches the cap.
-- ai_usage_log is unreadable to authenticated users, so the
-- function reads it with the definer's rights and only ever
-- returns the caller's own count.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned".

-- The daily cap must be a positive integer (no leading zeros).
alter table public.site_settings
  drop constraint if exists site_settings_cap_chk;
alter table public.site_settings add constraint site_settings_cap_chk
  check (key <> 'ai_daily_cap'
    or value ~ '^[1-9][0-9]*$');

-- The image flag must be "true" or "false".
alter table public.site_settings
  drop constraint if exists site_settings_images_chk;
alter table public.site_settings add constraint site_settings_images_chk
  check (key <> 'ai_allow_images'
    or value in ('true', 'false'));

-- Extend the read allowlist to the two new public-safe keys.
drop policy if exists "Signed-in read site settings" on public.site_settings;
create policy "Signed-in read site settings" on public.site_settings
  for select using (auth.uid() is not null
    and key in ('ai_chat_start', 'ai_chat_end',
                'ai_daily_cap', 'ai_allow_images'));

-- Seed the cap (500, the old hardcoded limit) and the image flag
-- (false, chat only). Existing rows are left alone on re-run.
insert into public.site_settings (key, value)
values ('ai_daily_cap', '500'), ('ai_allow_images', 'false')
on conflict (key) do nothing;

-- How many AI calls the caller has used in the last 24 hours.
-- SECURITY DEFINER so it can read ai_usage_log (revoked for
-- authenticated); it only counts the caller's own rows.
create or replace function public.ai_usage_today()
returns integer
language sql
security definer
stable
as $$
  select count(*)::integer
  from public.ai_usage_log
  where owner_id = auth.uid()
    and created_at >= now() - interval '24 hours';
$$;

revoke all on function public.ai_usage_today() from public;
grant execute on function public.ai_usage_today() to authenticated;
