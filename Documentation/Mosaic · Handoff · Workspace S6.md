# Handoff · Workspace S6 · 创建与上下文

> **Session 2026-09-04.** S6 implemented via grok-46-45-review.
> Independent Stage 3 first returned **FAIL** (other-room create, toast
> reinstall, Agent menu anchor); bounded repair then **PASS**
> (`grok-46-reviewer-xhigh`). Owner smoke on Mosaic Debug + harness looked
> good enough to commit.

**Branch:** `workspace-refactor`  
**Read when resuming create/context work:** `Agents.md` →
[`Mosaic · Workspace Connector Refactor.md`](./Mosaic%20%C2%B7%20Workspace%20Connector%20Refactor.md)
(S6 § + 创建与可发现性 + 上下文与目录) →
[`Design/Redesign/Workspace Hub 形态.html`](../Design/Redesign/Workspace%20Hub%20形态.html)
→ this file.

---

## Verdict

`REVIEW_VERDICT: PASS` (after one repair cycle)

---

## What landed

| Area | Notes |
| --- | --- |
| `TileDirectory.majority` / `resolvedLaunch` / lagging | MosaicCore |
| `WorkspaceBirth.hubFrame` | left → top → right → bottom of selection |
| `persistCanvas(pruneMissingWorkspaces:)` | AppFeature persist always prunes |
| In-memory `appendCanvasWorkspace` | loaded-room sheet / Cmd-G / folder-hub / harness Worktree…; undoable |
| Other-room / unplaced create | still `RoomStore.createWorkspace` |
| `createTile(placeInFrontColumn:)` | wire-create + hub quick add |
| Cmd-G / Connect as New Workspace… | File menu + chrome chord + graduate menu |
| Harness ⌘-drag | marquee select; legacy draft unchanged |
| Folder drop (harness, single dir, no ⌥) | empty hub |
| Hub `+ Shell` / `+ Agent` / `+ Files` | expanded card; Agent submenu window-anchored |
| Disconnect pin Files/Git | `pinningInherited` |
| Live Terminal/Agent context toasts | once per notice value |
| Hollow lagging ports | waiting amber wins; no S7 lamps |

Default renderer still `.legacyRegions` / `usesWorkspaceHarness` false unless
`-MosaicDebugWorkspaceRenderer harness`.

---

## Out of scope (S7+)

Waiting wire pulse, five-state lamps, sidebar/MCP membership cutover,
legacy region deletion, default renderer flip.

---

## Optional follow-ups

- Broader Force Touch / harness smoke beyond the owner pass
- Dedicated harness-marquee automated test
- UI automation for toast once-per-notice / Agent submenu anchor
