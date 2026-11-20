# Tiles

Every tile kind is a case of `CanvasNodeKind` in
`MosaicPackage/Sources/MosaicCore/CanvasModels.swift`.
Creation goes through `AppFeature` / `CanvasFeature`, whether the click came
from a menu or MCP `mosaic_create_tile`.

Shared title-bar buttons (accessibility labels, from each `*NodeView`):
**Tile Settings**, **Maximize** / **Restore**, **Close**. Some kinds add a
leading button (Copy, Reload, Refresh, Bring App To Front).

The gear opens `tileSettingsEntries` in
`MosaicPackage/Sources/MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift`,
except Files and Git, whose gear opens a card stack.

Common gear rows:

| id | Title | When |
| --- | --- | --- |
| `mosaic.tile.profile` | Profile… | Always |
| `mosaic.tile.rename` | Rename tile… | Kind is not self-titling (`sticky` and `text` name themselves from the first line) |
| `mosaic.fit-tile` | Fit tile | Not maximized |
| `mosaic.tile.open-space` | Move to open space | Always |
| (membership) | Connect / move / disconnect workspace | `WorkspaceMembershipMenu` |
| `mosaic.move-room…` | Move to room | Other rooms exist |
| `mosaic.lock` | Lock Mosaic | `rain`, `drops` |
| `mosaic.clone.right` | Clone right | Always |
| `mosaic.clone.bottom` | Clone below | Always |
| `mosaic.shortcut.add.<digit>` | Add ⌘N | A digit in 1…9 is free |
| `mosaic.shortcut.remove` | Remove ⌘N | This tile owns one |
| `mosaic.shortcut.full` | All shortcuts in use | Disabled when 1…9 are taken |

Right-click on empty canvas (or the ⌘N sheet) creates tiles. Debug:
`mosaic tile.create kind=<rawValue> x=… y=…` opens that menu and selects the
row. For an agent, `kind` is the tool and `agent=claude|codex|grok`
(optional `viaSubmenu=true`).

`mosaic tile.chrome id=<node> title=<accessibility label>` clicks a title-bar
button. `mosaic tile.edit` focuses an editable body. `mosaic tile.text` reads
visible text.

## tile.note

- **What:** Titled document. Body is editable. Title is independent of the body (sidebar can name it). Copy puts the body on the pasteboard.
- **Code:** `MosaicPackage/Sources/MosaicCanvas/NoteNodeView.swift`.
- **Reach:** Create menu / ⌘N **Note** (id `note`). Title bar **Copy Note**.
- **Prove:** `tile.create kind=note`, `tile.edit`, `type text=hello`, `tile.text`. MCP `mosaic_update_tile` can set title and body without typing. Tests: `NoteEditingMenuTests.swift`.

## tile.sticky

- **What:** Colored sticky. Self-titling from the first line. Editable body.
- **Code:** `StickyNodeView.swift`, `MosaicCore/StickyColor.swift`.
- **Reach:** **Sticky note** / sheet title **Sticky Note** (id `sticky`). **Copy Note** on the title bar.
- **Prove:** Same typing path as notes. Rename is absent from the gear (`isSelfTitling`).

## tile.text

- **What:** Compact label. Hugs its text, does not take a workspace slot (`occupiesLayoutSlot` is false), and does not activate on the first click. Self-titling. The view’s only title-bar button is **Tile Settings**. There is no Maximize or Close button on `TextNodeView`. ⌘W still closes the focused tile, and the gear menu still has the shared rows (profile, fit, clone, shortcut).
- **Code:** `TextNodeView.swift`, `MosaicCore/TextTile.swift`.
- **Reach:** **Text** (id `text`).
- **Prove:** `tile.create kind=text`, then edit and `type`. `tile.chrome` with title `Maximize` or `Close` should fail to find a button on this kind.

## tile.terminal

- **What:** A real PTY (SwiftTerm) in a tile. Output and the process keep running when the tile is off-screen or the window is parked. Attention status applies (see Attention).
- **Code:** `TerminalNodeView.swift`, `TerminalSessionStore.swift`, `MosaicPackage/Sources/MosaicFeatures/Agent/TerminalRuntimeClient.swift`.
- **Reach:** **Terminal** (id `terminal`). Lobby action id `terminal`. Inspector add-tile calls it **Shell**.
- **Prove:** MCP `mosaic_start_terminal`, `mosaic_send_terminal_input`, `mosaic_read_terminal` are the semantic path and work in Release. UI proof: `tile.create kind=terminal`, `type`, `tile.text` or `wait.text`. A prompt sitting idle is **quiet**, not waiting.

