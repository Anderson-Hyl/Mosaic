# Mosaic · Workflow Recipes

**Status:** P0/P1 implemented (`prReview` + `mosaic_run_workflow`); findings (R2) still open  
**Date:** 2026-08-12  
**Related:** Vision & Scope · Architecture & Data Model · Batch C handoff (Files / Sticky / Card stack shipped)

This document defines:

1. A **general template** for complex, multi-tile workstations on the Mosaic canvas.  
2. The first concrete recipe: **one-click PR review**.  
3. A later phase: **tile-to-tile communication** (e.g. agent findings → sticky), without requiring UI click-through.

Implementation should not start until tile shapes used by the first recipe are stable enough that layout slots and content contracts will not churn weekly. Batch C (Files, Sticky, settings cards) is the current baseline.

---

## Why recipes (not “custom run tiles”)

Campus-style “run custom content in a tile” is a useful *user* memory. Mosaic’s integration model is different and already settled:

| Prefer | Avoid |
| --- | --- |
| One **semantic action** that mutates canvas data (room, workspace, tiles) | UIDriver / menu clicking to “build” a layout |
| Shared path for **human menu** and **MCP agent** | Agent-only scripts that humans cannot invoke the same way |
| Fixed or declarative **layout slots** | Freeform shell output that paints the canvas |
| Durable tiles in SQLite | Ephemeral chrome that dies with a process |

A **Workflow Recipe** is a named procedure: given parameters, produce a known canvas shape. The PR review workstation is recipe `prReview`. Other jobs (bug repro, release checklist, design critique) are later instances of the same template.

Agent tiles (`claude` / `codex` / `grok`) remain **shells that run a CLI**. They are never the workflow engine. They may *call* recipe tools or finding tools like any other MCP client.

---

## Abstract template: Workflow Recipe

### Vocabulary

| Term | Meaning |
| --- | --- |
| **Recipe** | Named workflow kind (`prReview`, later `bugRepro`, …). Product-owned in v1; user-authored recipes are open. |
| **Run** | One execution of a recipe with concrete parameters (e.g. PR number + checkout path). |
| **Workstation** | The resulting Room (and usually one directory-bound Workspace) after a successful run. |
| **Slot** | A stable role in the layout (`reviewNote`, `blockersSticky`, `testsTerminal`, …), not a random tile id. |
| **Seed** | Initial durable content for a slot (note skeleton, sticky title, web URL, files root). |
| **Finding** (later) | Structured item an agent or human publishes into a slot (typically a sticky or note append). |

### Recipe contract (logical)

```text
Recipe {
  id: String                    // "prReview"
  title: String                 // "PR Review"
  parameters: [Parameter]       // typed inputs for the run sheet
  plan(params) -> WorkstationPlan
}

WorkstationPlan {
  room: { name, create | reuse }
  workspace?: { name, directoryPath, layout?, frame? }
  slots: [SlotPlan]             // tiles + geometry + seed
  camera: { fit: workspace | union, shortcuts?: [digit: slotId] }
  postRun?: [Hint]              // e.g. "run tests in Tests terminal"
}

SlotPlan {
  slotId: String                // stable within recipe, e.g. "blockers"
  kind: CanvasNodeKind
  placement: workspace | free
  frame: CanvasRect             // world units; recipe-owned constants
  title: String
  content: String               // kind-specific durable payload
  stickyColor?: StickyColor
  agent?: AgentTool
  shortcutDigit?: 1...9
}
```

### Execution rules

1. **Single semantic entry** — e.g. `AppFeature` action `workflow(.run(recipeId, params))` and MCP `mosaic_run_workflow`. Same reducer path for menu, sheet, and agent.  
2. **Data-only mutations** — compose existing operations: create/open room, create workspace, create tiles, set viewport, optional shortcuts. No synthetic clicks.  
3. **Idempotence policy (pick per recipe)** — default for `prReview`: always create a **new Room** named from parameters (easy to discard). Alternative later: reuse empty current room.  
4. **Failure** — if directory resolution or `gh` metadata fails before canvas writes, show an error and write nothing. If tile creation fails mid-way, prefer one undoable memento for the whole run (same spirit as move-to-open-space).  
5. **No silent remote side effects** — recipes must not approve PRs, push branches, or post GitHub reviews unless a future explicit step is user-confirmed. Bootstrap only prepares the local workstation.  
6. **Testable** — a run with fixture params asserts slot kinds, titles, sticky colors, workspace directory, and note seed text.

### Human entry points (priority)

| Priority | Entry | Notes |
| --- | --- | --- |
| P0 | Menu or sheet: **Open PR Review…** | Parameter form → run |
| P0 | MCP tool | Agents and scripts |
| P1 | Canvas context menu: **Workflows → …** | Discoverability |
| P2 | Optional **recipe card** on canvas | Content holds `{ "recipe": "prReview", … }`; Run calls the same action — not a general script host |
| Later | Command palette | When Mosaic has one |

