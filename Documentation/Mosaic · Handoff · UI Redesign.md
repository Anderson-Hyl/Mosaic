# Handoff · UI redesign (token audit → canvas)

> **Session 2026-08-17.** Claude Design inspected the live UI against
> `MosaicTheme` / `MosaicPalette`. The diagnosis and the canvas mock live in
> `Design/Redesign/`. Implementation is stepwise on `ui-design`.

**Branch:** `ui-design`

Read when resuming: `Agents.md` → this file →
[`Design/Redesign/Mosaic 设计检视.dc.html`](../Design/Redesign/Mosaic%20设计检视.dc.html) →
[`Design/Mosaic Design Audit.dc.html`](../Design/Mosaic%20Design%20Audit.dc.html) →
(for step 4) [`Design/Redesign/Canvas Redesign v2.html`](../Design/Redesign/Canvas%20Redesign%20v2.html) →
(for tiles) [`Design/Redesign/Mosaic Tile 检视（离线版）.html`](../Design/Redesign/Mosaic%20Tile%20检视（离线版）.html) →
[`Design/Redesign/Mosaic Tile 设计图（离线版）.html`](../Design/Redesign/Mosaic%20Tile%20设计图（离线版）.html).

The Telegram visual baseline is still
[`Mosaic · Telegram Component Reference.md`](./Mosaic%20%C2%B7%20Telegram%20Component%20Reference.md).

---

## Thesis

The token system is good. Implementation drifted: selected-ness has five
spellings, live vs selected look the same, workspace title bands ignore the
accent luminance clamp, and radii / type / alpha leaked into magic numbers.

Do **not** invent a second palette. Expand `MosaicTheme` and walk every
surface onto it.

---

## Source materials

| File | Role |
| --- | --- |
| `Design/Redesign/Mosaic 设计检视.dc.html` | Original audit (token baseline, 14 findings, proposal, landing order) |
| `Design/Redesign/Canvas Redesign v2.html` | Interactive canvas mock (chip header, selection matrix, chrome) |
| `Design/Redesign/export-src-v2.html` | Editable source of that mock |
| `Design/Redesign/uploads/` | 2026-08-17 screenshots of the pre-redesign app |
| `Design/Redesign/Mosaic Tile 检视（离线版）.html` | 2026-08-18 tile audit: 13 NodeViews, selection / badge / empty-state / metrics |
| `Design/Redesign/Mosaic Tile 设计图（离线版）.html` | Target-state mock per tile. Schematic copy — apply principles, do not paste content |
| `Design/Redesign/Canvas Chrome 提案（离线版）.html` | Step 8: zoom pill → Canvas panel (zoom row, readings, shortcuts, grow) |
| `Design/Redesign/Sidebar 设计（离线版）.html` | Step 9: sidebar modes, rows, menus, overlay |
| `Design/Redesign/Soundtrack Picker 提案（离线版）.html` | Soundtrack sheet: brand red as identity, accent on controls, maximized toolbar |
| `Documentation/Mosaic · Handoff · Workspace Hub v2 设计规范.md` | Historical 2026-09-04 square-core candidate; superseded by v3 below |
| [Workspace Hub v3 会话交接](<Mosaic · Handoff · Workspace Hub v3 会话交接.md>) | 2026-09-06 accepted circular constellation direction, repo-owned concepts, feature mapping and pending implementation checks; not yet implemented |
| [Workspace Hub v3 I1a](<Mosaic · Handoff · Workspace Hub v3 I1a.md>) | Hub selection/navigation separation landed; circular renderer still pending |
| [Workspace Hub v3 I1b](<Mosaic · Handoff · Workspace Hub v3 I1b.md>) | Read-only native Inspector and full-height window/toolbar integration implemented; user visual acceptance pending |
| `Design/Mosaic Design Audit.dc.html` | Repo-owned tracker: citations re-checked on `ui-design`, step status |
| `Design/Audit/` | Screenshots used by the tracker page |

