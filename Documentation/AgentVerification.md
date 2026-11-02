# Agent verification

Proposal for one command an agent runs before handing off a user-facing change.
This document does not add that command. It inventories what `Scripts/` and
`ci_scripts/` already do, and says what a later change should consolidate.

The feature ids below are the ones in [FeatureMap](FeatureMap/README.md).

## What “verified” should mean

Lauren Tan’s Control Glass approach is a feature map plus a CLI that drives the
real app and keeps the evidence. Mosaic already has both halves, split across
tools:

- The map is `Documentation/FeatureMap/`.
- The real app is `Mosaic.app`. Debug builds open a control socket. The `mosaic`
  CLI (`MosaicPackage/Sources/mosaic/main.swift`) sends one JSON command and
  prints one JSON line. `window.shot` writes a PNG of the window’s own pixels
  and does not ask for Screen Recording (`ControlCommand.swift`).
- Semantic MCP (`mosaic-mcp`) changes the same `AppFeature` reducer the menus
  use. It never opens a menu, so it cannot be the proof that a control is on screen.

A handoff command should do four things and then exit:

1. Build the Debug app the way `Scripts/run` does (`xcodegen`, then `xcodebuild` of the `Mosaic` scheme into `.build/DerivedData`).
2. Launch that exact `.app` (not a copy in `/Applications`).
3. Drive one feature id with the control socket, and read back `canvas.tiles` or `mosaic_read_canvas` when the feature has a model result.
4. Write a receipt next to a screenshot: git SHA, feature id, commands, image path, pass or fail.

Suggested shape, not an implementation:

```sh
Scripts/verify --feature tile.note
# receipt: .build/verify/<sha>-tile.note.json
# proof:   .build/verify/<sha>-tile.note.png
```

Default feature, if the flag is omitted: `shell.window` plus one note created
through `tile.create` (the menu path, not MCP), a `type`, and a `window.shot`.
That is enough to show the app launched and a gesture hit the real window.

`--feature` recipes should be a table in this file, keyed by feature id, each
a short list of `mosaic` commands copied from the map. Keep the recipes data,
not a second tour. Refuse an id that is not in the map.

Exit codes worth reserving: `0` receipt passed, `1` the app or the gesture
failed, `2` this machine cannot run the GUI (see below).

## What must stay out of that command

- Do not record a film. `Scripts/tour`, `Scripts/tour-cards`, `Scripts/demo-video`, and `Scripts/demo-terminal-codex` are takes. They mutate a named room, wait for Music or an agent CLI, and run for minutes.
- Do not notarize, staple, or publish. `Scripts/release`, `Scripts/release-build`, and `Scripts/publish-release` are the shipping gate.
- Do not loop. `Scripts/run`, `Scripts/launch`, `Scripts/xcode`, `Scripts/test-watch`, `Scripts/build-watch`, `Scripts/diff`, `Scripts/diff-watch`, and `Scripts/agent-status` wait on a person or a filesystem poll.
- Do not send `mosaic_set_camera` along a bezier and call it UI proof. `Scripts/demo-video` already does that, on purpose, for a recording.
- Do not turn MCP tools into click drivers. `Documentation/Mosaic · Open Issues.md` records click/drag/type as MCP tools as a non-goal. UI automation stays on the Debug socket.

Full `swift test` can be a separate flag later (`--tests`, implemented by calling `Scripts/release-tests`). It is the regression net. It is not a substitute for a screenshot of the feature the agent just edited.

## Inventory

### Desk loops (interactive)

| Script | What it does |
| --- | --- |
| `Scripts/run` | `xcodegen generate`, Debug `xcodebuild` into `.build/DerivedData`, `open` the built `Mosaic.app`, then waits for Return to rebuild. |
| `Scripts/launch` | Opens that same Debug app with no build. Refuses if the `.app` is missing. Waits for Return. |
| `Scripts/xcode` | `xcodegen generate` and `open Mosaic.xcodeproj`, then waits. |
| `Scripts/build-watch` | `swift build --package-path MosaicPackage` whenever sources, tests, `Package.swift`, or `project.yml` change. |
| `Scripts/test-watch` | Same watch, running `swift test --package-path MosaicPackage`. |
| `Scripts/diff` | `git status` and `git diff HEAD`, refresh on Return. |
| `Scripts/diff-watch` | Same diff, refresh when the output changes. |
| `Scripts/agent-status` | Polls `.agent/current` and `git status`. |

