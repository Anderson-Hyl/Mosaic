# Handoff · User-bound surfaces

> **Session 2026-08-14.** Owner considered a MusicKit tile, then rejected
> enumerating surfaces. The product move is **binding**, not a new kind.
> Design is written. **PR 1 (human one-shot create) ships in this line.**
> PR 2 (agent parity) is next.

**Branch:** `main`  
**Read in order when resuming:** `Agents.md` →
[`Mosaic · User-bound Surfaces.md`](./Mosaic%20%C2%B7%20User-bound%20Surfaces.md)
(the design; implement from it) → this file.

Room soundtrack / MusicKit is **not this worktree**. The owner is developing
that elsewhere. Do not start it here. Do not add `CanvasNodeKind.music`.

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

**Room soundtrack** (if it lands) is a **room property**, like wallpaper: enter
the room and sound starts. MusicKit is a reasonable implementation *for that*,
not for a Music tile. White noise as a Fun tile is the anti-pattern.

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

---

## Next on this line — PR 2

**Title:** One-shot `mosaic_create_tile` bindings + `mosaic_set_web_address`

Depends on PR 1 (`createBoundSurface` + create-then-bind). Spec is already in
the design doc, section Agent / PR Plan.

| Do | Do not |
| --- | --- |
| Add optional `url` (`kind=web`) and `window_id` (`kind=windowStream`) to `mosaic_create_tile` | Invent `mosaic_bind_surface` |
| Same order: validate → `createBoundSurface` → `windowRuntime.bind` only if `nodes[id]` exists | Bind then create; mint binding JSON without a live `CGWindowID` |
| New small `mosaic_set_web_address` (symmetric to `mosaic_bind_window`) | Loosen `mosaic_update_tile` to take any `content` |
| `read_canvas.web.homepage` = stored URL, not the live navigation | Teach agents to stuff URLs into `content` |
| Keep unbound `mosaic_create_tile` (omit `url` / `window_id`) | Route `prReview` / `storedContent` through the sheet |

Keep `mosaic_bind_window` / `mosaic_unbind_window` / `mosaic_list_windows`.

After PR 2: optional cheap follow-up — drop an http(s) URL from the browser
onto the canvas (today `CanvasFileDrop` only classifies files). Not required
for agent parity.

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
```

Human path: Mosaic Debug → empty canvas → **Web…** / **Window…**.
