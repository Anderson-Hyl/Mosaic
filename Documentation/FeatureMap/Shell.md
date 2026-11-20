# Shell

App lifecycle, menus, toolbar, sidebar, lobby, and the jump palette.
Menu construction is `buildMainMenu` in `Mosaic/MosaicApplication.swift`.
Chord parsing that bypasses the menu (local event monitor) is
`MosaicRootViewController.canvasChromeChord(from:)` and the digit parsers
beside it in `MosaicPackage/Sources/MosaicFeatures/MosaicRootViewController.swift`.
Those canvas chords no-op while a modal sheet is up, the key window is not
the canvas (or the maximize chrome), or the app is locked
(`canvasKeyboardShortcutsAreAvailable()`).

The `mosaic` commands below exist only while a Debug app is running and
`ping` lists them. See `Documentation/AgentVerification.md`.

## shell.window

- **What:** One main window. Closing it with the red light parks Mosaic in the status bar. Sessions keep running. ⌘Q and a Sparkle install are what actually terminate, and termination warns when sessions are still live (`applicationShouldTerminate` in `Mosaic/MosaicApplicationDelegate.swift`).
- **Code:** `Mosaic/MosaicWindowController.swift` (`windowShouldClose` returns false and calls `parkInMenuBar`), `Mosaic/MosaicApplicationDelegate.swift`.
- **Reach:** Red close button. Status item (SF Symbol `square.grid.2x2.fill`, tooltip “Mosaic”): left click shows the window; right click menu is **Show Mosaic** and **Quit Mosaic**. Dock reopen calls `applicationShouldHandleReopen` → `restoreFromMenuBar`.
- **Prove:** Debug: `mosaic app.hide` then `mosaic app.activate`, then `mosaic window.shot`. Confirm the process is still alive after the red close (status item visible). ⌘Q is a different path: `TerminationPrompt.liveSessions` in `MosaicCore/LiveSessionCensus.swift` shows “Quit Mosaic?” and “still running” when a terminal or agent is alive, with buttons **Quit** and **Cancel**. A failed save shows “Couldn't Save Mosaic”.

## shell.about

- **What:** About panel.
- **Code:** `MosaicApplicationDelegate.showAbout` (selector wired from the app menu).
- **Reach:** App menu → **About Mosaic**. No key equivalent.
- **Prove:** Menu row is present in `buildMainMenu`. Opening the panel needs a macOS GUI.

## shell.updates

- **What:** Sparkle “check for updates”.
- **Code:** `Mosaic/AppUpdater.swift`. `makeForCurrentApp()` returns nil in DEBUG, and nil unless the bundle id is `com.stareraadaspace.mosaic`.
- **Reach:** App menu → **Check for Updates…**, only when that factory returns an updater. No key equivalent.
- **Prove:** A Release build with that bundle id shows the item (`Scripts/check-app-updater`, `Scripts/check-update-install`). A Debug build has no item. Those scripts are manual or harnesses; they are not a handoff command.

## shell.hide

- **What:** Standard hide.
- **Code:** App menu item, action `NSApplication.hide`.
- **Reach:** **Hide Mosaic** (⌘H).
- **Prove:** Debug control socket uses `mosaic app.hide` / `mosaic app.activate` because a synthesized ⌘H can miss the menu (`ControlCommand.swift`).

## shell.lock

- **What:** Covers the canvas with a lock plate (digital-rain or particle-rain scene) and asks for Touch ID or password. The locked bit is a file named `locked` in that build’s Application Support folder, so Debug and Release do not share it.
- **Code:** `MosaicPackage/Sources/MosaicFeatures/MosaicLockOverlay.swift`, `MosaicPackage/Sources/MosaicCore/MosaicLockFlag.swift`, `MosaicRootViewController.mosaicLock`.
- **Reach:** App menu → **Lock Mosaic** (⌃⌘L). Tile gear → **Lock Mosaic** (`id` `mosaic.lock`) on kinds whose `lockVisual` is non-nil: `rain` (digital rain) and `drops` (particle rain). Overlay button **Unlock** (`accessibility` label comes from the button title).
- **Prove:** MCP `mosaic_lock` sets the same flag through the reducer. The Touch ID sheet itself needs a Mac with LocalAuthentication; a Linux VM cannot complete it. After unlock, `MosaicLockFlag.isLocked` is false (the file is removed).

## shell.quit

- **What:** Terminates the process. Warns when PTY / agent sessions are still running.
- **Code:** App menu **Quit Mosaic** (⌘Q); status-item **Quit Mosaic**.
- **Reach:** Those menu items.
- **Prove:** `applicationShouldTerminate` in the delegate. Do not quit the user’s real Mosaic as a casual check.