`run` is the right build-and-launch sequence for `Scripts/verify` to call once, without the `read` loop. The app it opens is the DerivedData Debug product. `Scripts/tour` does not use that product: it launches `/Applications/Mosaic Debug.app` or `/Applications/Mosaic.app` and checks the control socket’s peer PID so a different Debug copy cannot be driven by mistake.

### Package tests and release

| Script | What it does |
| --- | --- |
| `Scripts/release-tests` | Runs every test target named in `MosaicPackage/Package.swift`. The shared `Mosaic` scheme must list those targets with no scheme-level filters. Writes a receipt only after a passing run. |
| `Scripts/release` | Clean `origin/main` checkout, test gate, then the release pipeline. |
| `Scripts/release-build` | Stages: preflight, archive, export, verify, notarize, dmg, check. Calls `Scripts/verify-release-app`. Needs a Developer ID certificate and the `mosaic-notary` keychain profile. |
| `Scripts/verify-release-app` | Checks the exported app’s bundle id, Sparkle public key, and `MosaicSourceCommit`. |
| `Scripts/generate-release-info` | Merges `Configuration/Sparkle.Release.plist` into a generated Info.plist and stamps `MosaicSourceCommit`. |
| `Scripts/publish-release` | Publishes a notarized DMG, then the website and Sparkle appcast (`Anderson-Hyl/mosaic-web`). |
| `Scripts/check-app-updater` | Sparkle against isolated bundles and a loopback feed. |
| `Scripts/check-update-install` | Two local Release builds, loopback appcast. The menu click that installs stays manual. |
| `Scripts/tests/test_release_pipeline.py` | Python checks around the release scripts. |
| `Scripts/tests/AppUpdaterChecks.swift` | Helper compiled by the updater harness, not an app target. |
| `Scripts/ExportOptions.plist` | Export options for the archive. |

`ci_scripts/ci_post_clone.sh` installs XcodeGen if needed and runs `xcodegen generate`.
`ci_scripts/ci_pre_xcodebuild.sh` runs `Scripts/release-tests` only when the Xcode Cloud action is `archive`.
`ci_scripts/ci_post_xcodebuild.sh` prints where to download the archive. It does not notarize.

Xcode Cloud is a Mac. None of these scripts run on a Linux VM.

### Tours and marketing

| Script | What it does |
| --- | --- |
| `Scripts/tour` | Records a story (`three-strands` default, `rain-check` variant). MCP for durable state, control socket for gestures. Needs an installed Debug app, a Music library for the soundtrack beat, and agent CLIs for the agent beat. `--smoke` is a fast pass of that take, not a unit test. |
| `Scripts/tour-room` | Deletes and recreates a named room in the Debug database `~/Library/Application Support/Mosaic Debug/Mosaic.sqlite`. |
| `Scripts/tour-cards` | Drives `mosaic` against `Design/Tour Cards`. `TOUR_CHECK=1` reports frames and changes nothing. |
| `Scripts/tour-cut` | Trims a screen recording using the tour score log. |
| `Scripts/tour-audio` | Builds bed, voice, and music from that log. |
| `Scripts/tour-music-render.js` | Offline render of the tour music module. |
| `Scripts/make-tour-cards` | Draws card PNGs with Chrome. |
| `Scripts/tour-images` | Copies reviewed stills from `Design/Marketing/hub-v1` into `Mosaic/Assets.xcassets`. |
| `Scripts/marketing-assets` | `record` / `verify` / `export` for marketing snapshot baselines. Its `verify` reruns SnapshotTesting; it does not launch the product. |
| `Scripts/demo-video` | MCP-only camera demo. `--smoke` exercises tools. The script’s own comment says rooms cannot be deleted; `mosaic_delete_room` exists in `MosaicAgentServer.swift`. Treat the comment as stale until the script is read again. |
| `Scripts/demo-terminal-codex` | Three-act film: ⌘-drag, a terminal, then an agent using MCP. |
| `Scripts/agent-tour-brief.md`, `agent-brief-strand-a.md`, `agent-brief-strand-b.md` | Prompts for those films, not executables. |

There is already a smaller Debug hook than the tour. `MosaicApplicationDelegate.synthesizeRightClickIfRequested` runs when the app is launched with `-MosaicDebugSynthesizeRightClick YES` and writes `mosaic-contextmenu-open.txt` under the temp directory. `Scripts/verify` can use `window.shot` instead of growing that hook.

## macOS, and what a Linux VM cannot do

`MosaicPackage/Package.swift` declares `platforms: [.macOS(.v15)]`. The app target is an XcodeGen macOS application (`project.yml`, scheme `Mosaic`). `ControlServer` starts only inside `#if DEBUG` in the app delegate. `window.shot` and `window.record` use AppKit and, for recording, ScreenCaptureKit.

