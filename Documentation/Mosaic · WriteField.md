# Mosaic · WriteField

**Date:** 2026-09-17  
**Status:** Settled direction. WriteField is still in research; this file is the Mosaic-side contract so the two apps can share context without sharing a binary.

Product and spike detail live in `/Users/anderson/Developer/write-field` until that tree moves into this repository:

- `写作现场 · 产品构思 v0.2.md`
- `技术规划 v0.1 · 底座与架构.md` (§2.3 topology, §三 scene, §七 S0–S7, §十 workflow)
- `技术规划 v0.1 · 数据模型.md`
- `技术规划 v0.1 · AI 语义面.md`
- `AGENTS.md`

## What it is

WriteField (工作名：**写作现场**；**写作画布已弃用**) is a **separate app**: long-form Markdown, iPadOS + macOS, App Store sandbox. One-line product: **AI is the reader, not the author.**

It opens like Pages: a blank page in the middle; the manuscript is on it; AI, drafts, clips, and other temporary objects sit around the current paragraph. Temporary means “not the body” — the writing scene still restores overnight. It is not a Mosaic room, not an infinite canvas, and not a left editor plus right inspector.

The unit is a **Topic**: one paper plus its surround, one primary `topics.body`. There is no disk-bound Workspace. v1 soundtrack is still one song for the whole app. The document list may look like a Mosaic sidebar, but that list is chrome, not the writing scene, and it need not stay on screen.

The fork is the privileged surface: a linear paper that only scrolls vertically. Surround uses the horizontal axis. There is no second camera — no pan, no zoom, no world plane. The body is not a peer tile that zooms away.

## What it is not

| Shape | Verdict |
| --- | --- |
| A Mosaic room / tile kind | **No.** Audience, editor, and platform are wrong. |
| A second target inside `Mosaic.app` | **No.** Mosaic’s `project.yml` is macOS-only. WriteField needs iPadOS. |
| Mosaic Companion / an iOS destination on the Mosaic app | **No.** Companion stays parked (`AGENTS.md`). WriteField is a different bundle. |
| A rewrite of `InfiniteCanvasNSView` in this app | **No.** WriteField’s UI is new SwiftUI. Mosaic’s canvas stays AppKit. |
| An infinite canvas with the paper as one node | **No.** Product form as of 2026-09-17. Do not add a world camera. |

## What Mosaic should share

Borrow by default. Do not re-invent these because the writing app is new.

| Share | Mosaic source | WriteField use |
| --- | --- | --- |
| Circuit wire look and routing | `WorkspaceWireRouter` morphology (neck, Z, ρ=14); D3 | **Stroke locked to circuit** (S4). Margin wires use WriteField’s stable `CircuitWireDrawing` (same orthognal + rounded corners), not live `WorkspaceWireRouter` hub routing — the hub router flips family while a card slides past a fixed side port. **Fork:** WriteField edges are persisted, typed, and hit-testable. Mosaic wires stay membership-derived and non-hit-testable. |
| Drag-from-handle | Hub / ＋ handle, cancel zone, undo | Paper side edge (finger-sized, always present on iPad) → screen point → an `edges` row. Not a 6px gutter hub, not a world-canvas drop. |
| Attention vocabulary | runtime-only status, pill, MRU | Unresolved questions / nearby cards. Still do not persist “a request is in flight”. |
| MusicKit soundtrack | App property, in-process `ApplicationMusicPlayer`, persist the binding not the player | **Same scope as Mosaic: one song for the whole app.** Changing articles does not change the song. Restoring a writing scene does not restore the soundtrack. SwiftUI picker, not the AppKit sheet. Binding types can be shared; picker UI cannot. Not in S0–S7. |
| Persistence patterns | UUID, STRICT, JSON-in-TEXT, intent vs runtime | Same patterns. WriteField adds an `edges` table. Scene restore is caret + `openCardIDs`, **not** a canvas viewport. |
| Small semantic commands | MCP ops talk to data, not the mouse | Command set only; no MCP transport in the prototype |

Do **not** share: viewport culling / LOD / `CanvasTransform` (there is no canvas camera; on-screen cards follow whether the paragraph is on screen), AppKit views and view controllers, PTY, ScreenCaptureKit, Sparkle, `Process` for git, the Unix MCP socket, TCA as WriteField’s starting shell, system Writing Tools Rewrite / Compose.

## Engineering topology

Shared context is a **repository / Xcode workspace** problem, not an `Mosaic.app` target problem.

