# Handoff · Workspace S5b · 指针拉线

> **Session 2026-09-03.** S5b implemented via grok-46-45-review. First
> independent review **FAIL**ed; first repair round via the same workflow
> returned **PASS** (`grok-46-reviewer-xhigh`).

**Branch:** `workspace-refactor`  
**Draft commit:** `7c8eb5a` — pointer wiring draft + FAIL handoff  
**Repair:** committed after PASS (see git log)  
**Read when touching wires again:** `Agents.md` →
[`Mosaic · Workspace Connector Refactor.md`](./Mosaic%20%C2%B7%20Workspace%20Connector%20Refactor.md)
(S5b § + 交互设计) →
[`Design/Redesign/Workspace Hub 形态.html`](../Design/Redesign/Workspace%20Hub%20形态.html)
+ [`Workspace Redesign.html`](../Design/Redesign/Workspace%20Redesign.html)
→ this file.

S6 was **not** part of S5b. Blank-drop uses
`createTile(..., workspaceID:, snapToWorkspaceLayout: false)` at the drop
point. Full create/context work is S6.

---

## Verdict

`REVIEW_VERDICT: PASS` (first repair round)

Six REPAIR_BRIEF items all passed. Regression fence held (geometry,
membership, navigation, canvas feature, tile interaction, harness
renderer). Aggregated `WorkspaceHubInteractionTests` under piped runs can
still stall; prefer per-filter. No Force Touch manual pass recorded.

---

## What landed

| Area | Where |
| --- | --- |
| Front-edge `VacantWorkspacePort`; `nextFrontColumnFrame`; cubic distance; `tilePortEdge` | `WorkspaceHarnessGeometry.swift` |
| AppKit-local `WorkspaceWireSession` | `WorkspaceWireSession.swift` |
| Wire session, vacant port, ⌥-drag, hub-card Timer arm, Esc-without-collapse | `WorkspaceHarnessController.swift` |
| Tile-port / segment hit, blank-drop menu, hub-card arm sampling | `InfiniteCanvasNSView.swift` |
| 24pt port punch-through on live hosts | `CanvasNodeHostView.swift` |
| `createTile(..., snapToWorkspaceLayout:)` | `CanvasFeature.swift` |
| `workspaceHubMoveCommitted(memberFrameUpdates:)` | `AppFeature.swift` |
| `MosaicContextMenu.present(highlightsFirstItem:)` | `MosaicContextMenu.swift` |
| Geometry / membership / interaction / snap-flag tests | MosaicCore / MosaicFeatures / MosaicCanvas tests |

### Repair round fixes (on top of draft)

1. Origin tile/hub → candidate `nil` → `finishWire` `.cancelled` (not `.blank`).
2. Hub-card 250ms `Timer` so a still pointer can arm.
3. `CanvasNodeHostView.hitTest` punches 24pt port hole; `beginTilePortWire` gated like vacant.
4. Vacant chrome: r=3.5 dashed ring + vector plus inside 24×24 hit.
5. Esc cancelling a wire does not call `onFocusExit`.
6. Tests covering the above.

---

## Out of scope (still S6+)

New Workspace sheet trim, ⌘-drag marquee, Cmd-G / Connect as New Workspace,
folder→hub, Worktree… rewrite, quick-add buttons, createWorkspace undo,
directory pin on disconnect, live PTY/Agent toasts, hollow directory ports,
front-column birth for quick-add (S5b blank-drop stays at drop point).

---

## Manual follow-ups (optional)

- Force Touch trackpad pass with `-MosaicDebugWorkspaceRenderer harness`
- Screenshot check of vacant empty port vs Hub 形态 mock
- Unpiped full `WorkspaceHubInteractionTests` suite when convenient
