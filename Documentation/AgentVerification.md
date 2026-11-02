# Agent verification

`Scripts/verify` is the handoff command a person runs on a Mac. A cloud agent
on Linux cannot run it. The agent’s job is to leave a `## Manual checks`
section in the pull request body so the receipt can copy that list.

```sh
Scripts/verify                      # commit checked out here
Scripts/verify cursor/some-branch  # that branch
Scripts/verify 21                   # that pull request, when gh is installed
Scripts/verify --help
```

The script refreshes a detached git worktree at
`<repo-parent>/Mosaic-worktrees/<branch>`, so the checkout it was started from
is not modified. Uncommitted files are not included. It then:

1. `Scripts/run --once --no-launch` in that worktree (`xcodegen`, Debug `xcodebuild`).
2. `Scripts/test-watch --once` (`swift test --package-path MosaicPackage`).
3. Builds the `mosaic` CLI, launches that Debug app, and drives feature ids the diff against `main` maps to in `Documentation/FeatureMap/`.
4. Writes `.verify/<branch>/<timestamp>/receipt.md` and prints that path.

Dependency clones stay in the main checkout. Verify points `xcodebuild` at that checkout's `SourcePackages`, or at Xcode DerivedData whose `info.plist` `WorkspacePath` is this checkout's `Mosaic.xcodeproj` (a folder named `Mosaic-<hash>` is also accepted; other apps are not). It passes `-skipPackageUpdates`, `-onlyUsePackageVersionsFromResolvedFile`, and `-disableAutomaticPackageResolution`. A cache that already contains SwiftTerm and Sparkle working copies is preferred, so xcodebuild does not create those copies and then fetch their submodules. If that still fails with a submodule update error, verify retries once against another Mosaic `SourcePackages` that already has those checkouts, and does not fall back to the network for that error. A GitHub, TLS, or submodule failure is labeled **network/dependency resolution failed** in the receipt, separate from a compile failure.

Exit 0 when the build, the package tests, and every attempted gesture passed.
Exit 1 when one of those failed. Exit 2 on the wrong OS, a usage error, or a
missing tool. If a Debug Mosaic is already running, it is left alone and
screenshots are skipped; that skip does not by itself fail the run.

## Manual checks in the pull request

Agents that open a pull request for user-facing work add this section to the
body. `Scripts/verify` copies it into the receipt unchanged:

```markdown
## Manual checks

- [ ] What a person should look at on a Mac
- [ ] One box per thing the script cannot drive
```

The heading is exactly `## Manual checks`. Touch ID, Screen Recording, and
Apple Music are never driven. The receipt adds those itself when the diff
touches lock, window stream, soundtrack, or white noise.

## What the command will not do

- It does not record a film. `Scripts/tour` and the demo scripts stay takes.
- It does not notarize or publish.
- It does not call `Scripts/release-tests`. That archive gate is `xcodebuild test` of the shared scheme. The handoff runs the package suite `test-watch` already uses.
- It does not send UI events through MCP. Gestures go through the Debug control socket. MCP still does not open a menu.
- It does not run on Linux. `Package.swift` is macOS 15 only.

Feature recipes live in `Scripts/verify` (`features_for_path`, `drive_feature`, `manual_reason`). `Scripts/verify --self-test` checks the mapper and the checklist parser without Xcode.

## Inventory

### Desk loops (interactive)

