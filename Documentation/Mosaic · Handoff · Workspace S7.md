# Handoff · Workspace S7 · Attention + hub chrome

> **Session 2026-09-04.** S7 via grok-46-45-review; repair PASS
> (`grok-46-reviewer-xhigh`). Owner smoke found the first hub renderer
> misaligned with the design direction. The latest visual baseline is now
> `Documentation/Mosaic · Handoff · Workspace Hub v2 设计规范.md`:
> compact square core, neutral connection ring, and controlled radial wires.
> This replaces the old comb expectation for display alignment; the old
> shape comparison remains useful as exploration history.

**Branch:** `workspace-refactor`  
**Routing direction:** rounded orthogonal path with a short straight neck; no polyline or arrow.

---

## Verdict

`REVIEW_VERDICT: PASS` (functional S7 + first chrome pass)

Owner follow-up: **stop and realign hub display** against the design mock
before more stages. See next session / hub-display PR.

---

## What landed

| Area | Notes |
| --- | --- |
| Five-state lamps | running / idle / waiting / exited / lagging |
| Waiting wire + one-shot pulse | 600ms; Reduce Motion skips animation |
| Hub chrome (partial) | identity, ⌘⇧digit, path, quick-add, chips |
| Deferred git caption | expand-only porcelain |
| Jump Palette | explicit `N tile(s)` |
| Signposts | name + ⌘digit; amber when waiting |

---

## Known gaps (next pass)

Against the v2 specification:

1. **Hub geometry** — renderer must converge on the fixed `128 × 128` square frame,
   inner identity core, and thin neutral connection ring.
2. **Wire layer** — use `1.5px` neutral main line + `4px` dark under-stroke, rounded
   orthogonal paths, 16px straight neck and at most two bends; no arrows or colored
   Workspace wires.
3. **Hub chrome** — align identity, name/count, status points, folded backing and
   dynamic `+` with the 12px content inset and existing MosaicTheme tokens.
4. **Multi-workspace contrast** — selected Workspace raises only its own relation
   ink; other Hub/Tile content remains normally usable.
5. **Boundary states** — verify Light, high contrast, empty Workspace and single Tile
   before calling the visual baseline confirmed.

Keep attention status runtime-only, do not auto-reflow or move Tiles, and do not
reopen the already landed S8+ attention behavior.
