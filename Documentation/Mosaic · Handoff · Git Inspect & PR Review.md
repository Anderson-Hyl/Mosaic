# Handoff · Git inspect tile & PR Review recipe (R1)

> **Session 2026-08-12.** After worktree create (`a92440f`), shipped a read-only
> **Git inspect** tile and the first workflow recipe **`prReview`** (menu + MCP).

**Branch:** `main`  
**Unpushed range:** `git log origin/main..HEAD`

| SHA | Summary |
| --- | ------- |
| `a92440f` | Ship git worktree areas and fix free-tile room navigation |
| `19b6ec8` | Ship git inspect tile for branch and dirty status |
| `f55fa7f` | Ship `prReview` recipe + this handoff |

Read in order when resuming: `Agents.md` → this file →  
[`Mosaic · Workflow Recipes.md`](./Mosaic%20%C2%B7%20Workflow%20Recipes.md) →  
[`Mosaic · Open Issues.md`](./Mosaic%20%C2%B7%20Open%20Issues.md).

---

## Do not re-do

### Worktree create (`a92440f`)

New workspace / new room sheets: **Folder | Git worktree**. Runs
`git worktree add` to sibling `<repo>-<name>`, base-branch menu, optional
**Open as new room** without a blank starter workspace. Empty room rows can
select and switch the canvas. See `GitWorktree.swift`.

### Git inspect tile (`19b6ec8`)

| Piece | Detail |
| --- | --- |
| Kind | `git` |
| Create | Canvas context menu **Git** |
| Root | Workspace/room directory by default. `rootPath` is a preservation pin after a room move, not a user-facing folder picker. |
| Shows | Branch / upstream / ahead·behind, dirty `status --porcelain`, recent `log --oneline` |
| Refresh | Title-bar ↻ |
| Non-goals | No commit, stage, checkout, push, or any write to the repo |

Code: `MosaicCore/GitTile.swift`, `MosaicCanvas/GitNodeView.swift`.  
Tests: `MosaicCoreTests/GitInspectTests`, `MosaicFeaturesTests/GitTileTests`.

### PR Review recipe (R1 — this commit)

| Entry | Path |
| --- | --- |
| Human | **File ▸ Open PR Review…** (⇧⌘R) |
| MCP | `mosaic_run_workflow` recipe `prReview` |
| Plan | Pure `PRReviewRecipe.plan` → room + Checkout workspace + fixed slots |

**Slots:** `files`, `review`, `testsShell`, `gitShell`, stickies `blockers` /
`nits` / `praise` (yellow / pink / green), optional `prPage` + `reviewer`.  
**Shortcuts:** ⌘1 Review, ⌘2 Tests, ⌘3 PR page when present.  
**Idempotence:** always creates a **new room**.  
**Non-goals:** does not post GitHub reviews or mutate the remote PR.

Code pointers:

| Area | Start |
| --- | --- |
| Plan + `gh` meta | `Workflow/PRReviewRecipe.swift` |
| Sheet | `PRReviewEditorViewController.swift` |
| Orchestration | `AppFeature` `.agent(.runPRReview)` → install on `workspaceActivated` |
| MCP | `MosaicAgentServer.runWorkflowTool` |
| Menu | `MosaicApplication` File menu; `mosaicOpenPRReview:` |
| Tests | `PRReviewRecipeTests` |
| Stand-in script | `Scripts/pr-review` (still useful as a multi-tool playbook) |

---

## How to run

```sh
# Package tests
swift test --package-path MosaicPackage --filter 'Git|PRReview'

# Debug app
xcodegen generate
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug \
  -derivedDataPath .build/DerivedData build
open .build/DerivedData/Build/Products/Debug/Mosaic.app

# MCP
swift build --package-path MosaicPackage --product mosaic-mcp
```

Bundle id Debug: `com.stareraadaspace.mosaic.debug`.

**Smoke:**

1. New workspace → Git worktree → create area on canvas.  
2. Right-click → **Git** inside that area; confirm branch + dirty list.  
3. File ▸ Open PR Review… with a real PR number + this repo path; confirm room layout.

---

## Suggested next work

1. **R2** — `mosaic_add_finding` / compile review (slot-aware findings).  
2. Git tile empty state: move into a git workspace in this room, or bind the workspace/room folder. Gear shows the inherited path and **Follow workspace again** when pinned. Do not add a tile-level folder picker.  
3. Optional: `prReview` worktree / `gh pr checkout` automation (create UI already exists).  
4. Use a real PR room once; tune `PRReviewRecipe` geometry constants if needed.

---

## Open Issues touch-ups

Already reflected in `Documentation/Mosaic · Open Issues.md` for this session:

- C2 worktree create + git inspect tile marked fixed  
- R1 marked fixed; R2/R3 still open  
