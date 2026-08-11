# Handoff · Batch B (canvas interaction polish)

**Date:** 2026-08-11  
**Status:** Batch B **implemented** (B3 / B6 / B7). Batch C remains backlog.  
**Branch:** `main` (local, may still be ahead of `origin/main`)  
**Tip commits at original handoff:**

| SHA | Summary |
| --- | ------- |
| `906ecec` | Polish chrome, cloning, and safe closes for live shells |
| `313b1f2` | Give web tiles a real page, with a durable homepage |

Do not re-implement web tiles, Batch A, or Batch B.

Read in order when resuming: `Agents.md` → this file → code pointers below. Campus inventory / decisions docs only if Batch C is in scope.

---

## What just shipped (do not re-do)

### Web tile (`313b1f2`)
- `MosaicCore/Web.swift` — `WebAddress`, `WebPolicy`
- `MosaicCanvas/WebSessionStore.swift` + `WebNodeView.swift` — real `WKWebView`
- Homepage model: `node.content` is durable homepage; link navigation is session-only; address-bar Return → `.webAddressSubmitted` (undoable)
- Cookies: app-wide `WKWebsiteDataStore.default()`
- Tier: live input; preview keeps already-loaded pages; thumbnail snapshot; max 6 loaded pages

### Batch A + follow-ups (`906ecec`)
1. Close Room menu item `isDestructive`
2. Sidebar context: Delete Workspace / Delete Tile (destructive)
3. Canvas chrome: **removed** New note / Delete; width aligned to picker (248)
4. Rooms `+` → `MosaicIconButton` (fixed 28×28; `MosaicButton` was crushing the glyph)
5. Note + Code title-bar **copy** + bottom **「Copied」** status toast
6. Gear menu **Clone right** / **Clone below** (`CanvasFeature.cloneTile`)
7. **Warn before close** when `terminalSessions.isRunning` — title-bar ×, selection delete, and sidebar free-tile delete

---

## Batch B — do this next

Product feedback from the same use session as Batch A. Three items.

### B3 · Maximize + Mission Control (bug)

**Symptom:** Tile maximized → four-finger swipe (Mission Control) → maximize window shows a **black plate** with only a centered **「Mosaic」** pill; not the tile content.

**Evidence:** user screenshot `~/Desktop/Screenshot 2026-08-11 at 16.35.23.png` (Mission Control grid: dark Mosaic card next to Claude, water wallpaper behind).

**Likely root:** `CanvasWorkspaceViewController` moves the workspace into a dedicated **borderless** `MaximizeWindow` (`canBecomeKey` / `canBecomeMain` overridden). Mission Control samples that window; content/chrome may not be in the hierarchy or not painted for the snapshot.

**Start reading:**
- `MosaicPackage/Sources/MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift` — `MaximizeWindow`, `enterMaximize` / `exitMaximize` (or similarly named), `maximizeWindow`
- How `CanvasWorkspaceNSView` is reparented into the maximize window
- Room pill on canvas (`CanvasRoomButton` / workspace chrome) — may be what Mission Control is showing as the lone pill

**Acceptance:**
- Mission Control thumbnail shows the maximized tile’s content (or at least the same UI the user sees fullscreen), not an empty black frame
- Enter/exit maximize still works; Esc still exits; no regression on region maximize vs tile maximize

**Non-goals:** redesign maximize; click-through into other apps.

---

### B6 · Pin sidebar

**Ask:** Sidebar top gets a **pin** control. When pinned, sidebar **cannot collapse**. Update the canvas **toggle sidebar** control so it reflects pinned / unpinned state (disabled or different glyph when pinned).

**Current wiring:**
- `MosaicRootViewController.toggleMosaicSidebar(_:)` — toggles `splitViewItems.first.isCollapsed`
- Menu: View → Toggle Sidebar **⌃⌘S** (`Mosaic/MosaicApplication.swift`)
- Canvas: `CanvasIconButton` sidebar.leading → `onToggleSidebar` → same toggle
- Split item: `canCollapse = true`, thickness 200–360

**Suggested design (confirm if ambiguous):**
- Pin state: **session-only** first (in-memory on root VC); persistence optional follow-up (`@Shared` / UserDefaults)
- Pinned: `sidebarItem.canCollapse = false` and force `isCollapsed = false`; toggle button no-ops or is visually disabled; menu item reflects state
- Pin control: top of sidebar panel near Rooms header (same row as `MosaicIconButton` +), or next to canvas sidebar button — prefer **sidebar chrome** so pin is discoverable where the tree is