## tile.agent

- **What:** A terminal tile that launches Claude, Codex, or Grok (`AgentTool.command` is the raw value). Promoted on the top-level create menu: Claude and Codex. The **Agent** submenu lists all three, including Grok. Each tile has its own conversation. Profile (name, color, robot avatar) is per tile; working instructions exist on the identity sheet.
- **Code:** `MosaicCore/AgentTool.swift`, `AgentProfile.swift`, `MosaicFeatures/Agent/AgentIdentityPickerViewController.swift`, `AgentSeedField.swift`, `MosaicAgentServer.swift`.
- **Reach:** Create menu ids `mosaic.agent.claude`, `mosaic.agent.codex`, `mosaic.agent.grok`. Lobby action id `mosaic.agent`. Gear **Profile…**.
- **Prove:** `tile.create agent=claude x=… y=…`. The process must be on `PATH`. Identity sheet tests live under `MosaicFeaturesTests` (search `AgentIdentity`). **Uncertain:** README says Claude prompts for identity before creation; this pass did not re-trace that branch. The gear path to `AgentIdentityPickerViewController` is the one named here.

## tile.web

- **What:** In-process web view. Creating **Web…** asks for an address. Gear section **Page**: Reload, Back, Forward, Open in browser. Title bar **Reload Page**, **Back**, **Forward**.
- **Code:** `WebNodeView.swift`, `WebSessionStore.swift`, `MosaicCore/Web.swift`.
- **Reach:** Menu id `web` (titles “Web…”, sheet “Web Page”). Gear ids `mosaic.web.reload`, `mosaic.web.back`, `mosaic.web.forward`, `mosaic.web.open-externally`.
- **Prove:** MCP `mosaic_create_tile` with `url`, or `mosaic_set_web_address`. `https` is assumed when the scheme is omitted (`parseWebAddress`). UI: `tile.chrome` for Reload. Loading a page needs network. Scroll: `mosaic scroll`.

## tile.files

- **What:** Directory tree plus a read-only preview. Configuration is JSON in the tile `content` (`FilesTileConfiguration`). Gear opens cards **Files configuration** (root subdirectory, placeholder `src/lib`) and **Tile settings**, not the plain menu.
- **Code:** `FilesNodeView.swift`, files session store under `MosaicCanvas`.
- **Reach:** Menu **Files** (id `files`). Dropping a folder with Option, or dropping a folder when it does not become a hub, creates one. Title bar **Refresh**.
- **Prove:** `mosaic tile.row` clicks a file row (title / match / index). `mosaic_read_canvas` returns content JSON. Pointing at a file surfaces `canvas.path-focus` (see Attention).

## tile.git

- **What:** Read-only view of a checkout: branch, dirty files, commits versus a base, selected diff. The kind comment says it never mutates the repo. It shows the workspace’s checkout, or the room’s if it has no workspace; `rootPath` keeps identity when moved across rooms and is not a per-tile folder picker.
- **Code:** `GitNodeView.swift`, `MosaicCore/GitTile.swift`, `MosaicFeatures/GitWorktree.swift` (worktree *creation* is separate).
- **Reach:** Menu **Git** (id `git`). Gear cards titled **Git** and **Tile settings**. Title bar **Refresh**.
- **Prove:** `tile.row` on a file or commit. Inspector **Load Git Context** is the workspace-level snapshot, a different control (`mosaic-inspector-git-refresh`). Needs a git directory.

## tile.image

- **What:** Picture tile pointing at a file on disk. Mosaic does not copy a file drop; it stores the path. Inline pasteboard images are the exception (written under Application Support).
- **Code:** `ImageNodeView.swift`, `CanvasFileDrop`.
- **Reach:** Drop an image. Not in the ⌘N sheet.
- **Prove:** `mosaic file.drop` of a PNG, then `canvas.tiles` shows kind `image`.

## tile.code

- **What:** Read-only text of a source file, capped at 200_000 bytes (`CanvasFileDrop.maximumTextBytes`). Title keeps the extension.
- **Code:** `CodeNodeView.swift`. Title bar **Copy File Contents**.
- **Reach:** Drop a text or source file. Not in the ⌘N sheet.
- **Prove:** `file.drop` of a `.swift` file, `tile.text`.

## tile.windowStream