`Design/Mosaic Design Audit.dc.html` is the living status board. Update the
landing-order row when a step lands.

---

## Settled tokens (do not reopen)

Slate hue 215°, anchor `slate800` `#29303A`. Accent is the same hue at full
saturation (`accent500` `#2D74CC` is the brand tint). Danger, success, and
warning are the only hues that leave 215°.

| Scale | Values | Notes |
| --- | --- | --- |
| Radius | 4 nested / 6 small / 10 medium / 14 large | Nested rule: outer = inner + gap (workspace 14 = tile 10 + 4) |
| Type | 11 / 12 / 13 / 16 / 22 / 28 | 10pt abolished. 28 is lock overlay only |
| Alpha | 6 / 12 / 18 / 24 / 34 % | Area / hover / pressed / selected wash / stroke |
| Shadow | S `0.22/10/−2` · M `0.28/14/−2` · L `0.50/40/−12` | Toast / sheet / pills |
| Success | dark `#6FBF8A` / light `#2E7D4F` | Saturation matched to danger |
| Warning | dark `#EDD147` / light `#B8860B` | Storm toggle on-state. Same muted / pressed alphas as danger |

Code: `MosaicTheme` stored fields (`cornerRadius*`, `fontSize*`, `alpha*`) and
`MosaicPalette.successDark` / `successLight` / `warningDark` / `warningLight`.
Interaction fills:

- `hoverFill` = accent @ 12%
- `pressedFill` = accent @ 18%
- `accentMuted` = accent @ 24%

Same alphas in dark and light. Accent *colour* still goes through
`MosaicPalette.accent` (brightness clamp).

---

## Landing order

| Step | Status | What |
| --- | --- | --- |
| 0 | **Done** | Audit tracker page in `Design/` |
| 1 | **Done** | `systemRed` → `colors.danger`; add success; Git additions use it |
| 2 | **Done** | Radius / type / alpha scales in `MosaicTheme`; replace naked numbers |
| 3 | **Done** | One selection grammar on tile, sheet, minimap, sidebar; split selected vs focused |
| 4 | **Done** | Workspace title band → colour chip; selected workspace on the step-3 grammar |
| 5 | **Done** | `MosaicTextField` 33 → 28; toast / sheet / pills share radius, hairline, shadow S/M/L |
| 6 | **Done** | One `MosaicGlyphButton` (18 / 22 / 28); hover from `alphaHover` |
| 7 | **Done** | Tile audit: ⌘ badges, empty states, chrome metrics, warning token |
| 8 | **Done** | Canvas chrome panel: zoom row, readings, shortcuts disclosure, grow |
| 9 | **Done** | Sidebar: room pill + overlay, row hover, pin persist, empty state |

One class of token per step. The six-step token walk is complete. Step 7
walked the 13 NodeViews onto that grammar. Step 8 is the canvas
configuration card from `Design/Redesign/Canvas Chrome 提案（离线版）.html`.

---

## Done — do not re-do

### Step 1 · Semantic colour

- `MosaicPalette.successDark` / `successLight`
- `MosaicColorTokens.success` / `successMuted` / `successPressed` (washes 18 / 24, same as danger)
- 12 tile close buttons: `hoverTint: MosaicTheme.standard.colors.danger`
- `GitDiffRenderer.attributedDiff`: additions use success, not `systemGreen`

Tests: `MosaicPaletteTests`, `GitTileViewTests.attributedDiffUsesSuccessAndDangerTokens`.

### Step 2 · Three scales in the theme

Naked **10pt / 12.5 / 15** and corner radii **5 / 8 / 12 / 13 / 14** are gone
from `MosaicPackage/Sources`. Call sites use `theme.cornerRadius*`,
`theme.fontSize*` / `theme.font*`, `theme.alpha*`.

Notable mappings:

- Tile plates → `cornerRadiusMedium` (10)
- Sheet / chrome pills / workspace plate / marquee → `cornerRadiusLarge` (14)
- Text field / checkbox / title-bar glyph → `cornerRadiusSmall` / `Nested`
- Shortcut badges and git captions → 11 (`fontMonoCaptionMedium` / `fontCaption`)
- Sheet title → `fontTitle` (16); launch title → `fontDisplay` (22); lock → `fontLock` (28)

Tests: `MosaicThemeScaleTests` in `MosaicPaletteTests.swift`.

`MosaicTheme(tint:)` grew defaulted fields. Incremental SPM links can still
see the old init in stale `.o` files; touch the caller or rebuild the module.

### Step 3 · Selection grammar

One syntax on every surface:

```
hover 12% → pressed 18% → selected = 2px accent + 24% wash → focus = selected + outer halo
drop target = 18% + dashed 2px
```

- `MosaicSelectionChrome` + `MosaicTheme.selectionChrome` / `paintSelection` / `paintFocusHalo`
- Tiles: `TileSelectionChrome` from `applyColors()`. Selected = 2px + 12% plate wash (`alphaHover`; canvas mock is 10%). `.live` is focused: same plate chrome + 3px `accentMuted` halo as a `CALayer` on `CanvasNodeHostView` (not an extra NSView, and not inside `scaleView`). Compact rows (sheet / sidebar) keep the 24% selected wash.
- Zoom: camera resizes go through `CanvasNodeHostView.setCameraFrame` — gesture frames scale `scaleView.layer` only, `layoutContent()` (from `update(node:…)`) lands real geometry at settle. Writing `scaleView.frame`/`bounds` per gesture frame re-runs the content's Auto Layout, whose screen-pixel rounding moves every text frame in world units each tick — that was the flickering tile text. When geometry *is* written, frame then bounds must both be written (a frame write resets bounds, and chrome then solves against screen size). Contract: `ZoomTextStabilityTests`.
- New-item sheet cells and sidebar rows: 2px + 24% wash. Selected label ink stays `colors.text` (no more white-on-solid-accent)
- Minimap: idle workspace = 6% + 1px @ 34%; active workspace = selected chrome. Selected tiles are accent marks
- Workspace drop target: 18% + dashed 2px. Title band unchanged

Tests: `MosaicSelectionChromeTests`, `SelectionBorderTests`.

### Step 4 · Workspace chip (straight replace — the branch is the A/B)

- Solid title band is gone from `InfiniteCanvasNSView.redrawRegions`. The name
  rides in a chip: user colour verbatim, `cornerRadiusSmall`, 11pt semibold,
  ink via `MosaicPalette.ink(on:)` (Rec. 709 luma, threshold 150/255 — orange /
  green / pink get slate950 ink, blue / teal / red get white). Beside it a
  quiet `"N tiles"` count (`tertiaryText`; membership computed geometrically).
- Selected workspace speaks the step-3 grammar: 2px `colors.accent` border +
  3px `accentMuted` halo ring. The user colour stays identity only (6% plate
  wash, 34% idle stroke). Drop target unchanged (18% + dashed 2px, region
  colour). Grip echoes whatever the border colour resolved to.
- Region header buttons re-inked: `grayText` on normal plates; on wallpaper
  plates `MosaicPalette.ink(on: wallpaper)` at 0.92 / count at 0.65.
- Far out (strip shorter than the chip, ~zoom 0.45) the chip drops its text
  and stays a colour mark — same reading as the minimap.
- Minimap: full-width solid sliver → chip-sized mark top-left; selected
  workspace stroke is the system accent now (wash stays the region colour).
- `topRoundedRectPath` deleted (band was its only caller).

Tests: `chipInkFlipsWithTheAccentLuma` (MosaicPaletteTests),
`theActiveWorkspaceDrawsSelectionChromeInsteadOfABand` (replaced
`theActiveWorkspaceBrightensItsTitleBandInsteadOfABorder`).