**Acceptance:**
- Unpinned: collapse/expand works as today (button + ⌃⌘S)
- Pinned: cannot collapse via button, gesture, or menu; pin glyph active
- Unpin restores collapse ability

---

### B7 · Keyboard zoom + maximize toggle

**Ask:**
- For the **selected** tile or workspace, **⌘+** / **⌘=** (and optionally **⌘⇧+**) zoom in; **⌘-** zoom out
- Zoom must **keep the subject framed** (camera centers on selection / uses selection as zoom anchor — not zoom toward arbitrary cursor)
- Shortcut to **toggle maximize** on the focused/selected tile (and/or region when a workspace is the subject)

**Existing pieces:**
- Viewport: `CanvasViewport`, `CanvasTransform.zooming(by:anchorViewPoint:)`, `CanvasFeature.fitZoom`, `State.focusTile`
- Gesture zoom already anchors under cursor (`InfiniteCanvasNSView` scroll/magnify)
- Maximize: `.toggleMaximized` / `.toggleRegionMaximized`; chords ⌘1–9 already jump/maximize via local key monitor in root
- Menu key equivalents live in `MosaicApplication` + first responder chain; ⌘-digit uses **local monitor** so it works in the maximize key window

**Suggested shortcuts (product defaults unless user overrides):**

| Chord | Action |
| ----- | ------ |
| ⌘+ / ⌘= | Zoom in about selection |
| ⌘- | Zoom out about selection |
| ⌘⇧+M or plain **F** / **⌘↩** — pick one that does not fight system or editing | Toggle maximize for selected tile; if selection empty and active workspace, toggle region maximize |

Avoid stealing:
- Note/terminal first responders still need typing; prefer **local monitor** with “only when canvas is key and no text field is editing” (same spirit as ⌘-digit monitor)
- Or install menu items that go through the responder chain and no-op when a field is editing

**Acceptance:**
- With a tile selected, ⌘± changes zoom and the tile stays in view (center or fit step)
- With a workspace active / region selected (define “subject” clearly in code), same for region frame
- Maximize toggle matches title-bar maximize behavior
- No zoom while typing in a note or shell (or clearly documented if it does)

**Tests:** unit-test pure zoom math / subject frame if extracted; optional UIDriver later.

---

## Batch C — backlog only (after B)

Not for this handoff’s implementation pass unless B is done and user redirects.

| ID | Campus reference | Notes |
| -- | ---------------- | ----- |
| C-files | Files tile @ `$HOME` / area dir | Tree + preview; settings “Root subdirectory” |
| C-panels | Stacked settings cards on gear | Files config + camera shortcut (+ skip Peer access) |
| C-sticky | Sticky note | 5 colors, hover swatches; create sheet without Audience/Expires |

Screenshots (user Desktop):  
`Screenshot 2026-08-11 at 17.20.24.png` (Files), `17.25.47.png` (stacked settings), `17.31.16.png` / `17.32.45.png` (sticky).

---

## How to run

```sh
# Package
swift build --package-path MosaicPackage
swift test --package-path MosaicPackage --filter '…'

# App (Debug)
Scripts/run          # or: xcodegen generate && xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug -derivedDataPath .build/DerivedData build
open .build/DerivedData/Build/Products/Debug/Mosaic.app
```

Bundle id Debug: `com.stareraadaspace.mosaic.debug`.

---

## Suggested implementation order in the new session

1. **B3** first if maximize is actively broken in daily use (visual/system integration).  
2. **B6** pin (localized UI, low risk).  
3. **B7** keys (touches global input; careful with first responder).

Or **B6 → B7 → B3** if preferring pure app logic before Mission Control debugging.

Commit style in this repo: short imperative subject, optional body with *why* (see `906ecec`, `313b1f2`).

---

## Open Issues touch-ups for the next session

When editing `Documentation/Mosaic · Open Issues.md`:

- **C1** Web tile placeholder → **Fixed** (`313b1f2`)
- Add rows for B3 / B6 / B7 (or link this handoff)
- Note local main may still be unpushed (was **ahead 10** at handoff)