## shell.new

- **What:** Sheet “Choose what to place on the canvas”. Search field, sections Write / Run / Project / Fun / More, double-click or **Add to Canvas**. Cancel is **Cancel**. Footer note: “Double-click an item to add it instantly”.
- **Code:** `NewItemSheetViewController.swift`; section contents `CanvasWorkspaceViewController.newItemSheetSections`.
- **Reach:** File → **New…** (⌘N). Toolbar has no separate New item. Lobby quick-start actions are a smaller set (see `shell.lobby`).
- **Identifiers:** Cell views use the item id (`note`, `sticky`, `text`, `terminal`, `web`, `files`, `git`, `windowStream`, `placeholder`, `mosaic.worktree`, `mosaic.new-workspace`, `mosaic.agent.<tool>`).
- **Prove:** Debug: open with ⌘N (`mosaic key` only if the responder is the canvas — **Uncertain** whether `key` reaches the menu equivalent or only the responder chain). Safer: the control command `tile.create` opens the context menu, not this sheet. For the sheet, `mosaic sheet.info` after ⌘N from a focused canvas. Logic tests: `MosaicPackage/Tests/MosaicFeaturesTests/NewItemSheetTests.swift`.

Items in the sheet (titles from `newItemSheetSections`):

| Section | Items |
| --- | --- |
| Write | Note, Sticky Note, Text |
| Run | Terminal, then every `AgentTool`: Claude, Codex, Grok |
| Project | Files, Git, Worktree, Web Page, Window |
| Fun | Digital Rain, Rain, White Noise |
| More | Placeholder, and **New workspace…** when not maximized |

`image` and `code` are not in this sheet. They are created by dropping files (see Canvas).

## shell.connect-workspace

- **What:** Wraps the current selection as a new workspace. The menu action does not open the workspace editor; it sends `encloseSelectionAsWorkspace` when the canvas is ready, unlocked, and the selection is non-empty. Otherwise it returns.
- **Code:** `MosaicRootViewController.connectSelectionAsNewWorkspace`. Context-menu id `mosaic.graduate.enclose-workspace` (“Connect as New Workspace…”).
- **Reach:** File → **Connect as New Workspace** (⌘G). The same title is on the selection context menu.
- **Prove:** Select two tiles, send ⌘G, then `mosaic canvas.tiles` or `mosaic_read_canvas` shows a new workspace whose members are that selection. An empty selection is a no-op.

## shell.close-tile

- **What:** Closes the focused or selected tile, including its PTY / web / stream session.
- **Code:** `mosaicCloseTile` → `canvasController.closeTile`.
- **Reach:** File → **Close Tile** (⌘W). Title-bar **Close** (accessibility label “Close”) on tile chrome.
- **Prove:** `mosaic tile.chrome` with the close label, or MCP `mosaic_delete_tile` for the model path. `mosaic canvas.tiles` before and after.

## shell.edit

- **What:** Undo and redo of room edits, plus standard text editing when a text view or terminal is first responder.
- **Code:** Edit menu in `MosaicApplication.swift`. Undo/redo actions are `MosaicRootViewController.undo` / `redo`. Cut/copy/paste/select-all use `NSText` selectors.
- **Reach:** **Undo** (⌘Z), **Redo** (⇧⌘Z), **Cut** (⌘X), **Copy** (⌘C), **Paste** (⌘V), **Select All** (⌘A).
- **Prove:** MCP `mosaic_undo` / `mosaic_redo` walk the same history. Paste of plain text onto the canvas creates a note (`InfiniteCanvasNSView.applyPasteboard` → `textPasted` with kind `.note`). Paste of files or URLs follows the drop classifier (see `canvas.drop`).

## shell.sidebar

- **What:** Room → workspace → free-tile outline. Workspace rows show a count; free tiles get their own rows. Empty state offers **New Room**. Bottom of the panel: **Send Feedback…**.
- **Code:** `MosaicPackage/Sources/MosaicFeatures/SidebarViewController.swift`. Persistence of the pin: `AppSettingsStore.loadSidebarPinned` / `setSidebarPinned` (`isSidebarPinned` column). The comment in `SidebarViewController` that calls the pin session-only is stale relative to that store.
- **Reach:**
  - View → **Toggle Sidebar** (⌘\). Tooltip on the canvas button: “Show or hide the sidebar”. Accessibility label **Toggle Sidebar**.
  - Toolbar item **Rooms** (same action).
  - Pin button: accessibility **Pin sidebar** / **Unpin sidebar**, tooltip “Keep sidebar open” / “Unpin sidebar”.
  - **Add room** (accessibility label “Add room”, tooltip “New Room”) → `createRoomTapped`.
  - Unpinned sidebar collapses to an overlay; choosing a row collapses it again (`onChoseCanvasDestination`).
