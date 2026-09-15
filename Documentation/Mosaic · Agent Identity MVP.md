# Mosaic · Agent Identity MVP

Status: expanded to tile profiles for local trial, 2026-09-14.

## What we are trying

在同一个目录运行两个 Claude，一个实现功能，一个审查代码。用户先选身份，
Mosaic 为身份保存一张机器人脸。目录与 CLI 不决定身份，头像也不决定会话记忆。

```text
Project directory
  ├─ Tile A → Claude conversation A → Builder profile → robot A
  └─ Tile B → Claude conversation B → Reviewer profile → robot B
```

Profile = stable UUID + name + instructions + avatar seed + face style + color. A tile keeps a
snapshot of the selected profile, alongside its own tool/session binding.
Reusing a profile creates a new conversation; resuming a tile resumes that
tile's conversation. Names, folders, PIDs and session IDs never generate a
profile's seed. Changing the face does not change the profile ID.

## Current interaction

Every tile kind supports a profile. Open its **settings gear → Profile…**;
Files and Git put the same button in their Tile settings card. For a Text tile,
select it to reveal the gear. Choose a saved profile or create one, choose a
face and color, then **Apply profile**. **Remove from this tile** detaches it
without deleting the saved profile.

The title chrome and overview show the face and profile name. The underlying
tile title, note text, URL, folder settings, and provider/session stay intact.
Text tiles gain a compact identity row and continue to fit their body height.
Assignment and removal support canvas undo/redo; cancelling discards the draft.

Six face styles are available: Classic, Visor, Cyclops, Cat, Satellite and Arcade.
Choose Blue, Teal, Orange, Green, Pink or Red from Mosaic's existing workspace
palette. The color is required — there is no Theme option — and the swatch strip
is the same `AccentSwatchButton` the workspace inspector uses, so both surfaces
stay in step. Profiles saved before that (with a null color) decode to Blue.

### The picker is one act of choosing (2026-09-15)

The sheet follows `Design/Redesign/agent-identity-picker.html`: a profile's four
variables — seed, family, color, name — are asked for in the order they are
actually decided, and the six families are always drawn at the same seed.

- **Identity pills in the header.** Saved identities are capsules beside the
  sheet title: each is its own face in a 22 pt well plus its name, and `New`
  (`+`) is last. They share the header so the first question — reuse a face or
  start one — is answered before the form. The current identity is *raised*
  (`controlSurface`), not labelled, while a pill that can still be chosen keeps
  its outline.
- **The seed leads the form.** `seed://` and its value share one box with
  **Shuffle** (`AgentSeedField`): the seed is the face's only input, so it is
  editable and mono, and the button that regenerates it sits inside the same
  control. Typing a seed draws that face; shuffle rewrites only the seed, keeping
  family, color and profile id. New seeds read as `word-NNN`
  (`AgentProfile.randomSeed()`); the shape is free because the artwork only
  hashes the string, and old UUID seeds keep working unchanged.
- **Six families across, at one seed.** `AgentFaceCard` is now a family column:
  a square well, the family name and the silhouette in one line
  (`RobotFaceStyle.blurb`). The **well is the control** — border, hover and the
  app's one selection wash live on the plate under the face
  (`MosaicSelectionChrome`) — so choosing an outline is recognizing a character
  rather than comparing small cards. The chosen family's well *is* the draft's
  preview; there is no second hero portrait to keep in step.
- **What the seed varies.** One dim line beside `FAMILY` names the feature
  counts (`RobotAvatarTraits.shellCount` and friends), so the numbers live with
  the model that owns them.
- **One commit bar.** The name field, the `COLOR` heading and its swatches share
  the sheet's footer (`setFooterAccessory`), on the same plate as Cancel and the
  sheet's only solid button. The strip is the `AccentSwatchButton` the workspace
  inspector uses, at its published 32 pt pitch, so both surfaces stay in step.
- Working instructions remain a plain disclosure row (`chevron.right` →
  `chevron.down`), left-aligned at its own width: it must not become a
  full-width bar with a centered label.

