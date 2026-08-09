# Mosaic

Mosaic is a macOS-native, local-first development workspace inspired by Campus.
The intended implementation uses AppKit + SwiftUI, with SQLiteData as the
persistence layer and a deliberately small, data-oriented MCP surface.

The project is currently in product and architecture research. Start with the
documents in [`Documentation`](./Documentation/).

## Development

The app is an XcodeGen-generated macOS project with all feature code in a local
Swift package. It uses a provisional macOS 15 deployment target while the final
compatibility floor is still an open product decision.

```sh
xcodegen generate
open Mosaic.xcodeproj
```

Run the `Mosaic` scheme. `Mosaic.xcodeproj` is generated and never committed.

Package development works directly with SwiftPM:

```sh
swift build --package-path MosaicPackage
swift test --package-path MosaicPackage
```

The code is split along the current architecture boundaries:

- `Mosaic/`: app shell — AppKit application lifecycle and main window
- `MosaicPackage/`: the Swift package with all other modules
  - `MosaicFeatures`: stable business flows and SwiftUI composition using TCA
  - `MosaicPersistence`: SQLiteData bootstrap and future schema migrations
  - `MosaicCanvas`: the AppKit canvas boundary; no renderer is selected yet
  - `MosaicComponents`: shared macOS components; no visual system is fixed yet
  - `MosaicCore`: dependency-free domain types
  - `MosaicMCP`: dependency-free MCP protocol core and Unix-socket listener
  - `MosaicMCPShim`: the `mosaic-mcp` stdio executable agents connect through

## Agent integration (MCP)

The running app hosts an MCP server on a Unix socket
(`~/Library/Application Support/Mosaic/mcp.sock`, override with
`MOSAIC_MCP_SOCKET`). Agents speak ordinary stdio MCP to the bundled shim,
which proxies to the app — launching it first if needed:

```sh
swift build --package-path MosaicPackage
claude mcp add mosaic -- "$(pwd)/MosaicPackage/.build/debug/mosaic-mcp"
```

Tools are deliberately small, semantic, and data-oriented (see `AGENTS.md`):
they carry intent, never UI events. The surface covers what the app itself can
do — the durable structure, and the *presentation*: what the user is looking at.

**Read**

| Tool | Effect |
| ---- | ------ |
| `mosaic_overview` | rooms → workspaces tree with live tile counts and ids |
| `mosaic_read_canvas` | loaded room: regions, tiles, geometry, content, chords, and what is on screen |

**Rooms**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_room` | a whole canvas of its own, with one placed workspace; opens it |
| `mosaic_open_room` | switch the canvas to another room, flushing this one first |
| `mosaic_update_room` | rename the loaded room, rebind its project folder |

**Workspaces**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_workspace` | add a workspace, placed on free canvas |
| `mosaic_update_workspace` | rename, re-summarize, arrange (layout), recolor, move/resize |
| `mosaic_delete_workspace` | remove a region, freeing or deleting the tiles inside |
| `mosaic_focus_workspace` | move the user's camera to a workspace and fit it |

**Tiles**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_tile` | add a tile of any kind, snapping into a workspace's layout |
| `mosaic_update_tile` | retitle any tile; rewrite a note's body |
| `mosaic_move_tile` | move, resize or raise — geometry decides workspace membership |
| `mosaic_delete_tile` | remove a tile (its shell too, for a terminal) |
| `mosaic_focus_tile` | move the user's camera to a tile (maximizes it while fullscreen) |
| `mosaic_set_tile_shortcut` | assign or remove a tile's ⌘-digit camera shortcut |

**Presentation** — what the user is looking at, so an agent can walk somebody
through a flow instead of only leaving results behind.

| Tool | Effect |
| ---- | ------ |
| `mosaic_present` | fill the window with a tile or workspace, or return to the canvas |
| `mosaic_select_tiles` | set the selection — point at what you are talking about |
| `mosaic_set_camera` | pan and zoom directly |
| `mosaic_set_background_style` | grid / dots / blank |
| `mosaic_undo` · `mosaic_redo` | walk the room's history — the same one ⌘Z walks |

Closed sets (tile kinds, layouts, accents, background styles) are spelled out
as JSON Schema `enum`s, so an agent never has to guess them from whatever
happens to be on the canvas.

Every mutation flows through the same `AppFeature` reducer as user edits —
the app stays the single writer, changes appear on screen immediately, and
⌘Z steps back over agent edits like any other.

### Tool workspaces (FlutterFlow Campus)

Day-to-day development runs in a Campus room. Each tool tile is a PTY terminal
kept on one command at the **repo root**. Scripts live in [`Scripts`](./Scripts/).

#### Primary layout — room **Mosaic**

Recreate this when Campus data is missing. Bind the area/workspace to this
repository directory, then add four terminal tiles:

| Tile | Suggested title | Startup command | Interaction |
| ---- | --------------- | --------------- | ----------- |
| Agent / dev shell | `Agent · terminal` | interactive shell (default PTY; cwd = repo root) | talk to the agent, edit, git, etc. |
| Git diff | `Diff · enter` | `Scripts/diff` | show status + `git diff HEAD`; **Enter** refreshes |
| Build & run | `Run · Mosaic` | `Scripts/run` | `xcodegen` + Debug `xcodebuild`, then open app; **Enter** rebuilds |
| Launch only | `Launch · Mosaic` | `Scripts/launch` | open the already-built Debug app; **no rebuild** so sandbox path stays stable |

Recommended placement: Agent large on the left/center; Diff, Run, and Launch stacked
on the right.

Use **Launch** for day-to-day reopen. Use **Run** only when sources or the project
file changed. Both scripts target the same fixed DerivedData path
(`.build/DerivedData`), so containers do not jump until you rebuild.

#### Optional helper scripts

| Tile | Command | Shows |
| ---- | ------- | ----- |
| Diff (live) | `Scripts/diff-watch` | auto-refresh every ~1s |
| Xcode project | `Scripts/xcode` | regenerate and open `Mosaic.xcodeproj`; Enter reruns |
| Package build | `Scripts/build-watch` | `swift build` on source changes |
| Package tests | `Scripts/test-watch` | `swift test` on source changes |
| Agent status | `Scripts/agent-status` | `.agent/current` + short git status |

## Current document map

1. `Mosaic · Vision & Scope.md`
2. `Mosaic · Campus Feature Inventory.md`
3. `Mosaic · AppKit SwiftUI Tech Map.md`
4. `Mosaic · Architecture & Data Model.md`
5. `Mosaic · Decisions & Open Questions.md`
6. `Mosaic · Telegram Component Reference.md`
