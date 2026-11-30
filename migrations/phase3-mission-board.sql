-- Phase 3 — Mission Board (Looking for a Campaign Boards).
-- Run in the Supabase SQL editor. One file, idempotent where it can be.
--
-- 1. Campaigns get categories: a JSON array of the same option values
--    the profile checklist uses (long, short, dungeon-crawl, epic-quest,
--    mystery, intrigue, hexcrawl, heist, survival, war, roleplay, casual,
--    adult, family). The DM sets them when listing a campaign, or their
--    AI picks the best fit; the starter campaigns carry theirs in the
--    app (they are landing-page cards, not campaign rows).
-- 2. Campaigns get completed_at: the DM marks a campaign complete when
--    the story ends. A player may rate a campaign when any of these is
--    true: the DM marked it complete, all of its quests are Done, or the
--    player left after playing in it.
-- 3. campaign_ratings: one 1-5 star rating per player per campaign.
--    Only a player who played in the campaign and is eligible may write
--    their row; anyone signed in can read.
-- 4. campaign_players: a permanent record of everyone who ever joined
--    a campaign, kept in sync by a trigger on campaign_members, so a
--    player who left can still rate it. Existing members are backfilled
--    here.
-- 5. join_campaign and move_character are tightened: joins to a finished
--    campaign are refused, the join race is closed with on conflict,
--    the code comparison trims both sides, and execute is granted only
--    to authenticated users.

begin;

-- 1. Campaign categories.
alter table public.campaigns
  add column if not exists categories jsonb not null default '[]'::jsonb;

-- 2. Campaign complete marker.
alter table public.campaigns
  add column if not exists completed_at timestamptz;

