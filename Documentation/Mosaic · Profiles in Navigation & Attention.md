# Profiles in Navigation & Attention

2026-09-14 · Extension of [Tile Profile MVP](./Mosaic%20%C2%B7%20Agent%20Identity%20MVP.md).

## Product intent

Profile 回答「是谁」，tile 标题回答「在做什么」，状态回答「现在是否需要我」。
同一个 profile 可以同时出现在多个 tile 上，所以导航仍按 tile ID 工作，
不能把同一身份的几个会话合并成一个入口。

The basic profiles and picker are committed as `4af19d6`. This next slice
brings the same identity into the places people use to find and switch tiles.

## This slice

| Surface | Presentation | Interaction |
| --- | --- | --- |
| Minimap | Profile-colored tile footprints. A 16 pt robot on a 20 pt plate only when the footprint is at least 24 × 24 pt. | Hover for profile + tile title; click a profile mark to center its tile. Scrubbing remains continuous. |
| Waiting pill | Amber status dot, next waiter's 20 pt portrait and bounded name, total waiting count, existing key hint. | Same oldest-waiting queue and cross-room jump. Tooltip/accessibility identify the next tile and room. |
| Jump palette, ⌘K | Replace the kind glyph with a 22 pt portrait, retain title/context, state and shortcut. | Search both profile name and original tile title. Distinct tiles remain distinct results. |
| Focus switch, ⌥Tab | 28 pt portrait in the existing card, profile + tile title, separate state dot. | Preserve the existing preview, commit and cancel behavior. |

### Minimap density

It is a map first. Tiny footprints remain colored geometry; drawing a face at
4–8 pt would add noise without recognizable identity. Face plates do not overlap
each other or workspace hub markers; the selected tile wins an overlap and
there are at most 12 portraits. Folded members remain hidden unless revealed.
Workspace hubs retain their circular shape, existing colors and click priority.
Profile marks retain tile geometry and do not introduce another class of hubs.

The viewport outline and selected border keep their existing meanings. A profile
color never means waiting, running or failure. No pulsing or facial emotion is
inferred from terminal output. Hover text provides a name where the map has no
room for a readable portrait. Map navigation moves the camera without consuming
a waiting signal or adding an entry to the focus history.

### Waiting clarity

The pill shows one identity: the tile its next click will reach. It does not
show an unordered avatar pile that could imply a different target. Its count
always includes every waiting tile, including unprofiled tiles and tiles in
other rooms. When the next tile has no profile, the original count-only layout
is retained. Long names truncate independently of the count and key hint.

The existing explicit waiting signals and runtime-only lifetime are unchanged.
Persisted profile snapshots are used for cross-room labels and portraits; no
attention state is written to the database or canvas undo history.

## Other useful candidates

1. **Workspace member lists:** reuse small portraits in individual tile rows,
   while keeping the hub itself a project identity. Useful when many workers
   share one project; avoid adding a ring of tiny faces around every hub.
2. **Inspector:** show a compact profile summary with a direct edit entry.
   This could explain which instructions will apply on the next start without
   crowding ordinary tile chrome.
3. **Creation shortcuts:** recently used profiles next to agent choices, once
   actual reuse patterns are clear. Keep provider, directory and session choices
   explicit instead of making the face silently choose them.

Room/sidebar badge walls, per-profile waiting counts, automatic personality
expressions and global live role updates are outside this slice. They would
either mix identity with status or add another navigation hierarchy.

## Verification

Focused checks cover sparse/dense and overlapping minimap marks, selected and
folded members, click versus scrub targets, waiting count and accessibility,
cross-room profile lookup (including legacy snapshots), profile/title search,
and unchanged jump destinations. AppKit renders exercise light and dark
appearances, waiting pills, focus-switch cards and the actual jump palette.

Validation on 2026-09-14: 114 tests in 30 related suites passed; the Mosaic
Debug Xcode build succeeded. Native AppKit previews were inspected in light
and dark appearances, including a dense minimap and profile-name search.

Optional previews: set `MOSAIC_PROFILE_PREVIEW_DIR` when running the
`ProfileNavigation` and `ProfileDiscovery` tests.
