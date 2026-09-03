# Handoff · Workspace S5b · 指针拉线

> **Session 2026-09-03.** S5b implemented via grok-46-45-review. Independent
> Stage 3 review returned **FAIL**. Repair cycle was cancelled so work can
> continue in another session from this handoff.

**Branch:** `workspace-refactor`  
**Base before S5b:** `280af10` (S5a · menu-driven connect / disconnect)  
**Read in order when resuming:** `Agents.md` →
[`Mosaic · Workspace Connector Refactor.md`](./Mosaic%20%C2%B7%20Workspace%20Connector%20Refactor.md)
(S5b § + 交互设计) →
[`Design/Redesign/Workspace Hub 形态.html`](../Design/Redesign/Workspace%20Hub%20形态.html)
+ [`Workspace Redesign.html`](../Design/Redesign/Workspace%20Redesign.html)
→ this file → apply **REPAIR_BRIEF** below.

S6 is **not** landed. Blank-drop in S5b uses existing
`createTile(..., workspaceID:, snapToWorkspaceLayout: false)` at the drop
point. Do not pull full S6 into the repair.

---

## Verdict

`REVIEW_VERDICT: FAIL`

Geometry, membership wiring, option-drag undo, blank-drop create, and
theme constraints largely landed. Pointer cancel semantics, stationary
hub-card arming, tile-port hit-through, vacant-port chrome, and Esc-while-
wiring focus behavior do **not** meet the S5b acceptance bar. Tests that
passed mostly covered reducers / geometry / API-level Esc, not `finishWire`
or a still pointer.

---

## What already landed (keep; do not re-do)

| Area | Where |
| --- | --- |
| Front-edge `VacantWorkspacePort`; expanded frame `counts[front]+1` | `WorkspaceHarnessGeometry.swift` |
| `nextFrontColumnFrame`, `CubicBezier.closestPoint` / `distance`, `tilePortEdge` | same |
| AppKit-local `WorkspaceWireSession` (dashed preview, snap halo, feedback chip) | `WorkspaceWireSession.swift` |
| Vacant port control, wire begin/update/finish/cancel, ⌥-drag commit path | `WorkspaceHarnessController.swift` |
| Tile-port / segment hit paths, blank-drop kind menu, hub-card arm polling | `InfiniteCanvasNSView.swift` |
| `createTile(..., snapToWorkspaceLayout:)` | `CanvasFeature.swift` |
| `workspaceHubMoveCommitted(memberFrameUpdates:)` | `AppFeature.swift` |
| `MosaicContextMenu.present(highlightsFirstItem:)` | `MosaicContextMenu.swift` |
| Geometry / membership / option-drag / snap-flag tests | MosaicCore / MosaicFeatures / MosaicCanvas tests |

Scope fence still holds: no S6 sheet/Cmd-G/folder→hub/pin/toasts; no S7+;
default renderer still debug-flagged; no commit of geometric membership on
ordinary tile drag.

Visual note from owner: UI chrome should match the JS mocks as closely as
practical (especially vacant empty port: dashed ring + plus).

---

## FINDINGS (severity-ordered)

### High

1. **Origin classified as blank → spurious commit**  
   `WorkspaceHarnessController.swift` (~2156–2159, 1950–1952, 1962–1964);
   `InfiniteCanvasNSView.swift` (~2497–2507).  
   `resolveWireCandidate` falls through to `.blank` after skipping the
   source tile. `finishWire` treats `.blank`/`nil` as disconnect
   (tile-port) or create-at-blank (vacant-port). A drag that stays on the
   source tile/hub past the 3pt slop therefore **persists**. That is a
   cancelled gesture, not “空白”.

2. **Hub-card 250ms arm never completes while still**  
   `InfiniteCanvasNSView.swift` (~2277–2281);
   `WorkspaceHarnessController.swift` (~2030–2070).  
   Arming is only sampled from `mouseDragged`. AppKit does not emit
   dragged events while the pointer is still, so “停在卡片上 250 ms”
   cannot arm without jitter. Deadline exists; no Timer (unlike port
   preview ~2371).

3. **Tile-port 24pt hit does not punch through live hosts**  
   `InfiniteCanvasNSView.swift` (~727–740, 1420–1431);
   `CanvasNodeHostView.swift` (~83–86).  
   Tile-port hit-testing lives only on canvas `mouseDown`. Live tile
   content still wins on the body, so the common left-edge port (front
   column) is not a 24pt target; only an exterior ~12pt halo / title-bar
   case reaches the canvas.

### Medium

4. **Vacant port visual is wrong**  
   Vacant control layout (~255–260) and hub layout (~777–783): ~16pt
   filled ellipse inside the 24×24 control. Contract/mocks: ~6–9pt /
   r≈3.5 **dashed ring + plus** (`stroke-dasharray: 2 1.5`) with an
   independent 24pt hit.

5. **Esc during vacant-port wire also collapses hub focus**  
   `WorkspaceHubView.keyDown` (~716–723) vs focusExit (~1850–1854): Esc
   cancels the wire then calls `onFocusExit()`, so connecting does not
   return to focused — it also Esc-collapses.