| Script | What it does |
| --- | --- |
| `Scripts/run` | `xcodegen generate`, Debug `xcodebuild` into `.build/DerivedData`, `open` the built `Mosaic.app`, then waits for Return. `--once` does a single pass and exits. `--once --no-launch` is what `Scripts/verify` calls. `MOSAIC_ROOT` selects another checkout. |
| `Scripts/launch` | Opens that same Debug app with no build. `--once` opens once and exits. Verify does not call it: `open` drops the environment, and verify starts the executable so `MOSAIC_SKIP_WHATS_NEW=1` is inherited. |
| `Scripts/xcode` | `xcodegen generate` and `open Mosaic.xcodeproj`, then waits. |
| `Scripts/build-watch` | `swift build --package-path MosaicPackage` whenever sources, tests, `Package.swift`, or `project.yml` change. |
| `Scripts/test-watch` | `swift test --package-path MosaicPackage` whenever sources, tests, `Package.swift`, or `project.yml` change. `--once` runs that test once and exits. |
| `Scripts/diff` | `git status` and `git diff HEAD`, refresh on Return. |
| `Scripts/diff-watch` | Same diff, refresh when the output changes. |
| `Scripts/agent-status` | Polls `.agent/current` and `git status`. |

`run --once` is the Debug build `Scripts/verify` uses. The app it builds is the DerivedData product inside the worktree. `Scripts/tour` does not use that product: it launches `/Applications/Mosaic Debug.app` or `/Applications/Mosaic.app`.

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

`Scripts/verify` exits 2 on Linux before it creates a worktree. Do not weaken `Package.swift` platforms so a Linux agent can compile `MosaicCore`. That is a separate decision (`Documentation/Mosaic · WriteField.md` keeps Mosaic.app macOS-only).

A Linux agent can still do this much, and should say so in the handoff:

- Read the feature entry and name the files it changed.
- Run Linux-side checks that are not the app (Python `Scripts/tests/test_release_pipeline.py` is one example; it does not launch Mosaic).
- Leave UI proof as “not run: no macOS”.

## How the pieces fit

| Piece | Role next to `Scripts/verify` |
| --- | --- |
| `Scripts/run --once --no-launch` | The Debug build. The interactive `read` loop stays the desk workflow. |
| `Scripts/test-watch --once` | The package tests. |
| `swift build --package-path MosaicPackage --product mosaic` | The control-socket client. |
| `Scripts/debug-product.sh` | The DerivedData `Mosaic.app` path shared with `run` and `launch`. |
| `Scripts/release-tests` | Archive gate. Not invoked here. |
| `Scripts/tour` and the demo scripts | Left as takes. Verify does not import a story. |
| `Scripts/release*` and `ci_scripts/` | Left as the shipping pipeline. |

The receipt directory is `.verify/`, gitignored, so it is not the marketing snapshot tree and not `.build/`.

Gestures the script will attempt when the diff maps to them: launch baseline (`ping`, `window.size`, `window.shot`), inspector, sidebar, jump palette, lobby, overview, camera info, a file drop, and creating note, sticky, text, placeholder, digital rain, and particle rain. Everything else it recognizes (lock, Sparkle, window stream, soundtrack, white noise, terminal, web, files, git, image, agent, waiting pill, profiles, workspace and room sheets) is listed for a person.

## Gaps that remain

1. **The GUI only exists on macOS.** A Debug `Mosaic.app` has to be built with Xcode and launched in a window session before `mosaic ping` or `window.shot` can succeed. The Swift package is macOS 15 only, so a Linux VM cannot compile the tests either. `Scripts/verify` exits 2 there.

2. **Addressed on a Mac by `Scripts/verify`.** One command builds, tests, launches, screenshots mapped features, and writes a receipt. It still does not replace `Scripts/release-tests` or a tour take.

3. **The driver is Debug-only and only partly addressable.** Release builds do not listen on `control.sock`. MCP will create a note without ever showing the New sheet. Synthesized keys miss the local monitor that implements ⌥O, ⌥Tab, and ⌥\`. Chord-driver commands cover overview, focus bounce, workspace digits, inspector, and the undo toast. The waiting pill and the minimap are not given stable identifiers. `tile.rain` only hits particle-rain tiles. Touch ID, Screen Recording, and Music playback still need a person on that Mac. Launching the executable directly, moving `~/Library/Application Support/Mosaic Debug` aside for the run, and `ps -axww` matching the Debug binary were not executed on a Mac while this script was written.
