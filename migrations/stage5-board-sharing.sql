-- Stage 5 — Board sharing (DM tools, design DM-STORY-CREATOR-DESIGN.md,
-- Decision 2). A DM shares a finished story to the Mission Board, and
-- another DM starts a campaign from it.
-- Run this whole file in the Supabase SQL editor (same project,
-- lstaouwvgalwceswnwvi). Run the chunks in order: 1, then 2.
--
-- ADDITIVE ONLY. No existing table changes except two new columns on
-- stories. No behaviour change until the app code that uses these
-- objects deploys, and the app degrades gracefully until this runs:
-- the board shows no shared stories and the Share button says the
-- update is needed instead of crashing.
--
-- Chunk 1: the shared flag on stories, the shared-story read path,
-- and the copy used when a campaign starts from a shared story.
-- Chunk 2: ratings for shared stories, played-it-only like campaigns.
--
-- The shared-story read path (list_shared_stories) is a security
-- definer function because the stories table is owner-only: only the
-- DM who created a story can read it, and players never read the
-- table directly. The function returns a player-facing projection
-- only: never dm_background, premise, villain goal/plan/motive,
-- stakes, failure condition, climax, rewards, progression, or
-- secrets. Level range, party size, and starting level are
-- mechanical cover facts and are always shown; every other scalar
-- is shown only when the author marked it player-facing (the blurb,
-- hook, alternative hook, and what the players know default to
-- player-facing). List fields are projected the same way: locations
-- show name, read-aloud text, and map link only; NPCs show name and
-- role only; quests show giver, goal, and reward only. Encounters,
-- secrets, and endings are never shared. The function is granted to
-- anon as well as authenticated because the board is public content:
-- what it returns is safe for anyone to read.
--
-- The copy (copy_shared_story) is also a function, because the board
-- never holds the full story: the new DM's copy is made by the
-- database, which checks the story is still shared and the caller
-- owns the new campaign. The copy is the new DM's own story
-- (source_story_id points at the original), hidden from the story
-- list like every snapshot, so later edits to the original or
-- unpublishing it never change the running campaign. The stories
-- policy's WITH CHECK (a source story must be the caller's own) does
-- not apply here: the function runs as its owner and reads past RLS,
-- the same pattern as create_party_campaign.

-- Chunk 1: shared flag, shared-story read path, copy on start.
begin;

alter table public.stories
  add column if not exists shared boolean not null default false,
  add column if not exists shared_at timestamptz;

create index if not exists stories_shared_idx on public.stories (shared);

-- Player-facing projection of every story shared on the Mission
-- Board, plus the number of distinct players across all campaigns
-- started from each story (for the Most popular row).
create or replace function public.list_shared_stories()
returns table (
  id uuid, owner_id uuid, title text, blurb text,
  level_min int, level_max int, party_size int, start_level int,
  setting text, tone text, length text, hook text, hook_alt text,
  players_know text, structure text, checklist jsonb, fields jsonb,
  players bigint, shared_at timestamptz, created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    s.id, s.owner_id, s.title,
    case when coalesce(s.visibility ->> 'blurb', 'player') = 'player' then s.blurb end,
    s.level_min, s.level_max, s.party_size, s.start_level,
    case when s.visibility ->> 'setting' = 'player' then s.setting end,
    case when s.visibility ->> 'tone' = 'player' then s.tone end,
    case when s.visibility ->> 'length' = 'player' then s.length end,
    case when coalesce(s.visibility ->> 'hook', 'player') = 'player' then s.hook end,
    case when coalesce(s.visibility ->> 'hook_alt', 'player') = 'player' then s.hook_alt end,
    case when coalesce(s.visibility ->> 'players_know', 'player') = 'player' then s.players_know end,
    case when s.visibility ->> 'structure' = 'player' then s.structure end,
    coalesce(s.checklist, '{}'::jsonb),
    jsonb_build_object(
      'locations', case when jsonb_typeof(s.fields -> 'locations') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'name', v ->> 'name',
          'readaloud', v ->> 'readaloud',
          'map_id', v ->> 'map_id',
          'map_section', v ->> 'map_section'
        ))
        from jsonb_array_elements(s.fields -> 'locations') as loc(v)
      ), '[]'::jsonb) else '[]'::jsonb end,
      'npcs', case when jsonb_typeof(s.fields -> 'npcs') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'name', v ->> 'name',
          'role', v ->> 'role'
        ))
        from jsonb_array_elements(s.fields -> 'npcs') as npc(v)
      ), '[]'::jsonb) else '[]'::jsonb end,
      'quests', case when jsonb_typeof(s.fields -> 'quests') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'giver', v ->> 'giver',
          'goal', v ->> 'goal',
          'reward', v ->> 'reward'
        ))
        from jsonb_array_elements(s.fields -> 'quests') as q(v)
      ), '[]'::jsonb) else '[]'::jsonb end
    ),
    (
      select count(distinct p.user_id)
      from public.campaign_players p
      where p.campaign_id in (
        select snap.campaign_id from public.stories snap
        where snap.source_story_id = s.id and snap.campaign_id is not null
      )
    ),
    s.shared_at, s.created_at
  from public.stories s
  where s.shared = true
  order by s.shared_at desc nulls last, s.created_at desc;
