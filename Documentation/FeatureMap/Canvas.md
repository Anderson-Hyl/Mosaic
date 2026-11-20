# Canvas, rooms, and workspaces

The canvas is an AppKit `NSView` (`InfiniteCanvasNSView`) hosted by
`CanvasWorkspaceViewController`. The TCA store (`CanvasFeature`, `AppFeature`)
owns durable changes. Pointer events stay on the view.

## canvas.camera

- **What:** Pan and zoom an infinite canvas. ⌘0 fits the selection, or the active workspace when nothing is selected. The percent control resets zoom to 100%. Fit in the zoom track fits all tiles (`onFitAll`). Keyboard fit and the track’s Fit button are different subjects — the track calls `onFitAll`; ⌘0 uses `keyboardZoomSubject()`.
- **Code:** `MosaicPackage/Sources/MosaicCanvas/InfiniteCanvasNSView.swift`, `CanvasChromeView.swift`, `MosaicRootViewController` zoom/fit actions.
- **Reach:**
  - Scroll pans. ⌥-scroll or ⌘-scroll zooms. Space-drag pans (space is ignored while maximized). These four are also printed in the canvas card’s shortcut hints (`CanvasChromeView.shortcutHints`).
  - View menu **Zoom In** (⌘=), **Zoom Out** (⌘-), **Fit** (⌘0).
  - Toolbar **Canvas** opens `CanvasControlsPopover` (`mosaicCanvasSettings`). The card’s zoom track accessibility labels: **Zoom Out**, **Reset Zoom to 100%**, **Zoom In**, **Fit All Tiles**. Collapse control: **Collapse Canvas Controls**.
  - Background segment in the same card: **Grid**, **Dots**, **Blank** (`CanvasBackgroundStyle`).
- **Prove:** `mosaic camera.info`, `mosaic camera.to`, `mosaic window.size width=… height=…`, `mosaic window.shot`. MCP `mosaic_set_camera` and `mosaic_set_background_style` (`grid` / `dots` / `blank`) change the model without opening the popover. `control.click id=canvas` opens the card. Tests live under `MosaicCanvasTests` (camera and chrome files).

## canvas.minimap

- **What:** Bottom-right map of the whole canvas: hub markers, small tile marks, viewport outline. Click or drag moves the camera. It is explicitly impressionistic.
- **Code:** `MosaicPackage/Sources/MosaicCanvas/CanvasMinimapView.swift`, owned by `CanvasWorkspaceNSView`.
- **Reach:** Always on the canvas view. Accessibility role image, label **Canvas Overview**, help “Click a place on the map to move the camera there.”
- **Prove:** `mosaic window.shot` and `mosaic camera.info` after a click on the map. **Uncertain:** no accessibility identifier; a script has to hit coordinates.

## canvas.overview

- **What:** ⌥O pulls the camera out to a glance of the room. A tap shorter than 0.22s leaves it locked. A longer hold restores the origin viewport. Clicking a glance card focuses that tile (`onGlance` comment on the workspace controller: “A glance card was clicked in room overview.”).
- **Code:** `MosaicRootViewController` overview methods; glance views in `MosaicCanvas` (`GlanceNodeView` tests exist).
- **Reach:** View → **Overview** (⌥O). Control socket: `mosaic overview.toggle`, `mosaic overview.peek seconds=1`.
- **Prove:** `overview.toggle` returns `open`. `window.shot` while open. Tests: `MosaicCanvasTests/GlanceNodeViewTests.swift`, `FocusSwitchHUDTests.swift`. Synthesized ⌥O via `mosaic key` does not reach the monitor (see Shell chords).

## canvas.selection

- **What:** Click selects. Drag on empty canvas marquees. Delete and Forward Delete delete the selection when the canvas itself is first responder (a focused text view eats the key). Escape cancels an in-progress hub drag, circle connection, or tile drag. Undo restores a delete; a toast offers undo and the tour dismisses it with `toast.dismiss`.
- **Code:** `InfiniteCanvasNSView.keyDown`, `AppFeature` undo.
- **Reach:** Pointer, Delete, Forward Delete, ⌘Z. Context menus on the selection are `graduateMenuEntries`: **Split to New Room…** (`mosaic.graduate.split-room`), **Connect as New Workspace…** (`mosaic.graduate.enclose-workspace`), membership, and move-to-room.
- **Prove:** `mosaic canvas.tiles`, MCP `mosaic_select_tiles`, `mosaic_undo`. `mosaic toast.dismiss` returns `dismissed`.

## canvas.align

