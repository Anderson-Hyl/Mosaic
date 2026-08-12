# Handoff · Batch C (Files tile, stacked settings, sticky note)

> **Shipped 2026-08-11 (Claude Code).** All three items landed, plus two
> owner-requested improvements queued mid-session (move-to-open-space, tile
> rename). See the results section at the bottom for what deviated from this
> plan and what is still open.

**Date:** 2026-08-11  
**Branch:** `main`  
**Tip after Batch B:**

| SHA | Summary |
| --- | ------- |
| `1b2b669` | Ship Batch B: Mission Control maximize, sidebar pin, keyboard zoom |
| `309f46f` | Write Batch B handoff and mark web tile done in Open Issues |

**Working tree:** clean after Batch B commit. Do not re-implement Batch A/B or the web tile.

Read in order when resuming: `Agents.md` → this file → code pointers below. Use Campus inventory / Telegram component reference only for visual language.

---

## What just shipped (do not re-do)

### Batch B (`1b2b669`) — interaction polish

| ID | What |
| -- | ---- |
| **B3** | Maximize window is titled + `fullSizeContentView` (opaque); host shell `orderOut` while presenting so Mission Control does not show an empty 「Mosaic」 plate. |
| **B6** | Sidebar pin on Rooms header (session-only); `canCollapse = false` when pinned; canvas toggle + ⌃⌘S + menu reflect pin. |
| **B7** | ⌘=/⌘+ zoom in, ⌘- zoom out (about selection or active workspace; works while a tile holds focus); ⇧⌘M toggles maximize; glides via `moveCamera` (~0.28s). |

**Start reading if touching chrome/input:**
- `CanvasWorkspaceViewController` — `MaximizeWindow`, `enterMaximizeWindow` / `exitMaximizeWindow`
- `MosaicRootViewController` — `handleCanvasKeyboardChrome`, `performKeyboardZoom`, `toggleSidebarPin`
- `SidebarViewController` — pin button next to Rooms `+`
- `InfiniteCanvasNSView.moveCamera` — keyboard zoom animation path

### Still settled from earlier sessions
- Web tile is real (`WKWebView` + `WebSessionStore`); homepage in `node.content`
- Semantic MCP vs UI driver split; no click-as-MCP
- Rooms may be free-tile-only; no invented Scratch workspace on open

---

## Batch C — do this next

Product references are **Campus** screenshots on the user Desktop (2026-08-11). Mosaic has no Files or Sticky kinds yet — only `note`, `terminal`, `web`, `agent`, `image`, `code`, `windowStream`, `placeholder`.

Suggested order: **C-files → C-panels → C-sticky** (panels are mostly how Files settings present; sticky is independent).

---

### C-files · Files tile

**Campus ask:** A tile that browses a directory tree with a side-by-side preview.

**Evidence:** `~/Desktop/Screenshot 2026-08-11 at 17.20.24.png`

**UI shape (from screenshot):**
- Title bar: folder icon + **「files」** (or room/folder name), gear, maximize, close
- Split body: **left** expandable directory tree (user home or area root — screenshot shows `ANDERSON` home); **right** file preview (text log content in the sample)
- Path breadcrumb / current file path in the preview header (e.g. `.cabal/logs/build.log`)
- Refresh control on the tree side

**Product defaults for Mosaic (local-first):**
- Root: **room directory** when the room has one; else `$HOME`. Workspace directory can override when the tile sits inside a placed region (same idea as terminal cwd).
- Optional **root subdirectory** relative to that base (see C-panels) — empty means the base itself
- Durable state in `node.content` (or a small structured payload): root override / subdirectory / last selected path — pick one schema and document it
- Preview: start with **text** (UTF-8, size-capped) and **image** previews; binary → short placeholder. No full IDE
- Read-only first (code tile is already path + read-only; write-back is a separate product decision — Open Issues **C3**)

**Start reading:**
- `CanvasNodeKind` + `defaultTitle` / `defaultSize` in `CanvasFeature.swift`
- `DefaultCanvasNodeContentFactory` / `CanvasNodeContent.swift` — how kinds become views
- `Code` tile path model (if any) and `filesDropped` for path conventions
- Room / workspace directory: `AppFeature` roomDirectory / activeWorkspaceDirectory; terminal session cwd
- Create menu: `CanvasWorkspaceViewController.createMenuEntries`

**Acceptance:**
- Context menu / create path can place a Files tile
- Tree lists the configured root; expand folders; select file → preview pane updates
- Survives room switch / canvas rebuild (durable root + selection if modeled)
- Tier policy: live for interaction; preview/thumbnail may freeze or snapshot (match web/code patterns)

**Non-goals:** full Finder, write/delete/rename, iCloud peer sharing, Spotlight-quality search.

---

### C-panels · Stacked settings cards on gear

**Campus ask:** Gear opens **stacked cards**, not only a flat context menu.