### What is deliberately out of the template (v1)

- Arbitrary user bash that creates tiles  
- Plugin marketplace for recipes  
- Cross-room live sync of findings  
- Graph edges / wires between tiles as a requirement for the first recipe  

User-editable recipe documents (JSON/YAML of `WorkstationPlan`) can be discussed after two or three product recipes exist and share enough structure.

---

## First recipe: `prReview` (one-click PR review workstation)

### Intent

In one confirmed action, open a **Room** that holds everything needed to review a pull request: code context, shells, review draft, triage stickies, optional agent and PR URL — without tab thrash.

### Parameters

| Parameter | Required | Meaning |
| --- | --- | --- |
| `pr` | yes | Number, `owner/repo#n`, or PR URL |
| `directoryPath` | one of path / checkout | Existing checkout or worktree root |
| `checkout` | optional | If set, run or instruct `gh pr checkout` into a managed path (see Open Issues **C2** worktree form — may stay manual until that lands) |
| `includeAgent` | default false | Place an agent tile (Claude/Codex/Grok) |
| `agent` | if includeAgent | Which `AgentTool` |
| `includeWeb` | default true | Web tile with PR URL as homepage |

### Target layout (slots)

Geometry is recipe-owned; values below are illustrative and should be tuned once in code constants (`PRReviewLayout`).

```text
Room name:  pr/<number>-<slug>

Workspace "Checkout"  (directoryPath = resolved root)
┌──────────────────────────────┬──────────────────────────────┐
│ files          slot: files   │ note "Review"  slot: review  │
│ tree + preview               │ skeleton body                │
├──────────────────────────────┼──────────────────────────────┤
│ terminal "Tests"  testsShell │ terminal "Git"   gitShell    │
│ cwd = workspace              │ cwd = workspace              │
└──────────────────────────────┴──────────────────────────────┘

Free (right of region, stable order by creation):
  sticky yellow  slot: blockers   title "Blockers"
  sticky pink    slot: nits       title "Nits"
  sticky green   slot: praise     title "Praise"
  web (optional) slot: prPage     content = PR URL
  agent (optional) slot: reviewer  same directory as workspace
```

**Camera:** fit the workspace region.  
**Shortcuts (suggested):** ⌘1 → `review`, ⌘2 → `testsShell`, ⌘3 → `prPage` when present.

### Seed content

**Note `review` (example skeleton):**

```text
# PR <number> — <title>

## Summary


## Blockers


## Nits


## Test plan

- [ ]
```

**Stickies:** title only at create time; body empty until findings exist.  
**Files:** default files configuration (empty content → room/workspace root resolution).  
**Terminals:** no auto-running destructive commands; optional non-destructive first-line hint in title or a one-line note in the review seed (“Tests: … / Git: gh pr checks”).

### Acceptance (when implemented)

- Menu/sheet run with a valid local `directoryPath` + PR number creates the room and all required slots.  
- Workspace directory matches the path; Files resolves that root.  
- Three stickies use yellow / pink / green and the titles above.  
- Review note contains the skeleton (or updated template).  
- MCP can invoke the same run and return room id + slot → tile id map.  
- Undo (or explicit “delete room”) can discard a mistaken run without corrupting other rooms.  
- Does **not** post a GitHub review by itself.

### Dependencies / risks

- **`gh` on PATH** for metadata (title, URL) when the user does not paste a full URL.  
- **Worktree automation** is nice-to-have; P0 can require an already-checked-out directory.  
- Web tile homepage persistence already exists; windowStream is **not** required for P0 (optional later for “watch CI in another app”).

---

## Phase: tile interop (after recipes land)

### Goal

Once slots are stable, allow **structured handoff** between tiles — e.g. while reviewing with an agent, confirmed issues are summarized onto the **Blockers** sticky without the human copy-pasting.

### Principle (non-negotiable)

Interop is **canvas data + semantic tools**, never:

- Injecting clicks into another tile’s view  
- Scraping PTY scrollback with brittle regex as the primary API  
- OCR / click-through on windowStream  

Agents already create and update tiles via MCP. Interop adds **slot-aware** and **finding-shaped** operations so prompts and product UI share one contract.

### Finding model (logical)

```text
Finding {
  severity: blocker | nit | praise | note
  title: String
  body: String
  path?: String              // repo-relative file, if any
  sourceSlotId?: String      // e.g. "reviewer" agent
  targetSlotId: String       // e.g. "blockers"
}
```

### Suggested operations (later MCP / AppFeature)

