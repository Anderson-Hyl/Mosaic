# Handoff · User-bound surfaces

> **Session 2026-08-14.** Owner considered a MusicKit tile, then rejected
> enumerating surfaces. The product move is **binding**, not a new kind.
> Design is written. **PR 1 (human one-shot create), PR 2 (agent parity),
> and the URL drop follow-up ship in this line.**

**Branch:** `main`  
**Read in order when resuming:** `Agents.md` →
[`Mosaic · User-bound Surfaces.md`](./Mosaic%20%C2%B7%20User-bound%20Surfaces.md)
(the design; implement from it) → this file.

Room soundtrack / MusicKit is a **room property** on this branch — see
[`Mosaic · Handoff · Room Soundtrack.md`](./Mosaic%20%C2%B7%20Handoff%20%C2%B7%20Room%20Soundtrack.md).
Do not add `CanvasNodeKind.music`. Do not fold it into `createBoundSurface`.

---

## Product (settled; do not reopen)

Mosaic is the table, not a catalog of Apple frameworks. Official kinds stay
expensive and work-shaped. User freedom is **binding a surface** onto an
existing host:

| Host | Surface | What the user is doing |
| --- | --- | --- |
| `web` | http(s) URL | Nail a page to this room |
| `windowStream` | another app's window | Nail that window's picture |

Wonderful collisions come from sharing a **room**, not from official pairings
(rain × Music). Plugin SDK stays an open question in Decisions — **do not
invent one**. User-authored recipes stay open in Workflow Recipes.

**Room soundtrack** is a **room property**, like wallpaper: enter the room
and sound starts. MusicKit is the implementation *for that*, not for a
Music tile. White noise as a Fun tile is the anti-pattern.

Rain Metal streaks were judged “not quite right” and left as-is this session.

---

## What the sheet is for

The create sheet is **not** a settings form. It makes create **equal bind**:

- Before: menu drops an empty “Web” / “Window” widget; bind is a second edit;
  cancel leaves the empty tile; ⌘Z is two steps.
- After: menu asks what to hang; confirm creates an already-bound tile; cancel
  leaves the canvas unchanged; ⌘Z takes the whole tile.

If the user cannot name a URL or a window, nothing should occupy the table.

---

## Already done — do not re-do

### Design

[`Documentation/Mosaic · User-bound Surfaces.md`](./Mosaic%20%C2%B7%20User-bound%20Surfaces.md)
— reviewed to consensus, owner locked bind vocabulary (2026-08-14). Open
Questions: none.

### PR 1 — human one-shot

Right-click **Web…** / **Window…** → sheet / picker → `createBoundSurface` →
window stream `bind` only if the node exists. Cancel = no tile, no stream.

| Piece | Where |
| --- | --- |
| `BoundSurface`, `WebAddressTarget`, optional `WindowPickerTarget.nodeID` | `AppFeature.swift` |
| `bindSurfaceRequested` / `createBoundSurface` / `webAddressSheetCancelled` | same |
| Placement | `at != nil` → `CanvasFeature.placementFrame`; `at == nil` → `AppFeature.agentPlacementFrame` (shared with `agent.createTile`) |
| URL sheet | `WebAddressSheetViewController` (**Open a page** / **Place page** / *Enter a URL*) |
| Menu + gear **Bind window…** | `CanvasWorkspaceViewController` |
| Create-then-bind, sheet present, undo helper | `MosaicRootViewController` |
| Undo/redo session close | `CanvasUndoSessionClose` — **send sites only** (`undo` / `redo` / toast / `mosaic_undo`). Never observe `canvas.nodes` (room switch would kill the previous room’s `WKWebView` / `SCStream`). |
| Empty-state copy | `WebNodeView` / `WindowStreamNodeView` |
| Picker create subtitle | `WindowPickerViewController` |

Locked copy: *Bind a window to this tile.* / **Bind window** / **Web…** /
**Window…** / **Open a page** / *Enter a URL* / *Bind a page to this tile.*

Verified on device: Debug build, **Web…** → `example.com` → tile titled
`example.com`, address `https://example.com/`, no empty tile first. Window
picker shows the create subtitle; Screen Recording still required to list
windows (pre-existing TCC).

Tests: `BoundSurfaceTests`, `CanvasUndoSessionCloseTests`, plus updated
`WindowStreamTileTests` / `WindowStreamMenuTests` / `WindowStreamTests`.
Related `AppFeatureTests` / `AgentToolTests` / `UndoTests` still pass.

`agent.createTile` **unchanged**. Empty web/window from MCP still works.
`storedContent` still accepts a web URL (`prReview` depends on it). No schema
change. No **Change page…** / **Unbind page**. No Bind submenu.

### PR 2 — agent one-shot

Optional `url` / `window_id` on `mosaic_create_tile` → same
validate → `createBoundSurface` → bind-if-exists order. New
`mosaic_set_web_address`. `read_canvas` reports `web.homepage` (stored, not
live). Unbound create still works. `mosaic_bind_window` kept.

Tests: `AgentToolTests` (one-shot web/window, illegal url, wrong kind, create
failure does not bind, set address, `read_canvas.homepage`).

### URL drop

http(s) from a browser (or as text that already has a scheme) lands as a
bound web tile at the pointer. Files still win when the pasteboard also
has a droppable file. Bare hosts (`example.com`) stay a sheet, not a
drop. Several URLs cascade and undo as one step (`pagesDropped`).

Tests: `ImageDropTests` (classify + land under pointer), `BoundSurfaceTests`
(homepage, cascade, undo, no room).

---

## Next on this line

This line is done. Optional later: Change page… / Unbind page on the web
gear (PR 1 deliberately left those off).

---

## Parallel work (other worktree) — do not collide

Room soundtrack: room-level intent + MusicKit player. Must **not** appear in
the create menu and must **not** be a kind. Likely touches `Room` /
`RoomSettings` / `Schema` / `RoomStore`. Shared hot files if both land:
`AppFeature.swift`, `MosaicRootViewController.swift`. Stay off the create menu
and web/window empty states here.

---

## Do not

- New `CanvasNodeKind` (`bound`, `card`, `music`)
- Plugin / extension SDK
- MusicKit on this branch
- Click-through, window reparent, `SCContentSharingPicker`
- Terminal as a bindable host
- Observe `canvas.nodes` to garbage-collect sessions
- Feature-flag this; Mosaic is single-user local

---

## Resume commands

```sh
xcodegen generate
# Mosaic scheme, Debug — separate bundle / Application Support from Release
swift test --package-path MosaicPackage --filter BoundSurfaceTests
swift test --package-path MosaicPackage --filter CanvasUndoSessionCloseTests
swift test --package-path MosaicPackage --filter AgentToolTests
swift test --package-path MosaicPackage --filter ImageDropTests
```

Human path: Mosaic Debug → empty canvas → **Web…** / **Window…**.