Host lookup in title-bar / maximize tests now walks `cameraHostContainer`, so
`TileTitleBarTests.everyTitleBarControlDrawsInTheSameBox` and
`TileMaximizeTests` pass. Remaining known failures, unrelated:
`RegionMaximizeTests.draggingATileInFullscreenMovesItInTheWorld` (1),
`ContextMenuPresentationTests` (2), `TerminalSessionTests` (1).

### Step 5 · Controls and floating chrome

- `MosaicTextField` height is `theme.controlHeight` (28). Corner was already
  `cornerRadiusSmall` (6).
- Shadow tokens on `MosaicTheme`: S `0.22/10/−2`, M `0.28/14/−2`, L
  `0.50/40/−12`. `paintShadow` / `paintFloatingChrome` write plate + 1px
  `sheetHairline` + the chosen shadow.
- Family: toast = medium radius + M shadow; sheet = large + L; zoom / room /
  soundtrack pills and the 28pt chrome glyph plate = large + S. Disabled
  chrome glyph keeps S radius and drops opacity to 0.1.

Tests: `shadowScaleIsThreeSteps`, `textFieldMatchesControlHeight`,
`toastUsesMediumChrome`, `floatingChromeUsesTheLargeShadowAndHairline`.

### Step 6 · Glyph button

- `MosaicGlyphButton` is the one square icon control. Sizes `small` 18 /
  `medium` 22 / `large` 28. Ghost chrome (title bar, sidebar) washes
  `alphaHover` / `alphaPressed` of the tint; floating chrome (canvas sidebar
  toggle) reuses step-5 `paintFloatingChrome`. Close still takes
  `hoverTint: colors.danger`.
- `TileTitleBarButton` and `MosaicIconButton` are typealiases.
  `CanvasIconButton` is gone. Maximized / fullscreen header buttons step to
  22 (was 24).
- `CanvasRoomButton` stays a labelled pill — it is step-5 chrome, not an
  icon button.

Tests: `glyphButtonScaleIsThreeSteps`,
`glyphButtonUsesTheThreeSizesAndHoverWash`, `glyphButtonsShareABox`.

### Step 7 · Tile audit

The 2026-08-18 tile audit found the shared skeleton sound and the drift in
three places: selection (already step 3), ⌘ coverage, and empty states.
Mocks are schematic — keep live content, apply the principles.

- `TileChrome` holds padding / title-to-buttons / media inset / compact
  empty-state thresholds. `TileEmptyState` is the WindowStream shape:
  22pt icon + 11 medium copy + optional `TileActionButton`.
- ⌘ badges on Code / Image / Rain / Noise / Particle. Text stays chrome-less
  (no badge slot). Git badge is `firstBaseline` + `tertiaryText`, hidden on
  thumbnail like the others.
- Empty states: Terminal `Start shell` / `Restart` (card click still starts);
  Web unbound `Enter address`; Code / Image missing = icon + copy, no action.
- Metrics: title-to-buttons −8; Rain / Drops inset 12; Files refresh in the
  title cluster; Files tree 11; Files header 12sb + 11r; Web nav 18pt,
  disabled `alphaStroke`.
- Web address bar only takes hits when `.live` (click-to-activate first).
- Warning token for the storm toggle. Intensity plate black @ 24%.
- Noise thumbnail keeps the waveform; paused waveform is `tertiary`.
- Image missing thumbnail is icon-only — no leaked path.

Not extracted: a full `TileChromeBar`. Title rows are still copied per
NodeView. Image static cache is still unbounded (engineering note).

Tests: `TileChromeTests`, `warningHexMatchesTheTileAuditSteps`,
`WebNodePlaceholderTests.emptyTileOffersAnAddress`.

### Step 8 · Canvas configuration panel

The collapsed pill stays the glanceable zoom reading (26pt, icon + mono %).
The plate itself grows down-right (~120ms; instant under Reduce Motion).
Expanded card:

- Title row: `Canvas` + `N tiles` (11 mono). Empty canvas omits the count.
- Zoom track (same well as the background segmented control): `−` / `%` / `+` / `Fit`.
  Click `%` = 100%. `−` / `+` step 25 / 50 / 75 / 100 / 150 / 200. Fit frames
  every tile. Fit is disabled (34% ink) when the canvas is empty.
- Background segmented control unchanged.
- Meta: `N selected` (tertiary when 0). Empty canvas shows `0 tiles` instead.
- `Shortcuts ›` discloses a two-column cheatsheet. Default collapsed.

Esc or a click on the canvas collapses the card. ⌘± uses the same stops as
`−` / `+`. ⌘0 stays fit-subject (selection, else active workspace) — ⌘1 is
already a tile camera shortcut, so it is not remapped. Clicking `%` is 100%.

`MosaicPanel` now paints the floating-chrome family (large + S + hairline).

Tests: `CanvasChromeViewTests`, `nextZoomStopWalksTheChromeNotches`,
`nodesFrameUnionsEveryTile`, `panelUsesFloatingChromeTokens`.

### Step 9 · Sidebar

Three modes from `Design/Redesign/Sidebar 设计（离线版）.html`:

- **Pinned** — split column (200–360, autosave). Pin glyph is accent-filled.
  ⌘\\ is disabled (menu: Sidebar Pinned).
- **Unpinned overlay** — 248pt card over the canvas, shadow one step up.
  Click outside / Esc / ⌘\\ collapses. Selecting a row does not.
- **Unpinned collapsed (default)** — current-room pill (tint dot + name)
  beside the zoom pill. Click or ⌘\\ grows the overlay.

Also: list rows use a filled accent pill (not the canvas 2px grammar);
hover 12% / pressed 18%; context-menu anchor = wash + 1.5px stroke;
empty state; live-shell delete uses a Mosaic sheet; pin persists in
`AppSettings`. ↑↓ skip info rows; ←→ expand/collapse; Return opens.

Tests: `sidebarPinPersistsInAppSettings`, `emptyOutlineHasNoRows`,
`arrowsMoveSelectionAndReturnActivates`.

---

## How to look at what shipped

```sh
# Contract tests for steps 1–3 and 7
swift test --package-path MosaicPackage \
  --filter 'MosaicThemeScaleTests|MosaicPaletteTests|MosaicSelectionChromeTests|SelectionBorderTests|attributedDiffUsesSuccess|MosaicButtonTests|MosaicSheetTests|MosaicFloatingChromeTests|glyphButton|TileChromeTests|CanvasChromeViewTests|nextZoomStop|nodesFrameUnions|zoomSubjectPrefers|viewportBySettingZoom'

# App
xcodegen generate
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug \
  -derivedDataPath .build/DerivedData build
open .build/DerivedData/Build/Products/Debug/Mosaic.app
# or Scripts/run (watch loop) / Scripts/launch (already built)
```

Visual smoke (steps 1–3):

1. Hover a tile close button — Mosaic danger `#F26D6A`, not system red.
2. Git tile on a dirty repo — additions `#6FBF8A`, deletions danger.
3. Shortcut badges read as 11pt, not 10.
4. New-item sheet / room pill corners are 14; field corners are 6.
5. Hover wash is quieter than the old 22% fill.
6. System appearance Light: success and danger deepen (`#2E7D4F` / `#C83A34`).
7. Click a tile — 2px accent + quiet wash. Double-click / focus it — same
   chrome plus a 3px halo. A selected-but-not-live neighbour has no halo.
8. ⌘N sheet highlight and sidebar row use 2px + 24% wash, not a solid fill.
9. Drag a tile onto a workspace — dashed 2px drop ring, not a solid stroke.

Visual smoke (step 4):

10. Workspace header: no solid band — name chip + "N tiles" count on the
    plate. Orange / green / pink workspaces show dark chip text, the rest
    white.
