# DM Tools Design — written up from Nathan's calls, 2026-11-30

Two tools, designed before any code (standing rule). The **DM Story Creation tool** (hub todo #17) is where a DM writes an adventure. The **campaign select card Start / AI-framework handoff** is where a finished story becomes a campaign: the card shows the player the overview and hook, and on Start the AI gets the framework — setting and premise, quests and what finishes them, key NPCs and places, progression.

Research behind this design: `~/workspace/research_notes/dnd-adventure-creator-research-20261130-2329/report.md` (also published as the "D&D Adventure Creator Research" page). The field list it recommends — 21 must-have, 18 should-have, 12 nice-to-have fields, each with a one-line reason — is the starting point for the field set below.

## Decision 1 — Fields with AI drafting, plus an import path (LOCKED 2026-11-30 ~16:13 PT)

Fields are the underlying model. Two ways to fill them:

- **AI drafting.** The DM gives a few prompts (premise, villain, setting) and the AI drafts the fields, then the DM edits. The field blocks a new DM fills in themselves teach them to write.
- **Import.** An experienced DM with a pre-written adventure pastes the whole story into one box, the AI parses it into the structured fields, and the DM verifies each field before it is used.

Verification is the essential step, either way. The AI will misread things — a red herring taken as fact, a missed clue, a guessed DC — and it has to guess what is DM-only versus player-facing, so the DM sets those flags while verifying. Import needs text; a photo of handwritten notes or a scanned PDF would need extraction first. Named SRD monsters can be pulled in as stat blocks; homebrew stats need the DM to check them.

## Decision 2 — Both: run it, and optionally share it (LOCKED 2026-11-30 ~16:17 PT)

Every finished story becomes a campaign the DM runs, and sharing it to the Mission Board is the DM's choice. The both option encourages people to put their adventures on the app.

- The board shows only the player-facing blurb. Visibility flags guard the DM-only parts.
- Played-it-only ratings apply to shared adventures, same as starters.
- The author keeps control: edit, unpublish.
- Starting a campaign takes a copy, so later edits do not change running campaigns.
- User-made adventures appear in the board's New and All rows, possibly with their own community row.

## Decision 3 — Automatic as the primary way, manual paste as the fallback (LOCKED 2026-11-30 ~17:26 PT)

On Start the app hands the framework to the campaign's AI as structured instructions. No copy and paste. If no AI or key is set up, Start asks for that first, or falls back to giving the DM clean text to paste into their own AI.

## Decision 4 — Checklist with a warning at Start, never a hard gate (LOCKED 2026-11-30 ~18:14 PT)

The six-element adventure check is shown as a checklist, not enforced:

1. Three separate leads.
2. A twist in the middle and a twist at the end, with the first suspect never the whole story.
3. A choice with a real cost.
4. A non-combat way to win, and a way to lose without dying.
5. An NPC who wants something different, and an NPC who will lie for a good reason.
6. A consequence that carries forward.

The AI fills the checklist in from the fields, and the DM corrects the ticks it gets wrong, the same way they verify everything else. At Start, missing elements produce a warning and a nudge to try for a fully checked-off list, but the DM can start anyway. Nathan's reason: not every story needs every one of those elements to be interesting and fun.

## Creator incentives (starting set LOCKED 2026-11-30 ~17:03 PT)

- **Free host-tier months** earned by plays and good ratings.
- **Featured board placement plus creator badges/trophies** (profile trophy room).
- **Referral-style credit** when a group subscribes after playing your adventure (extends the planned referral codes).

Guardrail: reward plays and ratings, never uploads, or the board fills with junk. Played-it-only ratings are what make the rewards honest. Nathan's words: giving people free time to continue using the app is the idea starting out; it does two things, it incentivizes them to share and it gives stories for other people to play.

Later phase, not launch: **paid adventures and tipping a creator** (Nathan confirmed 2026-11-30 ~17:04 PT he definitely likes tipping later on). Needs Stripe payouts and tax plumbing.

## Supporting design (from the research, not yet decided)

- **Structure picker.** The creator offers a structure — five-room dungeon, three-act, node-based, Lazy DM, 2024 DMG — scaffolding the same fields differently.
- **Field-level visibility.** Every field carries a flag: player-facing, DM-only, or revealed-when. The player view is a generated projection of the fields. Kanka's per-field permissions plus preview-as-player is the model.
- **AI-DM handoff extras over paper.** Explicit information control (never reveal hidden info, never lead toward clues, narrate only what the character perceives, dice resolved before narration); machine-readable quests with testable completion and failure conditions; per-scene objectives, DCs, and branching (success, failure, partial, if skipped); per-NPC knowledge, voice, and state; a rules hierarchy (adventure over SRD 5.2 over oracle); and a persistent structured world-state register (dead/alive, revealed/unrevealed, promises, inventory, HP, quest flags, doom-clock stage) re-read every turn, the fix for documented AI forgetting, drift, and hallucination.
- **Map location picker.** When a story location is linked to a map the DM has already made, the creator shows the map itself with its sections highlighted, at least as a reference, not just a dropdown. A dropdown does not explain much — the DM needs to see where things are. The world map's named regions and the area maps' keyed locations are the sections to highlight. Each location in the story carries its map link (map plus section/marker) in the `fields` data, so the pick survives into the Start handoff.
