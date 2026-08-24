# Three strands · take 4 · 2026-08-22 09:33

Fourth real take, and the first that came out of the day with a soundtrack.
Evidence here: 21 window stills (ScreenCaptureKit, 3456×2160), `score.json`,
the script's stdout (`take.log`, redirected this time — take 3 had none), and
three frames lifted from the film itself under `film-frames/`, because the two
beats they show never reached the stills. The cut film — `Mosaic · Three
Strands · take 4 · sound.mp4`, 1728×1080, 147.3s, mono AAC — stays on the
recording machine, next to the silent cut and the mix WAV.

`Scripts/tour-cut` cut with its defaults (`--lead 1.0 --tail 2.0`) from the roll
marker at script time 26.7s, so **film time = `take.log` time − 25.7s**. Every
time below is film time.

| | |
| --- | --- |
| Roll → cut | 1.0s → 147.3s |
| Act 0 (the tabs prop) | 2.4 – 34.0 |
| The turn | 34.0 |
| The strands | 45.3 |
| Two asks | 71.8 (bells 73.3, 74.8) |
| The glance | 89.2 (hold-peek 93.6–96.4, locked overview 120.4) |
| Collect | 124.7 |
| Close | 137.2 (lock 145.2) |

## What improved over take 3

- **The release strand ran on camera and finished there.** The fixture was warm
  before the countdown, `swift test` starts at 63.9 on camera (still 12), and
  the failure is real: `exit 1` on the tile tag, on the glance card and in the
  sticky. Take 3's 100-second wait on a SwiftPM lock is gone.
- **All three strands did real work.** Strand A read `Scripts/diff-watch`, asked
  a scope question, took the answer, wrote `.tour/strand-a-notes.md` and left
  its conclusion in the Review note (stills 14, 20). Take 3 had a claude CLI at
  its usage limit and nothing on screen.
- **Act 0 is clean and fast.** No attention pill before the turn — the briefs go
  out at 30.3 and 34.0, and the pill first lights at ~55, inside The strands
  (still 11). The turn lands at 34.0 against take 3's 48.9.
- **No undo card anywhere on camera.** `strike_scenery` + `toast.dismiss` hold:
  the only "Deleted …" card in the evidence is at −24.0, off camera (still 01).
- **The Review note carries the verdict** (still 20): strand A's conclusion,
  then `Review — end of the afternoon` with a line per strand, including
  `[!] Release tests exited with a failure…`.
- **No empty workspace in frame.** The room's 0-tile default workspace is gone
  from every wide shot and from the overview.
- **Captions retire.** One caption tile is on the canvas in the final wide shot,
  not six, and every caption is fully in frame.
- **The soundtrack exists.** Bed, voice and music, built from `score.json` by
  `Scripts/tour-audio`: eight spoken lines, each landing on the caption that
  says the same words (measured: voice peaks ≈ −16 dBFS RMS over a ≈ −27 dBFS
  bed at 5, 18, 40, 54, 66, 82, 132 and 142).

## What take 4 exposed

### 1. Twenty-four seconds of dead air, waiting for a strand that never exits

From 96.4 (the peek restores) to 120.4 (the overview opens) the film holds one
static frame: the Meeting note, `bring the exit codes` already typed, nothing
moving (`film-frames/110.0-dead-air-on-the-note.png`). That is 16% of the film.

It is not the release strand. Its outcome was already on screen at 93.6 — the
peek frame shows `Focused tests · exit 1` and *shell exited (1)*. The wait is
the line after it:

```python
b_done = wait_for_status(
    session, room_id, tiles["b_agent"], {"succeeded", "failed"},
    2.0 if args.smoke else 20.0,
)
```

Strand B is the *upgrade* agent, and the film's own closing caption is **"Still
thinking. It'll keep."** — the take is built on B still running at the end. The
glance beat logs `upgrade=running`, and the last wide shot has Grok at
`Thinking… 53s`. The script spends twenty seconds waiting for the one thing it
has decided must not happen.

**Fixed for take 5.** The wait is gone — nothing here waits for strand B, and
"still running" is no longer filed as a degradation. The hold-peek stays where
it is; there is no longer a gap to cover.

### 2. The payoff still lands on an empty terminal