**Evidence:** `~/Desktop/Screenshot 2026-08-11 at 17.25.47.png`

**UI shape (from screenshot):**
1. **Files configuration** — “Root subdirectory” text field + helper copy (“Relative to the area directory…”) + Clear / Apply  
2. **Tile settings** — Camera shortcut (existing ⌘-digit assign/remove)  
3. **Peer access** — Campus collab; **skip for Mosaic** (local-first; no multiplayer surface)

**Mosaic mapping:**
- Today: gear → `MosaicContextMenu` via `tileSettingsEntries` (clone, camera shortcut, web/window actions)
- Target: for Files tiles at least, present a **panel stack** (popover or attached panel) carrying:
  - Files configuration (when kind is files)
  - Camera shortcut (all tiles that already support it)
- Other kinds may keep the flat menu until they grow config — do not force a huge redesign for note/terminal on day one unless the panel shell is cheap to reuse

**Start reading:**
- `CanvasWorkspaceViewController.presentTileSettingsMenu` / `tileSettingsEntries`
- `MosaicContextMenu` — keep for right-click create; gear may diverge
- Telegram / component reference for card chrome if needed

**Acceptance:**
- Files gear shows subdirectory field; Apply persists; Clear resets to base directory
- Camera shortcut still assignable/removable from the same presentation
- No Peer access card

**Non-goals:** multiplayer ACL; replacing every gear menu on every kind in one pass.

---

### C-sticky · Sticky note

**Campus ask:** Colored sticky notes distinct from plain notes; quick color swatches on the tile.

**Evidence:**  
- `~/Desktop/Screenshot 2026-08-11 at 17.31.16.png` — green sticky, title “sticky note”, 5 color dots top-right, “By …” footer (author is Campus collab — **optional / skip** for local Mosaic)  
- `~/Desktop/Screenshot 2026-08-11 at 17.32.45.png` — create sheet: body, color row, Advanced (Audience / Expires) — **omit Advanced** for Mosaic

**Mosaic mapping:**
- New kind e.g. `sticky` (or fold into `note` with a content flag — prefer **explicit kind** if chrome and default size differ)
- **5 colors** (yellow, blue, green, pink, purple — match Campus swatches)
- On-tile: hover or always-visible swatches to recolor; body is plain text like note
- Create: either place empty sticky then edit (like note), or a small sheet with body + color + Place/Cancel — **no Audience, no Expires**
- Footer author line: skip unless a local display name is trivial and wanted

**Start reading:**
- `NoteNodeView` — text editing, title-from-body, chrome buttons
- Create menu entries for `.note`
- Theme colors: `MosaicTheme` / accent patterns for swatches

**Acceptance:**
- Create sticky from canvas menu
- Body editable; color persists; 5 swatches work
- Looks like a sticky (filled body color, folded-corner optional polish)
- No collab/expiry UI

**Non-goals:** shared stickies, expiry, peer “By” attribution.

---

## How to run

```sh
# Package
swift build --package-path MosaicPackage
swift test --package-path MosaicPackage --filter '…'

# App (Debug) — close the running Debug app first if you need a fresh binary
xcodegen generate
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug \
  -derivedDataPath .build/DerivedData build
open .build/DerivedData/Build/Products/Debug/Mosaic.app
# or: Scripts/run
```

Bundle id Debug: `com.stareraadaspace.mosaic.debug`.  
Note: `open` on an already-running Debug instance will not pick up a new build until you quit.

---

## Suggested implementation order

1. **C-files** — new kind + tree/preview + directory model (largest product surface).  
2. **C-panels** — Files gear stack (config + existing camera shortcut).  
3. **C-sticky** — independent kind; can parallelize after kind plumbing is clear.

Commit style: short imperative subject, optional body with *why* (see `1b2b669`, `906ecec`).

---

## Open Issues touch-ups for the implementing session

When editing `Documentation/Mosaic · Open Issues.md`:

- Point **After B** / Batch C at this file
- Add C-files / C-panels / C-sticky rows (or keep a single Batch C table linking here)
- Leave Batch B rows as **Fixed**
- Unrelated backlog (W1–W5, T1–T5, C2–C8, …) unchanged unless touched

---

## Results (Claude Code, 2026-08-11) · what shipped and how it deviated

386→475 tests pass (the three pre-existing flaky families — ContextMenu
panels, UIDriver window pick, detached-PTY — still fail only under full
parallel load and pass in isolation; measured at the pre-session HEAD too).
Stickies and Files verified in the running Debug app through the control
socket; the settings cards and swatch clicks are unit-tested but not
pixel-verified (no screenshot access this session).

### Owner improvements first (queued mid-session)

