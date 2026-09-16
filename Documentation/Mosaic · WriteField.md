# Mosaic · WriteField

**Date:** 2026-09-16  
**Status:** Settled direction. WriteField is still in research; this file is the Mosaic-side contract so the two apps can share context without sharing a binary.

Product and spike detail live in `/Users/anderson/Developer/write-field` until that tree moves into this repository:

- `写作画布 · 产品构思 v0.2.md`
- `技术规划 v0.1 · 底座与架构.md` (§2.3 topology, §十 workflow)
- `技术规划 v0.1 · 数据模型.md`
- `技术规划 v0.1 · AI 语义面.md`
- `AGENTS.md`

## What it is

WriteField (工作名：写作画布) is a **separate app**: spatial long-form Markdown, iPadOS + macOS, App Store sandbox. One-line product: **AI is the reader, not the author.**

The **shell is allowed to look like Mosaic** (sidebar + current room), as a working hypothesis, not a requirement to clone chrome. The room is called a **Topic**. v1 is one canvas and one primary manuscript per Topic. There is no disk-bound Workspace. Soundtrack is app-wide in v1 because that is simpler, not because topic switches are as frequent as Mosaic room switches. The product doc records the dissent: writers often stay in one Topic for hours; a always-on room sidebar may be the wrong primary chrome.

The fork is what lives on the canvas: a privileged linear body plus thinking cards, not PTY / browser / agent tiles. The body is not a peer tile that zooms away.

## What it is not

| Shape | Verdict |
| --- | --- |
| A Mosaic room / tile kind | **No.** Audience, editor, and platform are wrong. |
| A second target inside `Mosaic.app` | **No.** Mosaic’s `project.yml` is macOS-only. WriteField needs iPadOS. |
| Mosaic Companion / an iOS destination on the Mosaic app | **No.** Companion stays parked (`AGENTS.md`). WriteField is a different bundle. |
| A rewrite of `InfiniteCanvasNSView` in this app | **No.** WriteField’s UI is new SwiftUI. Mosaic’s canvas stays AppKit. |

## What Mosaic should share

Borrow by default. Do not re-invent these because the writing app is new.

| Share | Mosaic source | WriteField use |
| --- | --- | --- |
| Circuit wire look and routing | `WorkspaceWireRouter`, `WorkspaceCircleGeometry`, `WorkspaceHarnessGeometry`; D3 | Same stroke (rounded-orthogonal, 1.5pt screen-space, knockout, families Z/L/D). **Fork:** WriteField edges are persisted, typed, and hit-testable. Mosaic wires stay membership-derived and non-hit-testable. |
| Drag-from-handle | Hub / ＋ handle, cancel zone, undo | Paragraph gutter → world point → an `edges` row |
| Attention vocabulary | runtime-only status, pill, MRU | Unresolved questions / nearby cards. Still do not persist “a request is in flight” |
| MusicKit soundtrack | App property, in-process `ApplicationMusicPlayer`, persist the binding not the player | **Same scope as Mosaic: one song for the whole app.** Changing articles does not change the song. Restoring a writing scene does not restore the soundtrack. SwiftUI picker, not the AppKit sheet. Binding types can be shared; picker UI cannot. |
| Viewport culling / LOD | `CanvasTransform`, render tiers | Card canvas only. The article body does not zoom with the canvas |
| Persistence patterns | UUID, STRICT, JSON-in-TEXT, intent vs runtime | Same patterns. WriteField adds an `edges` table |
| Small semantic commands | MCP ops talk to data, not the mouse | Command set only; no MCP transport in the prototype |

Do **not** share: AppKit views and view controllers, PTY, ScreenCaptureKit, Sparkle, `Process` for git, the Unix MCP socket, TCA as WriteField’s starting shell.

## Engineering topology

Shared context is a **repository / Xcode workspace** problem, not an `Mosaic.app` target problem.

```
<root>.xcworkspace          ← only Xcode entry; do not open Mosaic.xcodeproj alone
Mosaic.xcodeproj            ← this app, macOS, Sparkle, notarization
WriteField.xcodeproj        ← new app, iPadOS + macOS, own bundle id / scheme / signing
MosaicPackage               ← split portable products (iOS+macOS) from AppKit products (macOS)
```

WriteField links **only** portable products (geometry, circuit routing, attention types — or a thinner `MosaicWires` if Core is still too wide). Mosaic keeps linking everything.

`MosaicPackage/Package.swift` is `platforms: [.macOS(.v15)]` and Canvas imports AppKit unguarded. Adding an iOS destination to the Mosaic **app** does not fix that. Portable targets must declare iOS; WriteField must not link Canvas.