| Operation | Behavior |
| --- | --- |
| `mosaic_add_finding` | Resolve `targetSlotId` in the active (or given) room; append or create sticky/note content; set color from severity when target is sticky |
| `mosaic_list_findings` | Read slot bodies (and later structured content) for review export |
| `mosaic_compile_review` | Concatenate blockers/nits/praise (+ review note) into a single markdown body for the user to paste or pass to `gh pr review` **manually** |

Optional:

| Operation | Behavior |
| --- | --- |
| Select by path | If `path` is set, select Files/Code tile or reveal path when a files tile is present |
| `relatedTileIDs` | Soft links in content JSON for audit (“written by agent tile X”) — only if needed |

### Slot roles as the shared language

Recipes must keep **stable `slotId`s** so interop does not depend on English titles alone. Titles remain user-visible; `slotId` is the API.

Mapping for `prReview`:

| slotId | Severity / use |
| --- | --- |
| `blockers` | `blocker` |
| `nits` | `nit` |
| `praise` | `praise` |
| `review` | Long-form draft; compile target |
| `reviewer` | Source agent (optional) |

### Explicit non-goals for interop v1

- Bidirectional sync with GitHub review threads  
- Automatic approve / request-changes  
- General message bus between every tile kind  
- Drawn edges on the canvas (may revisit if spatial narrative is needed)

### Ordering relative to recipes

```text
1. Tile shapes stable (Files, Sticky, Note, Terminal, Web, Agent)     ← largely Batch C+
2. Recipe engine + prReview bootstrap                                   ← this doc P0
3. Slot-stable layouts + documentation for agents                       ← with P0
4. mosaic_add_finding / compile_review                                  ← interop
5. User-authored recipes / edges / event triggers                       ← open
```

Do not implement (4) before (2–3): findings need predictable slots.

---

## Other recipes (placeholders only)

Same template; not designed in full here.

| Recipe id | One-line intent |
| --- | --- |
| `bugRepro` | Workspace + failing test terminal + note for repro steps + sticky for hypotheses |
| `releaseChecklist` | Note checklist + terminals for build/tag + web for CI |
| `designCritique` | Web/reference + stickies by severity + note for write-up |

Discuss when `prReview` has been used for real reviews and slot patterns are proven.

---

## Implementation sketch (when scheduled)

### Code touchpoints (expected)

- `AppFeature`: `workflow` actions, parameter validation, orchestration effects  
- Layout constants module (e.g. `WorkflowRecipes/PRReviewLayout.swift`)  
- Sheet UI analogous to room/workspace editors  
- `MosaicAgentServer`: `mosaic_run_workflow` (and later finding tools)  
- Tests: plan fixtures + TestStore run assertions  

### MCP sketch

```text
mosaic_run_workflow
  recipe: "prReview"
  pr: string
  directory_path?: string
  include_agent?: bool
  agent?: "claude" | "codex" | "grok"
  include_web?: bool

→ {
  room_id,
  workspace_id?,
  slots: { "review": tile_id, "blockers": tile_id, ... }
}
```

### Phasing

| Phase | Deliverable |
| --- | --- |
| **P0** | Internal `WorkstationPlan` + `prReview` run from menu/sheet; fixed layout; tests; no worktree automation required |
| **P1** | MCP `mosaic_run_workflow`; context menu entry; return slot map |
| **P2** | Optional worktree / `gh pr checkout` integration when C2 is ready |
| **P3** | Finding tools + agent prompt notes for PR rooms |
| **P4** | Second product recipe or user-editable plan format (decision still open) |

---

## Decisions proposed (for Decisions log when accepted)

1. Workflows are **recipes** (semantic bootstrap), not arbitrary “run content” tiles.  
2. First recipe is **`prReview`**.  
3. Tile interop is **slot + finding** oriented and ships **after** the recipe engine.  
4. Recipes must not perform unattended GitHub write actions.

Open until product accepts them — this file is design, not a shipped decision.

---

## Open questions

- New Room every run vs. fill current empty room?  
- Should terminals receive a safe default command string, or only cwd?  
- How much `gh` failure is fatal vs. “create layout without PR title”?  
- Do slot ids need persistence on the tile row (new column / content envelope), or is “match by title within room” enough for P0? (**Recommendation:** persist a small content envelope or parallel map in room-level metadata once findings exist; P0 can use titles + return ids from the run only.)  
- Recipe card tile kind vs. always menu-driven?

---

## References

- `Documentation/Mosaic · Vision & Scope.md` — local-first, agent-operable workstation  
- `Documentation/Mosaic · Architecture & Data Model.md` — command/query style, persistence boundary  
- `Documentation/Mosaic · Handoff · Batch C.md` — Files, Sticky, card stack, rename, open space  
- `Documentation/Mosaic · Open Issues.md` — C2 worktree room form; backlog  
- Agent MCP: small semantic tools only (`Agents.md`)
