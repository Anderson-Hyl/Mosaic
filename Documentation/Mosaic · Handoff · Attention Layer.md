# Handoff · Attention layer (P0 + P1 + P2 + P3) + Lobby L0 + L1 + L2

> **Session 2026-08-19.** Attention layer on `attention`:
> P0 process-tile status + chrome pill, P1 MRU bounce (⌥Tab), P2
> room overview / glance, P3 jump palette, **L0 lobby**, **L1
> quick-start empty state**, and **L2 graduate menu**. L3 (room
> delete / archive, C8) is **not** started.

**Branch:** `attention`

**Read in order when resuming:** `Agents.md` → this file →
[`Mosaic · Attention Layer & Lobby.md`](./Mosaic%20%C2%B7%20Attention%20Layer%20%26%20Lobby.md)
(product design, still Draft) →
[`Design/Redesign/注意力层 设计（离线版）.html`](../Design/Redesign/注意力层%20设计（离线版）.html)
(1:1 pixels and timing for A–D). E (lobby) L0–L2 are in the app; L3 room delete is still ahead.

Status, the focus stack, and overview are **runtime only**. Do not persist
them, do not put them on undo, do not restore "waiting", MRU, or overview
across launch. Do not invent a second palette: amber and the succeeded
green already live on `MosaicPalette`.

How to try: Debug build (`./Scripts/run`). Start a terminal or agent tile
for status; overview works on any room that has tiles or workspaces.

