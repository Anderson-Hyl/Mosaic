# Three strands · take 3 · 2026-08-21 20:03

Third real take. Evidence here: 25 window stills (ScreenCaptureKit, 3456×2168)
and `score.json` — every act, beat, click, bell and typed line, timestamped.
The screen recording (3456×2234, 223.7s) stays on the recording machine;
video times below are `score.json` time minus ~10.2s.

Script stdout was not redirected this take, and `score.json` has no `warn`
kind, so the `[degraded]` warnings are recorded nowhere. Still 16 shows one
of them landing on camera as a tile tag.

## What improved over take 2

- ScreenCaptureKit stills are real composited pixels — terminals, the Metal
  rain on the lock screen (still 25), and the glance cards all read correctly.
  The cacheDisplay artifacts are gone.
- The Act 0 bell really flagged: `bell-action other` + `visual-bell on` put the
  marker in the tmux status bar (score 38.7) with no warning and no attention
  from Mosaic's own layer.
- Act 0 is faster — the turn lands at 48.9s against take 2's 76.8s.
- Strand B (grok) ran the whole brief for real: asked before acting, waited,
  took the answer, kept working (stills 11, 16, 24).

## What the take exposed

### 1. The release strand never ran on camera — cold fixture build

`ensure_fixture_worktree` created the worktree at score 0.3 and its **first**
build ran 20:03:45 → 20:06:45. The take rolled immediately, so the on-camera
`swift test` sent at score 78.9 (20:05:05) hit that build's lock and sat on

> Another instance of SwiftPM is already running using
> `…/tour-fixture/MosaicPackage/.build`, waiting until that process has
> finished execution…

for ~100s — the recording is static on that message from video 79 to 139
(still 14). Runbook step 3 warms the fixture in preflight precisely to avoid
this; it did not happen for this take. Staging should block until the fixture
build is quiet before the countdown, rather than trusting preflight.

Separately, `TmuxStage.begin_act0` claims its release window "warms the build
for strand C's on-camera run later", but it runs
`cd {REPO} && swift test --package-path MosaicPackage --filter MusicAppPlaybackTests`
— the main working tree, a different `.build` than the fixture worktree strand
C uses. It cannot warm strand C's build; the docstring and the filter are both
left over from rain-check.

**Fixed.** `warm_fixture_build` returns the process and `await_fixture_build`
blocks on it — before the countdown in the take, and in `--preflight` — with a
progress line every 15s. Act 0's release window is now documented as what it is,
a working-tree prop that must stay off the fixture's `.build`, and takes
`--release-filter` instead of the rain-check leftover.

### 2. The payoff beat lands on an empty terminal

When the camera flies to the release strand (score 207.1) the tile reads
**"shell exited (256)"** with a Restart button — the failing test output is
gone (stills 20–23). The failure itself was real and was captured: the glance
card reads `exit 1` (still 19) and the sticky carries it. Only the terminal
body, which is where "the conclusion is written where the strand lives" is
supposed to be legible, is empty. Note also that the tile surfaces the raw
wait status `256` where the card decodes it to `exit 1`.

**Half fixed.** `TerminalNodeView.processTerminated` now normalizes through
`TileAttentionStore.normalizedExitCode`, so both readings agree on `exit 1`.
Keeping the output on screen after the shell exits is still open: `.live` +
`shellDidExit` detaches the terminal and swaps in the empty state, and the
comments there explain that the detach is what lets a tile start a new shell.
That is a product decision, not a tour fix — the payoff beat needs it either
way, so until then frame the sticky with the tile rather than the tile alone.

### 3. The attention pill spoils Act 0

The `1 waiting` pill lights at video ≈36s, **2.6s before the turn** (score
48.9), while the tabs prop is still the whole story. T1 sends the briefs
off-camera specifically to keep the pill out of Act 0; strand B's brief went
out at score 36.3 and grok asked ~9s later, inside the act. The gap between
"brief sent" and "agent asks" has to be longer than the rest of Act 0, or the
briefs have to go out after the turn.

**Fixed.** The briefs moved to the end of Act 0 — after the bell beat, right
before the turn — so the same ~9s latency lands inside The strands, where the
attention layer is already the point. They stay off camera: the prop still
fills the frame and the input still goes through MCP.

### 4. Strand A produced nothing (environmental)

