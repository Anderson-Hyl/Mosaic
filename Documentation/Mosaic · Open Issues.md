# Mosaic · Open Issues

Session backlog from reviewing `main` after the 2026-08-11 pull/merge.
Items are **open product or engineering gaps**, not rejected ideas.
Settled non-goals (e.g. click-through into window-stream tiles, click-as-MCP)
stay out of this list unless someone reopens them.

Last updated: 2026-08-23 (terminal tile has no glyph fallback — take 4 filmed it).

---

## Cross-cutting

| ID | Issue | Notes |
| -- | ----- | ----- |
| X1 | Debug rebuild drops Screen Recording grant | Affects window-stream tiles **and** any self-recording attempt. Rebuild changes code signature → TCC miss. |
| X2 | `Campus Feature Inventory` / parts of HANDOFF are stale | e.g. agent tile is real (`TerminalNodeView`); region drag/resize exists in code + `RegionInteractionTests` while an older HANDOFF line still says “cannot”. Prefer code + tests over outdated handoff paragraphs. |
| X3 | Other machine may still hold unpushed work | This machine’s tree was clean after pull; local-only commits/stashes on the second machine are unknown. |

---

## Agent / MCP

| ID | Issue | Notes |
| -- | ----- | ----- |
| M1 | `mosaic_open_room` refuses a room with no workspaces | **Fixed 2026-08-11 (C):** rooms may be free-tile-only; `workspaceID` optional on open/activate; no bare workspace invented on load. |
| M2 | UIDriver window selection is flaky under parallel tests | **Fixed 2026-08-11:** pick among windows that host a canvas; prefer key → main → titled. Menu panels (key, no canvas) are skipped. |
| M3 | Detached-PTY tests flaky under full parallel load | Pre-existing; timeouts under load. Pass in isolation / `--no-parallel`. |
| M4 | Undo memento can record a no-op when reducer rejects | **Fixed 2026-08-11:** stage pre-edit capture, commit only if nodes/workspaces change. |
| M5 | Click / drag / type as MCP tools | **Non-goal.** Removed in merge. UI automation stays on DEBUG control socket only. |
| M6 | One-shot `mosaic_create_tile` bind (`url` / `window_id`) | **Shipped 2026-08-14 (PR 2).** Optional `url` / `window_id` on create; `mosaic_set_web_address`; `read_canvas.web.homepage`. Empty create still works. |

---

## Tour / recording

| ID | Issue | Notes |
| -- | ----- | ----- |
| T1 | Automatic take recording unsolved | Shell `screencapture`, driving ⇧⌘5, and in-app `SCRecordingOutput` all rejected. Working path: `Scripts/tour --countdown` + human start/stop. |
| T2 | `Scripts/tour-cards` only scripts U0–U3 | Product Tour doc targets U0–U12. Vocabulary exists; remaining units unwritten. |
| T3 | No control command for sidebar toggle | App has ⌃⌘S / `toggleMosaicSidebar:`; tour must rely on human or first-party menu. |
| T4 | Final wide shot vs thumbnail floor | ~13 columns push zoom under ~0.36 and blank terminals; composition or tier policy trade-off. |
| T5 | Grok trust-dialog timing in UI tour | `wait.text` multi-needle fix written; not fully re-validated on take. Pre-trust repo is an alternative. |

---

## Window stream

| ID | Issue | Notes |
| -- | ----- | ----- |
| W1 | `WindowStreamPolicy` numbers unmeasured | Preview/live FPS and `maxConcurrentStreams` still guesses. Fill `Demos/WindowStreamDemo/NOTES.md` then retune. |
| W2 | Source window resize mid-stream | Letterboxes only; does not reopen stream at new size. |
| W3 | No multi-display regression pass | |
| W4 | Click-through | Spike only (`Demos/WindowStreamDemo`); **not** product. Needs Accessibility. |
| W5 | Author visual pass incomplete | Layout reasoned + unit-tested; Screen Recording was declined in authoring session. |

---

