# Handoff · Mosaic (Grok → Claude Code)

**Date:** 2026-08-07  
**Branch:** `main` (many **uncommitted** local changes — nothing of this session is committed yet)  
**Repo:** `/Users/anderson/Developer/Swift/Mosaic`  
**Read first:** `Agents.md` then docs under `Documentation/` in the order listed there.

---

## Branch merge (Claude Code, 2026-08-11) · two agent surfaces, one product

`main` and `origin/main` had diverged from `34ad667` by 13 and 10 commits, with
22 files changed on both sides. The two lines had each grown their own way for
an agent to drive the app, and the merge is the decision about which is which.

**They are two layers, not two candidates.**

- `MosaicAgentServer` (`mosaic_*`, in-process socket + `mosaic-mcp` shim) is the
  **semantic** surface. An agent says what it wants; the command goes through
  `AppFeature` like a user edit. This is route A, unchanged — see the MCP
  decision note.
- `MosaicControl` (`UIDriver` + `ControlServer`, DEBUG only, `mosaic` CLI) is
  the **interaction** surface: real events through the real window. It opens
  the actual context menu, runs the canvas's own dragging destination, types
  through the responder chain. This is what proves the UI works, and it is the
  general form of the two `#if DEBUG` demo tools the tour was already using.

**Dropped from the remote line:** `MosaicMCP/Server.swift`, `ToolCatalog.swift`
and `Sources/mosaic-mcp/` — the shell that exposed `click` / `drag` /
`type_text` to agents *as MCP tools*. A coordinate script is the wrong contract
for an agent (it breaks when the UI moves, and it bypasses the single-writer
path that makes ⌘Z work), and it was also the source of the `mosaic-mcp`
product-name collision. `mosaic-mcp` remains local's shim.

**Taken from the remote line:** image and code tiles, canvas file drop, the
agent submenu (`AgentTool`: Claude / Codex / Grok), Shift+Enter → newline in
terminal tiles, room settings and close, the debug-build separation, and
`Design/Tour Cards`.

### Three things the merge itself had to decide

1. **An agent tile is a terminal.** Locally `.agent` fell through to
   `PlaceholderNodeView`; remotely it renders as `TerminalNodeView` and the
   create menu offers a tool. Remote's is the real feature — kept.
2. **Content scaling moved to frame/bounds** (remote) from a layer transform
   (local), and that quietly broke fullscreen: the canvas calls
   `host.update(node:…)` *before* `host.frame = viewRect`, so on the way into
   fullscreen the content sized itself against the tile's old on-screen box.
   `CanvasNodeHostView.setFrameSize` now re-lays out. Three maximize tests
   caught it; they pass.
3. **Two builds must not share one socket.** The Debug build moved its data to
   `Application Support/Mosaic Debug/`, but `MCPEndpoint` still hardcoded
   `Mosaic/mcp.sock`, so Debug and Release would fight over one path and an
   agent would drive whichever launched last. It now goes through
   `MosaicSupport.folderName`.

`Scripts/tour` (Python, MCP-driven, cinematic) and the remote's zsh card take
both survive; the latter is now `Scripts/tour-cards`, beside `tour-room` and
`make-tour-cards`.

### Known flaky, inherited, not caused here

Two families, both pre-existing, both passing in isolation. Measured, not
assumed — every branch was run:

| branch | tests | issues |
| ------ | ----- | ------ |
| pre-merge `main` | 334 | 6 (1 real: `outputProducedWhileDetachedSurvivesReattach`) |
| `origin/main` | 239 | 14 (UIDriverTests ×3 **and** AppFeatureTests ×3) |
| this merge | 386 | 12 |

1. **`UIDriverTests` is the source, not just a victim.** `UIDriver.window` takes
   `NSApp.windows.first { visible && has subviews }`, so with suites running in
   parallel it can find *another suite's* window — and its own typing lands
   somewhere else. That is where the `"Hello"` in
   `AgentTileTests.aTerminalTileTypesNothing` comes from. Run the seven suites
   this merge touched together and `UIDriverTests` is the only one that fails.
   The fix is in the driver (prefer `NSApp.keyWindow`), not in the tests, and
   it has a real-app consequence worth thinking about — a context-menu panel is
   also a key window — so it is deliberately not folded into a merge commit.
2. **The detached-PTY trio in `TerminalSessionTests`** waits on real shell
   output with 10s/30s budgets and loses under a loaded full run. Pre-merge
   `main` fails one of them too.

Note the merge *fixed* three `AppFeatureTests` that fail on `origin/main`.

---

## Window stream spike (Grok, 2026-08-09) · other apps as tiles

**Full write-up:** `Documentation/Mosaic · Window Stream Investigation.md`  
**Runnable demo:** `Demos/WindowStreamDemo/` (`./run`)  
**Source session:** Grok `019fe50b-3ecd-7153-9ec9-0c61bce57b72`  
(“Beyond Terminal: Other Apps as Tiles Feasibility”)

### Settled findings (do not re-investigate from zero)

1. **True embed of arbitrary third-party windows is impossible** on public
   macOS APIs. Terminal tiles work because they are **in-process** (PTY +
   SwiftTerm + `TerminalSessionStore`), not because Terminal.app is nested.
2. **ScreenCaptureKit can put another app’s pixels into a tile-like preview.**
   Demo: single-window `SCStream` → IOSurface → `CALayer`, window list +
   system picker, FPS/stats, Focus Source.
3. **Click-through is a separate path** (`CGEvent` + live `CGWindow` bounds +
   letterbox mapping in `InputForwarder`). Needs **Accessibility** as well as
   Screen Recording. Feasible for left-click; drag/scroll/keyboard are worse.
   Not the same product class as note/terminal input.
4. **Signing/TCC landmines** are documented in the investigation doc — use
   Xcode Automatic signing + team `J24ZKG6Q2X`, real `.app`, not ad-hoc TCC
   roulette. Demo bundle id: `com.stareraadaspace.mosaic.wsdemo`.

### Superseded by the integration below

The spike's "not done" list (no `CanvasNodeKind`, no usage string, no product
path) is closed. What is still open is the measurement work: `NOTES.md` is
still empty, and the frame rates and concurrency cap in the shipped policy are
guesses.

---

## Window stream integration (Claude, 2026-08-09) · the `windowStream` tile

**Design and rationale:** the "已接入产品的形态" section of
`Documentation/Mosaic · Window Stream Investigation.md`. Read that before
changing any of this — every choice below has a reason recorded there.

### What shipped

A `windowStream` tile kind: create it empty, press **Pick a window** in its
middle, pick a window from Mosaic's own picker, and the tile shows it live.
Clicking the picture — or the title bar's leading button — brings the real app
forward. That is the whole interaction: **no click-through**, and Mosaic never
asks for Accessibility. The empty state follows Campus's tile; the title bar
deliberately does not, so window tiles still look like Mosaic's other tiles.

An unfocused tile keeps updating (15 fps at `.preview`, 30 at `.live`). It only
freezes when zoomed down to `.thumbnail` or when it loses a slot to the
concurrency cap — Campus appears to freeze whenever the tile is inactive.

### Two silent stalls, found by measuring — do not reintroduce

The first cut looked fine and was not: change focus away and back, and the tile
froze forever while `status` still said `streaming` and no delegate error ever
arrived. Both causes fail quietly, so both are worth knowing:

1. **Never hand `updateConfiguration` the `SCStreamConfiguration` the stream is
   already using.** Mutating that object and passing it back leaves the stream
   alive but delivering nothing. Build a fresh, complete configuration.
2. **Never hold a `CVPixelBuffer`.** A retained buffer never returns to the
   capture pool and the stream starves, again silently. The freeze still is now
   a `CGImage` copied every 1.5s (`stillRefreshInterval`), and `queueDepth` is
   6, not 3.

The diagnostic that found it is now part of the surface: every window tile in
`mosaic_read_canvas` carries a monotonic `frame_count`. **Read it twice a second
apart** — `fps` cannot tell a dead stream from a window that simply is not
changing, because ScreenCaptureKit only sends frames on change (a static window
legitimately sits at ~3 fps).

Also: window listing uses `onScreenWindowsOnly: false`. A fullscreen window is
on its own Space and reads as off-screen, so the on-screen list hides exactly
the windows most worth watching. `WindowStreamSessionStore.isPickable` is what
keeps that list clean — a window needs a title, or to be on screen.

| Layer | File |
| ----- | ---- |
| Model | `MosaicCore/WindowStream.swift` |
| Runtime | `MosaicCanvas/WindowStreamSessionStore.swift` |
| Tile | `MosaicCanvas/WindowStreamNodeView.swift`, `TileActionButton.swift` |
| Picker | `MosaicFeatures/WindowPickerViewController.swift` |
| Agent | `MosaicFeatures/Agent/WindowRuntimeClient.swift` + 3 tools |

Also: `NSScreenCaptureUsageDescription` in `project.yml`, and the MCP surface
is now **27** semantic tools (was 24).

### Three things worth knowing before you touch it

1. **No `CGWindowID` is ever persisted.** The tile stores a
   `WindowStreamBinding` (bundle id + app name + window title) as JSON in its
   existing `content` column — no schema change. Re-resolution rules live in
   `WindowStreamCatalog.resolve` and are tested.
2. **The lifetime rule is the opposite of `TerminalSessionStore`'s.** A shell
   must survive culling; a stream must not. Leaving the viewport stops the
   capture and freezes the tile on its last frame.
3. **`WindowStreamPolicy`'s numbers are unmeasured.** 6 fps at preview, 30 at
   live, 4 concurrent streams. Filling `Demos/WindowStreamDemo/NOTES.md` is
   what should replace them.

### Not done

- `Demos/WindowStreamDemo/NOTES.md` still empty — the cost numbers behind the
  policy are still guesses
- A source window resized mid-stream letterboxes rather than reopening the
  stream at the new size
- No multi-display regression pass
- Not visually verified by the author: screenshot access was declined, so the
  tile's layout has only been reasoned about and unit-tested, not seen

---

## Recording a tour take (Claude, 2026-08-09) · what does not work

`Scripts/tour` is finished and runs clean. **Capturing it to video is the part
that is unsolved**, and three separate routes were tried and rejected. Read this
before trying a fourth.

### 1. From the script's own shell — permission

`screencapture -v -V 4 /abs/path.mov` returns **rc=1 and writes no file**, with
no message. The terminal driving a take has no Screen Recording grant, and
there is no flag that changes that. Same root cause as the note in
`mac-verification-constraints`: shell-side capture is simply not available here.

### 2. The ⇧⌘5 toolbar — cannot be driven

⇧⌘5 does open it (`screencapture -pdiU -z keyboard.interactive` and
`screencaptureui` both appear in `ps`), and `defaults read com.apple.screencapture`
confirms it remembers `style = display, video = 1`, so it is already set to
record the whole display. But:

- it is **invisible to computer-use screenshots** — unlisted apps are filtered
  out of the capture, and the toolbar is one