Take 3's §2 is unchanged, and the peek makes it worse than take 3 knew: from
93.6 onward, every frame that includes the Release workspace shows *shell
exited (1)* and a **Restart** button where the failing test output should be
(peek frame, stills 18, 19). The exit code now reads the same everywhere —
`exit 1` on the card, `shell exited (1)` on the tile — so that half of the fix
held.

Keeping output after the shell exits is still the open product decision
(`.live` + `shellDidExit` detaches the terminal). Until it lands, the Collect
beat should frame the sticky *with* the tile rather than flying to the tile
alone — still 19 gives the sticky most of the right half of the frame and the
empty terminal the left.

### 3. The two asks arrive twenty seconds before the act that announces them

The pill reads `1 waiting` by 55.8 (still 11) and `2 waiting` by 67.9 (still
12). The *Two asks* act opens at 71.8 and the two bells ring at 73.3 and 74.8 —
for asks the frame has already counted. Take 3's fix moved the briefs so the
latency would land inside The strands; it does, and now the announcement is
what is late.

**Fixed for take 5.** `note_asks` reads the two tiles at every seam of The
strands and rings on the transition, so a bell lands within a few seconds of the
amber dot. By the time the act opens it usually has nothing left to announce.

### 4. The hold-peek and the locked overview render differently — photographed

Take 3 asked for a frame from inside the hold. The stills still missed it (see
§7), but the film has it, and the two frames are now checked in side by side:

- `film-frames/094.6-hold-peek-live-tiles.png` — the ⌥O hold, 93.6–96.4, the
  whole room at once with **live tiles**: Claude reading the script, the diff,
  Grok thinking, the Review note, the failed release tile.
- `film-frames/121.0-locked-overview-glance-cards.png` — the locked overview,
  120.4 onward, the same room as **glance cards**: names, a status line, a red
  dot on the failure.

Both are the room "at a glance" and they do not agree. `CanvasNodeHostView`
swaps every tile for a `GlanceNodeView` whenever the canvas is overviewing, so
this is not a zoom threshold — the peek is a different presentation path. The
film currently uses the live-tile one for the beat billed as *the glance* and
the card one for the beat that ends it. Worth deciding on purpose; the cards
read better at 82% than the live tiles do at 135%.

### 5. Strand A asks its question in Chinese

Still 14, centre frame, under an English caption: 「等待回答中(tile 已标为
waiting)。问题:这份笔记只写 Scripts/diff-watch 本身的改进建议…」. The claude CLI
answered in the language of the room it was launched from; the brief never said
otherwise. The tile tag (`Asking one scope questio…`) and the Review verdict are
English, so it is one tile for ~15s, but it is the tile the caption is pointing
at.

**Fixed for take 5.** Both briefs now say it: *Everything you write is on
camera in a film with English captions.*

### 6. The prompt renders as tofu boxes

The tabs prop opens the film on `anderson ⟩ ? Mosaic ⟩ ? ?tour-rethink ↑6 ? ~1`
(still 02, and again in the Release tile in still 09): the powerline and
devicon glyphs have no coverage in the terminal tile's font. It is the first
thing on screen at 2.4s.

**Fixed for take 5, on the stage side.** Emptying `precmd_functions` is not
enough — measured on this machine, starship writes `PROMPT` back from a zle hook
— so the prop's three windows now run `PS1='%1~ $ ' zsh -f`: no rc file, prompt
from the environment, PATH (and so swift, claude, grok) inherited. Verified
against a real tmux server: all three windows come up on `Mosaic $ `.

The strand tiles are Mosaic's own shells and still show the user's prompt. That
half is a product bug, not a stage one — filed as C18 in
`Documentation/Mosaic · Open Issues.md`.

### 7. The peek still shot late, and act frames still fire before the camera lands

- `16-during-hold-peek.png` (97.4) is a second *after* the restore — the note,
  not the peek. `hold_peek` shot at half of the hold, and the camera needs
  `keyboardZoomDuration` to get out there. **Fixed after this take** (`dc2e2fa`,
  09:40): the shot now waits `0.5 + 0.7 × seconds`, which would have landed at
  ~95.8, inside the hold. Unverified until take 5.
- Act frames are shot at the *start* of the act, before the camera moves, so
  `04-tabs-switch-to-release` (13.3) still shows the refactor window,
  `13-two-asks` (72.0) shows empty floor mid-flight, and `15-the-glance` (89.4)
  shows the Refactor workspace. **Fixed for take 5:** `Director.act` only marks
  the frame owed; `Director.settle` takes it on the first camera landing or hold
  that follows, and an act that ends without either still gets its frame.
