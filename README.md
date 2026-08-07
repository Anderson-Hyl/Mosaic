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

### Tool workspaces

Day-to-day development runs in a Campus room where each tool-workspace tile is
a PTY terminal kept alive on one command at the repo root. The commands are
self-contained zsh scripts in [`Scripts`](./Scripts/):

| Tile  | Command                | Shows                                                                     |
| ----- | ---------------------- | ------------------------------------------------------------------------- |
| Diff  | `Scripts/diff-watch`   | auto-refreshing colored staged + unstaged diff; branch summary when clean |
| Xcode | `Scripts/xcode`        | regenerates and opens `Mosaic.xcodeproj`; return reruns                   |
| Run   | `Scripts/run`          | `xcodegen` + `xcodebuild` Debug, then opens `Mosaic.app`; return reruns   |
| Build | `Scripts/build-watch`  | `swift build --package-path MosaicPackage`, rerun when sources change     |
| Tests | `Scripts/test-watch`   | `swift test --package-path MosaicPackage`, rerun when sources change      |
| Agent | `Scripts/agent-status` | `.agent/current` phase files plus short git status                        |

In FlutterFlow Campus → room **Mosaic · Native Workspace** → area **Mosaic · Development**, the bottom row hosts `Diff · live`, `Xcode · project`, and `Run · Mosaic` as ready terminal tiles.

## Current document map

1. `Mosaic · Vision & Scope.md`
2. `Mosaic · Campus Feature Inventory.md`
3. `Mosaic · AppKit SwiftUI Tech Map.md`
4. `Mosaic · Architecture & Data Model.md`
5. `Mosaic · Decisions & Open Questions.md`
6. `Mosaic · Telegram Component Reference.md`