- **Context menu ids** (`SidebarViewController.contextMenuEntries`): `new-room` “New Room”, plus room rows **New Workspace**, **Room Settings**, **Delete Room**; workspace rows **Delete Workspace**; tile rows **Rename Tile…** (omitted for self-titling kinds), **Delete Tile**; pin/unpin room and **Color**.
- **Prove:** `mosaic sidebar.row match=<name>`, `mosaic control.click id=sidebar`, `mosaic control.click id=add-room`. Tests: `MosaicFeaturesTests` sidebar cases and `MosaicComponentsTests` outline tests. **Uncertain:** row accessibility identifiers are `NSUserInterfaceItemIdentifier("MosaicOutlineRow")`, not per-room ids, so `sidebar.row` matches visible title text.

## shell.inspector

- **What:** Trailing inspector. A workspace subject can be edited. A single regular tile is a read-only property pool (kind, path, shortcut, activity). Empty and unsupported selections get a message.
- **Code:** `MosaicPackage/Sources/MosaicFeatures/Inspector/InspectorViewController.swift`, `InspectorSubject.swift`.
- **Reach:** View → **Show Inspector** (⌥⌘I). Toolbar **Show Inspector**. The menu title stays “Show Inspector” in `buildMainMenu`; `MosaicRootViewController` updates validation separately.
- **Identifiers:** Root `mosaic-inspector`. Labels `mosaic-inspector-message`, `-name`, `-summary`, `-directory`, `-git`, `-members`, `-attention` and matching `-caption` ids. Controls: `mosaic-inspector-more`, `mosaic-inspector-add-tile`, `mosaic-inspector-shortcut-picker`, `mosaic-inspector-accent-picker`, `mosaic-inspector-git-refresh`, `mosaic-inspector-fit-workspace`, `mosaic-inspector-fold-workspace`, `mosaic-inspector-edit-identity`, `mosaic-inspector-actions`.
- **Workspace actions:** **Fit** (“Fit Workspace”), **Fold** / **Unfold Workspace**, **Edit…** (“Edit Name and Summary”). More menu: **Move to Open Space**, **Arrange Radially**, **Move to Room**, **Delete Workspace…**. Add-tile popup creates a member near the hub. Member rows can navigate, disconnect, hide (when folded), or move. **Load Git Context** reads a local git snapshot off the main thread.
- **Tile subject:** Read-only. Properties are at most a kind row plus Shortcut (`InspectorSubject.Tile.properties`). No add-tile popup on a tile subject.
- **Prove:** `mosaic inspector.show presented=true` (chord driver; returns `presented`). Then `window.shot`. Unit coverage: `MosaicPackage/Tests/MosaicFeaturesTests/InspectorTests.swift`. Add-tile choices are only Note, Shell, Files, Git, and the three agent tools (`WorkspaceMemberCreation.choices`) — narrower than the ⌘N sheet.

## shell.lobby

- **What:** The lobby is a room. On an empty lobby (no tiles, no workspaces, not maximized, not in overview) a quick-start card is shown: “Drop something to start”, subtitle “Folder → workspace · URL → web tile · Paste → note”, actions, and up to four recent rooms.
- **Code:** `MosaicPackage/Sources/MosaicCore/LobbyQuickStart.swift`, `MosaicPackage/Sources/MosaicCanvas/LobbyQuickStartView.swift`, `MosaicRootViewController.mosaicGoHome`.
- **Reach:** View → **Go to Lobby** (⌥H). Toolbar **Go to Lobby**. Canvas glyph button, accessibility **Go to Lobby**. Quick-start actions: Terminal, Agent, Note, Web, Worktree….
- **Identifiers:** Card `mosaic.lobby-quick-start`. Actions `mosaic.lobby-quick-start.action.<id>` where id is `terminal`, `note`, `web`, `mosaic.agent`, or `mosaic.worktree`. Rooms `mosaic.lobby-quick-start.room.<uuid>`.
- **Prove:** MCP `mosaic_open_room` on the lobby id from `mosaic_overview`, then `mosaic window.shot` on an empty lobby. `shouldShow` is pure and covered by core tests if present; the card’s visibility also depends on overview and maximize flags.

## shell.jump