- it **cannot be allowlisted**: `request_access` reports
  `com.apple.screencaptureui` / `Screenshot` as not installed, because it is a
  CoreServices bundle rather than an app
- pressing Return with it focused did not start a recording

So it can only be clicked blind, at guessed coordinates. Not worth it.

### 3. Mosaic recording itself — the grant does not survive a rebuild

Briefly implemented and **reverted** (see the commit "Let the tour wait for a
screen recorder instead of being one"). `SCRecordingOutput` is the right API and
it compiled fine, but `SCShareableContent.displays` came back **empty** —
every Debug rebuild changes the code signature, macOS drops Mosaic's Screen
Recording grant, and the recorder has nothing to record. A take is always
recorded right after a rebuild, so this fails exactly when it is needed.

**This affects window-stream tiles too, not only recording.** After any Debug
rebuild, a bound tile will show "Screen Recording is off" until the grant is
given again. The spike documented this for the demo app; it now applies to
Mosaic itself, and it is the main friction in the window-tile dev loop.

### What works

`Scripts/tour --countdown 8`: staging finishes, the canvas is empty, and the
script waits in real seconds while a human starts a recording. Put Mosaic in
fullscreen (⌃⌘F) first, stop with ⌘⌃Esc when it prints "cut".

### Left broken

Computer-use screenshots stopped working during this
(`Screenshot capture returned nil (permission missing or SCContentFilter
failure)`), most likely from `killall screencaptureui` while its capture session
was live. A re-grant or a login cycle probably clears it.

### Two app-level things this turned up

- **`mosaic_open_room` refuses a room with no workspaces.** The app itself
  loads one fine; only the tool insists on a workspace to activate. Emptying a
  room therefore leaves it impossible to reopen through the agent surface.
  `Scripts/tour` works around it by creating a workspace to land on first —
  the tool is arguably what should change.
- **Creating a workspace is an async database round trip.** Reading the canvas
  immediately after submitting the editor races it. Anything scripted has to
  poll, which `Scripts/tour.await_workspace` now does.

---

## Demo / product optimization (Grok, 2026-08-09) · canvas animation, terminal runtime MCP, Codex demo

Continues reliability hardening. Still uncommitted; preserve in-tree work and
the untracked `Scripts/demo-video` + new `Scripts/demo-terminal-codex`.

### 1) Snapshot-driven canvas animation
- Pure `SceneDiff` (`MosaicCanvas`) over node/workspace geometry.
- `InfiniteCanvasNSView.apply` animates model inserts (fade/scale), removes
  (departing fade), and retained frame moves (~0.22s ease-in-out). Layout
  updates animate every moved tile. Workspace plate insert/delete/frame uses a
  short `regionLayer` CATransition crossfade — not a keyed layer graph.
- **Never** animates: interactive pan/drag/resize/marquee, `forceViewport` /
  full scene replace (room load), fullscreen enter/exit, reduced-motion,
  culling attach/detach, viewport-only frames. Store echo after a local
  geometry gesture produces an empty diff. Final model geometry stays exact.
  `sceneAnimationDuration` is injectable (0 for tests).

### 2) Terminal runtime MCP (24 normal semantic tools)
- `TerminalSessionStore`: `startOrReuse`, `sendInput` (≤16KiB, optional CR),
  `readScreen` (visible active screen via `getLine`/`translateToString`, default
  ≤16KiB / hard max 64KiB, UTF-8-safe tail). No SQLite/TCA byte stream.
- `TerminalRuntimeClient` in MosaicFeatures: `.live(store)` + `.unavailable`.
- Root wires the same `terminalSessions` into `MosaicAgentServer`.
- Tools: `mosaic_start_terminal`, `mosaic_send_terminal_input`,
  `mosaic_read_terminal`. `ready_for_input` = session exists + process running
  (not prompt detection). Send never echoes input. Delete tile / delete
  workspace(`delete_tiles=true`) close matching runtimes (MCP path only).
- DEBUG-only (not in the 24): `mosaic_demo_command_drag_workspace`,
  `mosaic_demo_submit_workspace_editor` for visible marquee demos.

### 3) `Scripts/demo-terminal-codex`
- `--preflight`, `--rehearse` (printf only; no Codex), `--keep`, `--speed`, full run.
- Codex launch uses per-process overrides only:
  `codex --no-alt-screen -C <repo> -s read-only -a never -c 'mcp_servers.mosaic.command=…' -c 'mcp_servers.mosaic.args=[]'`.
  Never rewrites `~/.codex/config.toml`, never prints tokens.
- `Scripts/demo-video --smoke` catalog is now **24** tools (includes terminal trio).

---

## Reliability hardening (Grok, 2026-08-09) · async contracts, transient camera, demo-video, typed activation

Hardening slice on top of the (then) 21-tool agent surface. Uncommitted in the
working tree (plus the untracked `Scripts/demo-video`). Do not treat a false
tool success as possible for room/workspace completion any more.

- **Async completion contracts** (`MosaicAgentServer`):
  - `mosaic_create_room` always waits for the room + workspace in the outline;
    with `open=true` also waits for `roomID`, `activeWorkspaceID`, and a placed
    workspace on the canvas. Timeout throws `MCPToolFailure` — never a false
    success.
  - `mosaic_open_room` waits for room + target workspace focus (including
    same-room workspace switches). Timeout is in-band.
  - `mosaic_create_workspace` waits on the canvas when the room is loaded, and
    on that room's outline when it is not (no three-second wait for an
    impossible placement). `placed_on_canvas` matches the path taken.
- **Transient camera**: `mosaic_set_camera` takes optional `settled` (default
  true). `settled=false` → `CanvasFeature.viewportMoved` (in-memory only);
  `settled=true` → existing `viewportSettled` + `persistCanvasEffect`. Demo
  interpolation frames use false; final cut/glide frames use true.
- **`Scripts/demo-video`**: hardened transport (`notifications/initialized`,
  JSON-RPC errors, bounded request timeout, robust `close()`), argument
  validation, safe reuse of “Mosaic · Tour” only when its directory is this
  repo, visible teardown failures, deterministic `--chapter` prep, and
  `--smoke` (all 21 tools + restore home). Python stdlib only; do not run
  live `--smoke` against a personal DB from an agent session without asking.
- **Typed workspace activation**: `RoomStore.activateWorkspace` returns
  nonoptional `RoomSnapshot` and throws `WorkspaceActivationError`
  (missing room / missing workspace / room-workspace mismatch). AppFeature
  still reports via `withErrorReporting`. The
  `activatingAWorkspaceFromAnotherRoomIsRejected` test no longer uses
  `withKnownIssue` and asserts the exact mismatch error.

---

## Product / stack

- Native **macOS** spatial workspace (Campus-inspired), **AppKit + SwiftUI**, local-first.
- Persistence: **SQLiteData + StructuredQueries** (`MosaicPersistence`).
- Features: **TCA** selectively (`MosaicFeatures`).
- Canvas hot path: AppKit (`MosaicCanvas`), not every pointer event into TCA.
- Visual language: **Telegram / TGUIKit–inspired** (do not copy GPL code; style only). Reference: `Documentation/Mosaic · Telegram Component Reference.md`.

---

## Data model (settled this session)

```text
Room
 ├─ viewport + backgroundStyle
 └─ Workspace
     └─ Tile
```

- Implemented in `MosaicPackage/Sources/MosaicPersistence/Records.swift`, `Schema.swift`, `RoomStore.swift`.
- DB path (live): `~/Library/Application Support/Mosaic/Mosaic.sqlite`
- DEBUG: `eraseDatabaseOnSchemaChange = true` — schema changes wipe local DB and re-seed.
- Load/seed: `RoomStore.loadOrCreateActiveRoom()`
- Persist (viewport, background, tile frames/titles/kinds): `RoomStore.persistCanvas(...)`
- **Not** persisted: selection, focus, PTY/runtime.

---

## What works

- XcodeGen project + app shell; package modules build; **35 unit tests pass** (`swift test` in `MosaicPackage/`).
- **Note tiles are real** — editable text, three working render tiers, content persisted (see below).
- Canvas: pan/zoom, node drag, background style picker, demo/seed tiles.
- **Right-click / control-click create menu** (Telegram-style panel) — fixed & verified this session, see below.
- **Unified palette** anchored on the menu plate (`#29303A`), applied to canvas, grid, tiles, chrome card and background-style picker; light + dark.
- **Persistence:** tile positions + zoom/viewport + background style survive restart.
- Tile **create/delete** via chrome **New note** / **Delete**, via right-click menu, and via feature actions; create/delete persist.
- Segmented control interaction colors derived from tint (selected = solid tint, hover/press washes).
- Campus workspace tiles (external tooling, not in app): Agent / Diff / Run / Launch scripts.
  - `Scripts/run` — xcodegen + build + open  
  - `Scripts/launch` — open existing `.build/DerivedData/.../Mosaic.app` only (stable sandbox)  
  - `Scripts/diff` — Enter-refresh status+diff  

---

## NEXT SESSION · scripted tour (Claude Code, 2026-08-10)

The tour is recorded by **scripting the UI**, not by hand and not by writing
data. `Scripts/tour` drives the running app through a local control socket;
every command synthesises what a hand would do. **A clean take of U0–U3 was
recorded** — the choreography works and the remaining nine units are the job.

### How to run it

```sh
# 1. build (the socket only exists in DEBUG)
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug \
  -derivedDataPath .build/DerivedData -skipMacroValidation build

# 2. give the take its own room, fresh, touching no other — then launch
./Scripts/tour-room
.build/DerivedData/Build/Products/Debug/Mosaic.app/Contents/MacOS/Mosaic &

# 3. check the arithmetic without touching anything
TOUR_CHECK=1 ./Scripts/tour

# 4. wait until the owner is actually recording, then
./Scripts/tour | tee take.log
```

**Never wipe `tiles` or `workspaces` outright.** An earlier version of this
section did, and those tables hold every room's tiles, not the tour's — the
other rooms on this machine are real work, and at least one global wipe was run
against them before anybody noticed. `Scripts/tour-room` drops the tour room by
name instead; tiles and workspaces cascade from it, so the narrow delete is
also the complete one. The room is recreated rather than emptied so a take
inherits nothing — no viewport, no background style, no leftover workspace —
and it is stamped at the epoch because `RoomStore.fetchActiveRoom` simply takes
the oldest room and the app has no runtime room switch.

### Debug is a different application

A copy of the Release build lives in `/Applications` and is used for real, so a
debug build must not be able to reach it. The two are separated by build
configuration, not by anyone remembering:

| | Debug | Release |
| --- | --- | --- |
| identifier | `com.stareraadaspace.mosaic.debug` | `com.stareraadaspace.mosaic` |
| name in the Dock | Mosaic Debug | Mosaic |
| data | `Application Support/Mosaic Debug` | `Application Support/Mosaic` |