The panel is 780 pt wide — six family columns and one commit row. Its form
scrolls only when the window cannot give it the height it wants, so a short
window degrades instead of clipping.

`AgentFaceCard` and `AgentIdentityPill` handle their own `mouseDown`/`mouseUp`
instead of letting `NSButtonCell` track the mouse. The cell's tracking loop
blocks in `nextEventMatchingMask` until a mouse up arrives, which deadlocks
anything that sends a synthetic click — a test host hung for 14 hours on exactly
that before it was found. `MosaicButton` follows the same rule.

A pill or a well paints its plate as a `CGColor`, so both re-resolve it in
`viewDidChangeEffectiveAppearance`; a snapshotted plate would otherwise keep the
appearance the sheet was built in.

### Where the face is the content (2026-09-15)

The sheet header carries the draft's own robot in a 32 pt well, the tile title
chrome carries the tile's, and the picker's pills and lineup are nothing *but*
faces: where a profile **is** the subject, its robot is the content.

A menu row is not the subject — it is one command among commands. The context
menu's `Profile…` row and the tile-settings card's button therefore draw
`face.dashed`, the nearest glyph to what a profile actually is here: a blocky
robot face, not a human avatar. An 18 pt robot among 13 pt glyphs read as a
smudge in the corner. A tile with no profile still draws the neutral grey
placeholder wherever the face is the content, which means "no face yet" rather
than "a profile you forgot".

`AgentAvatarView.mark` paints into a bitmap of device pixels while the recipe is
authored in points, so the CTM must carry the backing scale — without it the
whole mark lands in the top-left quarter of its own image. The 32 pt header
plate is what made that visible.

### Working instructions are optional (2026-09-14)

Picking a face is the everyday flow, so working instructions start folded behind
**▸ Working instructions (optional)** on Claude tiles. They remain a preset that
is passed to Claude with `--append-system-prompt`; the fold keeps the text while
it is collapsed, so applying a profile never silently drops what was written.

A face cannot express what a tile is *for*. The profile **name** carries that,
and it is already shown on the tile ("Builder · title"). Do not try to encode a
role in the artwork.

### Layered artwork (2026-09-14)

All profiles use the layered robot recipe. All six families combine seed-driven
eyes, mouths, shell details and appropriate antennas/accessories. The identity
tint supplies a shaded shell, highlight, recessed screen and bright lenses.
Picker, chrome, navigation and waiting share this renderer.

The art is drawn on a pixel grid, so a unit must be a whole number of **device**
pixels and the grid is centered on one. Two tiers keep that true at every size:

| Tier | Units | Used when | Reads as |
| ---- | ----- | --------- | -------- |
| Fine | 24 | the box holds ≥ 2 device px per unit | full face with panel details at ≥ 3 px per unit |
| Coarse | 12 | anything smaller (the 20 pt waiting pill, the 22 pt chrome avatar on a 2x display, every size on a 1x display) | bold silhouette, no fine panel work |

The coarse tier exists for the same reason the reference set switches to an 8x8
grid at 32 px: below two device pixels a 24 unit recipe cannot survive. It has
fewer pixels to differ in, so seeded faces collide slightly more often there
(52–53 distinct of 64 seeds at 16–32 px, against 56+ on the fine tier).

The scale comes from the view that draws (`AgentAvatarView.scale(of:)`), never
from the graphics context: inside a layer-backed view the CTM stays identity
while `layer.contentsScale` carries the backing scale. A direct
`AgentAvatarView.draw(profile:theme:in:)` call must pass `scale` itself.
Fractional units are what smeared the old 22 pt chrome avatar and 44 pt face
previews — 44 pt on a 2x display is 3.67 px per unit.

Existing profiles immediately use the same artwork, retaining their saved seed,
ID, name, instructions, family and color. The earlier `avatarRecipe` field is
ignored on decode; there is no upgrade button or old renderer. **Apply profile**
saves edits to the tile's draft, and Cancel discards those edits.

