# Handoff · Alignment guides & digital rain

> **Session 2026-08-13.** After using the Release install, the owner listed
> five follow-ups. 1–5 are implemented (guides + rain + explicit Mosaic lock).

**Branch:** `main`  
**Read in order when resuming:** `Agents.md` → this file →
[`Mosaic · Telegram Component Reference.md`](./Mosaic%20%C2%B7%20Telegram%20Component%20Reference.md)
(for guide chrome) →
[`Mosaic · Decisions & Open Questions.md`](./Mosaic%20%C2%B7%20Decisions%20%26%20Open%20Questions.md)
(do not invent a plugin system).

---

## Already done this session (do not re-do)

| Item | Status |
| --- | --- |
| 1. Git tile always probed `$HOME` | **Shipped** `4120931`. `TileDirectory.inherited(workspace → room → home)`; room folder is set *before* first render. |
| 2. Fit for tiles | **Shipped** `4120931`. Gear **Fit tile**, View ▸ **Fit**, **⌘0** (selection union, else active workspace). Hidden while maximized. |
| 3. Move workspace / tile to another room | **Shipped** this commit. `RoomStore.moveWorkspace` / `moveTiles`; gear, region menu, sidebar. Lands on dest open space. No undo, no MCP. Tests: `MoveToRoomTests`, `RoomOutlineTests`. |
| Sidebar: click a free tile in another room, highlight jumps to the room header | **Shipped** this commit. `pendingSidebarFocusTileID` applied inside `workspaceActivated`; outline suppresses `onSelect` during programmatic reload. `SidebarTests.selectingAFreeTileInAnotherRoomKeepsTheTileHighlight`. |

Release install to `/Applications` after this session includes move-to-room and the sidebar focus fix, not only `4120931`.

---

## 4. Drag alignment guides

### What Campus does

While dragging a tile or workspace, Campus draws temporary vertical and
horizontal guides (pink / cyan in the reference screenshot) when an edge or
center lines up with another tile or workspace. The dragged object eases onto
that line within a small threshold. Guides vanish on mouse-up.

### What Mosaic has today

- Laid-out workspaces snap a dropped tile **to a slot on release**.
- Freeform drag is unconstrained. No mid-gesture snap, no painted guides.
- “Snap” in the canvas code is slot adoption, not sibling alignment.

### Product

- Show guides while dragging a **tile** or a **workspace region**.
- Align against: other tiles’ edges and centers; other regions’ edges and
  centers. Not the viewport, not the grid.
- Threshold: start around 6 world points; tune by feel. One strongest
  horizontal and one strongest vertical match at a time (Campus does not draw
  a forest of lines).
- Color: current workspace **accent**, or a dedicated pair if accent disappears
  on the grid. Do not copy Campus pink unless it still reads on Mosaic’s
  background.
- Guides are **runtime only**. They are not persisted, not undoable, not an
  MCP surface.

### Implementation (settled)

This is canvas hot-path work. Keep it out of TCA.

| Piece | Where |
| --- | --- |
| Match + snap | `InfiniteCanvasNSView` mid-drag, next to existing live geometry |
| Paint | `CAShapeLayer` (or one overlay view) above the background, below tiles |
| Clear | mouse-up / cancel; also when the drag target set is empty |
| Tests | Pure match function in `MosaicCore` or `MosaicCanvas` (given frames + threshold → guides + snapped origin). Drive the view only if a snapshot dump is needed. |

Do **not** send a store action per mouse-move. The store still learns the
final frame the way it does today (`nodesMoved` / `regionsChanged` on release).
If the live snapshot is adopted mid-drag, keep doing that — just apply the
snapped origin there.

### Non-goals

- Smart guides to the screen / window chrome.
- Persistent “pinned” guides.
- Align-on-resize in v1 (nice follow-up; same matcher, different edges).
- Changing slot-snap for laid-out workspaces.

---

## 5. Digital rain tile and Mosaic lock

### What was asked

Campus has toy tiles (dice, coin). The owner wants a **screensaver-like
tile**, using the Matrix rain from
[junebash/swift-digital-rain](https://github.com/junebash/swift-digital-rain)
(found via [junebash.com/posts](https://www.junebash.com/posts/); the original
write-up is gone, the repo remains). Stretch ideas: use it as a Mac wallpaper,
or lock Mosaic with Touch ID.

### Settled product (this session)

| Choice | Decision |
| --- | --- |
| System wallpaper / `.saver` | **No.** Different target, Spaces / TCC mess, not a tile. |
| First-party rain tile | **Yes.** Same class as sticky — a `CanvasNodeKind`, not a plugin. |
| Plugin / custom-tile system | **Do not start.** Still an open decision in the log. |
| Mosaic lock overlay | **Yes, later in the same slice if the tile is healthy.** `LocalAuthentication` + rain filling the Mosaic window. Not the system lock screen. |
| Dice / coin | Out of scope until rain exists. Same toy-tile slot. |

### What the GitHub repo actually is

- CLI: `swift run digital-rain` — **ANSI terminal effect**, not a SwiftUI /
  Metal / `NSView` you can host.
- **No LICENSE** on the repo (checked 2026-08-13). Do not add it as a package
  dependency. The algorithm (columns, glyphs, fall speed, afterglow) may be
  reimplemented. Credit the author in the handoff / commit if we port it.

### Implementation

**Tile (`kind` e.g. `rain`)**

- New case on `CanvasNodeKind` + create-menu row.
- View: AppKit + `CALayer` (or a small Metal layer if CPU compositing
  stutters). Pause or drop to a still when the node is `.thumbnail` /
  off-viewport — same live/preview/thumbnail rule as terminals.
- No durable content required for v1. Optional later: density, color, seed.
- Tests: kind is offered; default size; culling does not keep a full animation
  budget off-screen.

**Lock overlay (after the tile paints correctly)**

- App-level: a full-window cover, not a tile.
- Unlock with `LAContext` (Touch ID / password fallback).
- Rain reuses the tile’s renderer so there is one implementation.
- Policy still open: when it locks (idle timer vs explicit command). Default
  to an explicit “Lock Mosaic” until someone asks for idle.

### Non-goals

- Replacing the macOS wallpaper or screensaver.
- Accessibility / click-through into other apps (already a non-goal).
- Shipping rain as an SPM dependency on the unlicensed repo.

---

## Suggested order

1. Commit the uncommitted move-to-room + sidebar-focus work if it is still
   dirty when you start. **Done.**
2. Alignment guides — **shipped.** `AlignmentGuides` + mid-drag paint in
   `InfiniteCanvasNSView`. Slot-snap on release unchanged.
3. Rain tile — **shipped.** `CanvasNodeKind.rain`; `DigitalRainSimulation`
   reimplements the junebash algorithm (no dependency). Thumbnail / off-window
   pauses the display link.
4. Lock overlay — **shipped, explicit only.** Mosaic menu **Lock Mosaic**
   (⌃⌘L). Rain covers visible Mosaic windows; Touch ID / password via
   `LAContext`. No idle timer.

---

## Open Issues

Added to [`Mosaic · Open Issues.md`](./Mosaic%20%C2%B7%20Open%20Issues.md):

- **C15** Alignment guides while dragging
- **C16** Digital rain tile (+ optional Mosaic lock)
