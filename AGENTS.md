# Mosaic agent guide

## Purpose

Build a native macOS spatial development workspace inspired by Campus, using
AppKit + SwiftUI. Treat the project as local-first and make structured data-layer
operations available to agents instead of attempting to mirror every UI action.

## Before making changes

Read these documents in order:

1. `Documentation/Mosaic · Vision & Scope.md`
2. `Documentation/Mosaic · Campus Feature Inventory.md`
3. `Documentation/Mosaic · AppKit SwiftUI Tech Map.md`
4. `Documentation/Mosaic · Architecture & Data Model.md`
5. `Documentation/Mosaic · Decisions & Open Questions.md`

Use `Documentation/Mosaic · Telegram Component Reference.md` when working on
visual language or reusable macOS controls.

When working on **external apps as tiles**, window streaming, ScreenCaptureKit,
or click-through into other processes, also read:

6. `Documentation/Mosaic · Window Stream Investigation.md`
7. `Demos/WindowStreamDemo/README.md` (standalone spike; not part of the app target)

**Workflow recipes are removed.** Do not reintroduce `prReview`,
`mosaic_run_workflow`, Open PR Review…, slot layouts, or findings tools.
Worktree… bootstraps a checkout; drop a URL for a PR page. The tombstone is
`Documentation/Mosaic · Workflow Recipes.md`. Camera settle policy for dense
rooms still lives in `Documentation/Mosaic · Handoff · Post Batch C.md`.

When working on **drag alignment guides**, a digital-rain / toy tile, or
locking Mosaic with Touch ID, also read:

10. `Documentation/Mosaic · Handoff · Alignment Guides & Digital Rain.md`

When working on **room soundtrack**, MusicKit, or a canvas song poster,
also read:

11. `Documentation/Mosaic · Handoff · Room Soundtrack.md`
    and `Design/Redesign/Soundtrack Picker 提案（离线版）.html` when
    changing the picker sheet.

Do not add a music tile kind. Soundtrack is an app property. Playback
is in-process `ApplicationMusicPlayer` (set the queue, `play()`, then
`playbackRate = 1` if it returns paused). Do not bring Music.app
forward. `SystemMusicPlayer` is still unavailable on macOS.
Brand red marks the header note and the hero play badge only — picker
controls stay on the app accent.

When working on **user-bound surfaces** (web URL / window bind at create,
`createBoundSurface`, or one-shot `mosaic_create_tile`), also read:

12. `Documentation/Mosaic · User-bound Surfaces.md`
13. `Documentation/Mosaic · Handoff · User-bound Surfaces.md`

Do not fold soundtrack into `createBoundSurface`. Binding a page or
window is a separate line from the app's song.

When working on the **attention layer** (tile status, waiting pill, BEL,
`mosaic_set_tile_status`, MRU, glance overview), also read:

14. `Documentation/Mosaic · Handoff · Attention Layer.md`
15. `Documentation/Mosaic · Attention Layer & Lobby.md`
16. `Design/Redesign/注意力层 设计（离线版）.html`

Status is runtime only — not SQLite, not undo. Waiting needs an explicit
signal. The pill counts every waiting tile and can jump rooms. A grok (or other
agent) REPL that still owns the TTY is **running**, not quiet and not
waiting. Do not turn the silent heuristic on by default. Do not
reintroduce 10pt type.

**Companion is parked.** Do not add an iOS target, a Remote server, or
transcript tailing. Vendor remotes already continue an agent session
from the phone; the draft mixed that with a Mosaic attention pager.
Rethink the shape before any implementation. The snapshot is
`Documentation/Mosaic · Companion.md`.

**WriteField is a sibling app, not Companion and not a Mosaic target.**
It needs iPadOS + macOS, but that must not become an iOS destination on
`Mosaic.app`. Shared context is a future root `.xcworkspace` plus portable
SPM products (circuit routing, geometry, attention, MusicKit binding
model). Do not put WriteField in this app, do not import AppKit canvas
into it, and do not keep two git worktrees as the normal way of working.
Read `Documentation/Mosaic · WriteField.md` before changing package
platforms, adding an app target, or sharing wire/soundtrack code. Product
docs stay in `/Users/anderson/Developer/write-field` — do not copy them
here. WriteField-prep work in this repo starts at **M0**: extract
`MosaicGeometry` (circuit routing + canvas geometry), keep Mosaic.app
macOS-only, prove that product on iOS Simulator. Do not compile
`MosaicCore` / Canvas / Features for iOS.