The claude CLI hit its usage limit, so the refactor strand never did work. On
camera that costs three things: the Diff tile under the caption "The agent
edits. The diff answers." shows only a stray `M MosaicPackage/Package.resolved`
and `# .tour/strand-a-notes.md (not written yet)` (still 13); the layer-③
fallback fires and the Claude tile wears an orange **"reported by the tour
script"** tag right through the two-asks payoff (still 16); and the answer
typed at score 161.8 goes into a dead session.

Unrelated to the limit: `Package.resolved` is dirty in the working tree, and
the Diff tile has nothing else to show, so it is the only thing on screen.
Clean the tree before the next take.

### 5. Collect never reached the Review note

After Collect the note still reads "Review / Collected at the end of the
afternoon…." — no agent line, no verdict, no `[degraded]` line. The conclusion
went to the yellow sticky in the Release workspace instead, whose title renders
as `exit 1 —` with the same text repeated in the body and a dangling em dash.

### 6. Captions collide with chrome, and they accumulate

- Still 17: "The answer was already beside the question." runs under the
  Soundtrack and room chips; "The agent edits. The diff answers." is clipped by
  the top edge.
- Still 3: the first caption sits on the bottom edge, over the workspace headers.
- Still 24: six caption tiles are still on the canvas in the final wide shot.

The checklist item "every caption fully in frame, not occluded" fails. Fix is
in `TS_FRAMES` world coordinates, and captions need a retirement rule.

### 7. An empty workspace sits centre-frame the whole take

`Mosaic - Three Strands Tour · 0 tiles` — the room's default workspace — is
selected (blue outline) and overlaps Upgrade and Release in every wide shot
(stills 11, 19, 24), and appears as a card in the overview.

### 8. The two overview entries do not match

The hold-peek (score 170.3; video 155.2–159.0, ~3.8s on screen) renders the
room with **live tiles**. Only the locked overview (still 19) renders glance
cards with names, status lines and the red failed dot. The beat billed as the
real glance is the one without the status cards — worth confirming against
intent before changing anything.

### 9. Not shot at 1920×1080

Stills are 3456×2168 — the drive window at full screen, 1.594:1. Runbook step 6
says `--width 1920 --height 1080`. The recording is 3456×2234 and carries a
black menu-bar band with the macOS recording indicator dot at top right;
cropping to the window removes the dot, but the aspect is still not 16:9.

### 10. An undo card sits across the turn

Found later, while testing the caption fix — the first pass missed it because
the stills happen to fall either side of it. Deleting a tile raises a
"Deleted … Undo" card for six seconds (`undoToastDuration`), and the turn
deletes three: the tabs prop and both Act 0 captions. In the recording,
`Deleted "Which one was waiting? For how long?" [Undo]` is on screen from
video 40s to past 47s — the whole of The turn and into The strands, the
beat the film is built around.

**Fixed.** New DEBUG control command `toast.dismiss` (a fourth hook on the
existing `ChordDriver` channel; the MCP face is untouched) and a
`strike_scenery` helper that deletes a tile and takes the receipt down in the
same breath. Every on-camera deletion goes through it. `toast.dismiss` joins
the required-command set, so an older Debug build is refused up front rather
than filming the card again.

### 11. The stills instrumentation duplicates frames and misses the peek

Each act shoots a frame at the *start* of the act, ~150ms after the preceding
beat's shot, so `04≡05`, `20≡21` and `22≡23` are byte-identical. Nothing
captures the hold-peek itself — "after hold peek" fires once it is already over.

**Fixed.** `StillsCapture` drops a frame that is byte-identical to the one
before it and reuses the number, and `hold_peek` shoots from a second
connection while the first is still holding, so take 4 gets a
`during-hold-peek` frame. That frame is what §8 needs: it will say plainly
whether the peek presents glance cards or leaves the tiles live.

## Frame-by-frame checklist

| Item | Verdict |
| --- | --- |
| Every caption fully in frame, not occluded | **fail** — stills 3, 17, 20 |
| Act 0 tmux bell marker legible | pass — still 7 status bar |
| Amber / accent dots legible at their zoom | pass — stills 11, 19 |
| Pill text readable, count-change frame exists | pass, but lights too early (§3) |
| Glance card names and status lines readable, red card distinct | pass — still 19 |
| Sticky and Review note text readable | sticky pass, malformed title (§5); Review note never collected |
