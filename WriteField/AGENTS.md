# WriteField agent guide

WriteField is a **separate app** in this checkout. Opens like Pages: the
manuscript is a page in the middle; AI, drafts, and sources sit around it.
One-line product: **AI is the reader, not the author.**

Working name: **写作现场**. **写作画布 is retired** — the form is not a canvas.

Product, spike order, and floor rules live in
`/Users/anderson/Developer/Swift/write-field` until that tree moves here. Do not
copy those planning files into Mosaic. Do not implement the writing editor as a
Mosaic room or as a second target on `Mosaic.app`.

## Before making changes

1. `Documentation/Mosaic · WriteField.md` (this repository)
2. `/Users/anderson/Developer/Swift/write-field/AGENTS.md`
3. `/Users/anderson/Developer/Swift/write-field/技术规划 v0.1 · 底座与架构.md`
4. `/Users/anderson/Developer/Swift/write-field/技术规划 v0.1 · 数据模型.md`

## This target

- Scheme: **WriteField**. Open `Mosaic.xcworkspace`, not `Mosaic.xcodeproj`.
- Generate with `xcodegen generate --spec WriteField.yml`.
- Link **WriteFieldData** and only portable Mosaic products (`MosaicGeometry`
  today, unused until a later spike). Never link
  `MosaicCanvas`, `MosaicFeatures`, `MosaicControl`, or Sparkle.
- SwiftUI multiplatform. Do not write `NSView` / `NSTextView` /
  `InfiniteCanvasNSView`.
- Observation + SQLiteData `@FetchAll`. Do not start with TCA.
- S0/S1 shell is a paper in the center, not `NavigationSplitView`, not a canvas.
- Colors: `WriteFieldTheme` (surfaces follow `ColorScheme`; four
  `AnnotationRole` marks). Paper and cards are writing-suitable surfaces, not
  forever pure white. Role overrides via `RoleColorOverrides` later — do not
  invent a fifth kind color per AI verb.
- S1: cards hang on both sides of the current paragraph and follow its Y;
  they collapse when that paragraph leaves the paper. No world camera,
  pan/zoom, or viewport columns.
- S2: the paper is bundled CodeMirror 6 in `WKWebView` (`writefield://`
  scheme, not `file://`). Composition / marked text does not write
  `topics.body`. Selection and caret-paragraph Y are runtime-only.
  Do not add Jev, LLM, KaTeX, or a second kernel.
- S3: drag an expanded card without scrolling the paper; drag on the
  paper without the cards eating pan. Persist the author's offset in
  `cards.x` / `cards.y` relative to the paragraph, not world coordinates.
  A card taller than the scene scrolls its own content. Do not turn the
  paper into a LiveNode, and do not add a second camera.
- S4: pull from the **caret paragraph’s side** (finger-sized hit on the
  block edge — not the paper sheet chrome, not the character gutter) onto a
  card to insert a typed `edges` row. Keyboard equivalent: select a card,
  ⌘L /「链接到当前段落」. Wires use Mosaic’s `solveLeft` Z skeleton in
  Mosaic circuit look: orthogonal L + `roundCorners` (ρ=14). Do not feed
  paragraph ports into hub `WorkspaceWireRouter` (`detourClearance` must
  be > 0; the hub router still returns `.invalid` for a side port). Drag
  uses **global** pointer minus start (named scene space did not resolve
  from the card — origin was local ~40×6). Do not pin the card to
  paragraph Y. Do not open a blank-drop action menu yet (S6).
- No ScreenCaptureKit, PTY, `Process` for git, Unix MCP sockets, system
  Writing Tools Rewrite / Compose, or an iOS destination on Mosaic.app.

Mosaic AppKit rules (10pt type, Companion, tour film, TGUIKit) do not apply
here. WriteField floor rules (no `body.write`, no AI timer, clean Markdown)
do not apply to Mosaic.
