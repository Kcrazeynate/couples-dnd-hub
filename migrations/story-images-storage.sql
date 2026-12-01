-- Story images (DM tools, fix-batch #19 and #29). One Supabase
-- Storage bucket holds every image a DM uploads for a story: the
-- cover photo, NPC portraits, enemy images, and maps.
-- Run this whole file in the Supabase SQL editor (same project,
-- lstaouwvgalwceswnwvi). Run the chunks in order: 1, then 2. Run
-- it after migrations/stage5-board-sharing.sql: chunk 2 drops and
-- recreates list_shared_stories, which that file created.
--
-- Chunk 1: the bucket and its storage policies.
-- Chunk 2: the board projection learns the cover photo and NPC
-- portraits (the projection is dropped first, because its return
-- type changes and CREATE OR REPLACE cannot change a return type).
--
-- The cover photo lives in the story's fields jsonb
-- (fields ->> 'cover_image'), not a column, so saving a story
-- never breaks before this runs: there is no column to be missing.
-- NPC portraits and enemy images live on their list rows
-- (portrait on an NPC, image on an encounter), also in fields.
-- The board projection returns the cover and the portrait only for
-- items that are not hidden from the board. Encounters are never
-- shared, so enemy images never leave the author's account.

-- Chunk 1: the story-images bucket and its storage policies.
begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('story-images', 'story-images', true, 5242880, array['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
on conflict (id) do nothing;

-- Anyone may read an uploaded image: the board is public content,
-- and a cover on a shared story has to load for visitors.
drop policy if exists "Story images public read" on storage.objects;
create policy "Story images public read" on storage.objects
  for select using (bucket_id = 'story-images');

-- Only a signed-in DM may upload, and only into a folder named
-- with their own account id, so one DM cannot overwrite another
-- DM's images. The app uploads to <account id>/<kind>/<file>.
drop policy if exists "Story images own upload" on storage.objects;
create policy "Story images own upload" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'story-images' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Story images own update" on storage.objects;
create policy "Story images own update" on storage.objects
  for update to authenticated
  using (bucket_id = 'story-images' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'story-images' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Story images own delete" on storage.objects;
create policy "Story images own delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'story-images' and (storage.foldername(name))[1] = auth.uid()::text);

commit;

-- Chunk 2: the board projection learns the cover photo and NPC
-- portraits. The cover is player-facing by design: it is the
-- picture on the story's board card. An NPC portrait is shared
-- only when that NPC is not hidden from the board (hidden NPCs
-- stay out of the projection entirely, as before).
-- The function is dropped first because its return type changes.
begin;

drop function if exists public.list_shared_stories();

create function public.list_shared_stories()
returns table (
  id uuid, author_name text, title text, blurb text,
  level_min int, level_max int, party_size int, start_level int,
  setting text, tone text, length text, hook text, hook_alt text,
  players_know text, structure text, cover_image text, checklist jsonb, fields jsonb,
  players bigint, rating_avg numeric, rating_count bigint, my_rating int,
  shared_at timestamptz, created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    s.id, coalesce(nullif(pr.display_name, ''), 'Host'), s.title,
    case when coalesce(s.visibility ->> 'blurb', 'player') = 'player' then s.blurb end,
    s.level_min, s.level_max, s.party_size, s.start_level,
    case when s.visibility ->> 'setting' = 'player' then s.setting end,
    case when s.visibility ->> 'tone' = 'player' then s.tone end,
    case when s.visibility ->> 'length' = 'player' then s.length end,
    case when coalesce(s.visibility ->> 'hook', 'player') = 'player' then s.hook end,
    case when coalesce(s.visibility ->> 'hook_alt', 'player') = 'player' then s.hook_alt end,
    case when coalesce(s.visibility ->> 'players_know', 'player') = 'player' then s.players_know end,
    case when s.visibility ->> 'structure' = 'player' then s.structure end,
    s.fields ->> 'cover_image',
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
        where coalesce((v ->> 'hidden')::boolean, false) = false
      ), '[]'::jsonb) else '[]'::jsonb end,
      'npcs', case when jsonb_typeof(s.fields -> 'npcs') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'name', v ->> 'name',
          'role', v ->> 'role',
          'portrait', v ->> 'portrait'
        ))
        from jsonb_array_elements(s.fields -> 'npcs') as npc(v)
        where coalesce((v ->> 'hidden')::boolean, false) = false
      ), '[]'::jsonb) else '[]'::jsonb end,
      'quests', case when jsonb_typeof(s.fields -> 'quests') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'giver', v ->> 'giver',
          'goal', v ->> 'goal',
          'reward', v ->> 'reward'
        ))
        from jsonb_array_elements(s.fields -> 'quests') as q(v)
        where coalesce((v ->> 'hidden')::boolean, false) = false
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
    (select avg(r.rating) from public.story_ratings r where r.story_id = s.id),
    (select count(*) from public.story_ratings r where r.story_id = s.id),
    (select r.rating from public.story_ratings r where r.story_id = s.id and r.user_id = auth.uid()),
    s.shared_at, s.created_at
  from public.stories s
  left join public.profiles pr on pr.user_id = s.owner_id
  where s.shared = true
  order by s.shared_at desc nulls last, s.created_at desc;
$$;

revoke execute on function public.list_shared_stories() from public;
grant execute on function public.list_shared_stories() to anon, authenticated;

commit;

-- Sanity checks (run after both chunks):
-- select id, name from storage.buckets where id = 'story-images';
-- select * from public.list_shared_stories();
