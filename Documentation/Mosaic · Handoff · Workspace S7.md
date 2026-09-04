# Handoff · Workspace S7 · Attention + hub chrome

> **Session 2026-09-04.** S7 via grok-46-45-review; repair PASS
> (`grok-46-reviewer-xhigh`). Owner smoke found hub **layout/chrome still
> far from** `Design/Redesign/Workspace Hub 形态.html` (ports on all sides,
> messy card). Next pass: hub display alignment (comb + card), committed
> separately after this handoff.

**Branch:** `workspace-refactor`  
**S-curve routing:** kept (owner locked; not polyline).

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

From owner screenshots vs Hub 形态:

1. **Ports on every side** — live hub looks radial/messy; design is **single-side comb**: ports in one vertical list on the facing edge, wires as short horizontal S-curves to a front column of tiles.
2. **Hub card chrome** — still rough vs mock (header / path·branch·dirty / waiting line / lamp+digit column / bottom quick-add density).

Do not flip default renderer. Keep S-curves. Do not reopen S8+.
