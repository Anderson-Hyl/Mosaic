# Hub take 1 · 2026-09-06 22:26

`Scripts/tour --story hub --record --stills --no-lock --keep --countdown 0`
against the Debug build at `.build/DerivedData` (circle preview renderer,
launched by the tour with `-MosaicDebugWorkspaceRenderer harness -MosaicDebugCirclePreview`).
Agents: codex (login fix, the member that asks) and claude (refresh token, scenery).

- Film: `$TMPDIR/mosaic-tour-hub-20260906-222613.mp4`, 3456×1944 (the 16:9 window,
  toolbar included), 6330 frames, 110 s, filmed by the app itself (`window.record`).
- `score.json`: every beat, click, typed line, the `record` and `roll` markers.
  `Scripts/tour-audio --score score.json --mux <film> --voice -zh` rebuilds the soundtrack.
- `stills/`: one window still per act and caption (ScreenCaptureKit, composited pixels).

## What the frames show

| Still | Beat | Read |
| --- | --- | --- |
| 03 | Free tiles | Two hubs, six tiles; only Login fix is wired. Caption typed bottom centre. |
| 05 | The wire | The + wire landed on Refresh token: count 1 → 2, wire solid. |
| 07 | On nothing | Wire released on empty floor, Shell picked from the type menu, member 4 typed `git log`. |
| 10 | One circle | Wide shot; codex really asked ("Should the auth timeout fix apply only to login?"), amber arc + `1 waiting`, tile tag `waiting · 3s`. |
| 12 | Around the hub | Radial ring around the hub; the standing caption was retired first so it did not count as an obstacle. |
| 15 | Its color | Inspector open, Orange swatch current; hub, selection rings and wires follow. |
| 18 | Fold | Folded backplates, count 4, arc still lit; members hidden, sessions running. |
| 20 | Back | ⌘⇧1 flew back, Unfold restored the ring in place. |

## Known issues to fix before a release take

- The shell created on camera runs the user's powerline prompt (tofu glyphs) —
  staged terminals get a plain `zsh -f`, the on-camera one cannot without showing the setter.
- Typing a caption selects its Text tile, so the Inspector flips to "Tile details are
  not available" while a caption is typed with the Inspector open (Its color, Fold). The
  take re-selects the hub before pressing Inspector buttons; the flip is still visible.
- `window.size` could not make the canvas 16:9 (1728×920 under a 52 pt toolbar); the
  recording is the full window, which is 16:9 with the toolbar in frame.
- Agent B (claude) is scenery only; the ask comes from agent A via a printed BEL.
