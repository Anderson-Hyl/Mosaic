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
xcodegen generate
open Mosaic.xcodeproj
```

Run the `Mosaic` scheme. `Mosaic.xcodeproj` is generated and never committed.

Package development works directly with SwiftPM:

```sh
swift build --package-path MosaicPackage
swift test --package-path MosaicPackage
```

The code is split along the current architecture boundaries:

- `Mosaic/`: app shell — AppKit application lifecycle and main window
- `MosaicPackage/`: the Swift package with all other modules
  - `MosaicFeatures`: stable business flows and SwiftUI composition using TCA
  - `MosaicPersistence`: SQLiteData bootstrap and future schema migrations
  - `MosaicCanvas`: the AppKit canvas boundary; no renderer is selected yet
  - `MosaicComponents`: shared macOS components; no visual system is fixed yet
  - `MosaicCore`: dependency-free domain types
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
| `mosaic_overview` | rooms → workspaces tree with live tile counts and ids |
| `mosaic_read_canvas` | loaded room: regions, tiles, geometry, content, chords, and what is on screen |

**Rooms**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_room` | a whole canvas of its own, with one placed workspace; opens it |
| `mosaic_open_room` | switch the canvas to another room, flushing this one first; works with free-tile-only rooms (no workspace) |
| `mosaic_update_room` | rename the loaded room, rebind its project folder |

**Workspaces**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_workspace` | add a workspace, placed on free canvas |
| `mosaic_update_workspace` | rename, re-summarize, arrange (layout), recolor, move/resize |
| `mosaic_delete_workspace` | remove a region, freeing or deleting the tiles inside |
| `mosaic_focus_workspace` | move the user's camera to a workspace and fit it |

**Tiles**

| Tool | Effect |
| ---- | ------ |
| `mosaic_create_tile` | add a tile of any kind, snapping into a workspace's layout; `agent` says which CLI an agent tile opens |
| `mosaic_update_tile` | retitle any tile; rewrite a note's body |
| `mosaic_move_tile` | move, resize or raise — geometry decides workspace membership |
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
| `mosaic_present` | fill the window with a tile or workspace, or return to the canvas |
| `mosaic_select_tiles` | set the selection — point at what you are talking about |
| `mosaic_set_camera` | pan and zoom directly (`settled=false` for transient frames) |
| `mosaic_set_background_style` | grid / dots / blank |
| `mosaic_undo` · `mosaic_redo` | walk the room's history — the same one ⌘Z walks |

Closed sets (tile kinds, layouts, accents, background styles) are spelled out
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

The argument the product is built on, in six beats: you group by *what you are
working on*, not by what kind of thing each piece is. A ⌘-drag marks out the
work and the region gets a name; it fills with a spec, a shell, an agent tile
and a live window from another app — landing in a heap, because that is what a
layout is *for*. One call says how the region sits and the tiles take their
slots. Then both shells are set going and left running while the film moves on
to a second piece of work, shaped differently on purpose. Finally the workspace
fills the window and each tile in turn does the same, so fullscreen reads as a
way of looking rather than a mode.

```sh
Scripts/tour --list              # running order, about 108s at speed 1
Scripts/tour                     # the take
Scripts/tour --speed 2           # rehearse
Scripts/tour --smoke             # no holds, no agent; just prove it runs
Scripts/tour --window Safari     # pick the window-stream source
Scripts/tour --agent claude      # which CLI the agent tile opens, or `none`
Scripts/tour --keep              # stay in the tour room afterwards
```

It works in one reused room (`Mosaic · Tour`), emptied at the start of every
take, and returns you to the room you came from. Screen Recording is optional:
without it the window tile stays unbound and the take says so instead of
failing. An agent CLI is optional the same way — the tile falls back to a shell
that answers the question itself. The agent is only ever asked a read-only
question about this repository.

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