## Canvas / product surface

| ID | Issue | Notes |
| -- | ----- | ----- |
| C1 | Web tile still placeholder | **Fixed 2026-08-11 (`313b1f2`):** real `WKWebView` + `WebSessionStore`; homepage in `content`; embedded address bar. |
| C2 | Git worktree room / area | **Fixed 2026-08-12:** Worktree create on new workspace/room sheets (`a92440f`). **Git inspect tile** (`kind: git`) shows branch / dirty / recent log (read-only); inherits workspace/room dir. `rootPath` is a move-between-rooms pin, not a folder picker. Empty state offers move-into a git workspace or bind the container. No commit/push/checkout from the tile. **2026-08-15:** canvas **Worktree…** cuts a checkout and opens a workspace with Files, Git, and an agent or terminal (2+1 layout, no overlap). |
| C3 | Code tile is read-only | Path reference; write-back is a separate product decision. |
| C4 | No note rename UI | Title is first line of body (`noteTitle(for:)`). |
| C5 | Workspace rename in store, some paths UI-covered | Region menu has rename sheet; confirm free-tile/sidebar edges if any still missing. |
| C6 | Leaving a workspace does not suspend its terminals | Sessions keep running off-canvas by design; end-to-end untested. |
| C7 | Localization | UI strings marked `// TODO: localize` pending String Catalog. |
| C8 | Room deletion via agent | **Fixed 2026-08-20:** `mosaic_delete_room` permanently deletes an ordinary room (not the lobby). Sidebar **Delete Room** is the same cascade. Not undoable, no archive. |
| C9 | Tour still pre-creates a workspace before open | **Fixed 2026-08-11:** `Scripts/tour` opens free-tile-only rooms without inventing a Scratch workspace. |
| C10 | Tile chrome swims across the tile while zooming | **Fixed 2026-08-11:** `05c982d` scaled the *content* view by `frame` vs `bounds`; Auto Layout solves against `frame` and writes into `bounds`, so every edge-anchored control sat at `1 / zoom` of its place and a pinch drove that continuously. A dedicated scale view now carries the zoom; content keeps `frame == bounds`. `TileChromeZoomTests`. |
| C11 | Free-tile sidebar order jumps on activate; no selection pill | **Fixed 2026-08-12:** free list stable (not z-order); selection prefers free tile focus. |
| C12 | Sticky swatches only when focused / hard to pick | **Fixed 2026-08-12:** hover/selected/live; host tracking; optimistic recolor. |
| C13 | Ghost workspace (0 tiles, unfocusable) in sidebar | **Fixed 2026-08-12:** `placeUnplacedWorkspaces` on room open (`8586e19`). |
| C14 | Dense-room pan/zoom jank, title-band ghost, settle jolt | **Mitigated 2026-08-12:** CA actions off; no NSView affine camera; pan-only settle skips full host sync. Policy in Post Batch C handoff. |
| C15 | Alignment guides while dragging a tile or workspace | **Shipped 2026-08-13:** mid-drag edge/center snap; one H + one V; accent stroke; runtime only. `AlignmentGuides`. |
| C16 | Digital rain tile (+ optional Mosaic lock) | **Shipped 2026-08-13:** `kind: rain` tile named Digital Rain. Lock Mosaic (⌃⌘L / rain gear) is optional. Wallpaper is a **workspace plate fill** (solids now; images later), never the room canvas floor. |
| C17 | User-bound surfaces (web URL / window at create) | **Shipped 2026-08-14:** human create = bind; agent one-shot `url` / `window_id` + `mosaic_set_web_address`; drop http(s) onto the canvas. Design + handoff in `Documentation/`. Not a new kind. Room soundtrack is a separate worktree, not a Music tile. **2026-08-15:** a browser URL drop no longer loses to the hitchhiking favicon/preview image; `.webloc` lands as a page. |
| C18 | Terminal tile renders powerline / Nerd Font glyphs as tofu | Take 4 opened the film on `anderson > ? Mosaic > ? ?tour-rethink ^6 ? ~1` — every PUA glyph in a starship/p10k prompt is a box, in the tabs prop and in the strand tiles alike (`Design/Redesign/mosaic-three-strands-take-20260822-0932`, stills 02 and 09). Terminal.app, iTerm and Ghostty all fall back to an installed font for these codepoints; the tile draws with one font and stops. Anyone whose prompt is powerline sees this on first launch. The tour now dresses its own stage (`PROP_SHELL`), which is a stage fix, not this one. |

