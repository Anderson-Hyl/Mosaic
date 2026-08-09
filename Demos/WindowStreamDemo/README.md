# Window Stream Demo

Standalone spike for **Campus-style window tiles** via **ScreenCaptureKit**.
Not part of the Mosaic app target — but signed with the **same Apple Developer
team** (`J24ZKG6Q2X`) via Xcode automatic signing.

## Run

```bash
cd Demos/WindowStreamDemo
./run
```

This will:

1. `xcodegen generate` → `WindowStreamDemo.xcodeproj`
2. `xcodebuild` with `CODE_SIGN_STYLE=Automatic` and `-allowProvisioningUpdates`
3. `open` the Development-signed `.app` under `.build/DerivedData/…`

### Requirements

- Xcode + command-line tools
- [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Apple Development certificate for team **J24ZKG6Q2X** (same as Mosaic in the
  root `project.yml`). Override with `DEVELOPMENT_TEAM=… ./run` if needed.

First build may prompt for keychain access and will create a **Mac Development**
provisioning profile for `com.stareraadaspace.mosaic.wsdemo`.

## Why not ad-hoc / manual `codesign`?

| Approach | Result on this machine |
|----------|-------------------------|
| Ad-hoc + exec Mach-O | Runs, but TCC is flaky |
| Manual `codesign` with Development identity, no profile | SIGKILL / “malware” |
| **Xcode Automatic + team + profile** | Correct local Development app |

## Screen Recording

1. `./run`
2. In-app **Request Screen Recording…** (or enable in System Settings)
3. ⌘Q and `./run` again if the toggle only applies after relaunch

```bash
tccutil reset ScreenCapture com.stareraadaspace.mosaic.wsdemo
./run
```

## Layout

```text
project.yml                 XcodeGen — team, bundle id, hardened runtime
WindowStreamDemo.entitlements
Info.plist
Sources/                    AppKit + ScreenCaptureKit demo
run                         generate → build → open
Package.swift               optional SPM compile check only (not used for signing)
```

## What it validates

- Single-window `SCStream` → IOSurface → tile preview
- FPS / latency as a Campus-style “window stream” tile
- **Focus Source** — activate the real app
- **Click through** — map tile click → live `CGWindow` bounds → `CGEvent` left-click  
  (needs **Accessibility**; start from the window **list**, not System Picker)

### Click-through limits (by design)

| Can do | Cannot do well |
|--------|----------------|
| Left-click at a mapped point | True embed / reparent the window |
| Raise source app before click | Perfect drag / scroll / multi-touch |
| Works while source is on another Space (often) | Keyboard with full layout fidelity |
| | Apps that ignore synthetic HID events |

## Input permissions

1. Screen Recording — already required for the stream  
2. **Accessibility** — required for `CGEvent` injection  

Use **Request Accessibility…** in the demo, then enable **Window Stream Demo** under  
**System Settings → Privacy & Security → Accessibility**.
