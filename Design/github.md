repo: Anderson-Hyl/Mosaic
branch: main

## Last sync

date: 2026-08-17

### Updated in this project

- Derived a 22-tool MCP surface from `CanvasFeature.Action` and `AppFeature.Action`
- Built an MCP tool reference page with a schematic diagram per tool
- Lifted colors, spacing and type from `MosaicPalette` / `MosaicTheme`
- Filed the 2026-08-17 design audit: token baseline vs implementation drift, with a six-step landing order
- Landed steps 1–3 (success token, theme scales, one selection grammar). Plan: `Documentation/Mosaic · Handoff · UI Redesign.md`

## Screen map

| Project screen | Repo files |
| --- | --- |
| Mosaic MCP Tools.dc.html | MosaicPackage/Sources/MosaicFeatures/Canvas/CanvasFeature.swift, MosaicPackage/Sources/MosaicFeatures/AppFeature.swift, MosaicPackage/Sources/MosaicCore/CanvasModels.swift, MosaicPackage/Sources/MosaicCore/WorkspaceLayout.swift, MosaicPackage/Sources/MosaicCore/WorkspaceAccent.swift, MosaicPackage/Sources/MosaicComponents/MosaicPalette.swift, MosaicPackage/Sources/MosaicComponents/MosaicTheme.swift, MosaicPackage/Sources/MosaicFeatures/SidebarViewController.swift, MosaicPackage/Sources/MosaicCanvas/CanvasChromeView.swift |
| Mosaic Design Audit.dc.html | MosaicPackage/Sources/MosaicComponents/MosaicPalette.swift, MosaicPackage/Sources/MosaicComponents/MosaicTheme.swift, MosaicPackage/Sources/MosaicCanvas/NoteNodeView.swift, MosaicPackage/Sources/MosaicCanvas/InfiniteCanvasNSView.swift, MosaicPackage/Sources/MosaicCanvas/GitNodeView.swift, MosaicPackage/Sources/MosaicCanvas/TileTitleBarButton.swift, MosaicPackage/Sources/MosaicCanvas/CanvasNodeHostView.swift, MosaicPackage/Sources/MosaicCanvas/CanvasChromeView.swift, MosaicPackage/Sources/MosaicCanvas/CanvasMinimapView.swift, MosaicPackage/Sources/MosaicComponents/MosaicTextField.swift, MosaicPackage/Sources/MosaicComponents/MosaicSheet.swift, MosaicPackage/Sources/MosaicComponents/MosaicContextMenu.swift, MosaicPackage/Sources/MosaicFeatures/NewItemSheetViewController.swift, MosaicPackage/Sources/MosaicFeatures/SidebarViewController.swift |
| Redesign/Mosaic 设计检视.dc.html | Same as the audit tracker. Original Claude Design export. |
| Redesign/Canvas Redesign v2.html | MosaicPackage/Sources/MosaicCanvas/InfiniteCanvasNSView.swift, MosaicPackage/Sources/MosaicFeatures/SidebarViewController.swift, MosaicPackage/Sources/MosaicCanvas/CanvasWorkspaceNSView.swift, MosaicPackage/Sources/MosaicCanvas/CanvasChromeView.swift, MosaicPackage/Sources/MosaicCanvas/CanvasMinimapView.swift |