Clicks on portraits, labels or empty space inside the picker leave it open.
Only clicks outside the panel dismiss through the backdrop; Cancel, Escape and
the close button remain explicit dismissal controls. The shared sheet host
checks the event's window location so unhandled child clicks cannot dismiss it.

The seed remains a saved, independently generated value. Adding a folder and
tile name would not create additional visual combinations; the generator now
provides those. Same-name identities get distinct seeds, reusing a profile
keeps its face, and renaming or moving a tile never silently changes it.

Visual inspiration: [Agent Avatar Laboratory](https://botbin.io/2fu56d).
Mosaic uses its own AppKit artwork and its existing identity color palette;
the reference's JavaScript and image assets are not bundled.

For notes, browsers, files, terminals, and other non-Claude tiles the profile
is a visual identity. Instructions are shown and applied only for managed Claude
tiles. Manually starting Claude inside a shell is not intercepted; assigning a
profile never injects text into a running shell or model conversation.

Claude creation still offers the picker before a conversation is started:

1. Choose Claude from the existing canvas menu or New Item picker.
2. Choose Builder, Reviewer, or New identity. Existing saved identities are
   reusable across rooms and directories.
3. Preview the generated robot, edit the name and working instructions, or
   press Shuffle for another face. Cancel discards the draft.
4. Add Claude saves the identity and creates an agent tile, with its name,
   robot and Claude label. Focus/launch remains on the existing terminal path.
5. Repeat in the same directory with another identity. Both sessions use
   distinct conversation IDs and different working instructions.

Builder and Reviewer are editable starting examples. Reviewer instructions
ask it to inspect and report without editing by default; these are behavioral
instructions, not a security sandbox. Existing CLI permissions remain intact.

## Persistence and startup

- The reusable catalog is JSON in `appSettings.agentProfilesRaw` (additive v12
  migration). No process state, prompt output or image bytes are stored there.
- Each tile stores its own snapshot in `tiles.profileRaw` (additive v13 migration),
  separately from its contents. Legacy agent content JSON containing `profile`
  is still readable; explicitly editing that tile moves its snapshot to the
  new field without changing its provider/session binding.
- Updating the catalog and applying a profile changes only the selected tile.
  Other tiles retain their snapshots. Appearance changes immediately; Claude
  instructions take effect on its next start/resume. A live process is reused.
- Cloning an identity tile keeps its profile but drops the session binding.
- Claude starts with its tile UUID via `--session-id`; restoration uses
  `--resume`. Profile instructions are passed using `--append-system-prompt`
  on both paths, as one safely shell-quoted argument. Bash/zsh ANSI-C quoting
  escapes control characters; bounded continuation lines avoid the PTY's
  canonical input limit for longer instructions (the picker accepts up to 8 KB).
- Session discovery must preserve the profile snapshot when updating the
  provider/session/directory fields.
- Avatars use a shared local vector/pixel recipe and a fixed UTF-8 hash,
  never Swift's process-randomized `Hasher`. Rendering is offline, with no
  image service, library or network dependency. Identity stays the same across
  light/dark appearance; foreground/background use Mosaic theme tokens.

Claude flags verified in the installed CLI help and the
[official CLI reference](https://code.claude.com/docs/en/cli-reference).
The implementation appends instructions to the normal system prompt rather
than replacing the tool's defaults.

## Deliberately deferred

- Codex/Grok role adapters; their existing creation flow is retained.
- Applying role instructions to an already-running manually launched shell.
- Global live profile editing, deleting profiles, automatic delegation,
  shared memories, profile-owned tools or model selection.
- Animated thinking/working expressions. Existing attention signals continue
  to mean what they mean today; no inferred thought state.

## Acceptance and trial

- Create Builder and Reviewer in the same folder: distinct faces, session IDs
  and startup instructions.
- Select a saved identity again: same face and profile ID, new conversation.
- Restart the app and resume a tile: same profile/face, same bound conversation.
- Rename a profile or change instructions: face stays fixed. Shuffle
  generates a new seed with the current artwork while retaining the identity
  and instructions. Cancel makes no persistent change.
- Duplicate a tile: same profile, fresh session.
- Assign and remove profiles on all tile kinds, then undo/redo and reload:
  preserve the body/title, role appearance, and provider/session binding.
- Decode old profiles without style/color fields: keep Classic and Blue.
- Decode saved profiles with or without the earlier recipe field: use current
  artwork and preserve the identity fields and seed.
- Session discovery never strips the profile. Legacy unprofiled tiles still
  launch as before.
- Names/instructions containing quotes, dollar signs, backticks or newlines
  remain data and cannot execute as shell syntax.
- Verify persistence migration and backward decoding, then build the app and
  inspect the actual picker and terminal title chrome.

Trial questions: Can you identify the two roles at a glance? Does selecting a
role before starting feel useful? Do you expect one profile to represent one
worker or several simultaneous workers? These answers determine the next step.

## Local validation

- Picker simplification and click handling: 58 tests across 11 suites passed.
  Old recipe values render identically to current profiles with the same seed;
  avatar/panel-padding clicks stay open, backdrop clicks cancel, and forwarded
  clicks in an offset sheet use correct window coordinates. The native picker
  preview shows no upgrade button. Signed Xcode Debug build succeeded.
- Initial layered artwork: 33 tests across 8 suites passed, including all-tile profile
  persistence/undo, old-recipe decoding, explicit artwork updates and cancellation.
  Each of the six families produced at least 56 distinct images from 64 seeds
  at both 16 and 32 pt. Saved/renamed profiles rendered identically after decoding.
  The signed Xcode Debug build succeeded. Native light/dark contact sheets,
  old/new pickers, minimap and waiting/HUD previews were visually inspected.
  Set `MOSAIC_AVATAR_PREVIEW_DIR` for the `RobotAvatarTests` contact sheets.
- All-tile expansion: 523 tests across 111 suites passed, covering profile
  assignment/removal and undo/redo for all 15 kinds, migration from v12 and
  reopening, legacy decoding, session discovery, room moves and tile input.
  A further 5 picker checks passed after moving its render fixture into a real
  AppKit window; all six face names and seven color options remain visible.
- Swift package build and signed Xcode Debug app build.
- Focused identity/session/menu/tile/persistence tests, including upgrading a
  v11 database and reopening it, reuse vs clone, and modal cancellation.
- Real zsh PTY with a local Claude stub: quotes, command-substitution syntax,
  newlines, tabs/control characters, and a 7,500-byte instruction all arrive as
  a single literal argument. No model is called by these tests.
- Native picker and title/overview render checks; optional PNGs are emitted
  under `.build/agent-identity-preview` when `MOSAIC_IDENTITY_PREVIEW_DIR` is set.
- Initial MVP focused run: 55 tests passed. In the running Debug app, the Claude menu
  opened the picker; Add Claude saved Builder and launched Claude successfully
  in the `Agent Identity Trial` room. The CLI reached its input prompt with the
  tile UUID as its conversation ID. No work prompt was submitted to that agent.
- Picker redesign (2026-09-15): the sheet follows
  `Design/Redesign/agent-identity-picker.html` — identity pills in the header,
  an editable seed sharing one box with Shuffle, six families in one lineup, and
  a footer commit bar (name, color, Cancel, primary). The picker, sheet, avatar
  and profile-mark suites pass (39 tests in 6 suites), including typing a seed
  and rendering the sheet in both appearances; PNGs land in
  `.build/identity-preview` when `MOSAIC_IDENTITY_PREVIEW_DIR` is set. The full
  package run (1512 tests, 200 suites) failed only in the suites that need a real
  PTY, a control socket or a focused window, and the identical failing set
  reproduces on the parent commit in this environment. Signed Xcode Debug app
  build succeeded.

To try: open `.build/IdentityDerivedData/Build/Products/Debug/Mosaic.app`,
choose Claude from the canvas menu, then choose an identity and Add Claude.
Repeat with a different identity in the same room/project directory.
For an existing tile, open its gear and choose **Profile…**. If Debug Mosaic
is already running, restart it after finishing any terminal work to load the
new build. The implementation did not terminate the existing trial sessions.
