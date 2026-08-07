# Mosaic

Mosaic is a macOS-native, local-first development workspace inspired by Campus.
The intended implementation uses AppKit + SwiftUI, with SQLiteData as the
persistence layer and a deliberately small, data-oriented MCP surface.

The project is currently in product and architecture research. Start with the
documents in [`Documentation`](./Documentation/).

## Development

The initial project is a Swift package that Xcode can open directly. It uses a
provisional macOS 15 deployment target while the final compatibility floor is
still an open product decision.

```sh
open Package.swift
swift package resolve
swift run Mosaic
swift test
```

The package is split along the current architecture boundaries:

- `Mosaic`: AppKit application lifecycle and main window
- `MosaicFeatures`: stable business flows and SwiftUI composition using TCA
- `MosaicPersistence`: SQLiteData bootstrap and future schema migrations
- `MosaicCanvas`: the AppKit canvas boundary; no renderer is selected yet
- `MosaicComponents`: shared macOS components; no visual system is fixed yet
- `MosaicCore`: dependency-free domain types

## Current document map

1. `Mosaic · Vision & Scope.md`
2. `Mosaic · Campus Feature Inventory.md`
3. `Mosaic · AppKit SwiftUI Tech Map.md`
4. `Mosaic · Architecture & Data Model.md`
5. `Mosaic · Decisions & Open Questions.md`
6. `Mosaic · Telegram Component Reference.md`
