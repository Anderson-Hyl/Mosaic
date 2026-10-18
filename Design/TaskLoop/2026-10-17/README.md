# Task loop · dark reading design

2026-10-17 · static design reference. This is not production code and is not
wired into Mosaic. The content comes from `LoopDemoFixture` so the page can be
compared with the current Doc tile without inventing a second example.

- `index.html` — original 900 px Doc page.
- `v2.html` — earlier framed-sheet direction: 1040 px centered card, compact
  status row, 680 px reading column and a 200 px context rail.
- `v3.html` — earlier open-workspace direction: serif title and Goal, left
  plan rail, right context rail. Superseded by v4.
- `v4.html` — framed-panel direction: three panels on the canvas (Plan /
  document / context), token-scale type and panel radius 14. Production also
  adds a document footer and a progress summary in the context rail. The demo
  marks step 2 as a Key step; Key is a reading marker, not a gate.
- `tile.html` — default Doc tile, 560 × 460; the body scrolls.
- `plan-states.html` — focused mid-task plan: accepted, key, current,
  not started and removed rows.
- `gallery.html` — the full flow as 560 × 460 tiles: source, plan, agent,
  review, code, verification, issue and next step.
- `loop.css` — the fixed dark template. No external fonts, images, scripts or
  network requests.
- `Screenshots/` — Chrome headless captures:
  `doc-dark-900.png` is the full 900-wide page; `doc-dark-560.png` is the
  560 × 460 tile at its first scroll position; `plan-states-dark.png` is the
  focused mid-task plan; `flow-tiles-dark.png` is the full flow gallery;
  `doc-dark-v3.png` is the open-workspace design;
  `doc-dark-v4.png` is the framed-panel design;
  `compact-doc-v4.png` is the native 560 × 460 compact Doc. Compact Code and
  Verification reuse the same projection idea; their full evidence stays in
  the maximized HTML surface.
  `html-reading-live.png` is the app's maximized Doc after `loop.demo`;
  `html-reading-code.png` and `html-reading-verification.png` are the same
  run with `role=code` and `role=verification`. All are 2× captures.

Open `index.html` directly in a browser. The mock is intentionally dark-only;
light appearance and density variants come after this direction is approved.

The gallery order is: source note, Doc plan ready, Agent implementing, Doc
awaiting review, Code current change, Verification passed, Doc problem reported,
Doc accepted with the next step. It is the core flow, not every possible state.

## The design

The page reads as a work document, not a landing page:

1. title bar: `Doc`, a short task title, plan version
2. status band: checks, review state, step/attempt/plan/code identity
3. Goal — the user's words, first and largest
4. Understanding
5. Acceptance
6. Plan — one list, current row marked, status at the right
7. a dependency correction, inline on the affected step, only when the user changed an edge
8. Source and its binding note
9. one primary action, one secondary action

There is no second step spine in the page. The plan appears once. This is
deliberate: the current native Doc shows the step spine above the body and
filters the plan out of the body, which leaves `Plan 1 / 1` and dependency text
without the plan itself. The HTML document owns the plan.

The default 560 × 460 tile is intentionally shorter than the full page: it
shows Goal + Plan, not the explanatory Understanding and Acceptance sections.
The 900-wide page is the deep-reading view and keeps those two short sections.
This is one content model at two reading depths, not two different documents.
If acceptance must be visible in the default tile, add one compact acceptance
line below the Goal rather than restoring two full sections.

### Type and spacing

| Role | Size / line | Notes |
| --- | --- | --- |
| Goal | 18 / 28 | medium, the first reading target |
| Section heading | 16 / 24 | semibold |
| Body | 14 / 23 | regular; proposed reading token for this surface |
| Plan name | 14 / 22 | medium |
| Status | 13 / 20 | success is semantic, not only color |
| Meta / source | 11 / 17 | never below 11 |
| Code / path | 12 / 18 | true monospace |

The reading column is 680 px. The max page uses 44 px body padding and a
900 px card; the tile uses 22 px body padding and a 560 px card. The card
radius is 14 px in the page and 10 px in the tile; controls use 6 px. These
are the existing Mosaic radii, not a second scale.

The palette uses the dark Slate values already in `MosaicPalette`: `slate950`
canvas, `slate900` panel, `slate800` raised rows, `slate700` borders,
`slate50` text, `slate300` secondary, `slate400` muted, `accent300` action and
`successDark` checks. No new brand color.

## What is HTML and what stays native

This mock shows the **whole Doc surface**. A production integration should not
assume every part moves to WebKit:

- HTML: Goal, Understanding, Acceptance, plan text, dependency rationale,
  source text, long Markdown, code blocks, tables, lists.
- Native: tile chrome, window controls, revision/attempt selectors, step
  selection and scroll positions, output ports/wires, Accept/Redo/Report/
  Dependencies, prompt input, confirmation sheets.
- The plan in HTML and the native spine must not both be shown. Either the
  spine becomes a compact native navigation control/popover, or the page owns
  the plan and the canvas needs another anchor for step output wires. This is
  the first integration decision to settle.
