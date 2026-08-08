# Handoff · Mosaic (Grok → Claude Code)

**Date:** 2026-08-07  
**Branch:** `main` (many **uncommitted** local changes — nothing of this session is committed yet)  
**Repo:** `/Users/anderson/Developer/Swift/Mosaic`  
**Read first:** `Agents.md` then docs under `Documentation/` in the order listed there.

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

## Suggested next tasks (priority)

1. **Undo.** Still absent, and it gets more expensive with every action added.
   Deleting a tile is currently irreversible.
2. Node-specific menu (delete / rename) vs empty-canvas create menu.
3. Tile title rename (inline, reusing the note editing pattern).
4. `marqueeLayer` in `InfiniteCanvasNSView` is **dead code** — created, styled
   and themed, but nothing sets its path or unhides it. There is no rubber-band
   selection; dragging empty canvas pans, which conflicts with the chrome's own
   "space-drag pan" hint. Either wire it up or delete the layer.
5. Terminal tile — the tier system and the world-size/scale content path are now
   proven, so a PTY at `.live` has somewhere to live.
6. Keep agent surface data-oriented (MCP later); no UI event mirroring.

---

## Claude Code start prompt (paste)

```text
Continue Mosaic at /Users/anderson/Developer/Swift/Mosaic.

Read HANDOFF.md and Agents.md first. Uncommitted work is intentional.
Right-click create menu is fixed and verified (see RESOLVED section).

Next: node-specific context menu (delete / rename) when right-clicking a tile,
create menu only on empty canvas. Then note tile text editing.

Use Point-Free patterns already in tree (TCA observe, SQLiteData Room→Workspace→Tile).
Run Scripts/run after changes (kill any running Mosaic first — `open` won't relaunch).
Don't commit unless I ask.
```