| Action | Expected |
| --- | --- |
| Idle login shell | Quiet grey 8px dot, no tag, no pill |
| `printf '\a'` | Amber waiting dot + tag; chrome pill `N waiting` left of soundtrack |
| Click the pill or **⌥\`** | Camera fits the oldest waiting tile and clears it |
| Type in that tile | Waiting → quiet |
| Child holds the TTY (e.g. grok printing for 30s) | Running: accent blue, breathe, **no tag**, not in the pill |
| Grok finishes a turn but stays in the foreground | Still running. Its own prompt is not the shell |
| `exit 0` / `exit 65` in the **session** process | Succeeded green / failed red. Leaves on focus or 5 min |
| Child command exits, shell comes back | Quiet, not succeeded |
| Click tile A, then tile B, then **⌥Tab** | Camera glides back to A; another tap returns to B |
| Hold **⌥** and tap **Tab** | HUD of glance cards; further Tab walks; release Option commits; Esc restores the origin viewport |
| **⌥O** or View ▸ Overview | Fit the room (no 0.36 floor); tiles become identity cards; Esc / ⌥O again restores the snapshot viewport |
| Click a glance card | Camera fits that tile and leaves overview |
| **⌘K** / View ▸ Jump to… / chrome search | Palette over a dim; type to filter; ↵ flies into the highlighted row |
| Type `ag` then ↵ | Fits the first matching tile (waiting first among loaded tiles) |
| Highlight a tile and **⌘↵** | Fits then maximizes it |
| Highlight a room / PR Review / Worktree and ↵ | Opens that room or the matching sheet |
| Fresh database / first launch | Lands on **Lobby**: empty free-tile canvas, house row first in the sidebar |
| Open another room, quit, relaunch | Restores that room (`appSettings.lastOpenedRoomID`) |
| Chrome house / **⌥H** / View ▸ Go to Lobby | Opens the lobby. ⌘0 stays Fit |
| Sidebar ▸ Close Room on Lobby | No Close Room item; reducer and store also refuse |
| Pin another room | It sorts under Lobby, never above |
| Empty lobby | Centered quick start: drop invitation, Terminal / Agent / Note / Web / Worktree… / PR Review…, recent-room cards |
| First tile or workspace on the lobby | Overlay leaves. It is not a tile and does not mix with content |
| Click Terminal / Note / Web / Worktree… | Same path as ⌘N (`handleCreateMenuSelection` at the camera center) |
| Click Agent | Same Claude / Codex / Grok menu as the create list |
| Click PR Review… | Opens the PR Review sheet (`prReviewTapped`) |
| Click a recent-room card | Opens that room (lobby is never in the list) |
| Marquee / select tiles, right-click one | Graduate menu: **Split to New Room…** first, Enclose Workspace, Move to room |
| Split to New Room…, name it, Create | New free-tile room gets the selection; you stay here; PTY keeps the same tile id |
| ⌘Z after a split | Tiles return at their old frames; the empty room is deleted |
| Enclose Workspace | New region around the selection (title strip + 12pt pad); membership is the tile centre |

---

## Do not re-do

| Item | Status |
| --- | --- |
| Product slice | **P0 + P1 + P2 + P3 + L0 + L1 + L2 shipped.** A–D as before. E L0: `isLobby`, sidebar first, undeletable, house navigation, first launch lands on lobby. E L1: lobby empty-state overlay. E L2: selection graduate menu (split to new Room, enclose Workspace, existing move to Room). Not L3 (C8 delete). |
| Persistence | **Settled.** `TileAttentionStore` is a sibling of `TerminalSessionStore`. `TileFocusMRU` lives on `AppFeature.State`. Restart is quiet and the stack is empty. |
| Who has a status | `CanvasNodeKind.carriesProcess` — terminal and agent only. |
| Waiting | Explicit only: BEL, `mosaic_set_tile_status`, (later) opt-in heuristic. Heuristic stays **off**. |
| Running | `tcgetpgrp` vs shell `getpgid`, polled ~0.6s. Design also mentions "recent output"; that extra signal is **not** implemented. |
| Succeeded / failed | Session process exit, not a child returning to zsh. SwiftTerm's forkpty path hands a raw `waitpid` status (`65` arrives as `65 << 8`); `TileAttentionStore.normalizedExitCode` decodes it. |
| Pill | Count is waiting tiles **on the loaded room**. 0 hides the whole control. Failed / succeeded / running do not count. v2 can aggregate background rooms. |
| Focus vs input | `focusTile` (any source) clears waiting / succeeded / failed. Keystrokes / `send` clear **waiting only**. Running is unchanged. |
| BEL seam | `MosaicTerminalView` overrides `MacTerminalView.bell`. Do not replace `terminalDelegate`; SwiftTerm 1.16's default is `NSSound.beep()` and `processDelegate` never sees BEL. |
| Chrome zoom | Dot stays 8 **world** points. Inverse-zoom would swim the title bar (`TileChromeZoomTests`). Thumbnail hides buttons, ⌘ badge, and the tag — never the dot. |
| Type | Tag / pill / HUD title use caption **11**, not the mock's 10. |
| Copy | English, matching the rest of chrome (`2 waiting`, `waiting · 4 min`, `done · 2 min ago`, `exit 65`). MCP `note` replaces the default tag. |
| Tokens | `attentionAmber*` / `attentionGreen*` on `MosaicPalette`. Theme role `waiting` / `succeeded` (the latter is not `success`). HUD uses `panelBackground` / `controlSurface` / accent-or-waiting ring. |
| MCP | `mosaic_set_tile_status` (`waiting` / `succeeded` / `failed` / `clear` + optional `note`). `mosaic_read_canvas` adds `status` / `status_note` on process tiles only. Camera / overview / MRU / palette stay off the agent surface. |
| MRU stack | Per-room, newest first, adjacent dedup, cap 10. Whitelist: click (`focusNode`), ⌘digit, `focusTile` (pill / sidebar / fit), present. **Not** pan, **not** `selectionChanged`. Walk preview does not change focus until commit. |
| MRU keys | Straw man **⌥Tab**. Tap swaps the top two and glides the camera. Hold Option ~220ms then keep tapping Tab to walk the HUD; release Option commits; Esc restores the origin viewport. View ▸ Switch Tile is bounce only (no hold). |
| Overview | Straw man **⌥O** (letter O, not ⌘0 / ⌥0). Enter snapshots the live camera, fits nodes ∪ workspaces with `fitZoom` (no 0.36 floor, still clamped to `CanvasViewport.minimumZoom`), and flips `isOverviewing`. Glance cards are screen-space identity (icon + 11pt title + status). Live views get `.thumbnail` so they deactivate; sessions stay. Click = `focusTile(fit:)`. Esc / second ⌥O restores the snapshot. Not persisted, not undo, no agent tool. Hold-to-peek and three-finger swipe are **not** implemented. |
| Glance hit-testing | **Settled.** Keep `GlanceNodeView` out of the host tree unless overviewing. A hidden overlay that still claims `hitTest` steals title-bar buttons and the first responder (canvas `mouseDown` takes the keyboard; sheets still work). |
| Glance icon | **Settled.** Size the card, then paint. A zero-frame first paint hid the icon as "compact" until hover. `layout()` must paint; empty bounds are not compact. |
| Palette | Straw man **⌘K** (View ▸ Jump to…, chrome magnifying glass). Type-to-filter. Source order: loaded-room tiles (waiting oldest first, then title) → waiting tiles in other rooms (title carries the room name) → other rooms → recipe actions (`Open PR Review…`, `New Worktree…`). ↵ = fly in; ⌘↵ = maximize a tile (rooms / actions ignore the modifier). Esc / second ⌘K closes. Opening it does not dump overview; picking a tile does. Not persisted, not undo, no agent tool. |
| Lobby | **L0 + L1 + L2.** `rooms.isLobby` + well-known `Room.lobbyID`. Migration v9 is idempotent. Sidebar order: lobby, then B6 pins, then the rest. Not a B6 pin (`setRoomPin` no-ops). Close / delete refused in the menu, reducer, and store. Name and folder are identity: Room Settings is read-only, `updateRoom` / `renameRoom` / `mosaic_update_room` refuse, `ensureLobby` restores `Lobby` and clears a bound folder. Chrome house (filled when already there) + View ▸ Go to Lobby. Straw man **⌥H** — ⌘0 is Fit (B7). Restore uses `appSettings.lastOpenedRoomID`; `rooms.lastOpenedAt` is on the outline for L1 recency. Upgrade with existing rooms and no pointer still opens the oldest ordinary room. Quick start is a screen-space overlay on the canvas (not a tile): shown only when the lobby has 0 nodes and 0 workspaces; first tile or workspace dismisses it. Actions share ⌘N IDs / `handleCreateMenuSelection` (Agent opens the same tool menu; PR Review is `prReviewTapped`). Recent cards exclude the lobby, sort by `lastOpenedAt`, cap at 4. Copy is English. Graduate: right-click a tile (keeps a multi-select; replaces an unselected click with that tile). **Split to New Room…** reuses the New Room sheet, then `RoomStore.splitTilesToNewRoom` (one write). Stay on this canvas. One undo memento: ⌘Z unsplits and deletes the empty room; redo recreates the same room id. Enclose is `createWorkspace` with `LobbyGraduate.encloseFrame` (title inset + 12pt). Move to Room is the existing submenu. No agent tool. |

---

## Where it lives

| Piece | File |
| --- | --- |
| Status vocab + MCP write enum | `MosaicCore/TileAttention.swift` |
| Runtime store, decay, jump order | `MosaicCanvas/TileAttentionStore.swift` |
| Per-room focus stack + walk session | `MosaicCore/TileFocusMRU.swift` |
| AppFeature record / bounce / walk | `MosaicFeatures/FocusMRU.swift` + `AppFeature` |
| `tcgetpgrp` probe | `MosaicCanvas/ProcessAttention.swift` |
| BEL / keystrokes / exit callback | `MosaicCanvas/MosaicTerminalView.swift` |
| Wire store ↔ PTY, poll, reap without wiping completions | `MosaicCanvas/TerminalSessionStore.swift` |
| Title-row dot + tag | `TileAttentionDot` / `TileAttentionTag` / `TerminalNodeView` |
| Chrome pill | `AttentionPillView` + `CanvasWorkspaceNSView` |
| MRU HUD | `FocusSwitchHUD` |
| Overview session | `MosaicCore/TileOverview.swift` + `Overview.swift` + `AppFeature` |
| Glance card | `GlanceNodeView` on `CanvasNodeHostView` (screen space, not world-scaled) |
| Jump palette catalog | `MosaicCore/JumpPalette.swift` + `JumpPaletteAssembly` |
| Palette overlay | `JumpPaletteViewController` |
| Jump, ⌥\`, ⌥Tab, ⌥O, ⌘K, ⌥H, clear-on-focus | `MosaicRootViewController` |
| Lobby quick start | `MosaicCore/LobbyQuickStart.swift` + `LobbyQuickStartView` on `CanvasWorkspaceNSView` |
| Graduate frame + menu ids | `MosaicCore/LobbyGraduate.swift` |
| Split / unsplit | `RoomStore.splitTilesToNewRoom` / `unsplitTiles` |
| Graduate reducer | `AppFeature` (`graduateSplitTapped`, `encloseSelectionAsWorkspace`, `CanvasSplit`) |
| Graduate menu | `CanvasWorkspaceViewController.graduateMenuEntries` |
| Lobby flag + last-opened | `Room.isLobby` / `Room.lobbyID` + `AppSettings.lastOpenedRoomID` (schema v9); `RoomOutline.lastOpenedAt` |
| Agent write / read | `MosaicAgentServer` (`mosaic_set_tile_status`) |

Tests: `TileAttentionTests`, `TileFocusMRUTests`, `FocusMRUTests`, `FocusSwitchHUDTests`, `OverviewTests`, `GlanceNodeViewTests`, `JumpPaletteTests`, palette succeeded token, `AgentToolTests` status tools, `UIDriverTests` pill click, `TileShortcutTests` ⌥\` / ⌥Tab / ⌥O / ⌘K.

```sh
swift test --package-path MosaicPackage --filter TileAttention
swift test --package-path MosaicPackage --filter TileFocusMRU
swift test --package-path MosaicPackage --filter FocusMRU
swift test --package-path MosaicPackage --filter Overview
swift test --package-path MosaicPackage --filter GlanceNodeView
swift test --package-path MosaicPackage --filter JumpPalette
swift test --package-path MosaicPackage --filter setTileStatus
swift test --package-path MosaicPackage --filter 'loadOrCreateSeedsLobby|deleteLobby|goHomeOpens|closeLobby|pinningTheLobby'
swift test --package-path MosaicPackage --filter LobbyQuickStart
swift test --package-path MosaicPackage --filter LobbyGraduate
swift test --package-path MosaicPackage --filter 'splittingTiles|unsplittingMoves|enclosingSelection'
```

---

## Next (do not start unless asked)

| Phase | What |
| --- | --- |
| **L3** | Room delete / archive (C8). Ordinary rooms only — the lobby stays. |

Open questions still open: final key bindings (Q1 — ⌥Tab / ⌥O / ⌘K / ⌥H are straw men and are wired; ⌘0 is Fit), measured BEL coverage for claude / codex / grok (Q2), when to aggregate waiting across rooms (Q3 — palette already lists background waiting; the pill is still this room only). Q5 rename is **settled**: lobby name and folder cannot change.

---

## Do not

- Persist attention or MRU, or put either on the undo stack.
- Count running / succeeded / failed in the pill.
- Treat an agent REPL prompt as quiet or as waiting.
- Turn the silent heuristic on by default.
- Re-prove SwiftTerm BEL by swapping `terminalDelegate`.
- Reintroduce 10pt type or a second colour system.
- Record pan or marquee into the focus stack.
- Change focus while the MRU HUD is only previewing — commit or Esc first.
- Persist the overview camera, or put overview on undo.
- Leave `GlanceNodeView` in the host tree (or give it a `hitTest` that always returns `self`) while overview is off.
- Paint glance compact / icon visibility before the card has a real frame.
- Give agents an MRU / overview / lobby / palette tool. They already have `mosaic_focus_tile` / `mosaic_present`.
- Delete or close the lobby, or lift another room above it with B6 pin.
- Let Room Settings or MCP rename the lobby or bind it a project folder.
- Bind Go to Lobby to ⌘0. That chord is Fit.
- Draw the lobby empty state as a tile, or leave it up once tiles exist.
- Flatten the entire ⌘N picker onto the canvas. The overlay is the mock's curated row; ⌘N is still the full catalog.
- Close PTY / web / window sessions when graduating a tile. The id does not change.
- Give agents a graduate tool. They already have `mosaic_create_room` / `mosaic_move_tile`.