When working on the **marketing tour film**, Muse-grammar plates, 2D feature-form
icons, or the guitar-drum preview, also read:

24. `Documentation/Mosaic · Handoff · Tour Film 2D Forms.md`
25. `Design/Redesign/Tour Film · Muse Grammar.md`
26. `Design/Icons/forms-2d/README.md`

Do not go back to the isometric Blender candy for new film work. Do not commit
the Team Ghost mp3. Do not edit Palmier Timeline 1; the preview lives on the
`guitar-drum` timeline. The in-app proof reel stays
`Documentation/Mosaic · Product Tour.md`.

When working on **tile pop-out windows** (a terminal tile in its own window,
`poppedOutTiles`, `TerminalPopOutWindows`, `mosaic_pop_out_tile`), also read
`Documentation/Mosaic · Tile Pop-out Windows.md`. Pop-out is runtime only —
not SQLite, not undo — and closing the window returns the terminal to the
canvas; it never closes the tile.

When working on **UI redesign**, design tokens, selection language, workspace
chrome, `MosaicTheme` scales, or **tile chrome** (title bar, ⌘ badge, empty
state, NodeView metrics), also read:

17. `Documentation/Mosaic · Handoff · UI Redesign.md`
18. `Design/Redesign/Mosaic 设计检视.dc.html` (original audit)
19. `Design/Mosaic Design Audit.dc.html` (living step board)
20. `Design/Redesign/Mosaic Tile 检视（离线版）.html`
21. `Design/Redesign/Mosaic Tile 设计图（离线版）.html`
22. `Design/Redesign/Canvas Chrome 提案（离线版）.html` (canvas configuration card)
23. `Design/Redesign/Sidebar 设计（离线版）.html` (sidebar modes, rows, menus)

Do not invent a second palette. Expand `MosaicTheme` and walk surfaces onto
it. Do not reintroduce 10pt type or radius 5 / 8 / 12 / 13. Tile design
mocks are schematic: apply the principles on the current implementation;
do not replace live content with the drawings.

Do not re-prove ScreenCaptureKit feasibility from scratch, and do not redesign
the `windowStream` tile from first principles. Both are settled: single-window
capture ships in the app, true window reparenting is not available on public
APIs, and click-through is deliberately left in the demo. The investigation
document explains why each of those is the way it is.

## Builds and disk space

Do not invent a new `-derivedDataPath` per task. Every one of those kept a
full DerivedData plus a 1 GB copy of the SwiftPM checkouts, and `.build`
grew past 50 GB.

- App builds and xcodebuild tests for verification:
  `Scripts/agent-build build` or `Scripts/agent-build test -- <xcodebuild args>`.
  The build folder is deleted when the run ends; a failure keeps its log
  under `.build/AgentBuilds/logs/`.
- A build the user will launch: `Scripts/agent-build build --slot app`. The
  slot is reused (incremental) and kept; one run per slot at a time.
- Package tests: `Scripts/agent-build swift-test -- <swift test args>`. It
  reuses `MosaicPackage/.build`. Never pass `--scratch-path` / `--build-path`:
  each is a new multi-GB copy, and the script refuses them.
- `Scripts/release` archives published files to `.release-archive/` and keeps
  removes the snapshots under `.build/Releases/` after a successful run (a
  release is rebuilt from its commit when needed).
- `Scripts/build-cleanup report` / `prune` show what is there and what would
  go; only `prune --apply` deletes. Never `rm -rf` inside `.build` by hand,
  and never delete `.release-archive/`.

## Current technical direction

- UI shell: AppKit with SwiftUI where it provides clear leverage.
- Persistence: SQLiteData.
- Architecture: feature-oriented state and dependencies; use TCA selectively,
  especially for workflows that benefit from explicit effects and testing.
- Canvas: prioritize viewport culling, bounded live views, and measured
  performance over a purely SwiftUI implementation.
- Agent integration: keep MCP operations small, semantic, and data-oriented.

The repository is still in the research phase. Do not invent settled decisions
where the decision log marks an item as open.
