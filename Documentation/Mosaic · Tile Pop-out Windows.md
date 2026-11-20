# Mosaic · Tile Pop-out Windows

A terminal or agent tile can be shown in its own window, outside the Mosaic
window, and placed anywhere (another display included). Decided with the user
on 2026-11-20; the review file is `.agents/tasks/tile-popout/proposal.md`.

## Decisions

- **Terminal and agent tiles only** in the first version. Web, windowStream
  and the rest stay on the canvas.
- **The tile keeps its place.** The canvas draws a placeholder of the same
  size ("… is in its own window", Show Window). Links, layout, workspace
  membership and the ⌘ digit do not change. Clicking the placeholder raises
  the window.
- **Closing the window returns the terminal to the canvas.** It never closes
  the tile. In the window, ⌘W reads "Close Window" and ⌥⌘N reads "Return to
  Canvas".
- **Runtime only.** Not SQLite, not undo. After a relaunch every tile is on
  the canvas.
- **Keep on top** is a pin in the window's title bar, off by default
  (`NSWindow.Level.floating`).
- **The window outlives a room switch.** A tile from another room keeps its
  window, and its placeholder is back when that room loads.
- **Attention:** the window's title bar shows the tile's status dot. The pill
  still counts it, and jumping to it raises the window. Making the window key
  counts as focusing the tile.
- **Looking at a popped-out tile raises its window**: maximize (⇧⌘M),
  ⌘-digit, Jump (⌘K, also for another room's tile, without a room switch),
  the sidebar, `mosaic_focus_tile` and `mosaic_present` (which keeps the Task
  view and reports `mode: "window"`). Recorded as `popOutFocusRequest`,
  consumed by the root.
- **Lock:** while Mosaic is locked every pop-out window is hidden
  (`orderOut`), minimized ones included, and put back as it was on unlock.
  A window an agent opens during the lock stays hidden until unlock.
- **Keyboard:** only a pop-out the user asked for (button, menu, ⌥⌘N) takes
  the keyboard. One an agent opens is ordered front without becoming key.
- **Task owners cannot pop out.** A Task shows its owner's terminal in the
  Task view. A tile that becomes a Task owner while out goes back.
- **A tile needs a running session** to pop out ("Start the shell first.").
  When the process ends, the window closes and the tile shows its usual
  exited state with Restart.

## Entry points

- Tile title bar button (`macwindow.badge.plus`; `arrow.uturn.backward` while
  out). Hidden at thumbnail and on Task owners. Popping out a maximized tile
  leaves maximize and opens the window at the tile's size.
- Tile menu: Open in New Window / Return to Canvas.
- View ▸ Open in New Window, ⌥⌘N, on the focused tile.
- MCP `mosaic_pop_out_tile` (`tile_id`, `popped_out` default true,
  `always_on_top`). `mosaic_read_canvas` reports `popped_out` on process tiles.

## How it works

- `AppFeature.State.poppedOutTiles: [CanvasNodeID: PoppedOutTile]` is the
  source of truth. It is mirrored into `CanvasFeature.State.poppedOutTileIDs`
  on every change and on every room load, and from there into
  `CanvasSceneSnapshot` and `DefaultCanvasNodeContentFactory`, the same path
  as `taskSessionTileIDs`.
- `TerminalNodeView.setPoppedOut(_:)` detaches the terminal and shows the
  placeholder. `detachTerminal` only unparents a terminal parented to the
  tile, so it never pulls one out of the window.
- `TerminalPopOutWindows` (MosaicFeatures/Canvas) is owned by
  `MosaicRootViewController` next to `TerminalSessionStore`. `sync` runs in the
  root's observe loop. The window borrows the same `LocalProcessTerminalView`
  from the store, so the process, scrollback and attention binding are
  untouched. A tile whose session is gone (deleted, exited) closes its window
  and reports back.
- `CanvasFeature` ignores `toggleMaximized` for a popped-out tile; popping out
  a maximized tile exits maximize first.
- `TerminalPalette` paints the terminal in both places; the window repaints
  on theme and appearance changes, since the tile does not hold the terminal.
- A Dock click restores a main window parked in the menu bar even while a
  pop-out window is visible.

## Tests

`TilePopOutTests` (reducer, focus requests, room switch, menu, windows with a
`/bin/cat` PTY: lock, keyboard, palette, exit), `TerminalPopOutViewTests`
(placeholder never takes the terminal back, delegate handoff, button on Task
ownership, the canvas snapshot path), and the pop-out cases in
`AgentToolTests`. Review: `.agents/tasks/tile-popout/review.md`.