`MosaicSupport.folderName` is the single source of that split — the database,
the control socket and the dropped-image store all derive from it, so nothing
can be separated in one place and shared in another. The socket clients name
the debug folder outright rather than following their own build configuration:
only a debug build opens a socket, so there is nothing else to point them at.

This is what makes the rest safe. `eraseDatabaseOnSchemaChange` is on in DEBUG,
so a schema change wipes the database — previously the *shared* one. Takes
delete and recreate rooms. Neither can now touch the installed app.

The tour script refuses to start on a canvas that already holds tiles, since
recording over a previous take cannot be undone.

`MosaicPackage/.build/debug/mosaic <command> key=value …` is the client:
`ping`, `window.size`, `canvas.info`, `canvas.tiles`, `camera.info`,
`camera.to`, `click`, `drag`, `scroll`, `menu.open|hover|select|back`,
`tile.create`, `tile.text`, `file.drop`, `type`, `key`, `wait`, `wait.text`.
Values parse as JSON when they look like it.

### Run the check before every take

`TOUR_CHECK=1` runs the take's own arithmetic — the same functions on the same
code path — and prints every tile position and every framing without touching
the app. It exists because a take was lost to a bug that parsed fine: the
constants block was a `python3 -c '…'` holding `\"` inside single quotes, so
Python died, `eval` produced nothing, and **every** derived constant was empty.
`CARD_DX` and `NOTE_DX` both became `0` (note landed on top of the card) and
every framing divided by zero (no camera command was ever sent). `zsh -n`
passes such a script, and so does a look-alike snippet retyped in the shell —
only running the real path catches it. Hence also `set -euo pipefail` and the
explicit "did every constant compute" loop.

### How a unit is built

Composition is written in **world** coordinates and holds however the camera is
framed: `file.drop`, `tile.create`, `click`, `drag` and `scroll` all take
`worldX`/`worldY`, and the driver converts at the moment it acts. The old
"two coordinate spaces" trap is gone for composition — view coordinates remain
only for clicking something you can already see.

Each unit is one column, offsets derived from the tiles' own default sizes:

```
       ┌──── card ────┐          card    (i·stride,       -150)
       └──────────────┘          note    (i·stride - 210,  160)
  ┌ note ┐   ┌─ result ─┐        result  (i·stride + 140,  160)
  └──────┘   └──────────┘
```

Two moves per unit. `step i` opens wide on the previous unit plus the empty
ground the new one will occupy, so what lands next lands off to the right —
placed into space that was visibly there, not dropped into the middle of the
frame. `close_in` then pushes in to fit. The wide shot is always exactly two
columns, never the whole board so far: an establishing shot that grew with the
take would be a postage stamp by U12 and the push-in would flatten out with it.

**U3 is the deliberate exception** — it opens wide on the two agents and never
pushes in, because its claim is that no transition happened. Its card and note
sit in a strip *above* the pair rather than marching a column further right;
framing a third column would shrink both agents below reading size.

Every framing is a **fit** over a world rect, clamped to `[0.36, 1.5]`. The
floor is not cosmetic: below zoom 0.35 tiles drop to the thumbnail tier, where
`TerminalNodeView` detaches its terminal and **stops drawing entirely** — a
wide shot full of blank agent tiles argues the opposite of U3's point.

`STRIDE` is derived from the frame, not picked. The units want to be far apart
(the glide between them is the main thing the camera does) but the final
everything-at-once shot bounds it, so the stride is the widest that keeps that
last frame above 0.42. A smaller screen gets a shorter sweep instead of a
cropped final image. `TOUR_STRIDE` overrides.

### Pace

`TOUR_PACE` scales every camera duration together, leaving the composition
alone. The durations written into the script are the slow end of what reads
well; the default of `0.35` takes them to about a third of that — a wide move
lands near 1.0s and a push-in near 0.8s — which is where they stop feeling like
waiting. Below roughly 0.4s a move stops reading as travel and starts reading
as the cut the film exists to argue against, so that is the practical floor
even though the hard clamp is 0.15s.

Retiming in an editor is the wrong tool for this: the glide is interleaved with
the note typing and the agents' own output, and those are the product's motion,
meant to run at human speed. Speeding the clip speeds them too. If a recording
has to be retimed anyway, `./Scripts/tour | tee take.log` writes an edit list —
every beat stamped with its offset from the first — so the camera spans can be
cut without hunting for them.

### Set the frame, never measure it

`window.size` sets a known content rect, clamped to the screen and centred on
it. Necessary because the window opens at its hard-coded `1120×760` content
rect and only *later* gets its autosaved frame back — measured cold, a take
composes against a viewport that is about to change underneath it. Observed:
canvas `909×760` for eleven seconds after launch, then `1559×1018`.

Note `canvas.info` reports the canvas **view's** bounds in points — the
viewport. It is not an extent of the canvas: the canvas is not in an
`NSScrollView` and `CanvasViewport.clamped()` clamps zoom only, never centre,
so panning has no boundary to hit.

### Take 3 (the good one)

All nine tiles landed exactly where the check predicted, on the external
display (canvas 1559×1018, stride 1335).

- **Claude is proven end-to-end.** The prompt was typed on camera, sent, and
  answered — this was the open unknown and it is closed.
- **Grok was left sitting on its trust dialog.** The wait was 8s and its TUI
  had not drawn the question yet, so U2 and U3 recorded a modal instead of a
  working agent. Fixed but **not yet re-run**: `wait.text` now takes several
  needles and reports which arrived, and `ready()` waits for *trust or the
  shell prompt*, answering only what was actually asked. Waiting on one needle
  forces a choice between a timeout too short for a slow agent and one that
  stalls every take where the folder is already trusted.

Alternative worth trying: pre-trust the repo once before recording, so the
question never appears in frame at all.

### Open

- **U4–U12 are unscripted.** Only U0–U3 exist. The vocabulary (`step`,
  `close_in`, `card`, `note`, `agent`, `ready`, `frame_rect`) should carry
  them; `LAST_COLUMN` in the constants block must be updated as units are added
  or the stride will be computed for the wrong span.
- **The final shot cannot hold 13 units** without going below the 0.36 floor
  and blanking every terminal. Either the last frame excludes the agents, or
  the thumbnail tier needs to keep drawing something for terminals.
- **Claude tile shows an MCP-auth banner** in this environment — noise in the
  frame. Record from a clean shell env, or accept it.
- **A one-line note now shows its text twice**, once in the title bar and once
  in the body, since notes title themselves from their first line.
- **The sidebar is a fixed fraction of the window**, ~18.8%, not a fixed width:
  1120→211pt, 1400→264pt, 1700→320pt, 1920→361pt. At recording size it spends
  361pt on short room names. The tour doc also wants it collapsed for the
  opening and there is no control command for that — a responder-chain
  `toggleMosaicSidebar:` would do it without a new dependency.

### Notes name themselves

`CanvasFeature.noteTitle(for:)` gives a note its first line as its title, cut
at 42 characters. Nothing else can name a note — there is no rename — so this
overwrites nobody's choice, and it is what stops the sidebar's free-tile list
and the thumbnail tier from reading as a stack of identical `Note` rows. It
matters for U7 and U12, where zooming out is supposed to leave a row of
readable statements rather than a row of the same word. Covered by
`NoteContentTests`.

### Cards

`Design/Tour Cards/*.png`, regenerated by `Scripts/make-tour-cards` (Chrome
headless renders one HTML page per card). They carry **no text** — the wording
belongs to the note tiles, typed on camera in English. File names are the tile
titles, so they are on screen: keep them presentable and keep the numbering.

### Driving it as tools

`mosaic-mcp` is an MCP server over stdio wrapping the same socket, so a session
can drive the app as tools rather than by shelling out. Register it with:

```sh
swift build --package-path MosaicPackage --product mosaic-mcp
claude mcp add mosaic -- "$PWD/MosaicPackage/.build/debug/mosaic-mcp"
```

Twenty tools, one per command and nothing more. A second, higher-level
vocabulary on top of the socket would only be somewhere for the two to
disagree; composition belongs in whatever is calling.

- Tool names carry an underscore where the command carries a dot
  (`canvas_info` → `canvas.info`), and the mapping is an explicit table in
  `ToolCatalog` rather than a substitution either end has to guess at. Two are
  renamed outright for legibility: `type_text` and `key_press`.
- **The app must be running in Debug.** A call made before that comes back as a
  *tool* error rather than a protocol error — the app not being up is a fact
  about the world, not a malformed request, and the caller can act on it.
- A command that fails in the app is likewise flagged `isError` while still
  carrying the app's own reply verbatim. What a command returns — a tile list,
  a terminal's contents — is the answer, not evidence for one.
- The protocol half lives in `MosaicMCP` with the socket injected, so the whole
  conversation is tested without a running app (`MosaicMCPTests`); the
  executable is only transport. Stdout carries nothing but JSON-RPC — every
  diagnostic goes to stderr, or the transport desynchronises.

---

## Control socket (Claude Code, 2026-08-10) · scripting the UI

`MosaicControl` is a DEBUG-only listener on
`~/Library/Application Support/Mosaic/control.sock`, newline-delimited JSON in,
one JSON line out. It is started from `MosaicApplicationDelegate` and stopped on
terminate.

**The rule the surface is built on: drive the UI, never the data.** A scripted
tour has to exercise the same path a hand does or the recording shows something
the product does not actually do. So `tile.create` opens the real context menu
with a synthetic right-click and activates the row through
`MosaicContextMenu.selectForTesting`; `file.drop` builds a pasteboard and runs
the canvas's own `draggingEntered → draggingUpdated → performDragOperation`,
highlight and all; `type` sends key events through the responder chain, one
character at a time at a human rate. Nothing reaches into the store.

This extends the pattern the context-menu investigation left behind — a
synthetic `.rightMouseDown` through `NSWindow.sendEvent` (see the DEBUG hook in
`MosaicApplicationDelegate`), which was the only prior art in the repo.

`InfiniteCanvasNSView.moveCamera(to:duration:)` is new and is product code, not
test scaffolding: an eased glide of the viewport with one `viewportSettled` at
the end, the same move a pan-and-zoom gesture makes. `camera.to` calls it, and
"fit workspace" should use it too rather than cutting.

## Tile pass (Claude Code, 2026-08-10) · agent tiles, image drops

Two tile kinds stopped being placeholders (199 tests pass). Both are driven by
the tour script in `Documentation/Mosaic · Product Tour.md`, which now leads
with free tiles rather than workspaces.

- **Agent tiles are terminals that type their own command.** `AgentTool`
  (MosaicCore: claude / codex / grok) carries title, SF Symbol and command.
  The tile's *kind* stays `.agent` and the tool rides in `Tile.content` — no
  schema change, so no DEBUG re-seed. `CanvasNodeContent` routes `.agent` to
  `TerminalNodeView` alongside `.terminal`, and
  `TerminalSessionStore.session(…startupCommand:)` writes the command into the
  PTY right after `startProcess`. Type-ahead is deliberate: the tty buffers it
  until the shell reads, so it survives dotfile startup and the tile keeps the
  ordinary "exit → click to restart" affordance (restarting re-enters the
  agent). Status copy names the agent instead of "shell".
