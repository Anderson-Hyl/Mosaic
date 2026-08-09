# Experiment notes

Fill this in while poking the demo. Keep findings here so Mosaic integration
decisions stay evidence-based.

Canonical conclusions for other agents:
`Documentation/Mosaic · Window Stream Investigation.md`

## Setup

- macOS version:
- Chip:
- Screen Recording granted? (yes/no)
- Accessibility granted? (yes/no — only for click-through)
- First launch permission UX:
- Signing path used: `./run` (Xcode Automatic, team J24ZKG6Q2X)

## Capture quality

| Source app | FPS (shown) | Latency feel | Notes |
|------------|-------------|--------------|-------|
| Notes | | | |
| Safari | | | |
| Terminal.app | | | |
| Xcode | | | |
| Full-screen game / Metal | | | |

## Behaviours to check

- [ ] Source window resized while streaming — picture letterboxes / letterbox ok?
- [ ] Source window minimized
- [ ] Source on another Space
- [ ] Source occluded by another window
- [ ] Stream own demo window (should be filtered from list)
- [ ] Two demo instances (if you run two) — permission reuse
- [ ] System Picker vs popup list — same stream quality?
- [ ] Focus Source — brings correct app forward?
- [ ] Click through (list-selected window + Accessibility) — hit accuracy
- [ ] Click through with multi-display / moved source window

## Cost (Activity Monitor)

| Streams | CPU % | GPU / energy | Memory |
|---------|-------|--------------|--------|
| 1 | | | |
| 2 | | | |

## Input (implemented in demo)

Already in this spike (see `InputForwarder.swift`):

1. Click on tile → map local point (letterbox) → live `CGWindow` global point → `CGEvent` mouse down/up.
2. Requires **Accessibility**; start stream from the **window list** (needs `windowID`), not System Picker alone.
3. Keyboard inject helper exists but is not wired as the primary UX.

Still open:

- Drag / scroll / multi-touch
- Keyboard fidelity (layout / shortcuts)
- Multi-display offset edge cases

## Verdict for Mosaic

- Good enough for thumbnail / preview tile?
- Acceptable as focused “live” tile?
- Deal-breakers:

### Settled by the spike (do not re-litigate)

- **Pixels in a tile: yes** (ScreenCaptureKit).
- **True embed / reparent: no** (public API).
- **Click-through: possible but second-class** (Accessibility + geometry maintenance).
- Product default remains: **in-process tiles first, Launch next, window stream experimental**.
