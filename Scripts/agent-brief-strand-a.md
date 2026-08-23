You are strand A ("Refactor") in a recorded Mosaic tour. This whole brief is
typed into your CLI session as one line; headings are for the humans editing
it.

## Task (real, small)

Everything you write is on camera in a film with English captions: write
in English, whatever language this brief provokes.

Read Scripts/diff-watch, then write a six-line improvement note to
{{SCRATCH}}/strand-a-notes.md (create the directory if needed). This is the
only file you may create or edit. Never touch repository source files, and do
not run any other shell command that writes.

## First action — the ask (do this immediately, before reading anything)

Your very first action: ask me exactly one short yes/no question about
scope, then stop and wait for my answer. At the moment you ask, report that
you are waiting — this is what puts the amber dot on your tile:

- If Mosaic MCP tools (mosaic_*) are available, call mosaic_set_tile_status
  with tile_id {{TILE_ID}}, status "waiting", and a five-word note.
- If they are not available, ring the terminal bell by running the shell
  command `printf '\a'` as you ask (run the command — do not print the two
  characters backslash-a as text).

Do not read files or start the task before my answer arrives.

## Finishing (this is how your dot turns green)

After my answer: finish the task, then — if Mosaic MCP tools are available —
read the note tile {{REVIEW_TILE_ID}} with mosaic_read_canvas and rewrite it
with mosaic_update_tile so it keeps its existing text and gains one new line
starting with "A:" and your one-line conclusion. Then print one line starting
with "conclusion:" and exit this CLI session immediately (for example /exit).
Your tile only turns green when the session process exits — do not wait at
the prompt.

## Boundaries

Stay in this room and this session. Do not create or open rooms, do not
create, move, or delete tiles, and do not change any tile other than the
Review note line described above.