- **Create menu split.** Claude and Codex sit at the top level;
  `Agent ▸ Claude / Codex / Grok` holds all three. Ids are
  `mosaic.agent.<tool>` — the same id in both places, which is fine because
  both fire the same action. The whole entry list moved into
  `CanvasWorkspaceViewController.createMenuEntries(region:isPresentingMaximize:)`
  so it can be asserted without presenting a panel.
- **Images drop onto the canvas.** `InfiniteCanvasNSView` is an
  `NSDraggingDestination` for `.fileURL`, GIF, PNG and TIFF;
  `CanvasImageDrop` turns a pasteboard into `DroppedImage` values (path, title,
  pixel size). Files are referenced where they are; raw image data is written
  into Application Support/Mosaic/Images — **GIF bytes are written through
  unchanged**, since re-encoding would kill the animation. Dropping highlights
  the region under the pointer, same cue as dragging a tile.
- **`CanvasFeature.imagesDropped`** creates one `.image` node per file, sized by
  `DroppedImage.tileSize()` (fit into 420×320, thin images widened to stay
  grabbable — the tile is a frame, the image letterboxes inside it), cascading
  28pt per extra file. `placementFrame(…)` now holds the layout-slot snapping
  that `createTile` had inline, so both paths land identically in a laid-out
  region.
- **`ImageNodeView`** caches by path, animates GIFs, and stops animating at
  `.thumbnail` — the tier rule applies to motion, not just pixels. A missing
  file reads as `image not found · <path>`, never an empty tile.
- **A drag no longer freezes the whole scene.** `apply(snapshot:)` used to drop
  *every* node and region change while `dragNodeIDs` / `resizeNodeID` /
  `regionDragID` was set — so a tile created during a drag (or while a drag
  state had been left behind) never reached the canvas's local snapshot, never
  entered the spatial index, and therefore never got a host view. It showed up
  in the sidebar, which reads the store, and only appeared on the canvas after a
  relaunch. Found by creating an agent tile in the running app. Now
  `adoptingHeldGeometry(from:)` merges: the held tiles keep the canvas's frames,
  everything else — including insertions and deletions — is adopted.
  `DragAdoptionTests` pins both halves.
- **An image tile's title used to collapse.** `NSImageView`'s intrinsic size is
  the picture's pixel size, and at equal compression-resistance priorities the
  engine was free to give the title zero height to make room for it — so the
  file name, which is the tour's caption, never showed. The image view now
  yields (`.defaultLow` both axes) and the title resists (`.required`).
  `ImageTileLayoutTests` covers the big-picture-small-tile case that lost.
- **Code files drop in too.** `CanvasFileDrop` classifies each dropped URL by
  UTType — images first (an SVG is both text and a picture, and is worth more
  as a picture), then anything conforming to text/sourceCode/script becomes a
  `.code` tile. `CodeNodeView` is **read-only** on purpose: the tile references
  a path rather than owning a copy, so editing here would fork the file
  silently — writing back is a separate decision, not a side effect of dropping
  something in. Tiers are title / first 40 lines / scrollable text view, and
  reads are capped at 200 KB so a tile stays a window onto a file.

---

## Agent surface · complete (Claude Code, 2026-08-09) · 21 tools, presentation, socket fix

245 tests pass. An owner trial run found the surface too thin to do the asked
job — no way to create a room, and only note tiles — so it now covers what the
app itself can do, including *driving the UI*.

- **Tools: 8 → 21.** Rooms (`create_room` / `open_room` / `update_room`),
  workspaces (`update_workspace` covering rename, summary, layout, accent and
  frame; `delete_workspace`), tiles (`create_tile` for every kind,
  `update_tile`, `move_tile`, `delete_tile`), and a **presentation** group —
  `present` (fullscreen a tile or workspace, or return), `select_tiles`,
  `set_camera`, `set_background_style`, `undo`, `redo`. `create_note` /
  `update_note` are gone, generalized into the tile pair.
- **The agent had to guess the tile kinds.** It saw three on the canvas; there
  are five. Closed sets (`CanvasNodeKind`, `WorkspaceLayout`,
  `WorkspaceAccent`, `CanvasBackgroundStyle`) are now JSON Schema `enum`s
  built from `allCases`, so the schema is the source of truth and adding a
  case reaches agents for free.
- **`read_canvas` reports `presentation`** — what is maximized, focused,
  selected, the background style, and whether undo/redo have anywhere to go.
  That is how an agent reads the window without a screenshot.
- **A new room's workspace was invisible.** `RoomStore.createRoom` seeded it
  with a zero frame, and "a workspace with a zero frame has never been placed"
  means it appears in the tree but is never drawn — so *every* room made from
  the New Room sheet opened onto an empty canvas. It now takes a
  `frame:` defaulting to `defaultRoomWorkspaceFrame` (640×420 on the origin,
  where the default viewport already looks), plus caller-chosen ids.
- **A moved or resized region carries its tiles** through the tool, the same
  way dragging its corner does. The math moved to
  `CanvasRect.mapped(from:to:minimumSize:)` in MosaicCore and the canvas drag
  now calls it too; `CanvasNode.minimumSize` joins `shortcutDigits` there.
- **`mosaic_present` is not a toggle.** `toggleMaximized` means "the button was
  pressed"; an agent asking for fullscreen twice must not close what it just
  opened, and presenting a workspace while a tile fills the window drops the
  tile first.
- **Commands that write first now wait.** `create_room` / `open_room` /
  `create_workspace` land through the database, so the tool polls the store
  (`waitFor`, 3 s) before returning — otherwise the agent's next call races the
  room onto the canvas and is told no room is loaded. Everything else mutates
  synchronously and reads straight back.
- **Socket bug, found by the surface growing** (`MCPSocketServer`): Darwin
  hands the accepted socket the listener's `O_NONBLOCK`, and the write loop
  treated the resulting `EAGAIN` as a dead peer — so any reply past the ~8 KB
  send buffer was silently truncated mid-line and the agent hung forever.
  `tools/list` crossed that threshold at 21 tools; a busy `read_canvas` would
  have too. It now waits for `POLLOUT` (5 s cap).
  `deliversARepliesLargerThanTheSocketBuffer` fails without the fix.
- **Verified end to end**, not just in tests: app launched, driven through the
  real `mosaic-mcp` stdio shim → socket → reducer. Created a room, a workspace,
  one tile of each of the five kinds with ⌘1–⌘5, and read it all back. Driver
  and a UI-flow demo script are in this session's scratchpad
  (`mcp_drive.py`, `mcp_demo.py`).

Undo rule, now explicit in `AgentCommand`'s doc comment: a command that
*forwards* to an existing action inherits its memento, so it stays out of
`isUndoableEdit`; only the three that mutate in place (`createTile`,
`updateTile`, `setTileShortcut`) are listed.

## Agent surface · tiles (Claude Code, 2026-08-09) · read chords, focus a tile, bind a chord

227 tests pass. The chord work above is now reachable from MCP, and the agent
gained a tile-level counterpart to `mosaic_focus_workspace`.

- **`mosaic_read_canvas` reports `shortcut_digit` per tile** (null when
  unassigned). An agent reading the canvas sees the whole tile — it could not
  otherwise tell a bound digit from a free one before binding.
- **`mosaic_focus_tile`.** `mosaic_focus_workspace` moves the camera to say
  "look at what I did"; a tile had no such move, so a tool that created a note
  could only hand back coordinates. New `AgentCommand.focusTile(id:)` →
  `CanvasFeature.focusTile(_:)`, which is the body `shortcutTriggered(digit:)`
  used to hold — both now call one `State.focusTile(_:)`, so the chord and the
  tool cannot drift apart. The payload reports `mode` (`camera` /
  `maximized`), read *before* sending: while a fullscreen presentation is up
  the tile is maximized rather than centered, and saying "moved the camera"
  would be a lie the agent repeats to the user.
- **`mosaic_set_tile_shortcut`.** Assigns a 1–9 chord, or removes the tile's
  chord when `digit` is omitted; the payload names `replaced_tile_id` when the
  digit was taken from another tile (computed pre-send, while the previous
  holder still has it), so the agent can report the trade instead of silently
  rebinding keys. Its description tells the agent to prefer asking first —
  key bindings are the user's.
- **Undo.** `.agent(.setTileShortcut)` is in `isUndoableEdit`, matching the
  user-side `.canvas(.setTileShortcut)`; it mutates through the shared
  `State.setShortcut(_:forNode:)` rather than forwarding to the canvas action,
  so one command is one memento and one ⌘Z. The two camera moves
  (`focusWorkspace`, `focusTile`) stay out of history deliberately — they
  change what is on screen, not what is stored — and so does
  `createWorkspace`, matching its user-side sheet.
- **One digit range.** `CanvasNode.shortcutDigits` (1...9) replaces the
  literal that was repeated in the key monitor, the settings menu, and now the
  tool. The tool rejects non-chords (0, 10, 2.5, `"3"`) before they reach the
  store; the reducer guards again.
- **Tools are now testable.** `MosaicAgentServer.makeTools()` is internal, and
  `AgentToolTests` drives tool handlers against a live `Store` the way an
  agent does — the payload shape is the contract, and it had no coverage
  before. `MosaicFeaturesTests` gained a `MosaicMCP` dependency for it.

Known wart (pre-existing, unchanged): the memento interceptor runs before the
reducer, so an agent command the reducer *rejects* (unknown id, bad digit) can
still push an undo step that restores identical state. It applies equally to
`createNote` / `updateNote`. The tool layer rejects these first, so it takes a
direct `store.send` to reach.

## Tile camera shortcuts (Claude Code, 2026-08-09) · Campus's tile-settings chord

216 tests pass. Room-scoped ⌘1–⌘9 chords that jump to a tile.

- **Data.** `CanvasNode.shortcutDigit: Int?` ↔ `Tile.shortcutDigit` via a
  **new v2 migration** (`ALTER TABLE`), deliberately *not* an edit to v1 —
  appending migrates in place, so DEBUG's `eraseDatabaseOnSchemaChange` does
  not wipe local rooms. Room-scoped by construction: tiles belong to rooms.
- **Feature.** `CanvasFeature.setTileShortcut(id, digit:)` (assigning steals
  the digit from its previous holder — one chord, one tile per room; nil
  removes) and `shortcutTriggered(digit:)`: selects + focuses the tile, then
  centers the camera on it at the current zoom — or, while any fullscreen
  presentation is up, maximizes the tile instead (the canvas camera is not on
  screen). Both persist; assignment is undoable.