`Mosaic.xcodeproj/project.xcworkspace` is `location = "self:"` and cannot host a second project. The product entry is the root `Mosaic.xcworkspace` (Mosaic.xcodeproj + WriteField.xcodeproj + MosaicPackage).

**Do not move the tree yet.** Spikes stay in `/Users/anderson/Developer/write-field`. Move when S4 needs a stable link to the router, or when bouncing between repos is already dropping context.

## Development workflow

Three different words:

| Word | Job |
| --- | --- |
| Xcode workspace | Both codebases, docs, and jump-to-definition in one window |
| Git worktree | Two dirty working copies that do not clobber each other |
| Agent session | One `cwd`, one `AGENTS.md` |

**Default: one checkout, one Xcode workspace, two schemes.** Do not keep two git worktrees as the normal setup.

After the move:

- WriteField-only work → `write-field/…` branch; run the WriteField scheme.
- Mosaic-only work → existing Mosaic process; do not require WriteField.
- Portable package work → `shared/…` branch; **both schemes must build.** That code is not a disposable prototype. Prefer a local copy of an experimental route over breaking Mosaic wires.

A second git worktree only when Mosaic is in a release / notarize freeze **and** a WriteField spike must stay dirty for days. Each worktree is a full checkout with its own DerivedData (Xcode Unique, or `-derivedDataPath`). Do not point two Xcode windows at the same `xcuserdata`. Do not use two worktrees of the same branch.

Agent rule: one session, one primary app. The other app is read-only except for the portable package. Mosaic AppKit rules (10pt, Companion, tour film, TGUIKit) do not apply to WriteField. WriteField floor rules (no `body.write`, no AI timer, clean Markdown) do not apply to Mosaic.

Until the monorepo exists: a WriteField session must not edit Mosaic AppKit. Read and copy Foundation files. A Mosaic session must not start a WriteField iOS target on `Mosaic.app`.

## How the two sessions split

- **Planning, product, spike order** stay in `/Users/anderson/Developer/write-field` (this conversation’s home). Do not copy those markdown files here.
- **Engineering that WriteField needs from Mosaic** happens in this repository: portable SPM products, `Package.swift` platforms, later a root `.xcworkspace`. Do not grow `Mosaic.app`.

A Mosaic session doing WriteField-prep work reads this file, then `Package.swift`, then only the Core files listed below. It does not implement the writing editor.

## Mosaic engineering backlog (WriteField-prep)

Do these in order. Each is a Mosaic PR that must leave `Mosaic.app` building on macOS.

### M0 — Portable geometry product 【done】

`MosaicCore` as a whole is the wrong iOS unit. `TextTile.swift` uses `canImport(AppKit)` (true on a mixed SDK and pulls AppKit). `GitTile.swift` uses `Foundation.Process` (`/usr/bin/git`). A 2026-09-16 probe compiling `MosaicCore` with the iOS Simulator SDK died on `import AppKit` in `TextTile.swift`.

Extract a new target **`MosaicGeometry`** (name can change) that contains only Foundation geometry and circuit routing:

- `Geometry.swift`
- `WorkspaceWireRouter.swift`
- `WorkspaceCircleGeometry.swift`
- `WorkspaceHarnessGeometry.swift`
- `WorkspaceRelationLOD.swift`

`MosaicCore` depends on it (no behavior change for Mosaic). Add `.iOS(.v18)` to package `platforms` so WriteField can link **this product only**. Prove with:

1. Existing Mosaic package tests on macOS (especially wire / hub / geometry).
2. `MosaicGeometry` built for `iphonesimulator` (not the whole package).

Do not `#if` the rest of MosaicCore onto iOS. Do not add an iOS destination to the Mosaic app.

### M1 — Soundtrack binding types, if still one module

`RoomSoundtrack.swift` is already Foundation. Either it moves into `MosaicGeometry` / a `MosaicMedia` product, or WriteField copies the binding shape. Do not port the AppKit picker.

### M2 — Root workspace 【done】

`Mosaic.xcworkspace` is the Xcode entry: Mosaic.xcodeproj + WriteField.xcodeproj + MosaicPackage. Open that file, not `Mosaic.xcodeproj`. Generate WriteField with `xcodegen generate --spec WriteField.yml`. Do not put WriteField inside Mosaic.app.

### Explicitly not Mosaic work

- WriteField UI, CodeMirror, SQLite schema for articles
- iOS / iPad destination on `Mosaic.app`
- Compiling `MosaicCanvas` / `MosaicFeatures` for iOS
- Moving the write-field git tree in the same PR as M0
