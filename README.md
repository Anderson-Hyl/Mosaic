# Mosaic

Mosaic is a macOS-native, local-first development workspace inspired by Campus.
The intended implementation uses AppKit + SwiftUI, with SQLiteData as the
persistence layer and a deliberately small, data-oriented MCP surface.

The project is currently in product and architecture research. Start with the
documents in [`Documentation`](./Documentation/).

## Development

The app is an XcodeGen-generated macOS project with all feature code in a local
Swift package. It uses a provisional macOS 15 deployment target while the final
compatibility floor is still an open product decision.

```sh
xcodegen generate --spec project.yml
xcodegen generate --spec WriteField.yml
open Mosaic.xcworkspace
```

Run the `Mosaic` or `WriteField` scheme. Open the workspace, not `Mosaic.xcodeproj` alone. The Xcode projects are generated from `project.yml` and `WriteField.yml`. WriteField is a sibling iPadOS + macOS app (paper + surround, not a Mosaic room).

Package development works directly with SwiftPM:

```sh
swift build --package-path MosaicPackage
swift test --package-path MosaicPackage
swift test --package-path MosaicPackage --filter WriteFieldDataTests
```

### Release builds

`Scripts/release` takes a Release archive all the way to a signed, notarized,
stapled disk image in `.build/Distribution/`.

```sh
Scripts/release preflight       # certificate, notary profile, tools, version
Scripts/release                 # the whole path
Scripts/release --skip-notarize # signed locally, no round trip to Apple
```

It needs a **Developer ID Application** certificate and notary credentials
stored once under the `mosaic-notary` keychain profile — neither can be
scripted. Setup, the reasoning behind the empty entitlements, and the checks a
script cannot make are in
[`Documentation/Mosaic · Release & Notarization.md`](./Documentation/Mosaic%20%C2%B7%20Release%20%26%20Notarization.md).

The code is split along the current architecture boundaries:

- `Mosaic/`: app shell — AppKit application lifecycle and main window
- `WriteField/`: sibling SwiftUI app shell (iPadOS + macOS)
- `MosaicPackage/`: the Swift package with all other modules
  - `MosaicFeatures`: stable business flows and SwiftUI composition using TCA
  - `MosaicPersistence`: SQLiteData bootstrap and future schema migrations
  - `MosaicCanvas`: the AppKit canvas boundary; no renderer is selected yet
  - `MosaicComponents`: shared macOS components; no visual system is fixed yet
  - `MosaicGeometry`: portable Foundation geometry and circuit routing (iOS + macOS)
  - `WriteFieldData`: WriteField SQLiteData schema (`topics` in S0); iOS + macOS
  - `MosaicCore`: domain types; depends on MosaicGeometry
  - `MosaicMCP`: MCP protocol core and Unix-socket listener
  - `MosaicMCPShim`: the `mosaic-mcp` stdio executable agents connect through
  - `MosaicControl`: DEBUG-only UI driver — real events through the real window
  - `MosaicControlClient` / `mosaic`: the CLI that talks to that driver

### Screen Recording

A `windowStream` tile shows another app's window, which macOS gates behind
Screen Recording. Nothing asks for it until a tile is actually pointed at a
window, and the grant usually only takes effect after the app is relaunched.
Mosaic never asks for Accessibility: it shows the window and can bring that app
to the front, but it does not click or type into it. Why it stops there is in
[`Documentation/Mosaic · Window Stream Investigation.md`](./Documentation/Mosaic%20%C2%B7%20Window%20Stream%20Investigation.md).

```sh
tccutil reset ScreenCapture com.stareraadaspace.mosaic         # release build
tccutil reset ScreenCapture com.stareraadaspace.mosaic.debug   # debug build
```

## Agent integration (MCP)

Every tile's settings offer a reusable profile with a name, a required color
and a local robot avatar. Claude also offers the picker before creation and can
carry optional working instructions, folded away by default. Each agent tile
still owns its conversation. See
[Agent Identity MVP](<Documentation/Mosaic · Agent Identity MVP.md>) for the
trial flow, and [Profiles in Navigation & Attention](<Documentation/Mosaic · Profiles in Navigation & Attention.md>)
for minimap, waiting, search and focus-switch behavior.