- **UI.** Tile title bars (note + terminal) gained a gear `TileTitleBarButton`
  (settings) ahead of maximize/close. The chord badge sits **right after the
  title** ("Readme ⌘3"), not in the button cluster — it names the tile, it is
  not another control; it resists compression, so a long title truncates
  before the chord does. The gear opens a `MosaicContextMenu` ("Camera
  shortcut" — "Add ⌘N" for the lowest free digit / "Remove ⌘N"), anchored at
  `NSApp.currentEvent`. Plumbing: content view `onRequestSettings` → factory
  `onNodeSettingsRequested` → `CanvasSceneCallbacks.nodeSettingsRequested` →
  `CanvasWorkspaceViewController.presentTileSettingsMenu`.
- **Destructive menu rows.** `MosaicContextMenuItem.isDestructive` paints a
  row's label *and* icon in `MenuSurface.danger` (the same `dangerDark` /
  `dangerLight` reds `MosaicButton.destructive` uses), so "Remove ⌘N" reads as
  a removal. Available to every menu, not just this one.
- **Keys.** `MosaicRootViewController` installs a local `keyDown` monitor
  (not `performKeyEquivalent` — the fullscreen presentation lives in its own
  key window and the chord must work there). Guards: exactly ⌘+digit, no
  sheet up, key window is ours (main or the `CanvasWorkspaceNSView`
  fullscreen window — the context-menu panel is not), and the digit is
  actually assigned; otherwise the event passes through untouched.

## UI pass 4 (Claude Code, 2026-08-09) · room-switch save loss, resize scaling, undo card, selection border

Second batch of the day (187 tests pass).

