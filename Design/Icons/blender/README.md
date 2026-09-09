# Mosaic feature-form icons (isometric experiment)

Blender 5 isometric set. Same camera, lights, and materials.
Source of truth is `render_icons.py` — the `.blend` only holds the last icon.

The current family is the orthographic 2D set in `../forms-2d/`.

```sh
blender --background --python Design/Icons/blender/render_icons.py
blender --background --python Design/Icons/blender/render_icons.py -- hub
```

| File | Form |
| --- | --- |
| `mark` | App mark: three tiles on a grid plate |
| `shell` | Dark tile, green cursor |
| `agent` | Dark tile, amber waiting dot |
| `text` | White tile, two bars |
| `note` | White tile, four bars |
| `sticky` | Yellow tile |
| `git` | Dark tile, branch of four nodes |
| `files` | Two-sheet folder |
| `code` | Dark tile, brace pair |
| `web` | White tile, globe |
| `hub` | Blue disc, 2×2 cells |
| `waiting` | Dark stadium pill, amber dot |
| `rain` | Navy tile, drops |
| `window` | Window stream: traffic-light bar |
| `image` | White tile, sun and ridge |
| `noise` | Dark tile, bars |

`png/` is 2048 RGBA, generated locally, not tracked. `png/tight/` is cropped to the object. `png/contact-sheet.png` is the family.
