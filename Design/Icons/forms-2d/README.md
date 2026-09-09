# Mosaic feature-form icons (2D)

Orthographic, front-facing. Same camera as the app icon: thickness and shadow, not isometric.

Source of truth is `generate.py`.

```sh
python3 Design/Icons/forms-2d/generate.py
```

`svg/` and `png/` (1024). `png/contact-sheet.png` is the family. Open `board.html` for the set on a floor.

## Grammar

- Tile kinds keep the real silhouette: rounded rect, compact text, yellow sticky, circle hub, stadium pill.
- Palette is `MosaicTheme` only. No lettering.
- Agent-tool chips (`agent-claude` / `agent-codex` / `agent-grok`) are the exception: same dark plate as `agent`, SF Symbol from `AgentTool.systemImage`, vendor accent on the glyph and chrome dot. Generated locally via `stamp_symbols.swift`; not vendor logos.
- Hub is an empty identity circle. Count and 2×2 cells are not the mark.
- Connecting is a composition, not a new object: circuit necks into member tiles.

## Files

| File | Form |
| --- | --- |
| `mark` | App mark: three tiles on a grid plate |
| `shell` | Dark tile, green cursor |
| `agent` | Dark tile, amber waiting dot |
| `agent-claude` | Agent plate, Anthropic orange `#D97757`, `sparkle` |
| `agent-codex` | Agent plate, OpenAI green `#10A37F`, `chevron.left.forwardslash.chevron.right` |
| `agent-grok` | Agent plate, xAI light `#F2F5FA`, `bolt` |
| `note` | White tile, four lines |
| `text` | Compact white label |
| `sticky` | Yellow tile |
| `git` | White two-pane, file + diff |
| `files` | White two-pane, tree + preview |
| `code` | Dark tile, syntax bars |
| `web` | White tile, URL bar |
| `window` | Traffic-light bar |
| `image` | White tile, photograph |
| `rain` | Navy tile, glyph rain |
| `hub` | Identity circle |
| `hub-waiting` | Circle + amber arc |
| `connect` | Circle + three circuit necks + three chips |
| `belong` | Hub with member tiles and circuit wires |
| `fold` | Circle on a ghost tile |
| `wire` | One circuit landing on a tile |
| `waiting` | Light stadium, amber dot |
| `quiet` | Dark tile, grey dot, no tag |
| `running` | Dark tile, accent dot with breathe ring, no tag |
| `succeeded` | Dark tile, green dot and tag |
| `failed` | Dark tile, red dot and tag |
| `glance` | Two overview cards |
| `mru` | HUD: current card ringed, neighbors recede |
| `palette` | Jump-to panel, waiting row first |

The isometric Blender set in `../blender/` is the earlier experiment. New work uses this family.
