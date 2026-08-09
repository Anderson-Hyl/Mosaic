# Mosaic sprint-board tour

You are demonstrating **Mosaic** — a native spatial workspace. Use **only**
Mosaic MCP tools (`mosaic_*`). Do not edit repository files. Do not run shell
commands. Do not leave this room.

## Stay put

- Room: `{{ROOM_ID}}`
- Do **not** call `mosaic_create_room` or `mosaic_open_room`.
- Do **not** delete or rename workspace `{{DOCK_ID}}` (Agent dock that hosts you).
- Do **not** create tiles inside `{{DOCK_ID}}`.

## Story goal

Build a small **sprint board for Mosaic itself** on this canvas, step by step
so each change is visible:

1. **Product region** — `mosaic_create_workspace` named `Product` (this repo).
   Place it at about x=140, y=-280, width=1000, height=680. Layout `grid3x2`,
   accent `teal`, summary `Sprint board built by the agent`.

2. **Inside Product only**, create tiles with **exact** titles:
   - note `Roadmap` with body:
     ```
     Mosaic is local-first.
     Agents drive it through MCP.
     Rooms hold workspaces; workspaces hold tiles.
     ```
   - agent `Agent`
   - web `Docs`
   - placeholder `Scratch`
   - terminal `Build`

3. **Free note** — tile `Free thought` *without* a workspace_id, body
   `Outside every region, a tile is free.` Move near x=-220, y=240.

4. **⌘1** — `mosaic_set_tile_shortcut` on `Roadmap` digit `1`.

5. **Lighting** — `mosaic_set_background_style` to `dots`, then to `grid`.

6. **Look** — focus Product, focus `Roadmap`, `mosaic_present` the note,
   pause, then `mosaic_present` with neither id to return. Focus Product again.

When the board is complete, reply with one short confirmation line only.