- **What:** Palette to jump to a tile, room, or action.
- **Code:** `MosaicPackage/Sources/MosaicFeatures/JumpPaletteViewController.swift`.
- **Reach:** View → **Jump to…** (⌘K). Toolbar **Jump to…**. Canvas button accessibility **Jump to**, tooltip “Jump to a tile, room, or action”.
- **Identifiers:** `mosaic.jump-palette`, search `mosaic.jump-palette.search`, rows `mosaic.jump-palette.row.<id>`.
- **Prove:** `MosaicPackage/Tests/MosaicFeaturesTests/JumpPaletteTests.swift`. Debug: invoke ⌘K with the canvas key, then `mosaic sheet.info` / `window.shot`. Return activates a row; Escape dismisses (tests cover the key policy).

## shell.whats-new

- **What:** A tour window of What’s New pages. Can present on launch instead of the main window (`presentWhatsNewOnLaunch`).
- **Code:** `Mosaic/MosaicApplicationDelegate.swift`, `MosaicTourWindowController`, `MosaicPackage/Sources/MosaicComponents/MosaicTour.swift`.
- **Reach:** Help → **What’s New in Mosaic**. Tour chrome: accessibility **Previous page**, **Close tour**.
- **Prove:** Menu item exists. Page content comes from asset catalogs copied by `Scripts/tour-images`. **Uncertain:** the exact page list was not re-read for this map; follow `MosaicTour` callers and `Mosaic/Assets.xcassets`.

## shell.feedback

- **What:** Opens an email to send feedback.
- **Code:** `MosaicApplicationDelegate.sendFeedback`. Sidebar button calls `onSendFeedback`.
- **Reach:** Help → **Send Feedback by Email…**. Sidebar **Send Feedback…** (tooltip “Send feedback by email”).
- **Prove:** Menu and button exist. Actually sending mail needs a macOS mail client. Do not send mail as a verification step.

## shell.toolbar

- **What:** The window toolbar. Default order from `toolbarDefaultItemIdentifiers`: Go to Lobby, Rooms, Canvas, Jump to…, flexible space, Soundtrack, space, Room Info, inspector tracking separator, flexible space, Show Inspector.
- **Code:** `MosaicRootViewController` toolbar delegate, around the `NSToolbarDelegate` extension.
- **Reach:** Each item’s label, symbol, and tooltip are set in `toolbar(_:itemForItemIdentifier:)`. Canvas opens the zoom/background popover (`shell` feature `canvas.controls` in [Canvas](Canvas.md)). Soundtrack tooltip: “Show Now Playing; Choose a Soundtrack with ⌘U”. Room Info tooltip: “Room Info and Settings”.
- **Prove:** `mosaic window.shot` after launch. `control.click` aliases that hit this chrome include `sidebar`, `canvas`, `add-room`, `waiting`, `soundtrack` (aliases are accessibility-label substrings in `UIDriver.controlAliases`).

## Canvas chords

Handled in `canvasChromeChord` or the digit monitors, in addition to any menu item.

| Chord | Feature |
| --- | --- |
| ⌘N | `shell.new` |
| ⌘G | `shell.connect-workspace` |
| ⌘W | `shell.close-tile` |
| ⌘= / ⌘+ | Zoom in (`canvas.camera`) |
| ⌘- / ⌘_ | Zoom out |
| ⌘0 | Fit. Lobby does not use ⌘0 |
| ⇧⌘M | Toggle maximize (`canvas.maximize`) |
| ⇧⌘E | Move selection to open space |
| ⌥⌘L | Arrange the active workspace radially |
| ⌘U | Soundtrack picker |
| ⌘K | Jump palette |
| ⌥H | Lobby |
| ⌥O | Overview: a short press locks it open; holding peeks and restores (`shouldLockOverview`, threshold `focusSwitchHoldDelay` = 0.22s) |
| ⌥` | Next waiting tile (`attention.pill`) |
| ⌥Tab | Focus MRU bounce (`attention.mru`). The View menu item **Switch Tile** has an empty key equivalent; the chord is the monitor, not the menu |
| ⌘1–⌘9 | Camera shortcut of the tile that owns that digit |
| ⇧⌘0–⇧⌘9 | Select the workspace that owns that digit |

⌥O, ⌥Tab, and the workspace digit chord are installed as an `NSEvent` local monitor. `window.sendEvent` never reaches that monitor, so `mosaic key` cannot perform them. The Debug socket calls the same gates through `overview.peek`, `overview.toggle`, `focus.bounce`, and `workspace.shortcut` (`ControlCommand.ChordDriver`, installed next to `ControlServer`).