- HTML is read-only. Links and step references post a message to Swift; Swift
  validates the task, revision and step before acting. No model-provided HTML,
  JavaScript, remote images or navigation.
- Restore/rollback stays native. The page must keep the exact statement that
  the code was not rolled back.

## Known gaps before implementation

- The 560 × 460 page only shows Goal / Understanding before scrolling. If the
  plan must be visible in the default tile, the status area needs a compact
  “4 steps” control or the tile needs a taller default.
- The 14 px body is a proposal; the current `MosaicTheme` body token is 12 and
  the reading layer uses 13. Adding 14 is a reading-scale decision, not a new
  palette.
- Long Chinese, nested lists, a real table, a fenced code block, 200% zoom,
  selection/copy and VoiceOver still need a second pass.
- The mock has no JavaScript interactions. Step jump, scroll preservation after
  a state update, and focus/Esc behavior remain to be prototyped.


## Plan state rules

These rules are part of the reading contract, not decoration:

- **Only `Accepted` is crossed off.** `Checks passed` means evidence is green;
  it still needs review and is not complete. Do not count it in progress.
- **A reported problem or pending recheck outranks completion.** The row loses
  the strike and becomes `Needs review` / `Recheck pending`; the earlier
  acceptance stays in history, but it is not a current pass.
- **`Removed` stays visible.** Keep its former number, strike it, and say which
  revision removed it. It is not complete and must not be silently deleted.
- **One current row.** The accent rail belongs to the execution pointer, not
  to the most recently changed row.
- **`Key` is explicit.** It is a user/agent reading mark and changes nothing
  about order, execution or acceptance. Do not infer importance from prose.
  Adding it needs a domain field on `LoopPlanStep`; it is not in the current
  model.
- **`Gates N` is derived.** Count later steps that depend on this one through
  explicit dependency edges. It is a graph fact, not a judgment. Under the
  serial-assumption policy, do not present it as a precise critical path.
- **Status uses icon + text + color.** Color alone must not distinguish
  `Accepted`, `Needs review` and `Removed`.
- **Phase state stays in the status band.** `Stopping`, `Execution state
  unknown`, `Paused` and `Abandoned` are task-level states; do not turn them
  into step rows.
- **HTML stays read-only.** Accept, Redo, Report, Dependencies, Restore and
  any code rollback stay native. The page must keep the exact statement that
  the code was not rolled back.

The focused example assumes the plan has explicit dependencies: step 2 gates
step 4, step 3 is independent, and step 5 was removed in v2. It is a design
example, not a new fixture.


## Mapping to the current text model

The plan-state page is not a new source of truth; it maps to the existing loop
projection:

| Reading label | Existing source |
| --- | --- |
| Accepted | `LoopStepProjection.accepted` / kept-step acceptance |
| Checks passed | `LoopStepProjection.checksPassed`; not accepted |
| Current | `LoopStepRow.isPointer` |
| Needs review | `LoopStepProjection.issueReported` |
| Blocked by dependency | `LoopStepProjection.dependencyReview` |
| Recheck pending | `LoopStepProjection.recheckPending` / `recheck` |
| Failed | task failure or failed check; keep the reason |
| Removed | `LoopStepRow.placed == false` or removed step |
| Not started | `notStarted` / `insertedNotStarted` |
| Added in this plan | `LoopPlanStep.Relation.inserted` |
| Historical plan | `selectedRevision != activeRevision` |
| Key | **not in the model**; add a versioned `isKey`/reason to `LoopPlanStep` |
| Gates N | derive from explicit `dependsOn`; do not infer under serial assumption |

Do not parse the current status strings to decide these states. The HTML
renderer should take a structured row model; otherwise a wording change in
`LoopStepProjection` would silently break the page.

The word `Completed` is reserved for `LoopPhase.completed` (the round ended).
A step is `Accepted`, not `Completed`; using both for different concepts would
make the plan lie about the task state.


## References used for v2

These are visual references, not copied templates. The palette, type sizes and
controls remain Mosaic's.

- **Linear Method** — editorial confidence, one accent, large display type and
  generous negative space. We kept the single accent and strong title, but not
  the marketing hero.
- **Fumadocs** — a bordered document sheet, quiet side rail, compact meta and
  clear card surfaces. This is the closest layout reference.
- **Nextra** — a readable content column with a right-side context rail; the
  status/meta row is quieter than the content.
- **Starlight** — a single strong headline and restrained color; only the
  hierarchy was borrowed, not the landing-page composition.
- **Vercel Geist / GitHub Primer** — monochrome technical surfaces, crisp
  borders and status/diff grammar.

The v2 change is structural: the previous full-bleed HTML page had a 680 px
column floating in a 1440 px tile. A centered sheet, a real title, a compact
status row and a right rail give the eye a frame and a place to land. The plan
became a timeline with numbered nodes; the reading step gets a chip.