- The byte-identical dedupe works (no duplicates in 21 frames) but near-
  duplicates survive: 03≈04, 05≈06, 09≈10 differ by a cursor blink and a
  status dot.

### 8. Not shot at 1920×1080 — and the script said so

1728×1080, 1.60:1. `take.log` line 6 is the warning, printed before the
countdown: *the window is 1728x1080 (1.60:1), not 16:9 — pass --width 1920
--height 1080 for a take that cuts clean*. It was not passed. Third take in a
row that is not 16:9.

**Fixed for take 5.** The advice could not have worked: 1920 clamps back to the
screen's 1728 and the shot stays 1.60:1. `size_drive_window` now asks the screen
how big it is, requests the largest 16:9 box that fits (1728×972 here), measures
the canvas it actually got and corrects the frame by exactly the miss. The wide
shot is width-bound, so the composition check gives the same 0.76 zoom it gave
at 1080. A window in macOS full screen ignores the request entirely — that case
now says so, before the countdown, instead of filming 1.60:1 in silence.

### 9. The ending is cut before it resolves

The lock lands at 145.2 and the film ends 2.0s later, with the digital rain
about a third of the way down the screen and the mix already dropped to ≈ −38
dBFS for the last 3.5s. The last shot is the app's best-looking frame and it
gets two seconds.

**Fixed for take 5.** The cut ends `--tail` after the last *scored* event, and
that was the beat before the lock — so the fix is a beat, not a flag: the take
now holds three seconds for the rain and scores "the rain has filled the lock
screen". The cut, and the music's finale, run to the end of the shot.

### 10. The mix is quiet, and the working tree was dirty again

- Integrated **−24.7 LUFS**, true peak −1.4 dBFS, LRA 11.0. That is ~9 LU under
  what a web player expects; normalize to ≈ −16 LUFS before publishing anywhere.
- `M MosaicPackage/Package.resolved` is still the only line in the Diff tile
  under the caption "The agent edits. The diff answers." (stills 09–11), exactly
  as in take 3. Clean the tree before rolling, or the Diff tile has nothing to
  answer with until strand A writes its notes.
- Grok's telemetry banner (*Help improve Grok · [Opt out] [Opt in]*) sits inside
  the Upgrade tile for most of the film. Stage dressing, not product, but it is
  in frame more than any caption.

## Frame-by-frame checklist

| Item | Verdict |
| --- | --- |
| Every caption fully in frame, not occluded | **pass** — one collision left: the Act 0 caption covers the Release workspace pill (still 07 vs 06) |
| Captions retire; final wide shot is clean | pass — one caption in still 20; it does appear as a card in the overview (still 17) |
| Act 0 tmux bell marker legible | pass — `1:upgrade!` in the status bar, stills 05, 06 |
| No attention pill before the turn | pass |
| Pill text readable, count-change frame exists | pass — `1 waiting` still 11, `2 waiting` still 12; rings late (§3) |
| Amber / accent tags legible at their zoom | pass — `Asking one scope questio…` still 14, `Waiting for y…` still 12 |
| Glance card names and status lines readable, red card distinct | pass — still 17 |
| Hold-peek captured | fail in the stills, pass in the film (§4, §7) |
| Sticky and Review note text readable | pass — Review carries the verdict (still 20); sticky title still reads `tests failed —` with the dangling dash (fixed after the take, `dc2e2fa`) |
| Payoff beat shows the failing output | **fail** — empty terminal (§2) |
| No dead air | **fail** — 24s (§1) |
| 16:9 | **fail** — 1.60:1 (§8) |
| Undo cards off camera | pass |
| Empty workspace out of frame | pass |

## Verdict

Take 4 is the first take where the story actually happens: three real strands,
a real failure, a real answer to a real question, the room seen twice without
moving, and a sound bed that matches the frame. Two things keep it from being
the film — the 24-second hole in the middle (§1) and the empty terminal at the
payoff (§2). The first is one line of script. The second is a product decision
that has been open since take 3.

§1, §3, §5, §6, §7 and §9 are fixed in the tree (2026-08-23), and §8 is fixed
by measuring the screen rather than by advice. None of them has been through a
camera yet — take 5 is the test. On the written running order it should come in
around 2:24 with nothing dead in it. If the terminal still empties on exit by
then, frame the sticky with the tile and cut anyway.