6. **Tile-port wiring not gated like vacant-port**  
   `beginTilePortWire` (~1894–1900): vacant-port wiring is
   expanded/non-proxy only; tile-port wiring is not. Collapsed /
   folded-revealed / clamped-proxy members can still start
   disconnect/replug.

7. **Test gap**  
   Suites never exercise `finishWire` membership, origin-as-cancel,
   hub-card arm with time and **no** further `mouseDragged`, segment
   drag/double-click retract, or tile-port hit through a host. That is
   why pointer ACs looked green.

---

## ACCEPTANCE_CHECKLIST (reviewer)

| Criterion | Result |
| --- | --- |
| Esc / cancelled gestures leave nodes, workspaces, undo/redo, SQLite identical | **FAIL** — origin → `.blank` commits; explicit `cancelWireSession()` itself does not persist |
| Ports visual ~6–9pt; hit 24pt; segment 8pt when expanded | **FAIL** — segment OK; vacant visual ~16pt filled; tile-port 24pt does not punch through hosts |
| Wire connect/disconnect/replug == S5a menu state/undo/persistence | **FAIL** — happy path uses `setWorkspaceMembership`, but cancel can write membership menus would not |
| Tile drag past hub without 250ms linger unchanged; linger+release connects and docks | **FAIL** — pass-by OK; stationary linger cannot arm (mouseDragged-only) |
| Segment drag only other-end frame; ⌥-drag relative origins bit-for-bit; one undo | **PASS** (no dedicated segment unit test) |
| Blank-drop at drop point with `workspaceID`; one undo; dismiss creates nothing | **PASS** |
| Plain hub drag anchor-only; folded/overview/proxy no wiring; legacy path unchanged | **FAIL** — plain hub drag OK; tile-port wiring not gated like vacant |
| No new palette / 10pt / radius 5·8·12·13; no default comments | **PASS** |

---

## VALIDATION_ASSESSMENT

Builder-claimed suites are insufficient for pointer ACs. Independently
confirmed green (reviewer): `WorkspaceHarnessGeometryTests`,
`WorkspaceHubS4GeometryTests`, `WorkspaceMembershipFeatureTests` (8),
`WorkspaceHubNavigationTests`, `CanvasFeatureTests`, `TileInteractionTests`,
`WorkspaceHarnessRendererTests`, plus sampled interaction cases
(`vacantPortIsHitOnlyWhenExpandedAndWirePreviewCancelsOnEsc`,
`hubCardArmRequiresLingerAndDisarmsOnLeave`,
`reduceMotionSkipsWireSnapHaptic`,
`hubDragKeepsFramesLocalAndCommitsExactlyOnceOrCancelsCleanly`).

Full `WorkspaceHubInteractionTests` filter can stall under piped /
aggregated runs (RunLoop / timer). Prefer per-test or suite without early
pipe close.

Manual Force Touch trackpad pass with
`-MosaicDebugWorkspaceRenderer harness` was **not** run.

---

## REPAIR_BRIEF (do this next — one focused cycle)

1. **`resolveWireCandidate`:** do not default to `.blank` on the origin.
   Pointer over the source tile (tile-port) or source hub card
   (vacant-port) → candidate `nil`. `finishWire` must treat `nil` as
   `.cancelled`. `.blank` only when the pointer is actually empty canvas.
   Keep the existing 3pt click-slop cancel.

2. **Hub-card arm:** 250ms `Timer` on enter; invalidate on leave / Esc /
   multi-tile / overview. Keep `mouseDragged` for enter/leave tracking so
   a still pointer can arm. Mouse-up still docks via
   `setWorkspaceMembership` + `nextFrontColumnFrame`.

3. **Tile-port hit:** punch a 24pt hole in `CanvasNodeHostView.hitTest`
   (return `nil`, same as title bar) so canvas `hitTestWorkspaceTilePort`
   runs. Gate `beginTilePortWire` like vacant-port: expanded, not
   overview / folded / proxy.

4. **Vacant visual:** ~7pt dashed ring + plus inside the existing 24×24
   hit control (mock r=3.5, dash `2 1.5`); do not fill the hit square.

5. **Hub Esc:** if a wire session was cancelled, return **without**
   `onFocusExit`.

6. **Tests to add:**
   - vacant → tile membership
   - tile-port → blank disconnect only **off** the source tile
   - origin tile/hub cancel with **no** membership
   - hub-card arm with time passing and **no** extra `mouseDragged`
   - tile-port hit through a live host
   - Esc during vacant wire leaves `expandedWorkspaceID` set

Do not reopen S6. Do not flip the default renderer. Do not revive
geometric membership on ordinary tile drag.

---

## Suggested next-session command

Continue with `/grok-46-45-review` (or a focused repair) against this
handoff’s **REPAIR_BRIEF** only, then re-review. Owner preference: match
JS design mocks for chrome while fixing semantics.
