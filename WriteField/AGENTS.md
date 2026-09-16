# WriteField agent guide

WriteField is a **separate app** in this checkout: spatial long-form Markdown,
iPadOS + macOS, App Store sandbox. One-line product: **AI is the reader, not
the author.**

Product, spike order, and floor rules live in
`/Users/anderson/Developer/write-field` until that tree moves here. Do not copy
those planning files into Mosaic. Do not implement the writing editor as a
Mosaic room or as a second target on `Mosaic.app`.

## Before making changes

1. `Documentation/Mosaic · WriteField.md` (this repository)
2. `/Users/anderson/Developer/write-field/AGENTS.md`
3. `/Users/anderson/Developer/write-field/技术规划 v0.1 · 底座与架构.md`

## This target

- Scheme: **WriteField**. Open `Mosaic.xcworkspace`, not `Mosaic.xcodeproj`.
- Link **only** portable SPM products (`MosaicGeometry` today). Never link
  `MosaicCanvas`, `MosaicFeatures`, `MosaicControl`, or Sparkle.
- SwiftUI multiplatform. Do not write `NSView` / `NSTextView` /
  `InfiniteCanvasNSView`.
- Observation + SQLiteData when persistence starts. Do not start with TCA.
- No ScreenCaptureKit, PTY, `Process` for git, Unix MCP sockets, or an iOS
  destination on Mosaic.app.

Mosaic AppKit rules (10pt type, Companion, tour film, TGUIKit) do not apply
here. WriteField floor rules (no `body.write`, no AI timer, clean Markdown)
do not apply to Mosaic.
