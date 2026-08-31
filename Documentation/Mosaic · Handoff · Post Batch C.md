# Handoff · Post Batch C (review polish, PR practice, camera)

> **`prReview` / `Scripts/pr-review` were removed 2026-08-31.** Do not restore
> them. Camera settle policy below still stands. Tombstone:
> [`Mosaic · Workflow Recipes.md`](./Mosaic%20%C2%B7%20Workflow%20Recipes.md).

> **Session 2026-08-12.** Batch C shipped, then owner review found sidebar /
> sticky / ghost-workspace bugs and camera jank on dense rooms. Workflow
> recipes are **designed** (not implemented); a MCP script stands in for
> hands-on PR review practice.

**Branch:** `main`  
**Unpushed tip (after this handoff commit):** see `git log origin/main..HEAD`

| SHA | Summary |
| --- | ------- |
| `21ac76a` | Ship Batch C: Files, stickies, settings cards, and open space |
| `67c3389` | Document workflow recipes and the PR review workstation |
| `8586e19` | Place ghost workspaces when a room opens |
| `19fc30b` | Add `Scripts/pr-review` for a hands-on PR workstation |
| `ddbc457`…`7c185d3` | Camera: drop region ghosting, kill affine thrash, settle without jolt |

Read in order when resuming: `Agents.md` → `Documentation/Mosaic · Workflow Recipes.md` → this file. Full Batch C product plan remains in `Documentation/Mosaic · Handoff · Batch C.md`.

---

## Do not re-do

### Batch C product (`21ac76a`)

Files tile, sticky notes, `MosaicCardStack` gear panels, move-to-open-space,
tile rename — see Batch C handoff **Results** section.

### Sidebar free tiles (in Batch C commit + tests)

| Bug | Fix |
| --- | --- |
| Free-tile rows jumped on activate | Outline free list no longer follows canvas z-order; DB outline uses `createdAt`; live outline preserves prior free order |
| No selection pill on free tiles | `selectedItemID` prefers focused/sole-selected free tile over active workspace |

### Sticky swatches (post-ship polish in tree)

| Bug | Fix |
| --- | --- |
| Swatches only at `.live`; hard to pick | Show on hover / selected / live; host-level tracking feeds `setHovered`; swatch hit-test whenever visible; optimistic fill on pick |

### Ghost workspaces (`8586e19`)

| Bug | Fix |
| --- | --- |
| Sidebar workspace with **0 tiles**, cannot focus | Agent create in an unloaded room used `frame = .zero`; open never placed it. `roomSnapshot` now runs `placeUnplacedWorkspaces` |

### Workflow recipes (design only — `67c3389`)

[`Mosaic · Workflow Recipes.md`](./Mosaic%20%C2%B7%20Workflow%20Recipes.md): abstract **Recipe / Slot / WorkstationPlan**, first instance `prReview`, later **findings** interop (agent → sticky). Not implemented in app code.

### PR practice script (`19fc30b`)

```sh
# Debug Mosaic running; mosaic-mcp built
Scripts/pr-review --pr 42
Scripts/pr-review --pr-url 'https://github.com/org/repo/pull/42' --agent claude
Scripts/pr-review --list   # playbook only
```

Builds a room with Files / Review note / Tests / Git / stickies (+ optional web/agent) via MCP. Does **not** post GitHub reviews. Temporary stand-in until R1 (`mosaic_run_workflow`).

### Camera / dense-room pan-zoom (`ddbc457` … `7c185d3`)

Owner saw jank and title-band **ghosting** only on dense rooms (e.g. PR Review layout). Iterations:

1. Disable CA implicit actions when rebuilding region/grid layers (ghosting).  
2. Avoid full content `apply` on pure pan (hosts: frame only).  
3. **Reverted** interactive affine transforms on NSView layers — they fought AppKit and caused large frame thrash.  
4. Settle after scroll/magnify pause: do **not** full `syncHostViews` on pan-only settle (that was the “jolt when movement stops, even without releasing”). Zoom settle still full-syncs.

**Current camera policy (keep this):**

- Interactive pan/zoom: `redrawBackground` + `redrawRegions` (actions off) + `syncHostsForCamera` (frames, pixel-aligned, cull/attach).  
- Minimap ~20 Hz while gesturing.  
- Settle (~0.12 s quiet): `viewportSettled` then `isInteracting = false`; full host sync **only if zoom changed**.  
- Do **not** reintroduce NSView-layer affine camera without a dedicated container that does not fight view geometry.

---

## How to run

```sh
# Package tests (sidebar / ghost / camera-related)
swift test --package-path MosaicPackage --filter 'SidebarTests|WorkspaceRegionTests|StickyTileTests'

# Debug app
xcodegen generate
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug \
  -derivedDataPath .build/DerivedData build
open .build/DerivedData/Build/Products/Debug/Mosaic.app

# MCP shim for Scripts/pr-review
swift build --package-path MosaicPackage --product mosaic-mcp
Scripts/pr-review --pr <n>
```

Bundle id Debug: `com.stareraadaspace.mosaic.debug`. Release install to `/Applications` was **not** refreshed in this session.

---

## Suggested next work

1. **R1** — implement `prReview` recipe (menu + `mosaic_run_workflow`); retire or thin-wrap `Scripts/pr-review`.  
2. **R2** — findings tools after slots stable.  
3. Canvas perf (optional): reuse region CALayer paths without full rebuild; demote non-focused live tiles while gesturing.  
4. Backlog unchanged: C2 worktree UI, Files dir watch, etc. (`Open Issues`).

---

## Open Issues touch-ups for this session

When editing `Documentation/Mosaic · Open Issues.md`:

- Point at this handoff for post–Batch C polish  
- Mark ghost-workspace / sidebar free-tile / sticky-hover as fixed if listed  
- Keep R1–R3 as design / not implemented  
- Camera jank: note current policy, not open unless new regressions  

---

## Code pointers

| Area | Start |
| --- | --- |
| Ghost place on open | `RoomStore.placeUnplacedWorkspaces` / `roomSnapshot` |
| Free-tile sidebar order + selection | `AppFeature.outlineWithLiveCounts`, `SidebarViewController.selectedItemID` |
| Sticky hover + pick | `StickyNodeView`, `CanvasNodeHostView.setHovered` |
| Camera gesture | `InfiniteCanvasNSView.applyInteractiveViewport`, `syncHostsForCamera`, `scheduleViewportSettle` |
| PR practice | `Scripts/pr-review` |
| Recipe design | `Documentation/Mosaic · Workflow Recipes.md` |