- **What:** While tiles are dragged, matching edges draw alignment guides.
- **Code:** `MosaicPackage/Sources/MosaicCore/AlignmentGuides.swift`, drawn from `InfiniteCanvasNSView` (`showAlignmentGuides`).
- **Reach:** Drag a tile until an edge matches another. No menu.
- **Prove:** `mosaic drag` with intermediate frames, then `window.shot` during the drag. **Uncertain:** the control command returns after the gesture; a shot of the guides requires the drag to still be on screen, which `drag` may not leave. A unit test of `AlignmentGuides.match` proves the geometry without pixels.

## canvas.command-drag

- **What:** ⌘-drag on empty canvas sketches a new workspace (comment on `InfiniteCanvasNSView`: “A ⌘-drag in flight: the sketch of a new workspace.”). The canvas card lists the hint “⌘-drag / new workspace”.
- **Code:** `InfiniteCanvasNSView`, `WorkspaceEditorViewController` for the sheet that follows a create.
- **Reach:** Hold ⌘ and drag on empty canvas. Also File-adjacent **New workspace…** in the create menu (`mosaic.new-workspace`), hidden while a tile is maximized.
- **Prove:** Debug MCP tool `mosaic_demo_command_drag_workspace` synthesizes the marquee (DEBUG only, in `MosaicAgentServer`). It is a demo hook, not a product tool to build on. Prefer `mosaic drag` with `modifiers=cmd` if the driver accepts it (`click`/`drag` take a `modifiers` string: cmd, shift, opt, ctrl).

## canvas.drop

- **What:** Dropping onto the canvas creates tiles, or a workspace when the drop is a single folder without Option.
  - One directory, Option up → a workspace hub bound to that folder (`folderHubDropped`). Lobby copy matches this: “Folder → workspace”.
  - Option held, several files, or a non-directory → tiles (`filesDropped`).
  - File kind (`CanvasFileDrop.kind`): directory → `files`, image UTType → `image` (SVG counts as an image), text / source / script → `code`. Other extensions are ignored.
  - `http(s)` URLs and `.webloc` files become web tiles. A bare host without `://` is not a page.
  - A raw image on the pasteboard (GIF or PNG) is written under Application Support `Images/` and becomes an image tile.
  - Paste (⌘V) uses the same classifier. Leftover plain text becomes a note at the viewport center.
- **Code:** `MosaicPackage/Sources/MosaicCanvas/CanvasFileDrop.swift`, `InfiniteCanvasNSView.applyPasteboard`, `AppFeature.canvasFilesDropped`.
- **Reach:** Drag from Finder or a browser. ⌘V.
- **Prove:** `mosaic file.drop paths='["/path"]' x=400 y=300` runs the real dragging destination. Then `mosaic canvas.tiles`. The command fails if a path does not exist.

## canvas.hubs

- **What:** A workspace is a hub on the canvas (circle preview), with member tiles and wires. Tab / ⇧Tab move among hubs when the canvas is key and not in overview or maximize. Return activates the expanded hub.
- **Code:** `WorkspaceCirclePreviewView`, `WorkspaceHarnessController`, `InfiniteCanvasNSView` key handling (`keyCode` 48 and 36/76).
- **Reach:** Click a hub. Accessibility id `mosaic.circleHub.<uuid>`. Label includes the name, tile count, and waiting count (tests expect strings like “Accessible, 0 tiles, 0 waiting”).
- **Prove:** `MosaicCanvasTests/WorkspaceCircleSelectionTests.swift`, `WorkspaceCircleAppearanceTests.swift`. `mosaic hover x=… y=…` returns the workspace id under the pointer when it hits a hub.

## canvas.workspace-menu

- **What:** Right-click on a workspace adds workspace commands after the create list.
- **Code:** `CanvasWorkspaceViewController.createMenuEntries`.
- **Reach:** Right-click the hub or its plate. Rows, when not maximized: **Fit workspace** (`mosaic.fit-workspace`), **Move to open space** (`mosaic.open-space-workspace`). Always (if other rooms exist): **Move to \<room\>** or submenu **Move to room…** (`mosaic.move-room.<uuid>`). **Rename workspace…** (`mosaic.rename-workspace`). **Arrange Radially** (`mosaic.arrange-radially`). **Color** (`mosaic.accent`) with a checked swatch per `WorkspaceAccent`.
- **Menu equivalents:** View → **Move to Open Space** (⇧⌘E). View → **Arrange Workspace Radially** (⌥⌘L) calls `mosaicArrangeWorkspaceRadially`, which returns immediately unless the inspector subject is a workspace. The context-menu row `mosaic.arrange-radially` is the path that does not depend on that subject.
- **Prove:** `mosaic menu.open` / `menu.hover` / `menu.select id=mosaic.arrange-radially`. Context-menu rows set their accessibility identifier to the item id (`MosaicContextMenu.swift`).

