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

| Tool | Effect |
| ---- | ------ |
| `mosaic_overview` | rooms → workspaces tree with live tile counts and ids |
| `mosaic_read_canvas` | loaded room: regions, tiles, geometry, note content |
| `mosaic_create_note` | add a note tile, snapping into a workspace's layout |
| `mosaic_update_note` | rewrite a note's title/content |
| `mosaic_create_workspace` | add a workspace, placed on free canvas |
| `mosaic_focus_workspace` | move the user's camera to a workspace |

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