On a Linux VM, including the usual cloud-agent machine:

| Step | Result |
| --- | --- |
| `xcodegen` / `xcodebuild` / `open Mosaic.app` | Tools and the GUI are absent. |
| `swift test --package-path MosaicPackage` | The package refuses to build: the declared platform is macOS 15. `MosaicCore` is not a Linux target today. |
| `mosaic ping`, `window.shot` | Nothing is listening. The socket is created by the running Mac app. |
| Screen Recording, Touch ID, MusicKit playback, Sparkle install | Need a signed Mac, a window server, and usually a logged-in user. |

`Scripts/verify` should detect `uname` (and `xcodebuild`) first and exit `2` with that table in the receipt, rather than starting a build that cannot succeed. Do not weaken `Package.swift` platforms just so a Linux agent can compile `MosaicCore`. That is a separate decision (`Documentation/Mosaic · WriteField.md` keeps Mosaic.app macOS-only).

A Linux agent can still do this much, and should say so in the handoff:

- Read the feature entry and name the files it changed.
- Run Linux-side checks that are not the app (Python `Scripts/tests/test_release_pipeline.py` is one example; it does not launch Mosaic).
- Leave UI proof as “not run: no macOS”.

## Consolidation

Keep the scripts. Point the new command at them.

| Keep as its own entry | `Scripts/verify` should |
| --- | --- |
| `Scripts/run` | Call the same `xcodegen` + Debug `xcodebuild` + `open` once. Delete the `read` loop from the verification path only. |
| `MosaicPackage/.build/debug/mosaic` | Build with `swift build --package-path MosaicPackage --product mosaic` and use it as the only client. |
| `Scripts/release-tests` | Optional `--tests`. Default off, so a one-feature handoff is not a full suite. |
| `Scripts/tour` and the demo scripts | Leave them. A feature recipe must not import a story, a countdown, or a soundtrack match. |
| `Scripts/release*` and `ci_scripts/` | Leave them. CI already runs the suite on archive. Verification receipts are local evidence for a PR, not a notarized build. |
| `Scripts/marketing-assets verify` | Leave the name collision alone by calling the new command `Scripts/verify`, and by writing its receipt under `.build/verify/` so it cannot be mistaken for marketing snapshots. |

First recipes worth writing, because the control socket can finish them without Touch ID, Screen Recording, or a Music library:

| id | Gesture |
| --- | --- |
| `shell.window` | `ping`, `window.size`, `window.shot` |
| `tile.note` | `tile.create kind=note`, `tile.edit`, `type`, `tile.text`, `window.shot` |
| `shell.jump` | ⌘K via the menu or the canvas button, `sheet.info`, `window.shot` |
| `shell.inspector` | `inspector.show presented=true`, `window.shot` |
| `canvas.drop` | `file.drop` of a fixture file, `canvas.tiles` |
| `attention.pill` | MCP `mosaic_set_tile_status` to create a waiter, `control.click id=waiting`, `window.shot` |

Recipes that should be listed as manual until a Mac harness exists: `shell.lock` (Touch ID), `shell.updates` (Sparkle UI), `tile.windowStream` (Screen Recording plus a second app), `soundtrack` playback (MusicKit authorization). Their model calls (`mosaic_lock`, `mosaic_set_soundtrack`) can still be smoke-tested when those daemons are available; a passing tool call is not a picture of the sheet.

## Gaps that block an agent from doing this today

1. **The GUI only exists on macOS.** A Debug `Mosaic.app` has to be built with Xcode and launched in a window session before `mosaic ping` or `window.shot` can succeed. The Swift package is macOS 15 only, so the Linux VM used by many cloud agents cannot compile the tests either.

2. **Nothing is one command.** Build, launch, gesture, and screenshot are four different habits: an interactive `Scripts/run`, an installed-app `Scripts/tour`, and a `mosaic` CLI that assumes the app is already up. No script writes a receipt a reviewer can open.

3. **The driver that can take the picture is Debug-only and only partly addressable.** Release builds do not listen on `control.sock`. MCP will create a note without ever showing the New sheet, so a green tool call does not prove the control. Synthesized keys miss the local monitor that implements ⌥O, ⌥Tab, and ⌥\`. Chord-driver commands cover only overview, focus bounce, workspace digits, inspector, and the undo toast. The waiting pill, minimap, and toolbar items are found by accessibility-label substring (`UIDriver.controlAliases`), not by a stable identifier. `tile.rain` only hits particle-rain tiles. Touch ID, Screen Recording, and Music playback still need a person on that Mac.
