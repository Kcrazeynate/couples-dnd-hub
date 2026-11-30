# Fix batch — small fixes, compiled

Started 2026-11-29 ~22:25 PT, Nathan: "Starting a new list. Just compile
these from here on until we say fix it again."

Rule: collect small fixes here. Nothing on this list is built or deployed
until Nathan says to fix it. When he does, build the whole batch and
deploy it in one upload.

First set (items 1-3) built and deployed as v182, live-verified 2026-11-29
~22:42 PT (live index app.js?v=182, live app.js byte size matches local,
contains switchCampaignInPlace and the #20/#21 changes, zero old
first-load comment). Item 4 is open for the next round.

## 1. Vote to skip in a solo campaign — DONE in v182

Added 2026-11-29 ~22:13 PT. In the "new test" campaign with only Cassian
in it, the music pop-out shows "Vote to skip (0/2)" and the solo player
can never skip. Nathan's rule: in a solo campaign the one player should
be able to skip a song on their own. Suspected cause (not yet confirmed):
musicSkipVoters() falls back to ["Milo", "Sylvie"] when charPlayers is
empty, and the home page loads the party through loadHomeParty(), which
queries characters separately and never populates charPlayers, so the
button reads the fallback pool and the solo player's vote ("Cassian")
does not count. Fix: build the voter pool from the campaign's actual
players with characters, and make sure it is loaded before the music UI
reads it, so one player means one vote skips.

## 2. Background pops in on campaign switch, no smooth transition — DONE in v182

Added 2026-11-29 ~22:21 PT. Switching campaigns does a full page reload,
and applyBackground()'s first-load path sets the base art directly with
no morph, so the background loads in abruptly instead of crossfading the
way mood changes do inside a session. Likely fix: fade the base layers in
on first load (start at opacity 0, transition to 1 once the image is
applied), so a switch feels like the normal morph.

## 3. Music does not resume after a campaign switch (bigger fix) — DONE in v182

Added 2026-11-29 ~22:21 PT, confirmed as item 22 on 2026-11-29 ~22:23 PT.
Switching from "new test" (opening) back to the couples campaign (battle)
switched the background and the music settings, but playback stayed paused
and Nathan had to push Play again. Cause: a switch is a full page reload,
and browsers block audio autoplay on a fresh load without a user gesture;
the app never attempts autoplay on load (its own code comment at the
play() call says "autoplay blocked: user taps Play again"). The mood and
background switch over because they are just state. The real fix is
switching campaigns in place without a reload, so the audio never stops.
That is a bigger build: it needs re-running the per-campaign data loads
(memberships, home, characters, quests, combatants, board, music state)
without location.reload(), keeping the audio element and the playing
state across the switch, so the background morphs and the new campaign's
track keeps playing.

## 4. Party test campaign ended up public on the Mission Board

Added 2026-11-29 ~22:26 PT. "new test" (a private party test campaign)
shows on the Mission Board in Most popular, New, and All, with "2
players". The board lists it because is_public is true in the database.
The party start flow never asks about public/private and the column
defaults to private, and the only place that writes is_public is the
Invite settings save in Campaign Settings, so it most likely got flipped
there. Open: confirm how it went public, and decide the rule, whether
party campaigns should be listable on the public board at all. Side
note: the board shows "2 players" because it counts campaign members,
and Angela is a member of "new test" through the party even though she
has no character in it.

## 5. Vote to skip follow-up: vote went in as Milo, and the rule is majority

Added 2026-11-29 ~22:47 PT. After v182 Nathan tested vote to skip on his
phone and nothing happened. The database showed the vote recorded as
["Milo"], not ["Cassian"]: the vote label fell through to the dice roller
name (Milo, from the couples campaign) because the "my character" key is
guessed from the email address and Cassian's key is "crazeynate", not
"nathan", so the guess failed and the stored key stayed empty. The vote
then did not count toward the solo pool ["Cassian"]. Fix in v183:
guessMyPlayerKey matches by character ownership (user_id) first, and
musicVoterName falls back to the character this account owns in this
campaign; the home party loader also selects user_id now so the guess
works there too. Second fix in v183, Nathan's rule: the skip threshold
was unanimous (every voter), so one vote in a two-player campaign did
nothing; it is now a majority (more than half), so one player in a solo
campaign skips on their own and two of three skip without the third.
Note: there is no DM-message step in the code; the vote was always meant
to auto-skip. After v183 Nathan needs to close and reopen the app on his
phone to pick up the new code.