- **Move to open space.** `CanvasFeature.moveToOpenSpace(OpenSpaceTarget)`
  (`.nodes(Set)` block move / `.region(id)` carries contained tiles) reuses
  the agent surface's spiral `freeFrame` search — now hoisted to
  `CanvasFeature.freeFrame`. One action, one memento, one ⌘Z. The
  choreography (`CanvasWorkspaceViewController.performMoveToOpenSpace`) is
  three strictly serialized acts — pull back to show old+new ground (zoom
  floored at 0.36 so terminals keep drawing), let the scene's own 0.22s move
  glide run, push in on the landing — because `moveCamera` holds
  `isInteracting` for its whole glide and a model move sent during one snaps
  instead of gliding. Reduced motion collapses to teleport+fit. Entry points:
  ⇧⌘E (selection, else active workspace), View menu, tile gear, region
  right-click. A tile block lands *outside* every region on purpose:
  membership is geometric, and "declutter" must not quietly re-home tiles.
- **Tile rename.** `AppFeature.tileRename` + `TileRenameViewController`
  (WorkspaceRename pattern), reachable from the tile gear and the sidebar
  tile row's right-click. Self-titling kinds (note, sticky —
  `CanvasNodeKind.isSelfTitling`) are never rename targets; the sidebar and
  gear hide the row for them. Code and Image tiles finally got a gear, which
  also gives them clone / camera shortcut / open space for free.

### C-files

- Kind `files`; durable state is `FilesTileConfiguration` JSON in `content`
  (`rootPath` absolute pin from a folder drop / `rootSubdirectory` relative /
  `selectedPath`), collapsing to empty content while default — the
  WindowStreamBinding pattern. Base directory resolves live per use:
  region dir → room dir (`FilesSessionStore.defaultDirectory`, pushed like
  the terminal store's) → `$HOME`.
- `FilesNodeView`: own lazy `NSOutlineView` (not `MosaicOutlineView`, which
  force-expands every group), `FileSystemItem` lists on demand — dirs first,
  natural order, dotfolders shown (the Campus sample shows them), 300
  entries/dir cap. Preview reuses `CanvasFileDrop.text` (200 KB cap) +
  image preview; binary → placeholder. Selecting a file rewrites the config
  through the note-typing debounce path (not undoable, deliberately).
- **Dropping a folder onto the canvas creates a pinned Files tile** —
  `CanvasFileDrop.kind(of:)` now classifies directories first.
- Expansion state lives in `FilesSessionStore` (session-only), closed
  everywhere the other session stores are.

### C-panels

- New `MosaicCardStack` (MosaicComponents): Campus-style stacked cards in a
  borderless *key* NSPanel child window — same anchor/dismiss mechanics as
  `MosaicContextMenu` (outside click, Esc, app deactivation), key so the text
  field can edit. The files gear presents **Files configuration** (Root
  subdirectory + Clear/Apply; helper copy names the pinned folder when there
  is one; Apply clears `selectedPath` since the old selection may be
  unreachable under the new root) over **Tile settings** (camera shortcut
  add/remove + Rename + Move to open space, so the card stack loses nothing
  the flat menu had). Other kinds keep the flat menu. No Peer access card.

### C-sticky

- Kind `sticky`, explicit — `StickyNodeView` is a NoteNodeView clone on an
  absolute pastel fill (`StickyColor`: yellow/blue/green/pink/purple, fills +
  edge tones + one shared ink, contrast ≥4.5:1 asserted in tests). Color is
  a **new `stickyColorRaw` column via appended v3 migration** — not content
  JSON, so the body stays plain agent-legible text. Body self-titles exactly
  like a note (`noteTitle(for:kind:)`); agents may write sticky bodies
  (`mosaic_update_tile` guard now keys on `isSelfTitling`, and a body write
  re-derives the title so the next keystroke doesn't undo the tool).
- Swatch pill floats over the body's top-right; **post-ship polish (2026-08-12)**
  shows it on hover / selected / live (host tracking + hit-test), not only at
  `.live`. Recoloring is `.canvas(.stickyColorChanged)` — undoable, persisted,
  snapshot-echoed, with optimistic fill on pick.
- No author footer, no Audience/Expires, folded corner skipped.

### Open after this session

- Sticky folded-corner polish.
- Files tile: no directory *watching* — refresh is manual; a dropped-folder
  pin has no UI to unpin (clear it by editing content via agent, or delete
  the tile); `selectedPath` under a renamed folder just shows "file not
  found".
- `mosaic_read_canvas` does not expose `sticky_color`.
- MosaicCardStack is files-only; migrating other kinds' gear menus to cards
  is a product decision, not plumbing.
- The two new kinds appear in agents' `mosaic_create_tile` enum
  automatically; `Scripts/demo-video --smoke` still passes 27 tools (no new
  tools were added).

### Follow-up session (2026-08-12)

See [`Mosaic · Handoff · Post Batch C.md`](./Mosaic%20%C2%B7%20Handoff%20%C2%B7%20Post%20Batch%20C.md): sidebar free-tile order/selection, sticky hover, ghost workspaces, workflow-recipes design, `Scripts/pr-review`, camera settle jank.
