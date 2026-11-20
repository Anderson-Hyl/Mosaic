# Mosaic feature map

A map of Mosaic’s user-facing behavior, derived from the current sources.
Use it to decide what a change is allowed to touch, how a person reaches the
behavior, and what would count as proof that it still works.

This is a description of the code, not a product promise. Where a menu, a
comment, and a reducer disagree, the entry says so and marks the gap
**Uncertain**. The Campus inventory in `Documentation/Mosaic · Campus Feature Inventory.md`
is older than this map; follow the files named here.

## How to read an entry

Each feature has a stable id (`shell.sidebar`, `tile.web`).

| Field | Meaning |
| --- | --- |
| What | What the person gets. |
| Code | Module and file that own the behavior. Paths are relative to the repo root. |
| Reach | Window, menu, toolbar, button, keyboard chord, or accessibility id. |
| Prove | A check that exercises that path. UI proof means a Debug build on macOS; see `Documentation/AgentVerification.md`. |

Closed sets an agent can also pass as data (tile kind, accent, background)
are enumerated in the MCP tool schemas in `MosaicPackage/Sources/MosaicFeatures/Agent/MosaicAgentServer.swift`. Those tools change the model through `AppFeature`. They do not open menus. A screenshot of a menu, sheet, or pill needs the Debug control socket (`mosaic` CLI), also described in the verification proposal.

## Two ways to reach the same product

| Surface | When it is on | What it proves |
| --- | --- | --- |
| Menus, toolbar, canvas, sheets | Every build | What a person does |
| MCP (`mosaic-mcp` → `mcp.sock`) | App is running. Debug and Release use different Application Support folders | The model changed: rooms, tiles, camera, soundtrack binding, terminal bytes |
| Control socket (`mosaic` → `control.sock`) | `#if DEBUG` only, started in `Mosaic/MosaicApplicationDelegate.swift` | A gesture happened: click, menu row, typing, `window.shot` |

Socket files live under `~/Library/Application Support/Mosaic Debug/` for a Debug build and `~/Library/Application Support/Mosaic/` for Release (`MosaicPackage/Sources/MosaicCore/MosaicSupport.swift`). MCP can be overridden with `MOSAIC_MCP_SOCKET`. The control client reads `MOSAIC_CONTROL_SOCKET`.

## Index

- [Shell](Shell.md) — window, menus, toolbar, sidebar, lobby, jump palette, lock
- [Canvas](Canvas.md) — camera, rooms, workspaces, inspector, drop, alignment
- [Tiles](Tiles.md) — shared chrome and every `CanvasNodeKind`
- [Attention, soundtrack, profiles](Attention.md) — waiting, MRU, overview glance, song, identity

Keyboard chords that the canvas handles itself are collected in [Shell](Shell.md#canvas-chords). Menu items that only set `keyEquivalent` are listed with the feature they invoke.