-- 3. Ratings.
create table if not exists public.campaign_ratings (
  campaign_id uuid not null references public.campaigns(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  rating integer not null check (rating between 1 and 5),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (campaign_id, user_id)
);

alter table public.campaign_ratings enable row level security;

-- Auto-update updated_at on rating changes.
create or replace function public.set_campaign_rating_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists campaign_ratings_updated_at on public.campaign_ratings;
create trigger campaign_ratings_updated_at
  before update on public.campaign_ratings
  for each row execute function public.set_campaign_rating_updated_at();

-- Who may rate a campaign: the caller played in it, is not its owner,
-- and any of these is true: the DM marked it complete, all of its
-- quests are Done, or the caller left after playing in it. This is
-- Nathan's rule, so the app and the policy enforce the same thing.
create or replace function public.can_rate_campaign(p_campaign_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and exists (
      select 1 from public.campaign_players p
      where p.campaign_id = p_campaign_id and p.user_id = auth.uid()
    )
    and not exists (
      select 1 from public.campaigns c
      where c.id = p_campaign_id and c.owner_id = auth.uid()
    )
    and (
      exists (
        select 1 from public.campaigns c
        where c.id = p_campaign_id and c.completed_at is not null
      )
      or exists (
        select 1 from public.campaign_players p
        where p.campaign_id = p_campaign_id
          and p.user_id = auth.uid()
          and p.left_at is not null
      )
      or (
        exists (select 1 from public.quests q where q.campaign_id = p_campaign_id)
        and not exists (
          select 1 from public.quests q
          where q.campaign_id = p_campaign_id and q.status <> 'Done'
        )
      )
    );
$$;

revoke execute on function public.can_rate_campaign(uuid) from public, anon;
grant execute on function public.can_rate_campaign(uuid) to authenticated;

drop policy if exists "Ratings read" on public.campaign_ratings;
create policy "Ratings read" on public.campaign_ratings for select
  using (auth.uid() is not null);

drop policy if exists "Own rating write" on public.campaign_ratings;
create policy "Own rating write" on public.campaign_ratings for insert
  with check (
    user_id = auth.uid()
    and public.can_rate_campaign(campaign_id)
  );
drop policy if exists "Own rating update" on public.campaign_ratings;
create policy "Own rating update" on public.campaign_ratings for update
  using (
    user_id = auth.uid()
    and public.can_rate_campaign(campaign_id)
  )
  with check (
    user_id = auth.uid()
    and public.can_rate_campaign(campaign_id)
  );
drop policy if exists "Own rating delete" on public.campaign_ratings;
create policy "Own rating delete" on public.campaign_ratings for delete
  using (user_id = auth.uid());

-- 4. Permanent record of everyone who ever played in a campaign.
create table if not exists public.campaign_players (
  campaign_id uuid not null references public.campaigns(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  left_at timestamptz,
  primary key (campaign_id, user_id)
);

alter table public.campaign_players enable row level security;

drop policy if exists "Players read" on public.campaign_players;
create policy "Players read" on public.campaign_players for select
  using (auth.uid() is not null);

-- Backfill: everyone who is a member now has played here.
insert into public.campaign_players (campaign_id, user_id, joined_at)
select campaign_id, user_id, joined_at from public.campaign_members
on conflict (campaign_id, user_id) do nothing;

-- Keep campaign_players in sync with campaign_members, so every path
-- that adds or removes a member (join, invite, kick, owner transfer,
-- character move) records it here. This is the only writer.
create or replace function public.sync_campaign_players()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.campaign_players (campaign_id, user_id, joined_at)
    values (new.campaign_id, new.user_id, new.joined_at)
    on conflict (campaign_id, user_id) do update set left_at = null;
    return new;
  end if;
  if tg_op = 'DELETE' then
    update public.campaign_players
    set left_at = now()
    where campaign_id = old.campaign_id and user_id = old.user_id;
    return old;
  end if;
  return null;
end;
$$;

drop trigger if exists campaign_members_sync_players on public.campaign_members;
create trigger campaign_members_sync_players
  after insert or delete on public.campaign_members
  for each row execute function public.sync_campaign_players();

-- 5. join_campaign: refuses finished campaigns, closes the join race
-- with on conflict, trims both sides of the code comparison, and
-- inserts the membership once. The trigger records the player.
create or replace function public.join_campaign(p_campaign_id uuid, p_code text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_is_public boolean;
  v_code text;
  v_completed timestamptz;
  v_allowed boolean;
  v_inserted uuid;
begin
  if auth.uid() is null then
    raise exception 'join_campaign requires a signed-in user.';
  end if;
  select is_public, join_code, completed_at
    into v_is_public, v_code, v_completed
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_completed is not null then
    raise exception 'This campaign is finished.';
  end if;
  if exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign_id and user_id = auth.uid()
  ) then
    raise exception 'Already a member of this campaign.';
  end if;
  if v_is_public then
    v_allowed := true;
  else
    v_allowed := v_code is not null
      and p_code is not null
      and btrim(p_code) = btrim(v_code);
  end if;
  if not v_allowed then
    raise exception 'Wrong join code.';
  end if;
  insert into public.campaign_members (campaign_id, user_id, role)
  values (p_campaign_id, auth.uid(), 'player')
  on conflict (campaign_id, user_id) do nothing
  returning campaign_id into v_inserted;
  if v_inserted is null then
    raise exception 'Already a member of this campaign.';
  end if;
  return true;
end;
$$;

revoke execute on function public.join_campaign(uuid, text) from public, anon;
grant execute on function public.join_campaign(uuid, text) to authenticated;

-- 6. move_character: the trigger stamps left_at when the membership
-- is removed, so a player who moved out can still rate the campaign
-- they left. The rest of the function is unchanged from Step 4.
create or replace function public.move_character(p_character_id uuid, p_target_campaign_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_old_campaign uuid;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  select user_id, campaign_id into v_owner, v_old_campaign
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only move your own character.';
  end if;
  if v_old_campaign = p_target_campaign_id then
    raise exception 'Your character is already in that campaign.';
  end if;
  if public.is_campaign_owner(v_old_campaign) then
    raise exception 'You own this campaign, so you cannot abandon it. Transfer ownership or delete the campaign first.';
  end if;
  if not public.is_campaign_member(p_target_campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  if exists (select 1 from public.quests where campaign_id = p_target_campaign_id and status = 'Active') then
    raise exception 'That campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_target_campaign_id,
      join_mode = 'pending',
      status = 'pending',
      updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  if not exists (
    select 1 from public.characters
    where user_id = auth.uid()
      and campaign_id = v_old_campaign
      and id <> p_character_id
  ) then
    delete from public.campaign_members
    where campaign_id = v_old_campaign and user_id = auth.uid();
  end if;
end;
$$;

revoke execute on function public.move_character(uuid, uuid) from public, anon;
grant execute on function public.move_character(uuid, uuid) to authenticated;

commit;
