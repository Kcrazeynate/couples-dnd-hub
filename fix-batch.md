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

## 5. Vote to skip follow-up: vote went in as Milo, and the rule is majority — DONE in v183

Added 2026-11-29 ~22:47 PT, deployed and live-verified 2026-11-29 ~22:58 PT (live index app.js?v=183, live app.js byte size matches local, contains the ownership and majority changes, zero old unanimous check).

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

## 6. Music pop-out should show the music category under the song title

Added 2026-11-29 ~22:53 PT. The pop-out shows the song title (e.g. Black
Shadow), the skip vote, Pause, and Volume, but not which category the song
is from. Add the mood label underneath the song title in the pop-out
(e.g. Combat under Black Shadow). Implementation note: musicUpdateUI
already writes the mood label into every [data-music-mood-label] element,
so a small element with that attribute under the title in #music-panel
(index.html line ~1038) gets filled automatically; it needs a small CSS
rule for the sub-label (muted, smaller than the title) and must sit below
the title row, not inside the scrolling title span.

## 7. First load shows the opening scene, then fades to the set mood — CLOSED, keep as is

Added 2026-11-29 ~22:54 PT. Nathan tested v182: switching campaigns with
music playing works, background fades nicely. But on a fresh load the
background starts on the opening scene, then switches to whatever mood
the campaign is set to (e.g. combat). Cause: the page's default art is
the opening scene (styles.css default), and musicMood defaults to
"opening" before loadMusicState reads the real mood from the database,
so the first apply locks the mood to opening and the real mood arrives
as a second morph. Nathan's call 2026-11-29 ~23:00 PT: "its fine how it
is." No change; do not re-propose landing directly on the set mood.

## 8. Landing hero back to the mission image (Icespire Peak dragon)

Added 2026-11-29 ~23:12 PT. The signed-out landing hero is the two-armies-
camped panorama (assets/landing-camps.webp, put there Nov 29); Nathan
wants it changed back to a mission image. The image before it was the
Dragon of Icespire Peak white dragon over the snow peak
(assets/campaign-icespire-peak.webp, the current spoiler-fixed version,
not the -OLD original). Change: index.html line ~163, swap the hero img
src from assets/landing-camps.webp to assets/campaign-icespire-peak.webp
and update the alt text to the dragon over the snow peak. The hero slot
is 16:9 with object-fit cover, which is the frame the dragon image used
before. landing-camps.webp stays in the repo unreferenced.

## 9. Phone shows playing (Pause button) but no sound

Added 2026-11-29 ~23:17 PT. Nathan: on the phone the Play button flips to
Pause and it looks like it is playing, but nothing is heard. Silent mode
was on at first, now off, still silent. Diagnosis: musicStart() resumes
the AudioContext inside the tap, then awaits musicRefreshShared() (a
network fetch), and only then calls musicPlayTrack(), so play() and the
second context resume happen after the tap gesture has expired. On iOS
that leaves the element playing through a non-running AudioContext
(silence) or play() rejected, and the catch in doPlay swallows the
rejection while musicPlaying=true flips the UI to Pause. Fix: start
playback synchronously inside the tap (play the locally-known shared
track immediately, seek when metadata arrives), then correct to the
fresh shared state once it arrives; also surface a failed play() instead
of swallowing it. Workarounds to try first: Pause then Play again, or
close the app fully and reopen then tap Play (fresh AudioContext).

## 10. Music drifts out of sync between phone and desktop

Added 2026-11-29 ~23:21 PT. Nathan: after closing and reopening the
phone (audio back), he switched to the same campaign on phone and
computer and they were not synced up. When he did get it playing,
they were playing DIFFERENT songs. Nathan's rule (2026-11-29 ~23:26
PT): "if you have music playing and you switch campaigns, it just
treats it like a pause and resyncs with wherever the music is playing
in that campaign." Gaps in the sync as built:
(a) sync only re-aligns when a device taps Play, the track changes,
or a campaign switch lands on a different song; (b) if both devices
are already playing the SAME song, switching campaigns does not
re-align their positions, because musicFollowShared returns false
when the shared track equals the file already playing, so each keeps
its own spot in the song; (c) a paused phone never follows on its own
(loadMusicState only follows when musicPlaying); (d) pause state is
not synced at all, the playing flag is written but never read, so one
device can be paused while the other plays; (e) Realtime drops on
phones, and the 15s interval does not re-read music state, so a phone
can sit a whole song behind until it re-reads, and when the follow
fails for any reason (stale offset over the 600s cap, a turned-off
song) each device picks its own next track from its own random
shuffle, so they land on different songs; (f) pause does not
rewrite started_at, so the shared offset keeps ticking while paused
and a rejoining phone lands ahead of the paused device. Fix: on
campaign switch, if the device was playing, stop the old campaign's
track (treat as pause) and unconditionally follow the new campaign's
shared track at its offset, dropping the same-file shortcut and the
600s cap for the switch path (if the offset is past the track's
length, start it from 0, same song at least). Plus a periodic re-sync
(on the 15s tick and on focus/visibility): if playing and the shared
track differs, follow it; if it is the same file but the position is
off by more than a few seconds, seek to the shared offset; if shared
playing is false, pause. Also rewrite started_at on resume.
Immediate workaround: on the phone tap Pause then Play, which
re-reads the shared row fresh and joins at the other device's exact
spot.
