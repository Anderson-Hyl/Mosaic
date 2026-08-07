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