The running app hosts an MCP server on a Unix socket
(`~/Library/Application Support/Mosaic/mcp.sock` — `Mosaic Debug/` for a Debug
build, override with `MOSAIC_MCP_SOCKET`). Agents speak ordinary stdio MCP to
the bundled shim, which proxies to the app:

```sh
swift build --package-path MosaicPackage
claude mcp add mosaic -- "$(pwd)/MosaicPackage/.build/debug/mosaic-mcp"
```

Mosaic has to be open; the shim will not start it. Launching on demand sounds
helpful and is not — quit Mosaic and the socket dies, the shim exits, the
agent's client restarts it as a failed server, and the app you just closed is
back. `MOSAIC_MCP_LAUNCH=1` opts into it for unattended runs; that is what the
demo scripts below do.

Tools are deliberately small, semantic, and data-oriented (see `AGENTS.md`):
they carry intent, never UI events. The surface covers what the app itself can
do — the durable structure, and the *presentation*: what the user is looking at.

**Read**

| Tool | Effect |
| ---- | ------ |
| `mosaic_overview` | rooms → workspaces tree with live tile counts and ids; app soundtrack |
| `mosaic_read_canvas` | loaded room: regions, tiles, geometry, content, chords, what is on screen, and the app soundtrack |

**Rooms**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_room` | a whole canvas of its own, with one placed workspace; opens it |
| `mosaic_open_room` | switch the canvas to another room, flushing this one first; works with free-tile-only rooms (no workspace) |
| `mosaic_update_room` | rename the loaded room, rebind its project folder |
| `mosaic_delete_room` | permanently delete an ordinary room (not the lobby); not undoable |

**Soundtrack** — an app property. Switching rooms does not change the song.

| Tool | Effect |
| ---- | ------ |
| `mosaic_list_soundtracks` | recently added albums and playlists the app can play |
| `mosaic_set_soundtrack` | bind a catalog song, album, or playlist, or pass an empty `catalog_id` to clear it |

**Workspaces**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_workspace` | add a workspace, placed on free canvas |
| `mosaic_update_workspace` | rename, summary, accent, shortcut, fold, or hub anchor |
| `mosaic_delete_workspace` | remove a workspace, freeing or deleting its explicit member tiles |
| `mosaic_focus_workspace` | move the camera to fit the hub and its member tiles |
| `mosaic_set_workspace_shortcut` | assign or remove a workspace's ⌘⇧-digit shortcut |
| `mosaic_set_tile_workspace` | connect, disconnect, or atomically replug tiles by membership |