- **What:** Pixels of another app’s window via ScreenCaptureKit. Mosaic does not embed the window and does not click into it. Binding stored on the tile is bundle id, app name, and window title (`WindowStreamBinding` in `content`). The live `CGWindowID` and stream are runtime-only.
- **Code:** `WindowStreamNodeView.swift`, `WindowStreamSessionStore.swift`, `WindowRuntimeClient.swift`. Product decision: `Documentation/Mosaic · Window Stream Investigation.md`.
- **Reach:** Menu **Window…** / sheet **Window** (id `windowStream`). Gear: **Bind window…** or **Change window…** (`mosaic.window.choose`), **Bring app to front** (`mosaic.window.focus-source`, disabled when unbound or source missing), **Disconnect** (`mosaic.window.unbind`). Title bar **Bring App To Front**.
- **Prove:** MCP `mosaic_list_windows`, `mosaic_bind_window`, `mosaic_focus_window_source`, `mosaic_unbind_window`. Listing windows needs Screen Recording, and the grant usually applies only after relaunch. A Linux VM cannot capture. Click-through exists only in `Demos/WindowStreamDemo`, not in this menu.

## tile.rain

- **What:** Matrix-style digital rain. The tile does not lock the app by itself; **Lock Mosaic** on its gear uses the digital-rain lock scene.
- **Code:** `RainNodeView.swift`, `MosaicCore/RainNoise.swift`.
- **Reach:** Fun submenu and ⌘N section Fun, title **Digital Rain** (id `rain`).
- **Prove:** `tile.create kind=rain`, `window.shot`. `mosaic tile.rain` does not target this kind. `rainPlateControl` in `InfiniteCanvasNSView` only walks `drops` tiles.

## tile.drops

- **What:** Particle rain. Empty content means medium. Intensity Light / Medium / Heavy (`RainIntensity`). Thunderstorm toggle (accessibility **Thunderstorm**, bolt icon) is shown for heavy rain; lightning is active only when intensity is heavy and the toggle is on.
- **Code:** `ParticleNodeView.swift`, `WeatherRainView.swift`, `MosaicCore/RainIntensity.swift`.
- **Reach:** Fun → **Rain** (id `drops`). Intensity control accessibility label **Rain intensity**. Gear **Lock Mosaic** uses the particle-rain lock scene.
- **Prove:** `mosaic tile.rain id=medium` (also `light`, `heavy`) or `id=thunderstorm` (aliases `thunder`, `storm`; the toggle is returned only while `isStormToggleVisible`). Optional `title=` narrows which drops tile. The command is scheduled on the next main-queue turn (`scheduleClickRainControl`). Configuration round-trips through tile `content` as `RainTileConfiguration`. `window.shot` for the picture.

## tile.noise

- **What:** White noise. Audible while Mosaic is open and unlocked, including when the tile is off-screen or in another room.
- **Code:** `NoiseNodeView.swift`, `MosaicCore/WhiteNoise.swift`.
- **Reach:** Fun → **White Noise** (id `noise`).
- **Prove:** Create the tile and confirm a session exists in the noise session store. Hearing it needs the Mac’s audio output. **Uncertain:** there is no control-socket command that asserts “sound is playing”; a shot of the tile only shows the chrome.

## tile.placeholder

- **What:** Dashed placeholder tile.
- **Code:** Kind `placeholder`, system image `rectangle.dashed`. Rendered through the generic node content path.
- **Reach:** ⌘N section More, and the create menu after a separator. Title **Placeholder**.
- **Prove:** `tile.create kind=placeholder`, `canvas.tiles`.

## tile.shortcuts

- **What:** ⌘1–⌘9 focus that tile’s camera. ⇧⌘0–⇧⌘9 select a workspace. One owner per digit.
- **Code:** `CanvasNode.shortcutDigits` (1...9), `CanvasWorkspace.shortcutDigits` (0...9), monitors in `MosaicRootViewController`.
- **Reach:** Gear **Add ⌘N**, or inspector shortcut popup for a workspace (`mosaic-inspector-shortcut-picker`). MCP `mosaic_set_tile_shortcut`, `mosaic_set_workspace_shortcut`.
- **Prove:** `MosaicFeaturesTests/TileShortcutTests.swift`. Debug: `mosaic workspace.shortcut digit=1` for the workspace chord (goes through the chord driver). Tile digits: **Uncertain** whether a dedicated control command exists; `names` in `ControlCommand` lists `workspace.shortcut` and not a tile-digit command. Use the real ⌘1–9 on a Mac, or MCP `mosaic_focus_tile` for the camera result without the key.