```
<root>.xcworkspace          ← only Xcode entry; do not open Mosaic.xcodeproj alone
Mosaic.xcodeproj            ← this app, macOS, Sparkle, notarization
WriteField.xcodeproj        ← SwiftUI app, iPadOS + macOS, own bundle id / scheme / signing
MosaicPackage               ← portable products (iOS+macOS), including WriteFieldData, plus AppKit products (macOS)
```

WriteField links **WriteFieldData** (S0: `topics`) and, for now, **MosaicGeometry** so the WriteField scheme keeps proving that portable product on iPadOS. It does not call geometry APIs in S0–S3. Never link `MosaicCanvas`, `MosaicFeatures`, `MosaicControl`, or Sparkle.

`MosaicPackage` already declares `.iOS(.v18)` for portable targets. Adding an iOS destination to the Mosaic **app** does not fix AppKit modules. WriteField must not link Canvas.

`Mosaic.xcodeproj/project.xcworkspace` is `location = "self:"` and cannot host a second project. The product entry is the root `Mosaic.xcworkspace`.

The **app project already lives here.** Product docs, spike order, and floor rules stay in `/Users/anderson/Developer/write-field` until that tree moves. Do not copy those planning files into Mosaic.

## Development workflow

Three different words:

| Word | Job |
| --- | --- |
| Xcode workspace | Both codebases, docs, and jump-to-definition in one window |
| Git worktree | Two dirty working copies that do not clobber each other |
| Agent session | One `cwd`, one `AGENTS.md` |

**Default: one checkout, one Xcode workspace, two schemes.** Do not keep two git worktrees as the normal setup.

- WriteField-only work → `write-field/…` branch; run the WriteField scheme.
- Mosaic-only work → existing Mosaic process; do not require WriteField.
- Portable MosaicPackage work → `shared/…` branch; **both schemes must build.** That code is not a disposable prototype. Prefer a local copy of an experimental route over breaking Mosaic wires.

A second git worktree only when Mosaic is in a release / notarize freeze **and** a WriteField spike must stay dirty for days. Each worktree is a full checkout with its own DerivedData (Xcode Unique, or `-derivedDataPath`). Do not point two Xcode windows at the same `xcuserdata`. Do not use two worktrees of the same branch.

Agent rule: one session, one primary app. The other app is read-only except for a shared portable package. Mosaic AppKit rules (10pt, Companion, tour film, TGUIKit) do not apply to WriteField. WriteField floor rules (no `body.write`, no AI timer, clean Markdown) do not apply to Mosaic.

A WriteField session must not edit Mosaic AppKit. Read and copy Foundation files, or wait for a shared product. A Mosaic session must not start a WriteField iOS target on `Mosaic.app`.

## How the two sessions split

- **Planning, product, spike order** stay in `/Users/anderson/Developer/write-field`. Do not copy those markdown files here.
- **WriteField app / `WriteFieldData` / S0–S7** happen in this repository on the WriteField scheme. Do not grow `Mosaic.app`.
- **Engineering Mosaic must do for WriteField** (further portable products, soundtrack binding types) also happens here, without an iOS destination on Mosaic.app.

A Mosaic session doing WriteField-prep work reads this file, then `Package.swift`, then only the Core files listed below. It does not implement the writing editor.

## Mosaic engineering backlog (WriteField-prep)

Each Mosaic-side item must leave `Mosaic.app` building on macOS.

### M0 — Portable geometry product 【done】

`MosaicGeometry` holds Foundation geometry and circuit routing. `MosaicCore` depends on it. Package platforms include `.iOS(.v18)`. Do not `#if` the rest of MosaicCore onto iOS. Do not add an iOS destination to the Mosaic app.

WriteField no longer needs this product for the writing scene itself (no canvas camera, no LOD). Keep the iOS-capable target; S4 may copy the router. Do not extract viewport culling for WriteField.

### M1 — Soundtrack binding types, if still one module

`RoomSoundtrack.swift` is already Foundation. Either it moves into `MosaicGeometry` / a `MosaicMedia` product, or WriteField copies the binding shape. Do not port the AppKit picker. Not on the S0–S7 path.

### M2 — Root workspace 【done】

`Mosaic.xcworkspace` is the Xcode entry: Mosaic.xcodeproj + WriteField.xcodeproj + MosaicPackage. Open that file, not `Mosaic.xcodeproj`. Generate WriteField with `xcodegen generate --spec WriteField.yml`. Do not put WriteField inside Mosaic.app.

### Explicitly not Mosaic work

- WriteField UI, CodeMirror, SQLite schema for Topics
- iOS / iPad destination on `Mosaic.app`
- Compiling `MosaicCanvas` / `MosaicFeatures` for iOS
- A world camera, pan/zoom, or `scenes.viewport*` columns
- Moving the write-field git tree in the same PR as M0