$$;

revoke execute on function public.list_shared_stories() from public;
grant execute on function public.list_shared_stories() to anon, authenticated;

-- Copy a shared story for a campaign started from the board. The
-- caller must own the campaign, and the story must still be shared
-- at the moment of the call: unpublishing between loading the board
-- and tapping Start makes this fail with a plain error instead of
-- copying a story the author took down. Returns the new story id.
create or replace function public.copy_shared_story(p_shared_story_id uuid, p_campaign_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_new_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in to start a campaign from a shared story.';
  end if;
  if p_campaign_id is not null and not public.is_campaign_owner(p_campaign_id) then
    raise exception 'You can only start a campaign you own.';
  end if;
  insert into public.stories (
    owner_id, source_story_id, campaign_id,
    title, premise, blurb, level_min, level_max, party_size, start_level,
    setting, tone, length, hook, hook_alt, players_know, dm_background,
    villain_name, villain_goal, villain_plan, villain_motive,
    stakes, failure_condition, climax, rewards, progression, structure, status,
    fields, visibility, checklist
  )
  select
    auth.uid(), s.id, p_campaign_id,
    s.title, s.premise, s.blurb, s.level_min, s.level_max, s.party_size, s.start_level,
    s.setting, s.tone, s.length, s.hook, s.hook_alt, s.players_know, s.dm_background,
    s.villain_name, s.villain_goal, s.villain_plan, s.villain_motive,
    s.stakes, s.failure_condition, s.climax, s.rewards, s.progression, s.structure, s.status,
    s.fields, s.visibility, s.checklist
  from public.stories s
  where s.id = p_shared_story_id and s.shared = true
  returning id into v_new_id;
  if v_new_id is null then
    raise exception 'This story is no longer shared on the Mission Board.';
  end if;
  return v_new_id;
end;
$$;

revoke execute on function public.copy_shared_story(uuid, uuid) from public, anon;
grant execute on function public.copy_shared_story(uuid, uuid) to authenticated;

commit;

-- Chunk 2: played-it-only ratings for shared stories.
-- Mirrors campaign_ratings (Phase 3): 1 to 5 stars, one rating per
-- player per story, and can_rate_story mirrors can_rate_campaign:
-- the caller played in a campaign started from this story, is not
-- its author, and that campaign is complete, or the caller left it,
-- or all of its quests are Done.
begin;

create table if not exists public.story_ratings (
  story_id uuid not null references public.stories(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  rating integer not null check (rating between 1 and 5),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (story_id, user_id)
);

alter table public.story_ratings enable row level security;

-- Reuses the generic set_updated_at from story-creator.sql.
drop trigger if exists story_ratings_updated_at on public.story_ratings;
create trigger story_ratings_updated_at
  before update on public.story_ratings
  for each row execute function public.set_updated_at();

create or replace function public.can_rate_story(p_story_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and exists (select 1 from public.stories s where s.id = p_story_id)
    and not exists (
      select 1 from public.stories s
      where s.id = p_story_id and s.owner_id = auth.uid()
    )
    and exists (
      select 1
      from public.stories snap
      join public.campaigns c on c.id = snap.campaign_id
      join public.campaign_players p on p.campaign_id = c.id and p.user_id = auth.uid()
      where snap.source_story_id = p_story_id
        and snap.campaign_id is not null
        and (
          c.completed_at is not null
          or p.left_at is not null
          or (
            exists (select 1 from public.quests q where q.campaign_id = c.id)
            and not exists (
              select 1 from public.quests q
              where q.campaign_id = c.id and q.status <> 'Done'
            )
          )
        )
    );
$$;

revoke execute on function public.can_rate_story(uuid) from public, anon;
grant execute on function public.can_rate_story(uuid) to authenticated;

drop policy if exists "Story ratings read" on public.story_ratings;
create policy "Story ratings read" on public.story_ratings for select
  using (auth.uid() is not null);

drop policy if exists "Own story rating write" on public.story_ratings;
create policy "Own story rating write" on public.story_ratings for insert
  with check (
    user_id = auth.uid()
    and public.can_rate_story(story_id)
  );
drop policy if exists "Own story rating update" on public.story_ratings;
create policy "Own story rating update" on public.story_ratings for update
  using (
    user_id = auth.uid()
    and public.can_rate_story(story_id)
  )
  with check (
    user_id = auth.uid()
    and public.can_rate_story(story_id)
  );
drop policy if exists "Own story rating delete" on public.story_ratings;
create policy "Own story rating delete" on public.story_ratings for delete
  using (user_id = auth.uid());

grant select, insert, update, delete on public.story_ratings to authenticated;

commit;

-- Sanity checks (run after both chunks):
-- select count(*) from public.stories where shared = true;
-- select * from public.list_shared_stories();
