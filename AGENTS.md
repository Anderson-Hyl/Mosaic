# Mosaic agent guide

## Purpose

Build a native macOS spatial development workspace inspired by Campus, using
AppKit + SwiftUI. Treat the project as local-first and make structured data-layer
operations available to agents instead of attempting to mirror every UI action.

## Before making changes

Read these documents in order:

1. `Documentation/Mosaic · Vision & Scope.md`
2. `Documentation/Mosaic · Campus Feature Inventory.md`
3. `Documentation/Mosaic · AppKit SwiftUI Tech Map.md`
4. `Documentation/Mosaic · Architecture & Data Model.md`
5. `Documentation/Mosaic · Decisions & Open Questions.md`

Use `Documentation/Mosaic · Telegram Component Reference.md` when working on
visual language or reusable macOS controls.

When working on **external apps as tiles**, window streaming, ScreenCaptureKit,
or click-through into other processes, also read:

6. `Documentation/Mosaic · Window Stream Investigation.md`
7. `Demos/WindowStreamDemo/README.md` (standalone spike; not part of the app target)

When working on **workflow recipes** (one-click workstations such as PR review,
slot layouts, or later tile-to-tile findings), also read:

8. `Documentation/Mosaic · Workflow Recipes.md`
9. `Documentation/Mosaic · Handoff · Post Batch C.md` (practice script, camera policy)

When working on **drag alignment guides**, a digital-rain / toy tile, or
locking Mosaic with Touch ID, also read:

10. `Documentation/Mosaic · Handoff · Alignment Guides & Digital Rain.md`

When working on **user-bound surfaces** (web URL / window bind at create,
`createBoundSurface`, or one-shot `mosaic_create_tile`), also read:

11. `Documentation/Mosaic · User-bound Surfaces.md`
12. `Documentation/Mosaic · Handoff · User-bound Surfaces.md`

Do not add a Music tile or a plugin SDK. Room soundtrack, if any, is a room
property developed in another worktree — not a `CanvasNodeKind`.

Do not re-prove ScreenCaptureKit feasibility from scratch, and do not redesign
the `windowStream` tile from first principles. Both are settled: single-window
capture ships in the app, true window reparenting is not available on public
APIs, and click-through is deliberately left in the demo. The investigation
document explains why each of those is the way it is.

## Current technical direction

- UI shell: AppKit with SwiftUI where it provides clear leverage.
- Persistence: SQLiteData.
- Architecture: feature-oriented state and dependencies; use TCA selectively,
  especially for workflows that benefit from explicit effects and testing.
- Canvas: prioritize viewport culling, bounded live views, and measured
  performance over a purely SwiftUI implementation.
- Agent integration: keep MCP operations small, semantic, and data-oriented.

The repository is still in the research phase. Do not invent settled decisions
where the decision log marks an item as open.