**Tiles**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_tile` | add a tile of any kind; `workspace_id` writes explicit membership; `agent` says which CLI an agent tile opens |
| `mosaic_update_tile` | retitle any tile; rewrite a note's body |
| `mosaic_move_tile` | move, resize or raise — geometry never changes membership |
| `mosaic_delete_tile` | remove a tile (its shell too, for a terminal) |
| `mosaic_focus_tile` | move the user's camera to a tile (maximizes it while fullscreen) |
| `mosaic_set_tile_shortcut` | assign or remove a tile's ⌘-digit camera shortcut |

**Windows** — a `windowStream` tile shows another app's window. Pixels only:
nothing here types or clicks into the other app.

| Tool | Effect |
| ---- | ------ |
| `mosaic_list_windows` | the windows a tile could show (needs Screen Recording) |
| `mosaic_bind_window` | point a windowStream tile at one of them and start it |
| `mosaic_unbind_window` | stop showing it; the tile offers its picker again |

**Presentation** — what the user is looking at, so an agent can walk somebody
through a flow instead of only leaving results behind.

| Tool | Effect |
| ---- | ------ |
| `mosaic_present` | fill the window with a tile, or return to the canvas; `workspace_id` focuses the hub |
| `mosaic_select_tiles` | set the selection — point at what you are talking about |
| `mosaic_set_camera` | pan and zoom directly (`settled=false` for transient frames) |
| `mosaic_set_background_style` | grid / dots / blank |
| `mosaic_undo` · `mosaic_redo` | walk the room's history — the same one ⌘Z walks |

Closed sets (tile kinds, accents, background styles) are spelled out
as JSON Schema `enum`s, so an agent never has to guess them from whatever
happens to be on the canvas.

Every mutation flows through the same `AppFeature` reducer as user edits —
the app stays the single writer, changes appear on screen immediately, and
⌘Z steps back over agent edits like any other.

### Driving the UI (Debug only)

The MCP surface above is *semantic*: an agent says "create a tile", and the
command goes through the same reducer a menu click would. That is the right
surface for doing work, and the wrong one for proving the UI works — it never
opens a menu, never highlights a drop target, never moves a caret.

So a Debug build also opens a second, separate socket
(`~/Library/Application Support/Mosaic Debug/control.sock`) with a driver that
does only interactions: click, drag with intermediate frames, scroll, walk a
context menu's levels, type through the responder chain, and run the canvas's
real dragging destination. What a script does through it is what a hand could
have done.

```sh
swift build --package-path MosaicPackage --product mosaic
MosaicPackage/.build/debug/mosaic ping
```

Never exposed to agents as tools. A coordinate script is the wrong contract for
an agent — it breaks whenever the UI moves, and it bypasses the single-writer
path that makes ⌘Z work.

### Product tour (`Scripts/tour`)

**Rain Check** is the current end-to-end story tour. On a rainy Saturday
morning, a programmer opens Mosaic; the opening note mentions the rain and a
Rain tile answers it, clicked up to Heavy with the thunderstorm bolt on its
own weather plate. A new Room is created on camera, given an Apple Music
soundtrack, a workspace is drawn around yesterday's MusicKit merge, Review /
Files / Git / Tests / Agent / Web are gathered, the focused tests run, and the
fullscreen walk handles the evidence — scrolls the docs, opens a file, picks a
commit — before the verdict sticky is typed on camera and dragged into line.
Text tiles narrate the take through real character events with a synchronized
typewriter and mouse-click sounds. The soundtrack picker is opened through the
chrome music pill so the pick is visible. The take ends by locking Mosaic
after a last rest note.

```sh
Scripts/tour --list                         # running order, about 2m30s
Scripts/tour --preflight                    # sockets, tools, Music, agent; no edits
Scripts/tour --countdown 8                  # record-ready take
Scripts/tour --soundtrack-match "Suite"     # choose a stable Music library item
Scripts/tour --speed 2 --no-music --agent none
Scripts/tour --smoke                        # full fast UI regression
Scripts/tour --keep                         # leave the completed Room open
Scripts/tour --no-lock                      # skip the rest-and-lock ending
Scripts/tour --reuse-room                   # skip the on-camera New Room sheet
Scripts/tour --adopt-room                   # one-time claim of an old disposable tour Room
```

The take launches the installed app from `/Applications`. Real typing, menus,
sheets, and drags need `Mosaic Debug.app`; Release deliberately has MCP but no
UIDriver socket. `Scripts/run` only refreshes
`.build/DerivedData/.../Mosaic.app` — after UIDriver changes, copy that
product over `/Applications/Mosaic Debug.app` and quit any already-running
Debug process, or the take fails with `Broken pipe` on `ping` or
`unknown command: control.click`. Durable state and runtimes go through semantic MCP, while only
the gestures an audience should see use UIDriver. The script checks the Unix
socket's peer PID so another DerivedData Debug copy cannot be driven by
mistake, takes a single-process run lock, and aborts if the loaded Room changes
mid-take.

The dedicated `Mosaic - Rain Check Tour` Room is reused only after its recorded
owner id and directory match; an unclaimed existing Room requires the explicit,
one-time `--adopt-room` acknowledgement. A default take ends on Mosaic Lock and keeps the tour Room. Pass `--no-lock`
to restore the starting Room, camera, selection, background, and presentation
instead. Test or Agent failure is written honestly into the final Note and Sticky. See
[`Documentation/Mosaic · Product Tour.md`](Documentation/Mosaic%20%C2%B7%20Product%20Tour.md)
for the shot-by-shot script and recording boundary.

### Feature checklist demo (`Scripts/demo-video`)

Scripted product tour driven entirely through the MCP surface (stdlib Python;
requires a running Mosaic and a built `mosaic-mcp` shim).

```sh
swift build --package-path MosaicPackage   # builds mosaic-mcp
# launch Mosaic.app first, then:

Scripts/demo-video --list                 # shot list with running times
Scripts/demo-video                        # full record-ready tour
Scripts/demo-video --chapter 4            # re-shoot one chapter (prepares stage)
Scripts/demo-video --speed 2              # rehearse faster
Scripts/demo-video --keep                 # leave the tour room after the take
Scripts/demo-video --smoke                # exercise the tool surface (no cinema waits)
```

Recording tips: hide the sidebar (⌃⌘S), record at `--speed 1`, leave a few
seconds of handles at each end. Chapter mode builds the required tiles and
order itself — it does not depend on a prior `--keep` run. `--smoke` restores
the original room and avoids disposable work where the surface allows (rooms
themselves cannot be deleted today).

### Tour cards (`Scripts/tour-cards`)

The other kind of take: a composed frame built out of `Design/Tour Cards`,
driven through the control socket rather than the MCP surface, so every step is
a real interaction. Needs a Debug build and an empty canvas.

```sh
Scripts/tour-room                # a clean room to record in
TOUR_CHECK=1 Scripts/tour-cards  # report every position and framing, act on nothing
Scripts/tour-cards               # the take
```

Run the check before every take: a take is expensive to redo, and the geometry
is easy to get wrong in a way that still parses.

### Agent product tour (`Scripts/demo-terminal-codex`)

Three-act product film with an agent **inside** Mosaic:

1. **Sketch** — ⌘-drag a workspace (real marquee + system cursor)
2. **Invite** — terminal tile, short `grok --prompt-file …` (≤4s fullscreen)
3. **Build** — agent runs `Scripts/agent-tour-brief.md` via Mosaic MCP; camera
   breathes (wide / mid / close + idle drift)

Project `.grok/config.toml` wires Mosaic MCP so the launch line stays short.
Codex remains a fallback. Never rewrites `~/.grok` / `~/.codex`.

```sh
Scripts/demo-terminal-codex --preflight   # checks only
Scripts/demo-terminal-codex --rehearse    # scripted tour; no agent binary
Scripts/demo-terminal-codex               # full take (Grok builds the board)
Scripts/demo-terminal-codex --keep        # leave the tour room focused
```

### Tool workspaces (FlutterFlow Campus)

Day-to-day development runs in a Campus room. Each tool tile is a PTY terminal
kept on one command at the **repo root**. Scripts live in [`Scripts`](./Scripts/).

#### Primary layout — room **Mosaic**

Recreate this when Campus data is missing. Bind the area/workspace to this
repository directory, then add four terminal tiles:

| Tile | Suggested title | Startup command | Interaction |
| ---- | --------------- | --------------- | ----------- |
| Agent / dev shell | `Agent · terminal` | interactive shell (default PTY; cwd = repo root) | talk to the agent, edit, git, etc. |
| Git diff | `Diff · enter` | `Scripts/diff` | show status + `git diff HEAD`; **Enter** refreshes |
| Build & run | `Run · Mosaic` | `Scripts/run` | `xcodegen` + Debug `xcodebuild`, then open app; **Enter** rebuilds |
| Launch only | `Launch · Mosaic` | `Scripts/launch` | open the already-built Debug app; **no rebuild** so sandbox path stays stable |

Recommended placement: Agent large on the left/center; Diff, Run, and Launch stacked
on the right.

Use **Launch** for day-to-day reopen. Use **Run** only when sources or the project
file changed. Both scripts target the same fixed DerivedData path
(`.build/DerivedData`), so containers do not jump until you rebuild.

#### Optional helper scripts

| Tile | Command | Shows |
| ---- | ------- | ----- |
| Diff (live) | `Scripts/diff-watch` | auto-refresh every ~1s |
| Xcode project | `Scripts/xcode` | regenerate and open `Mosaic.xcodeproj`; Enter reruns |
| Package build | `Scripts/build-watch` | `swift build` on source changes |
| Package tests | `Scripts/test-watch` | `swift test` on source changes |
| Agent status | `Scripts/agent-status` | `.agent/current` + short git status |

## Current document map

1. `Mosaic · Vision & Scope.md`
2. `Mosaic · Campus Feature Inventory.md`
3. `Mosaic · AppKit SwiftUI Tech Map.md`
4. `Mosaic · Architecture & Data Model.md`
5. `Mosaic · Decisions & Open Questions.md`
6. `Mosaic · Telegram Component Reference.md`
7. `Mosaic · Product Tour.md`
8. `Mosaic · Window Stream Investigation.md`
9. `Mosaic · Terminal Tile Investigation.md` — in progress, not acted on
10. `Mosaic · Attention Layer & Lobby.md` — design, not scheduled; mocks in
    `Design/Attention Layer & Lobby Mocks.html`
11. `Mosaic · Release & Notarization.md` — signing, notarization, distribution
