-- Kick a character out of a campaign (Nathan, 2026-12-03).
--
-- Rule: as the owner of a campaign, you can kick any character
-- out of it. The kicked character goes back to its owner's
-- vault, not deleted. This is the owner's side of "a character
-- is never stuck in a campaign": the player can leave, and the
-- owner can remove a character. Found when Borg Wolfmaw was
-- accidentally brought into the Nathan & Angela campaign and
-- there was no app path to get him out (the owner cannot move a
-- character out of a campaign they own, and the DM does not get
-- the "Move here" button).
--
-- The kicked character lands in its owner's vault as a clean
-- vault character (status 'approved', join_mode null), the same
-- state as leaving. Its XP, gold, items, level, and stats travel
-- with it untouched; only the campaign seat is lost. The kicked
-- player stays a member of the campaign, so they can bring in
-- another character; only the character is kicked, not the
-- player. Kicking the owner's own character does not remove the
-- owner's membership. There is no membership cleanup here, by
-- design: a member with no character is a normal state (the DM,
-- or a player who has not brought a character in yet).
--
-- The owner check accepts either the campaign_members owner
-- role or campaigns.owner_id, because legacy rows can have a
-- null owner_id. A character already in the vault cannot be
-- kicked. The character_move flag is set around the update so
-- the block_campaign_move trigger allows it.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned".

create or replace function public.kick_character(p_character_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_campaign uuid;
  v_char_owner uuid;
  v_is_owner boolean;
begin
  if auth.uid() is null then
    raise exception 'kick_character requires a signed-in user.';
  end if;
  select campaign_id, user_id into v_campaign, v_char_owner
  from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_campaign is null then
    raise exception 'That character is already in the vault.';
  end if;
  -- Only the campaign owner can kick a character out.
  select exists (
    select 1 from public.campaign_members
    where campaign_id = v_campaign and user_id = auth.uid() and role = 'owner'
  ) or exists (
    select 1 from public.campaigns
    where id = v_campaign and owner_id = auth.uid()
  ) into v_is_owner;
  if not v_is_owner then
    raise exception 'Only the campaign owner can kick a character out.';
  end if;
  -- The character goes back to its owner's vault, not deleted.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  return true;
end;
$$;

revoke execute on function public.kick_character(uuid) from public, anon;
grant execute on function public.kick_character(uuid) to authenticated;