---

## Batch B (interaction polish) — done 2026-08-11

Full plan: [`Mosaic · Handoff · Batch B.md`](./Mosaic%20%C2%B7%20Handoff%20%C2%B7%20Batch%20B.md).

| ID | Issue | Notes |
| -- | ----- | ----- |
| B3 | Maximize + Mission Control black thumbnail | **Fixed:** maximize window is titled + `fullSizeContentView` (opaque, Mission Control–snapshottable); host shell `orderOut` while presenting so MC does not show an empty 「Mosaic」 plate. |
| B6 | Sidebar pin | **Fixed:** pin control on Rooms header (session-only); `canCollapse = false` when pinned; canvas toggle + ⌃⌘S + menu no-op / reflect pin. |
| B7 | ⌘± zoom + maximize shortcut | **Fixed:** ⌘=/⌘+ zoom in, ⌘- zoom out about selection or active workspace (works while a tile holds focus); ⇧⌘M toggles maximize; keyboard zoom glides via `moveCamera`. |

---

## Batch C — Files, settings cards, sticky — done 2026-08-12

Full plan + results: [`Mosaic · Handoff · Batch C.md`](./Mosaic%20%C2%B7%20Handoff%20%C2%B7%20Batch%20C.md). Shipped `21ac76a`.

| ID | Issue | Notes |
| -- | ----- | ----- |
| C-files | Files tile @ room dir / `$HOME` | **Fixed:** tree + preview; `FilesTileConfiguration`; folder drop pins root. |
| C-panels | Stacked settings on gear | **Fixed:** `MosaicCardStack` for Files (config + camera + rename + open space); no Peer. |
| C-sticky | Sticky note | **Fixed:** kind `sticky`, 5 colors, hover/selected swatches, v3 `stickyColorRaw`. |

---

## Workflow recipes

Design: [`Mosaic · Workflow Recipes.md`](./Mosaic%20%C2%B7%20Workflow%20Recipes.md).  
Handoff: [`Mosaic · Handoff · Git Inspect & PR Review.md`](./Mosaic%20%C2%B7%20Handoff%20%C2%B7%20Git%20Inspect%20%26%20PR%20Review.md).

| ID | Issue | Notes |
| -- | ----- | ----- |
| R1 | Recipe engine + `prReview` one-click workstation | **Fixed 2026-08-12:** File ▸ Open PR Review… (⇧⌘R); `mosaic_run_workflow` recipe `prReview`; pure plan + install on room load. `Scripts/pr-review` remains a manual MCP playbook stand-in. |
| R2 | Tile interop / findings | After R1: agent → sticky/note via slot-aware tools; no click-as-MCP. |
| R3 | Further recipes / user-authored plans | Open; same template as `prReview`. |

---

## Merge residue (two agent surfaces)

Settled on merge (do not re-litigate without new evidence):

- **Semantic MCP** (`MosaicAgentServer` + `mosaic-mcp`) = agent contract.
- **UI driver** (`MosaicControl` + `mosaic` CLI, DEBUG) = tour / proof-of-UI.
- Remote’s “click as MCP tools” shell dropped.

Residual work is M2/M3 quality, not dual-architecture cleanup.

---

## Suggested next reviews

1. R2 findings tools (`mosaic_add_finding` / compile review) once PR rooms are used in anger.
2. Optional worktree auto-checkout inside `prReview` (C2 create is ready; recipe still wants an existing directory).
3. Persistence / room switch edge cases; reconcile stale inventory docs (X2).