- **Room switching could lose the outgoing room's edits.** The cross-room
  flush shared `CancelID.persistCanvas` with ordinary saves
  (`cancelInFlight: true`), so the incoming room's first save cancelled the
  flush mid-write — the outgoing room's last edits silently never landed, and
  switching back showed stale layout (the owner's screenshot). Ordinary saves
  stay cancellable (each carries full state, a newer same-room save
  supersedes); the switch flush passes `cancellable: false`.
- **Resizing a workspace scales its tiles.** `beginRegionDrag` now captures
  contained tiles for resize too, and the resize branch scales each tile
  relative to the region's fixed origin (clamped to the 120×80 tile minimum),
  live during the drag. Laid-out regions still re-flow into slots on finish;
  freeform regions no longer strand tiles outside when shrunk.
  `finishRegionDrag` only reports tiles whose frame actually changed, so a
  click on the corner that never drags is not an edit.
- **Undo card.** Deletions (tile close/delete, workspace delete) set
  `AppFeature.State.undoToast` — worded from pre-delete state in the memento
  interceptor, `revision` bumped so identical wording still restarts the
  timer. `MosaicRootViewController` shows `MosaicToastView` (new component,
  bottom-center) with an Undo button (`.undoRequested`); dismissal is a
  view-level 6 s `DispatchWorkItem` (`.undoToastDismissed`), deliberately not
  a reducer clock so feature tests never wait on it. The card clears on undo
  and on room switch (different history).
- **Selection border reads as primary everywhere.** It was already
  `theme.colors.accent`, but only at `.preview`/`.live` for notes and
  terminals — thumbnails never showed it and `PlaceholderNodeView` (web,
  agent, placeholder kinds) ignored selection entirely. Selected is now a 2pt
  accent border at every tier for every kind.

## UI pass 3 (Claude Code, 2026-08-09) · sidebar rows, menu width, icon button, sidebar toggle

Five owner-reported UI issues, all landed and test-covered (179 tests pass).

- **Free tiles are listed, not counted.** `RoomOutline.freeTiles`
  (`FreeTileOutline`: id, title, kind) replaces the stored `freeTileCount`
  (now computed); `readOutline` lists them in `zIndex` order and
  `outlineWithLiveCounts` rebuilds the list live from canvas geometry. The
  sidebar shows one row per free tile with its kind's glyph, as a new
  non-selectable `.info` outline kind (`SidebarID.tile`) — a listing, not a
  destination.
- **Sidebar refresh bug.** `MosaicOutlineView` reloaded before rebuilding its
  item cache, so the data source re-registered rows for items that no longer
  existed — deleting a middle row left a blank one. The cache is now rebuilt
  *before* `reloadData()`; regression test drives the real `NSOutlineView`.
- **Menu labels truncated.** `fittingWidth` only reserved the accessory
  column for rows that had an accessory, but the row layout always reserves
  it (a hidden accessory view keeps its constraints) — accessory-less labels
  like "New Workspace" clipped. The width now always grants the column.
- **Invisible sidebar `+` icon.** `MosaicButton` demanded 12pt padding per
  side; inside the sidebar's fixed 28pt width that left 4pt for the glyph and
  AutoLayout crushed it (hover fill survived → the empty rectangle). Icon-only
  buttons (empty title + symbol) now use 6pt padding and hide the empty label.
- **Sidebar toggle on the canvas.** New top-left `CanvasIconButton` pill
  (`sidebar.leading`, before the chrome pill, same plate as the room pill)
  toggles the sidebar: `CanvasWorkspaceNSView.onToggleSidebar` →
  `CanvasWorkspaceViewController` → `MosaicRootViewController.
  toggleMosaicSidebar` (already reachable via View ▸ Toggle Sidebar, ⌃⌘S).
  Hidden while fullscreen, like the rest of the canvas chrome.

## UI pass 2 (Claude Code, 2026-08-09) · minimap, room, marquee, delete, undo

Second owner-reported batch, all landed (176 tests pass; the two PTY exit
tests are marked known-intermittent under *parallel* test load — `forkpty`
from a many-threaded test runner can deadlock the child pre-exec; they run
green with `--no-parallel` and in the app).

- **Create snaps into layouts.** `CanvasFeature.createTile` drops the new
  tile into a free slot when the point lands in a laid-out region — fixes
  "create in a fullscreen workspace appears outside the arrangement".
- **Chrome yields to the canvas.** Clicking the canvas floor (outside every
  region) collapses the chrome card (`InfiniteCanvasNSView.onCanvasFloorClick`
  — a view-level hook, not a feature callback).
- **No selection border on workspaces.** The active region's only cue is its
  title band at full alpha (1.0 vs 0.85); Campus draws no border and the
  user's chosen color stays the loudest thing. Tiles keep the accent border.
- **One way out of a fullscreen tile.** The header no longer shows its own
  exit button in tile mode (`showsExit: false`) — the tile's Restore button
  sits directly below it and doubled up.
- **Room pill + settings sheet.** Top-right pill (room name + gear) opens
  `RoomSettingsViewController` (name + directory, Browse) →
  `RoomStore.updateRoom`. Members/sharing from the Campus reference is
  server territory, deliberately absent.
- **Minimap.** `CanvasMinimapView`, bottom-right: workspaces as blocks of
  their accent (band sliver on top), tiles as marks, the viewport as a
  clamped outline. Follows mid-pan frames via
  `InfiniteCanvasNSView.onSceneUpdated`; hidden while fullscreen (the return
  thumbnail lives in that corner).
- **⌘-drag sketches a workspace.** The long-dead `marqueeLayer` finally
  works: ⌘-drag draws the rect, release opens the new-workspace sheet with
  that frame (`workspaceDraftRequested` → `WorkspaceEditorTarget.frame`);
  tiny drags dissolve, small ones grow to the 240×180 minimum. ⌘-drag no
  longer pans (space-drag still does). Contained tiles join geometrically.
- **Close = confirmed delete.** The region close button only *asks*
  (`regionCloseRequested`); `WorkspaceDeleteViewController` (Telegram-style
  sheet) confirms, with an "also delete N tiles" checkbox. Confirming
  deletes the workspace row (`RoomStore.deleteWorkspace`), optionally the
  tiles (terminal sessions closed at the root controller). This also kills
  the ghost-buttons bug — the region is actually gone, and empty-frame
  regions no longer hit-test.
- **Undo/redo.** `AppFeature` keeps a 50-deep memento stack of the durable
  canvas structure (nodes + workspaces), captured by a Reduce that runs
  *before* the canvas child on undoable edits (move, create, delete, close,
  reorder, region edits, layout, accent, rename, workspace delete — never
  loads: `regionsLoaded` exists precisely to stay out of history).
  ⌘Z/⇧⌘Z arrive via `MosaicRootViewController.undo/redo(_:)`; an active
  NSTextView keeps its own typing undo. Each restore is written through —
  `persistCanvas` now re-creates missing workspace rows, so undoing a
  workspace deletion is durable. Restores never move the camera.
- **Sidebar shows free tiles.** Per-room "Free tiles" row
  (`RoomOutline.freeTileCount`, live geometric count in
  `outlineWithLiveCounts`), shown only when non-zero. `RoomOutline.tileCount`
  now includes free tiles.
- **Two real bugs found by the new tests:** `loadOrCreateActiveRoom` used to
  *re-seed the demo over the user's data* when `Room.activeWorkspaceID`
  dangled (exactly what deleting the active workspace produces) — it now
  falls back to any workspace and backfills a bare one if none remain. And
  `persistCanvas` required an active workspace id it never used — saving is
  per-room now, so deletion/deselection/undo still persist.
- The note text menu test no longer asserts the Font submenu — AppKit
  includes it based on process-level font-panel state that varies between
  runs; the view still opts in via `usesFontPanel = true`.

## UI pass (Claude Code, 2026-08-08) · chrome, regions, maximize, colors

Ten owner-reported UI issues, all landed and test-covered (161 tests pass).

- **Canvas chrome collapses.** `CanvasChromeView` is now a small pill
  (controls glyph + zoom %) by default; clicking expands the full card, a
  chevron collapses it back. The chrome no longer reserves a 260pt column.
- **Workspace activation = using it.** Clicking anywhere inside a region
  (body, not just title strip) makes it the active workspace; clicking open
  canvas *deselects* (`regionSelected` is now `UUID?`, nil = release focus →
  `AppFeature.workspaceDeselected`).
- **Camera rules.** `workspaceSelected` carries a `source`:
  `.canvas` activates in place (fixes the "sudden zoom" when clicking another
  workspace's gear), `.sidebar` navigates — centers *and fits* the region
  (`focusRegion(_, fit:)`). Fit zoom needs the view size, so the canvas
  reports it via the new `viewSizeChanged` callback into
  `CanvasFeature.State.viewSize`; fit is padded 48 world-units and capped at
  1.5× (`CanvasFeature.fitZoom`). "Fit workspace" is also in the region's
  context menu.
- **Workspace summary + rename.** `Workspace.summary` column (and
  `CanvasWorkspaceRegion.summary`); "Rename workspace…" in the region menu
  opens `WorkspaceRenameViewController` (name + description sheet) →
  `RoomStore.renameWorkspace(workspaceID:name:summary:)`.
- **Maximized tile gets the header.** A fullscreen tile now sits below the
  same 38pt header a fullscreen region uses; it names the containing
  workspace (name · summary · path, geometric membership) and offers only
  the way out. Region header also shows the summary now.
- **Bigger buttons at window scale.** `TileTitleBarButton.setProminent` +
  24pt sizing on maximized tiles and in the header (18pt on canvas tiles).
- **Workspace title-strip colors.** `WorkspaceAccent` (blue = brand tint,
  teal, orange, green, pink, red — Campus's six with purple swapped for our
  blue), persisted in `Workspace.accentRaw`. The region's title strip is a
  solid band of it (white label/glyphs), plate fill/stroke follow it, and a
  "Color" submenu with round swatches (`MosaicContextMenuItem.swatch`) picks
  it. Colors are deliberately absolute — same in light and dark.
- **Main menu exists now** (`MosaicApplication.buildMainMenu`): App/Edit/
  View/Window. Edit gives notes and terminals ⌘C/⌘V/⌘A; View → "Toggle
  Sidebar" ⌃⌘S hits `MosaicRootViewController.toggleMosaicSidebar` — NOT
  `toggleSidebar(_:)`, which only works on sidebar-*behavior* split items,
  and ours is a plain item on purpose.
- **Snapshot dumps:** `MOSAIC_DUMP_MAXIMIZE=<dir> swift test --filter
  MaximizeSnapshotDump` renders colored regions + the color submenu and a
  maximized tile with header, dark and light (same pattern as
  `MenuSnapshotDump`).

Schema note: `workspaces` gained `summary` and `accentRaw` — the v1 migration
was edited in place, so DEBUG's `eraseDatabaseOnSchemaChange` wipes and
re-seeds the local DB on next launch.

## RESOLVED (Claude Code, 2026-08-07) · RIGHT-CLICK CONTEXT MENU

**Root cause:** `MosaicContextMenuView.init` unconditionally activated constraints
between `searchContainer` and `root`, but `searchContainer` only joins the view
hierarchy when `showsSearch == true`. The create menu passes `showsSearch: false`
→ cross-hierarchy constraint → `NSGenericException` thrown mid-`rightMouseDown`.
AppKit's event loop swallows exceptions, so the menu silently never appeared —
which is why all presentation-level fix attempts changed nothing.

Found by driving a synthetic `.rightMouseDown` through `NSWindow.sendEvent`
against the real hierarchy in a package test (crashes loudly there instead of
being swallowed). See `Tests/MosaicCanvasTests/ContextMenuPresentationTests.swift`
(5 tests: empty-canvas, over-tile, control-click, Esc-close, row-select).

**Also fixed while in there (all latent, all test-covered):**

- Borderless `NSPanel` can never become key → new `MosaicContextMenuPanel`
  subclass overrides `canBecomeKey` so Esc/arrows/search typing work and
  `windowDidResignKey` dismissal actually fires.
- Control-click showed no menu: AppKit routes it through `menu(for:)` (and,
  when that returns nil, additionally through `mouseDown`) — the canvas now
  presents from both interception points with a per-event dedupe.
- First click on menu rows (and canvas) could be eaten by window-activation
  click-through → `acceptsFirstMouse` returns true on menu content, rows,
  and canvas.
- `hidesOnDeactivate` hid the panel without closing the controller → replaced
  with a `willResignActiveNotification` observer that calls `close()`.

**Secondary finding:** a stale Mosaic instance from 9:48 PM was still running
during verification — `open` (used by both `Scripts/run` and `Scripts/launch`)
only activates an already-running app, it does not relaunch it. Earlier "still
broken" reports were very likely made against a stale process. Kill the old
instance (`pkill -f Mosaic.app/Contents/MacOS/Mosaic`) before relaunching.

**Verification (no human click needed):** DEBUG-only hook in
`MosaicApplicationDelegate` — launch with
`open Mosaic.app --args -MosaicDebugSynthesizeRightClick YES` — synthesizes a
right-click through `window.sendEvent` 2.5 s after launch and writes panel
state to `$TMPDIR/mosaic-contextmenu-open.txt` / `…-afterhide.txt`. Last run:
`visible=true key=true frame=(985, 340, 210, 200)` while open, `visible=false`
after deactivation. Note: `log show` on this machine did not surface unified-log
entries even from a probe CLI — use Console.app streaming or the report files,
not `log show`, when debugging here.

**Instrumentation kept:** `os.Logger` (subsystem `com.stareraadaspace.mosaic`,
category `ContextMenu`) traces gesture → presentCreateMenu → present/show.

### Visual pass against the Telegram reference

Measured the reference screenshot (`Screenshot 2026-08-07 at 9.35.16 PM.png`,
2x — note the filename contains a U+202F narrow no-break space, so quote/glob it)
pixel by pixel and retuned the menu to match. All values now live in one place,
`MenuMetrics` + `MenuSurface` in `MosaicContextMenu.swift`.

| | Reference | Was | Now |
|---|---|---|---|
| Border | none | 1px separator stroke | **removed** |
| Plate fill | flat `#29303A` | `controlBackgroundColor` @ 0.98 | `#29303A` dark / `#FFFFFF` light |
| Icon colour | white `#FAFAFA` | `secondaryLabelColor` (grey) | same as label |
| Row height | 28pt | 34pt | 28pt |
| Separator | `#3C444E`, 15pt inset, 4pt band | @0.55, 10pt inset, 9pt band | `#3C444E`, 15pt, 4pt |
| Corner radius | 9pt | 10pt | 10pt (kept, on-token) |
| Width | 178pt (long labels) | fixed 210pt | sized to content, 168–320pt |

Horizontal metrics (icon 16pt from plate edge, label at 44pt, chevron 16pt from
the right) already matched the reference within ~1pt and were left alone.

Colours are resolved eagerly against `effectiveAppearance` and re-applied from
`applyColors()` on appearance change — CALayer `cgColor` does not re-resolve on
its own, so the previous code would have been stuck in whatever mode the menu
was first built in.

**Seeing the UI without screen recording:** `MenuSnapshotDump` renders the whole
workspace — canvas, chrome card, tiles and the open create menu — to PNGs in
both appearances. It no-ops unless you opt in:

```sh
cd MosaicPackage && MOSAIC_DUMP_MENU=/tmp swift test --filter MenuSnapshotDump
# → /tmp/workspace-dark.png, /tmp/workspace-light.png
```

Window shadows are missing from those PNGs (`cacheDisplay` renders views, not
windows), so the menu and chrome card look flatter there than in the app.

---

## Palette (`MosaicPalette` + `MosaicColorTokens`)

The whole app now runs off one ramp, anchored on the context-menu plate the
user signed off on. `MosaicPackage/Sources/MosaicComponents/MosaicPalette.swift`.

**Slate ramp** — every step shares hue 215°, anchored on `slate800 = #29303A`:

```text
50  #F2F5FA   400 #818B99   800 #29303A  ← anchor (menu plate)
100 #E1E6ED   500 #626C7A   900 #1E242B
200 #C5CCD6   600 #4A5361   950 #15191F
300 #A2ABB8   700 #38404D
```

Sanity check: the separator colour measured off the Telegram screenshot
(`#3C444E`) lands within a couple of values of `slate700` — the ramp is
consistent with the reference it was derived from.

**Role → step.** Dark mode climbs the ramp with elevation; light mode inverts,
putting white surfaces on a soft slate floor.

| Role | Dark | Light | Used by |
|---|---|---|---|
| `canvasBackground` | 950 | 50 | infinite canvas floor |
| `elevatedBackground` | 950 | 50 | window / root shell |
| `background` | 900 | white | tiles |
| `panelBackground` | 800 | white | chrome card, menu plate |
| `controlTrack` | 950 | 100 | segmented-control well |
| `text` / `grayText` / `tertiaryText` | 50 / 300 / 400 | 950 / 500 / 400 | |
| `border` / `subtleBorder` | 600 / 700 | 200 / 100 | |
| `gridMajor` / `gridMinor` / `gridDot` | 800 / 900 / 700 | 200 / 100 / 300 | canvas grid |

**Accent ramp** — the *same* hue as the slate steps, saturated. The accent is
the surface family at full strength, not a colour sitting beside it:

```text
accent300 #6FADF7   accent500 #2D74CC  ← MosaicBrand.tint
accent400 #4492F2   accent600 #235A9E   accent700 #183F70
```

`MosaicBrand.tint` was the legacy purple `#413A67`; it is now `accent500`.
That is the single seed — picker selection, selected-tile border, marquee,
button `.primary` and all hover/pressed washes derive from it, so nothing else
had to change.

`MosaicPalette.accent(tint:)` resolves a tint into a usable fill per appearance.
The clamps only *rescue* a tint that would be unreadable on the surface; one
already in range passes through untouched, so the palette's own accent is not
second-guessed. Hue and saturation are always preserved, only brightness moves.
The brand tint therefore lands exactly on the ramp:

| | Resolved | White text on it | On its surface |
|---|---|---|---|
| dark | `#2D74CC` (accent500, unchanged) | 4.69:1 | 2.84:1 on `slate800` |
| light | `#235A9E` (accent600) | 6.94:1 | 6.94:1 on white |

Hover and pressed are ±0.07 brightness on that same colour.

**Two things to know when touching colours:**

1. Tokens are **dynamic** `NSColor`s. Anything consuming `NSColor` directly
   (`textColor`, `contentTintColor`) adapts to light/dark on its own, but
   `cgColor` is a *snapshot* — layer-backed views must re-apply from
   `viewDidChangeEffectiveAppearance()` and resolve inside
   `withEffectiveAppearance { }` (helper on `NSView` in `MosaicPalette.swift`).
   `InfiniteCanvasNSView`, `MosaicPanel`, `MosaicSegmentedControl`,
   `PlaceholderNodeView` and the context menu all do this now.
2. `MosaicColorTokens.resolve(tint:)` is **cached per tint** — it used to rebuild
   ~18 colours on every access, including inside the canvas redraw path.

Chrome card and menu plate both lost their 1px border (depth is shadow only),
matching the Telegram reference.

### `MosaicButton`

`MosaicComponents/MosaicButton.swift` replaces the stock `NSButton`s in the
chrome card. Same construction rules as the menu and picker: flat fill, no
stroke, interaction shown by stepping the surface.

| Style | Normal | Hover | Pressed |
|---|---|---|---|
| `.primary` | `accent` | `accentHover` | `accentPressed` |
| `.secondary` | `controlSurface` (700/100) | `…Hover` (600/200) | `…Pressed` (500/300) |
| `.plain` | clear | `controlSurface` | `controlSurfaceHover` |
| `.destructive` | `controlSurface` + `danger` text | `dangerMuted` | `dangerPressed` |

Chrome uses `.secondary` for *New note* and `.destructive` for *Delete*.
Destructive stays quiet until engaged — red content on the ordinary control
plate — rather than shouting with a filled red button.

`danger` is the only role that leaves the slate hue: `#F26D6A` on dark (4.5:1 on
`slate800`) and `#C83A34` on light (5.1:1 on white).

The button is a real control, not a styled view: accessibility role and label,
space/return activation, focus-ring mask, drag-off-to-cancel, and it drops out
of the key loop when disabled. Six tests in the new `MosaicComponentsTests`
target cover those.

## Note tiles (first real tile kind)

Tiles were all `PlaceholderNodeView` — the app had no content. The note tile is
now real, which also puts the first genuine load on the tier system.

**The three tiers are now genuinely different views** (`NoteNodeView.swift`):

| Tier | View | Cost |
|---|---|---|
| `.thumbnail` | title only | one label |
| `.preview` | title + body via `NSTextField` | static text, no text system |
| `.live` | title + `NSTextView` | full text system |

`NodeRenderTierResolver` used to return `.live` for `isFocused || isSelected`.
It is now **focus only** — selection alone must not promote a tile, or select-all
would spin up one live view per visible tile (an NSTextView today, a PTY once
terminals land). `CanvasNodeHostView` tears the old content view down on a tier
change rather than updating in place, since the tiers aren't the same class.

**Zoom scales content instead of reflowing it.** `CanvasTransform.viewRect`
multiplies width/height by zoom, so the host view's *frame* shrinks — content
inside was laying out at natural point size in a smaller box. Invisible with
placeholder rectangles; wrong the moment there is real text (at 50% zoom you'd
get half a box of full-size text, reflowed and clipped). Fix is contained to
`CanvasNodeHostView`: the host keeps the scaled frame, so hit-testing and
culling are untouched, but the content view is laid out at **world** size and
scaled by a layer transform, with `contentsScale` raised to stay crisp.

**Content is plain text**, not an archived attributed string, and
`NoteTextView.isRichText = false`. `Agents.md` calls for a data-oriented agent
surface — an RTF blob in the `content` column would be opaque to it. Rich text
would have to be a separate presentation layer over plain storage.

**Interaction rules settled here** (these were the open questions):

- A **single click** activates the tile (resolved on mouse-up). Dragging a tile
  never puts a caret in it.
- Esc, clicking another tile, or clicking empty canvas ends editing.
- `NoteTextView.menu(for:)` returns nil so the canvas create menu wins over the
  text system's spelling menu — one context menu on the canvas.
- Delete key now deletes the selection (it was a stubbed empty `if`). It can't
  fire while editing, since the text view is first responder and eats the key.
- External state never overwrites in-progress typing (`isUserEditing` guard).

**Persistence:** `Tile.content` column + `CanvasNode.content`. Writes are
debounced 600 ms on their own cancel ID (`CancelID.persistContent`), so a burst
of typing collapses into one write without delaying geometry saves.
`NoteContentTests` covers the round-trip, the debounce collapse, and that
re-sending identical text is a no-op.

## Conventions

- **No Chinese in code** — comments, identifiers, test names and user-facing
  string literals are all English, so localisation stays possible. Owner's call,
  2026-08-08. UI strings are marked `// TODO: localize` pending a String Catalog.
  Conversation happens in Chinese; `Documentation/` keeps its existing Chinese.

## Terminal tile · session store (implemented)

`TerminalSessionStore` (MosaicCanvas) owns `LocalProcessTerminalView` instances
keyed by node ID. `TerminalNodeView` is now a thin shell that **borrows** the
session while on screen: it attaches on `.live`, detaches (`removeFromSuperview`
only) otherwise, and never terminates. The canvas is free to destroy and rebuild
that shell — culling and tier changes do exactly that — without the shell noticing.

Ownership sits in `MosaicRootViewController`, above `canvasController`, because
that controller is rebuilt on phase change and (later) Room switch.

Sessions end **only** on explicit tile deletion
(`CanvasWorkspaceViewController.deleteSelection`) or app exit. Deliberately not
garbage-collected against the current snapshot: a Room switch also empties the
snapshot, and that must not kill anyone's shell.

`TerminalSessionTests` (8 tests) covers: session starts only at `.live` (so
opening the app spawns nothing), survives culling as the *same* instance,
survives tier drop, reattaches rather than restarting, ends on close, notes stay
disposable, and — the premise the design rests on — a **detached terminal keeps
reading its PTY**, with output produced off screen still present after reattach.

**Tiers mean something different for terminals.** A terminal's cost is its
*process*, not its pixels — once the shell is running, drawing it is nearly free.
So losing focus takes the keyboard, not the picture:

| Tier | Terminal |
|---|---|
| `.live` | attached, holds the keyboard, starts the shell if needed |
| `.preview` | attached and still updating if a session exists; a never-opened tile stays a placeholder and does **not** spawn a shell |
| `.thumbnail` | detached — too small to read |

A visible-but-unfocused terminal would otherwise swallow every click, so
`TerminalNodeView.hitTest` returns nil unless the tile is `.live`, letting the
canvas keep mouse events for selection and dragging.

**Black border fixed.** SwiftTerm's `nativeBackgroundColor` setter only repaints
the emulator palette; the view's own layer keeps what `setupOptions()` gave it,
which is black. The character grid is a whole number of rows and columns, so the
remainder showed that black through as a frame. `TerminalNodeView.applyColors`
now sets `terminal.layer?.backgroundColor` explicitly, inside a
`withEffectiveAppearance` block so dynamic colours resolve before SwiftTerm
converts them straight to sRGB.

**Focus survives culling too.** Detaching from the window drops first responder,
so a tile being typed into came back keyboard-dead — you had to click empty
canvas and click it again. Both `TerminalNodeView` and `NoteNodeView` now
reclaim first responder from `viewDidMoveToWindow()` (and after `apply`) whenever
they are at `.live` and on screen, since `.live` *means* this node is the focused
one. `syncHostViews` also adds the host to the canvas **before** updating it, so
content views see a real window and can restore window-scoped state.

**Testing trap worth remembering:** SwiftTerm delivers PTY data on the main
queue. Under Swift Concurrency the MainActor owns the main thread, so
`RunLoop.run(until:)` never drains those blocks and a working terminal looks
completely dead — no output, no `processTerminated`, even though
`LocalProcess.running` is true. Tests must `await` (e.g. `Task.sleep`) instead.
Test suites use `/bin/sh -i` rather than the login shell to skip dotfiles.

## Terminal tile · first pass (SwiftTerm wired up)

`SwiftTerm 1.16.0` is now a dependency of `MosaicCanvas`, and
`TerminalNodeView.swift` hosts a real `LocalProcessTerminalView`. Tiers mirror
the note tile: title only at `.thumbnail`, a status line at `.preview`, a live
shell at `.live` (i.e. only when focused, so opening the app does not spawn
shells). The shell is `$SHELL -l` so the child inherits PATH from the profile;
`environment: nil` lets SwiftTerm supply `TERM=xterm-256color` and friends.

**This pass deliberately keeps the known defect** — it is built on the plain
content-factory model, so culling kills the shell. The point was to get it
running before designing the session store. `teardownTerminal()` is where the
process dies.

Swift 6 note: SwiftTerm's `LocalProcessTerminalViewDelegate` has no `@MainActor`
annotation, so the conformance is declared `@preconcurrency`.

## Terminal tile · investigation

**Library: SwiftTerm** (MIT, v1.16.0 2026-08-07, actively maintained). Provides
AppKit `TerminalView`, `LocalProcessTerminalView`, a UI-agnostic `Terminal`
engine, and a fully UI-independent `LocalProcess` (PTY). Proven in Secure
Shellfish / La Terminal / CodeEdit. **libghostty is not viable yet** — the
embedding API is explicitly unstabilised; only `libghostty-vt` (sequence parsing
and terminal state, no rendering, no PTY) exists today, C/Zig, signatures in flux.

**The blocker is Mosaic's canvas, not the library.** `TerminalView` always
constructs its own `Terminal` and cannot adopt an existing engine, while the
canvas destroys host views on viewport culling.

`ViewportCullingTests` measures the current behaviour (it will need inverting
once terminals are real — that is the point of keeping it):

| Verified | Result |
|---|---|
| Tile leaves the visible rect | whole host subtree detached from the window |
| Canvas is the only owner | content view is **released** (weak ref goes nil) |
| Tile returns | a **brand new** instance is built; old state unrecoverable |
| Node kind | irrelevant — terminals get no special treatment |
| Cull boundary | visible world rect expanded by 64pt |

So a terminal built like the note tile would have its shell killed by *panning
the canvas*, long before any Room switch. A session store is mandatory, not
optional.

Implementation note found while testing: `syncHostViews` calls
`removeFromSuperview()` on the **host**, so the content view keeps its
`superview` (the host) and only `window` goes nil. Check `window`, not
`superview`, when asking "is this still on the canvas".

**Owner's requirements** (2026-08-08): terminals must survive panning and Room
switches; they are expected to die on app relaunch (matches the existing
"PTY/runtime is not persisted" decision). Room switching does not exist yet
(`RoomStore` only has `loadOrCreateActiveRoom`), but `MosaicRootViewController`
destroys `canvasController` wholesale on phase change — so the session store has
to live **above** the canvas, or it dies with it.

Still to settle before building: Esc must reach the shell (conflicts with the
note tile's Esc-to-exit rule), scroll wheel must switch between canvas pan and
scrollback by focus, `Tile` needs a `workingDirectory` column, and the preview
tier should render the last N lines from the `Terminal` buffer. Also note the
app is **unsandboxed** (empty entitlements) — which is what makes spawning a
shell possible; enabling App Sandbox later would break it and rule out the Mac
App Store without a helper process.

## Tile interaction

Mouse-down over a tile now resolves three different gestures, all decided from
the same event (`InfiniteCanvasNSView`, `TileInteractionTests`):

| Gesture | Result |
|---|---|
| Click (moves ≤ 3pt) | activates the tile — resolved on **mouse-up**, so a drag can win instead |
| Drag | moves the tile, never activates it |
| Drag from the bottom-right 16pt handle | resizes; origin stays put, size follows |

Resize reports through the existing `nodesMoved` frame-update path — a resize and
a move are both just a new frame — so persistence needed no changes. Minimum tile
size is 120×80. The diagonal cursor comes from `NSCursor.frameResize` (macOS 15+),
rebuilt from `resetCursorRects` and invalidated whenever `syncHostViews` runs.

**Content views are no longer rebuilt on a tier change.** They handle tiers
internally — a note swaps its own label for a text view, a terminal attaches or
detaches its session — so `CanvasNodeHostView` keeps the view across tier
changes. Rebuilding made terminals blink and cost notes their keyboard focus.
Two consequences worth knowing:

- `update()` now sizes the content view **before** filling it
  (`layoutContent()` → `layoutSubtreeIfNeeded()` → `updateContentView`). Content
  that lays itself out from its own bounds — the terminal derives rows and
  columns that way — must never see a placeholder size first.
- `TerminalSessionStore.session(for:initialSize:startingIfNeeded:)` takes the
  real display size, and `TerminalNodeView` defers attaching until the tile has
  one. Previously the store hard-coded 400×240, so a terminal appeared at that
  size for a frame and visibly snapped.
- Because the view survives a tier change, nothing implicitly drops first
  responder any more, so `TerminalNodeView` now explicitly hands the keyboard
  back to the canvas when it falls below `.live`. A test caught this.

**Hit-testing splits each tile three ways** (`NoteNodeView` /
`TerminalNodeView`):

- **Title bar** → always the canvas, so an *active* tile can still be dragged.
- **Bottom-right handle** → always the canvas, so content can't swallow resize.
- **Everything else** → the content view when `.live`, the canvas otherwise.
  That last rule is what makes a single click activate: an inactive tile lets
  the click fall through to the canvas.

This also fixed **scrolling inside tiles**. An earlier `hitTest` override
returned nil for every non-`.live` tile to let clicks through, which also blocked
scroll wheel and made the scroller un-draggable. Now an activated tile hands the
content view everything, so scrolling and the scroller work.

## Room → Workspace → Tile

**One room is one canvas.** A workspace is not a separate page you switch to —
it is a **region drawn on that canvas**, bound to a project folder. This was
corrected after a first pass built workspaces as swappable scenes; the evidence
was in the schema all along, since `Workspace` has always carried
`originX / originY / width / height`, and Campus words it as "Tiles inside an
area … inherit its project folder".

```text
Room       one infinite canvas, one viewport, one background style
Workspace  a rectangle on that canvas, bound to a directory
Tile       a node on the canvas; free unless a region contains it
```

**Membership is geometric, not stored intent.** A tile belongs to whichever
region contains its *centre*, resolved topmost-first so overlapping regions
behave like draw order. It is recomputed on every save, so dragging a tile into
or out of a region changes what it belongs to. `Tile.workspaceID` is therefore
**nullable** and is a derived cache; `Tile.roomID` is what actually owns it.

**What this changed:**

- `RoomStore` loads *all* of a room's tiles, never a workspace's subset.
  `activateWorkspace` records focus and returns the same canvas either way.
- Selecting a workspace in the sidebar **moves the camera** (`focusRegion`) and
  records focus. It no longer reloads anything. Only crossing to a *different
  room* swaps the canvas, and that path still flushes the outgoing one first.
- `outlineWithLiveCounts` counts by geometry for the loaded room, so a badge
  moves as you drag a tile across a region boundary.
- A terminal opens in the folder of the region containing it
  (`workingDirectoryForNode`), falling back to the store default when free.
- New regions are placed centred on the current viewport
  (`AppFeature.newRegionFrame`). A workspace with a zero frame has never been
  placed: it appears in the tree but is not drawn.
- The canvas draws regions in `regionLayer`, between the background and the
  tiles: a soft accent plate, hairline border, and the workspace name.

### Layouts

`WorkspaceLayout` (MosaicCore) is freeform plus eight grids. Everything except
freeform is just columns × rows; `slots(in:)` returns the rectangles, inset for
padding, gutters and the region's title. Dropping a tile into a laid-out region
snaps it to `slot(forDropAt:in:occupied:)` — the nearest slot, preferring one no
other tile already sits in, so a drop into a busy region doesn't stack tiles.
Picking a layout re-flows the tiles already inside; free tiles are untouched.

The picker lives **one level down** in the canvas context menu, matching Campus.
`MosaicContextMenuItem` now takes a `submenu` and an `isChecked` flag, and the
menu **drills down in place** rather than flying a panel out sideways — Esc walks
back up one level and only closes at the root. `MosaicContextMenu.selectForTesting`
and `.goBackForTesting` drive that without synthesising clicks.

### Drag, drop and z-order

- Dragging tiles over a region **highlights it** as a drop target
  (`dropTargetRegionID`), so the drop is not a guess.
- Clicking a tile raises it to the front, which is also the persisted `zIndex`
  order, via `nodesReordered`.
- Terminals fall back to the **room's** folder (`Room.directoryPath`) when the
  tile is free, and override it per session when inside a region.
- New regions are placed by `freeRegionFrame(near:avoiding:)` — a square spiral
  outward from the viewport centre until nothing overlaps — and the camera then
  centres on it. Dropping a region on top of existing work would bury it.

**Still open:** regions cannot yet be moved or resized on the canvas — they are
placed once, on creation. `CanvasFeature.regionsChanged` is the action that will
carry that when the interaction is built.

### New-room sheet (`RoomEditorViewController`)

Two source types, matching Campus: **Folder** and **Git worktree**, chosen with
`MosaicSegmentedControl`. Only Folder is implemented. The worktree side shows its
real fields (git folder, base branch, worktree name) so the shape is visible, but
carries a notice and keeps Create disabled — showing a working-looking form that
silently does nothing would be worse. `RoomDraft.directoryPath` already reports
the repository path for the worktree case, so the folder binding is ready.

**Where new-room / new-workspace can be started:** the sidebar `+` button and its
context menu, and — this is what was missing — **right-clicking empty canvas**,
which now offers *New workspace…* below the tile kinds. That travels through
`CanvasWorkspaceViewController.onCreateWorkspace`, since creating a workspace
belongs to `AppFeature`, not `CanvasFeature`.

### Sidebar is a floating card

`NSSplitViewItem(sidebarWithViewController:)` installs the system's translucent
sidebar material, which showed through as a grey frame around our own panel. It
is a plain `NSSplitViewItem` now; the column paints `canvasBackground` and the
panel is inset 8pt with a corner radius and shadow, so it reads as a card
floating on the canvas rather than a grey gutter. `MosaicOutlineView` is
transparent so it doesn't stack a second plate on the panel.

### New-workspace sheet

Modelled on Campus's "New area" sheet. Three new components, following the
Telegram reference doc's instruction to derive the design language rather than
copy TGUIKit code (its equivalents are `Modal.swift`, `CheckBox.swift`):

- `MosaicSheetViewController` — centred panel over a dimmed backdrop, with
  header (icon/title/subtitle/close), a content slot and a footer. Deliberately
  **not** `presentAsSheet`, which slides from the title bar and takes its chrome
  from the system; this owns the plate so it carries the palette. Esc cancels.
- `MosaicTextField` — explicit normal/hover/focused border states rather than
  the system focus ring.
- `MosaicCheckbox` — a real control: keyboard focus, space/return, accessibility.

`WorkspaceEditorViewController` collects name, directory (with **Browse** via
`NSOpenPanel` and **New folder** via `NSSavePanel`) and an *Open as new room*
toggle that changes what gets created entirely — a room bound to the folder
instead of a workspace in the current one. Create is disabled while the typed
directory doesn't exist. Wallpaper from the reference is deliberately deferred.

**The directory is the point.** It now flows
`Workspace.directoryPath` → `RoomSnapshot.workspaceDirectory` →
`AppFeature.State.activeWorkspaceDirectory` →
`TerminalSessionStore.useWorkingDirectory(_:)`, so a terminal tile opened in a
workspace starts its shell in that workspace's folder. Only *new* sessions are
affected; a running shell has its own working directory and is left alone.

**Not done yet**: switching workspace doesn't yet suspend or hide terminals
belonging to the workspace you left (their views are simply not on the new
canvas, and the sessions keep running, which is the intended behaviour but
untested end-to-end). Renaming is in the store but has no UI.

## Architecture touchpoints

- **App shell:** `Mosaic/` + `MosaicRootViewController` uses SwiftNavigation/`observe { }` for AppKit ← store.
- **AppFeature:** loads room on `viewAppeared`, scopes `CanvasFeature`, persists on viewport settle / nodes moved / background / create / delete.
- **CanvasFeature:** in-memory nodes + viewport + selection; `createTile(kind:at:)` / `deleteSelection`.
- **Theme:** `MosaicTheme` / `MosaicColorTokens` — interaction fills from tint.

---

## Uncommitted paths (high level)

- Persistence: Records, RoomStore, Schema rewrite; tests under `MosaicPersistenceTests/`
- Features/Canvas/Components as above + `MosaicContextMenu.swift`
- Context-menu fix + visual pass: `MosaicContextMenu.swift`, `InfiniteCanvasNSView.swift`,
  `CanvasWorkspaceViewController.swift`, `MosaicApplicationDelegate.swift` (DEBUG hook),
  `Package.swift` (test dep), `Tests/MosaicCanvasTests/ContextMenuPresentationTests.swift`,
  `Tests/MosaicCanvasTests/MenuSnapshotDump.swift`
- Palette: new `MosaicComponents/MosaicPalette.swift`; rewritten `MosaicTheme.swift`
  colour tokens; `MosaicPanel.swift`, `MosaicSegmentedControl.swift`,
  `CanvasNodeContent.swift`, `InfiniteCanvasNSView.swift` re-pointed at the tokens
- New `MosaicComponents/MosaicButton.swift` + `CanvasChromeView.swift` using it;
  new `MosaicComponentsTests` target (`Package.swift`) with `MosaicButtonTests.swift`
- `MosaicCore/MosaicBrand.swift`: tint changed from the legacy purple `#413A67`
  to the palette's `accent500` `#2D74CC`
- Note tiles: new `MosaicCanvas/NoteNodeView.swift`; `CanvasModels.swift`
  (`CanvasNode.content`, tier rule), `CanvasNodeHostView.swift` (world-size +
  scale), `CanvasNodeContent.swift`, `CanvasSceneSnapshot.swift` (3 new
  callbacks), `InfiniteCanvasNSView.swift`, `CanvasFeature.swift`,
  `AppFeature.swift` (debounced content save), `Records.swift`, `Schema.swift`,
  `RoomStore.swift`; new `Tests/MosaicFeaturesTests/NoteContentTests.swift`
- README Campus layout + `Scripts/diff`, `Scripts/launch`
- Architecture doc hierarchy update

Do **not** commit unless the user asks.

---

## Dev loop

```sh
# From repo root
Scripts/run          # rebuild + launch
Scripts/launch       # launch last build only
cd MosaicPackage && swift test
xcodegen generate && open Mosaic.xcodeproj
```

---

## Suggested next tasks (priority) — HISTORICAL / OUTDATED

> **Do not treat this list as current guidance.** It dates from early handoff
> writing and has been overtaken by later work (undo exists, agent surface is
> complete, note editing and context menus landed, etc.). Prefer the newest
> sections at the **top** of this file and the docs under `Documentation/`.

1. ~~**Undo.** Still absent…~~ (shipped)
2. ~~Node-specific menu…~~ (largely shipped)
3. ~~Tile title rename…~~
4. `marqueeLayer` in `InfiniteCanvasNSView` may still be dead code — verify
   before acting.
5. Terminal tile live PTY polish (sessions exist; product depth is open).
6. ~~Keep agent surface data-oriented…~~ (MCP surface is live; keep it semantic)

---

## Claude Code start prompt (paste) — HISTORICAL

```text
# Outdated starter prompt from early handoff. Prefer the newest HANDOFF sections.
Continue Mosaic at /Users/anderson/Developer/Swift/Mosaic.
Read HANDOFF.md and Agents.md first.
Don't commit unless I ask.
```
