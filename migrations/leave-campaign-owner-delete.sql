-- Leave a campaign: a character is never stuck in a campaign
-- (fix-batch item 34 follow-up, Nathan 2026-12-03).
--
-- Rule (Nathan, 2026-12-03): "Your character shouldn't be stuck
-- in a campaign, I should be able to take him out and the
-- campaign gets deleted." When the owner is the only member of a
-- campaign, leaving takes their character out to the vault and
-- deletes the campaign, instead of blocking with "You are the
-- only owner. Hand the campaign to someone else first."
--
-- When other members remain, the owner must still hand it off
-- first, so the campaign is not deleted out from under them.
-- A regular player leaving is unchanged: their character goes to
-- the vault and the campaign stays.
--
-- The delete path moves the owner's characters to the vault FIRST.
-- characters references campaigns ON DELETE CASCADE, so deleting
-- the campaign first would delete the characters instead of
-- vaulting them. The story survives (stories.campaign_id is
-- SET NULL), and the campaign's messages, quests, logs, maps,
-- and other rows cascade away with it. The campaigns trigger
-- only guards INSERT and UPDATE, not DELETE, so no state-change
-- flag is needed for the delete itself.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned".

create or replace function public.leave_campaign(p_campaign_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_party uuid;
  v_role text;
  v_owner_count integer;
  v_member_count integer;
begin
  if auth.uid() is null then
    raise exception 'leave_campaign requires a signed-in user.';
  end if;
  select party_id into v_party
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    raise exception 'That campaign is in a party. Leave the party instead.';
  end if;
  select role into v_role
  from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this campaign.';
  end if;
  -- A character is never stuck in a campaign. When the owner is
  -- the only member, leaving takes their character out to the
  -- vault and deletes the campaign. When other members remain,
  -- the owner must hand it off first.
  if v_role = 'owner' then
    select count(*) into v_member_count
    from public.campaign_members
    where campaign_id = p_campaign_id;
    if v_member_count <= 1 then
      -- Sole member and owner: vault the character, then delete
      -- the campaign. Characters are moved first because their
      -- foreign key cascades on campaign delete.
      perform set_config('app.character_move', '1', true);
      update public.characters
      set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
      where user_id = auth.uid() and campaign_id = p_campaign_id;
      perform set_config('app.character_move', '', true);
      delete from public.campaigns where id = p_campaign_id;
      return true;
    end if;
    select count(*) into v_owner_count
    from public.campaign_members
    where campaign_id = p_campaign_id and role = 'owner';
    if v_owner_count <= 1 then
      raise exception 'You are the only owner. Hand the campaign to someone else first.';
    end if;
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, updated_at = now()
  where user_id = auth.uid() and campaign_id = p_campaign_id;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  update public.campaign_players set left_at = now()
  where campaign_id = p_campaign_id and user_id = auth.uid();
  return true;
end;
$$;