11. Click a workspace — 2px *system* accent border + halo, whatever the
    workspace's own colour; idle neighbours keep a 1px stroke of their own
    colour at 34%.
12. Minimap: small colour mark top-left of each workspace block, no
    full-width sliver; the active block's stroke is the system accent.

Visual smoke (step 5):

13. A sheet field and its neighbour button share a 28pt row. Field corners
    are 6.
14. Toast, zoom pill, room pill, soundtrack pill and the sheet plate all
    carry a 1px hairline. Toast is radius 10; the rest are 14.
15. Sheet shadow is the deep L step; toast is M; the pills are the quiet S
    step. They should read as one family, not three unrelated cards.

Visual smoke (step 6):

16. Tile close / settings / maximize sit on one line and share a box. Hover
    is a 12% wash, not a solid fill; close hover is Mosaic danger.
17. A maximized tile's title-bar glyphs step to 22, not 24.
18. Sidebar pin / add-room and the canvas sidebar toggle are 28pt. The
    canvas one still has the pill hairline and S shadow; the sidebar ones
    are ghost plates that only wash on hover.

Visual smoke (step 7):

19. Assign ⌘5 to a Code / Image / Rain / Noise / Drops tile — the badge
    sits on the title baseline in preview, and disappears at thumbnail.
20. A terminal with no shell shows icon + “Start a shell.” + Start shell.
    After `exit`, the capsule reads Restart. Whole-card click still starts.
21. An unbound web tile offers Enter address. Preview clicks on the
    address bar select the tile first; only `.live` edits the field.
22. Files refresh sits in the title cluster, same row as gear / maximize /
    close. Tree rows are 11pt.
23. Drops on Heavy: the storm toggle on-state is Mosaic warning yellow,
    not a hardcoded RGB. Intensity plate is a 24% black wash.

---

## Do not

- Do not add a second palette or a “redesign theme” beside `MosaicTheme`.
- Do not treat `NSColor.systemRed` / `systemGreen` as semantic colour again.
- Do not reintroduce 10pt or radius 5 / 8 / 12 / 13.
- Do not fold soundtrack or user-bound surfaces into this track.
- `TileTitleBarTests.everyTitleBarControlDrawsInTheSameBox` now walks
  descendants (hosts live on `cameraHostContainer`). Do not revert that
  to `canvas.subviews`.

---

Visual smoke (step 8):

24. Click the zoom pill — it grows in place into a Canvas card. The title
    row sits where the pill was. Esc or a click on the canvas collapses it.
25. `−` / `+` land on 25 / 50 / 75 / 100 / 150 / 200. Click the percentage
    to return to 100%. Fit frames every tile; it is quiet and inert on an
    empty canvas.
26. Tile count rides next to the title. Selected sits on the meta row and
    fades at 0. Shortcuts stay closed until asked.

---

Visual smoke (step 9):

27. Launch unpinned: left chrome is a room pill + zoom pill, no split column.
    Click the room pill — overlay grows over the canvas. Click the canvas or
    press Esc — it collapses. Selecting a workspace inside does not.
28. Pin the sidebar — it becomes a column and the canvas yields. Pin glyph
    is accent. Unpin — it stays as an overlay until the next outside click.
29. Hover a row: 12% wash. Right-click: wash + thin stroke while the menu
    is open. Selected row is a solid accent pill with light ink.

---

## Suggested next session

1. Confirm the step-9 smoke items (27–29) against a Debug build.
2. Soundtrack picker (separate track) landed from
   `Design/Redesign/Soundtrack Picker 提案（离线版）.html` v2: brand red is
   header + hero play only; maximized is a 60pt now-playing bar, Finder
   toolbar (segments hug, search 380 right), skeleton loading, inset 28.
3. Extract `TileChromeBar` so title + badge + button cluster stop being
   copied across 13 NodeViews. That is the audit's remaining root-cause fix.
4. Image static cache has no cap (`ImageNodeView`) — engineering, not design.