## canvas.workspace-sheet

- **What:** Creating or editing a workspace collects a name and a source: folder, git worktree, or empty. Worktree runs `git worktree add` and binds the new sibling checkout `<repo>-<name>`. **Open as new room** creates a room bound to that path instead of a hub in the current room.
- **Code:** `MosaicPackage/Sources/MosaicFeatures/WorkspaceEditorViewController.swift` (`WorkspaceDraft`).
- **Reach:** **New workspace…**, sidebar **New Workspace**, ⌘-drag, lobby **Worktree…**, create-menu **Worktree…** (`mosaic.worktree`).
- **Prove:** `mosaic sheet.info` and `sheet.row` while the sheet is up. Worktree creation needs `git` and a repository. DEBUG tool `mosaic_demo_submit_workspace_editor` submits the sheet programmatically; treat it as a demo hook.

## canvas.room-sheet

- **What:** A new room is a folder or a git worktree. Fields: Type, Name, Directory (Browse, New folder) or Git folder, Base branch, Worktree name. Notice: “Creates a sibling folder \<repo\>-\<name\> with a new branch of the same name.”
- **Code:** `RoomEditorViewController.swift`. Opened from sidebar add, **New Room**, and `createRoomTapped`.
- **Reach:** Sidebar **Add room**. Sidebar context menu **New Room** / **Room Settings**. Toolbar **Room Info**. Canvas room button (`onRoomSettings`).
- **Prove:** MCP `mosaic_create_room`, `mosaic_update_room`, `mosaic_open_room`, `mosaic_delete_room` (ordinary rooms; the lobby is not deletable). The sheet UI still needs `sheet.info` on a Debug app. `mosaic_delete_room` is not undoable.

## canvas.wallpaper

- **What:** `WorkspaceWallpaper` (none, black, graphite, navy, forest, wine) is stored on the workspace and applied by `CanvasFeature.regionWallpaperChanged`.
- **Code:** `MosaicPackage/Sources/MosaicCore/WorkspaceWallpaper.swift`, `CanvasFeature.swift`. Menu id constants `mosaic.wallpaper` / `mosaic.wallpaper.menu` exist on `CanvasWorkspaceViewController`.
- **Reach:** **Uncertain / no user path found.** `MosaicRootViewController` sets `canvas.onWallpaperRequested = { _ in }`, and nothing in Sources calls `onWallpaperRequested`. Do not document a wallpaper picker as reachable until a caller exists. Room floor style (grid / dots / blank) is `canvas.camera`, a different type (`CanvasBackgroundStyle`).

## canvas.maximize

- **What:** One tile fills a separate window. Title-bar maximize becomes **Restore**. Maximize chrome includes **Workspace Layout**, **Workspace Settings**, and **Exit Full Screen** (`MaximizeOverlays.swift`). Creating a workspace is omitted from menus while maximized. ⌘1–9 and ⇧⌘M still work in that window (`isCanvasShortcutKeyWindow`).
- **Code:** `MosaicRootViewController.mosaicToggleMaximize`, `CanvasFeature` maximize presentation.
- **Reach:** View → **Toggle Maximize** (⇧⌘M). Title-bar button accessibility **Maximize** / **Restore**.
- **Prove:** `mosaic tile.chrome` targeting that label, then `window.shot`. MCP `mosaic_present` fills the window with a tile or returns to the canvas; `mosaic_focus_tile` maximizes when already fullscreen. Those MCP calls do not press the button.

## canvas.inspector

See `shell.inspector` in [Shell](Shell.md). Fit / fold / radial / open-space / accent / shortcut on a workspace are the same operations the hub menu offers, with stable accessibility identifiers on the inspector buttons.

## canvas.open-space

- **What:** Moves a workspace or tiles into open space on the canvas.
- **Code:** `WorkspaceOpenSpace.swift`, `performMoveToOpenSpace`.
- **Reach:** ⇧⌘E. Menu **Move to open space**. Inspector more menu. Tile settings id `mosaic.tile.open-space`.
- **Prove:** `MosaicFeaturesTests/OpenSpaceTests.swift`. Positions before and after via `mosaic canvas.tiles` or `mosaic_read_canvas`.
