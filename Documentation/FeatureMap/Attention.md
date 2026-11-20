# Attention, soundtrack, and profiles

Runtime signals on top of the canvas. Attention is not a row in SQLite and
not an undo step: a relaunch starts quiet (`TileAttention.swift`).

## attention.status

- **What:** A process tile (`terminal` or `agent`) shows a status dot and, for waiting, a title-bar tag.
  - `quiet` — default. A shell at a prompt with no explicit signal stays quiet.
  - `running` — the foreground process has left the shell, or there is recent output. Agents cannot set this; the PTY does.
  - `waiting` — BEL, or MCP `mosaic_set_tile_status`. An opt-in silent heuristic exists and must stay off by default.
  - `succeeded` / `failed` — process exit. Clears on focus or after a short decay.
- **Code:** `MosaicPackage/Sources/MosaicCore/TileAttention.swift`, `MosaicCanvas/TileAttentionStore.swift`, `TileAttentionDot.swift`, `TileAttentionTag.swift`. Dot accessibility labels: Waiting, and the other status names from `TileAttentionDot.accessibilityLabel`.
- **Reach:** Dots appear on tiles that carry a process. No menu creates a status.
- **Prove:** MCP `mosaic_set_tile_status` with `waiting`, `succeeded`, `failed`, or `clear`. `mosaic_read_canvas` includes the runtime status. A grok (or other) REPL that still owns the TTY is running, not waiting. Tests: `MosaicCanvasTests/ProfileNavigationTests.swift` (pill copy), attention store tests if present under `MosaicCanvasTests`.

## attention.pill

- **What:** Chrome chip that counts every waiting tile in the app and can jump rooms. Hidden at count 0. Label “N waiting”. Shows the next waiter’s avatar and name. Key cap text is `⌥``.
- **Code:** `AttentionPillView.swift`, `TileAttentionCopy.pillLabel`. Jump handler `onJumpNextWaiting` → oldest waiting tile, skipping the current one when another exists.
- **Reach:** The pill sits left of the soundtrack control on `CanvasWorkspaceNSView`. Click jumps. Chord ⌥\` .
- **Identifiers:** No accessibility identifier found. `UIDriver` alias `waiting` matches an accessibility label containing “waiting”.
- **Prove:** Set two tiles waiting via MCP, `mosaic control.click id=waiting`, `window.shot`, then `camera.info` / `mosaic_read_canvas` for which tile is focused. `control.click` is scheduled and returns before the click finishes (`scheduleClickControl`).

## attention.mru

- **What:** ⌥Tab swaps the two most recently focused tiles and glides the camera. The HUD accessibility label is “Switch tile”.
- **Code:** `TileFocusMRU.swift`, `MosaicFeatures/FocusMRU.swift`, focus-switch HUD in the root controller.
- **Reach:** ⌥Tab. View menu **Switch Tile** has no key equivalent.
- **Prove:** `mosaic focus.bounce` (false when fewer than two tiles are in the MRU). Tests: `FocusSwitchHUDTests.swift`.

## attention.path-focus

- **What:** A pill left of the waiting pill names the file just pointed at in a Files or Git tile. Activating it returns there.
- **Code:** `PathFocusPillView` on `CanvasWorkspaceNSView` (`onPathFocusActivate`). `MosaicCore/RoomPathFocus.swift`.
- **Reach:** Select a row in Files or Git.
- **Prove:** `mosaic tile.row` then `window.shot`. **Uncertain:** the pill’s accessibility label string was not copied into this map; read `PathFocusPillView` before matching it in `control.click`.

## soundtrack

- **What:** One song for the whole app, not a room setting and not a tile kind. The database stores the catalog binding (kind, id, title, artist, url, optional artwork template). Playback is in-process `ApplicationMusicPlayer`. The picker is a sheet; choosing a cover or title binds and plays; Done closes the sheet. Switching rooms does not switch songs.
- **Code:** `MosaicCore/RoomSoundtrack.swift`, `SoundtrackTransportView.swift`, `SoundtrackPopover.swift`, `SoundtrackToolbarButton.swift`, `MosaicFeatures/MusicAppPlayback.swift`.
- **Reach:**
  - Toolbar **Soundtrack** (tooltip “Show Now Playing; Choose a Soundtrack with ⌘U”).
  - View → **Soundtrack…** (⌘U) opens the picker (`mosaicSoundtrack`).
  - Transport on the canvas: accessibility labels **Previous Track**, **Pause Soundtrack** / play, **Next Track**. The grouped label looks like “Soundtrack, Playing, \<name\>” (tests in `SoundtrackTransportTests.swift`).
  - Picker lists use accessibility labels such as “See all \<feed\>”, “Load more \<feed\>”, “Retry \<feed\>”.
- **Prove:** MCP `mosaic_list_soundtracks` and `mosaic_set_soundtrack` (empty `catalog_id` clears). They need Music authorization and a library; they do not open the sheet. UI: `control.click id=soundtrack`, `sheet.info`. Hearing playback needs a signed Mac with a Music library. `SystemMusicPlayer` is unavailable on macOS; do not drive Music.app. Brand red is limited to the header note and the hero play badge.

## profiles

- **What:** A reusable identity on a tile: callsign, role, chassis (Classic, Visor, Cyclops, Cat, Satellite, Arcade), color, robot avatar, optional working instructions. Shown on tile chrome, the MRU HUD, the waiting pill, and the jump palette.
- **Code:** `AgentIdentityPickerViewController.swift`, `MosaicComponents/AgentAvatarView.swift`, `AgentFaceCard.swift`, `AgentIdentityPill.swift`, `MosaicCore/RobotAvatarTraits.swift`.
- **Reach:** Any tile’s gear → **Profile…** (`mosaic.tile.profile`). The sheet is about 880pt wide, title from the picker (the file comment calls it Agent Identity Studio).
- **Prove:** Open the gear menu and `menu.select id=mosaic.tile.profile`, then `window.shot` and `sheet.info`. Persistence is on the tile / profile model; `mosaic_read_canvas` should show the profile fields after save. **Uncertain:** the exact MCP arguments for editing a profile were not listed in the tool-name sweep (`mosaic_update_tile` retitles and can rewrite a note body). Do not assume a profile field is writable through MCP without reading that tool’s schema.

## attention.inspector

- **What:** The inspector’s Activity row repeats waiting state for the workspace’s process members, or for a tile subject whose kind `carriesProcess`.
- **Code:** `InspectorViewController` attention label `mosaic-inspector-attention`. Member cells mention “Shown temporarily” when a folded workspace reveals one (tested in `InspectorTests.swift`).
- **Reach:** ⌥⌘I with a workspace or process tile selected.
- **Prove:** Set a status, show the inspector, read the Activity label in a screenshot. The label is selectable text with that accessibility id.
