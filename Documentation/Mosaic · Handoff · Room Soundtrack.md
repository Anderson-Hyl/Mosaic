# Handoff · Room soundtrack (MusicKit)

> **Session 2026-08-14.** Spike only. Search + play in Music.app works.
> Binding, persistence, and the canvas poster are **not** started.

**Branch:** `room-music`  
**Tip:** `8dd5cb7` Spike room soundtrack search and play through Music.app

**Read in order when resuming:** `Agents.md` → this file →
[`Mosaic · Decisions & Open Questions.md`](./Mosaic%20%C2%B7%20Decisions%20%26%20Open%20Questions.md)
→ [`Mosaic · Architecture & Data Model.md`](./Mosaic%20%C2%B7%20Architecture%20%26%20Data%20Model.md)
(persist intent, not the player).

The product instinct is also in
`/Users/anderson/Developer/Mosaic/Documentation/Mosaic · User-bound Surfaces.md`
(not copied into this worktree). That design **defers** MusicKit as a
non-goal of the web/window bind MVP. Room soundtrack is a **separate**
room-attribute line. Do not fold it into `createBoundSurface` or add a
`music` kind.

---

## Do not re-do

| Item | Status |
| --- | --- |
| Product shape | **Settled.** Soundtrack is a **Room** property, like `backgroundStyle`. Not a `CanvasNodeKind`. Not a user-bound surface. |
| Portal (Debug) | **Done by owner.** App ID `com.stareraadaspace.mosaic.debug` has **App Services → MusicKit**. Team `J24ZKG6Q2X`. |
| Usage strings | **In tree.** `NSAppleMusicUsageDescription`, `NSAppleEventsUsageDescription` in `project.yml` / `Info.plist`. No `com.apple.developer.musickit` entitlement (that breaks Automatic signing). |
| Catalog search | **Works.** `MusicAuthorization` + `MusicCatalogSearchRequest`. |
| In-app player | **Failed on this Mac.** `ApplicationMusicPlayer` → `MPMusicPlayerControllerErrorDomain` 6. Can crash or flash-quit Music.app. **Do not retry it** without new evidence. |
| Play path | **Works.** Open the song’s catalog URL in Music.app, wait for the store page, send **one** space to Music. |

How to run the spike: Debug build (`./Scripts/run` or the DerivedData `Mosaic.app`). Menu **Mosaic Debug ▸ Try Room Soundtrack…**. First launch may ask Media & Apple Music, Automation (control Music), and Accessibility (click Play). Open Music once, sign in, accept the latest privacy policy if `MusicSubscription.current` throws `privacyAcknowledgementRequired`.

---

## Spike map

```text
Mosaic/MusicKitSpike.swift          DEBUG-only sheet + Music.app play
Mosaic/MosaicApplication.swift      menu item (DEBUG)
Mosaic/MosaicApplicationDelegate.swift  tryRoomSoundtrack(_:)
project.yml / Mosaic/Info.plist     usage descriptions
```

`MosaicPackage` is untouched. MusicKit must stay out of `MosaicCore` /
`MosaicCanvas`. Models are ids and strings; the player is a session.

**Play recipe that actually starts audio** (do not “improve” it back to
AppleScript `play` / `search`):

1. Resolve `Song` with `MusicCatalogResourceRequest` (need `url`).
2. `NSWorkspace.open([songURL], withApplicationAt: Music.app)` with
   `activates = true`. Wait ~2.4s. Music must stay running.
3. Activate Music. Post **one** space (`CGEvent` virtual key `0x31`) to
   Music’s pid. Optionally one AX press on a Play button.
4. Read `player state` only. Do not loop `play` / `play current track` /
   `search library`.

Why: the store page has its own preview transport. Scripted `play` does
not bind to that item; it clears the scrubber. The owner screenshot was
an empty Music bar (Apple glyph, play triangle, no track) after that
loop. Space on the frontmost store page starts the preview for real.

On sheet close the spike **pauses** Music. Product code should pause
when leaving the room, not whenever a sheet dismisses.

---

## Next session (product, in this order)

Do **not** start the canvas poster until bind + play is a room setting.

### 1. Durable binding

New value type in `MosaicCore`, e.g. `RoomSoundtrack`:

- `kind`: song (album / playlist later)
- `id`: `MusicItemID.rawValue`
- `title`, `artistName`
- `url` (Music.app open target)
- optional `artworkURL` template — **not** pixels

Persist on `Room` as one TEXT column (`soundtrackRaw` JSON) via a **new**
migration v6. Do not edit v1. Follow window-stream: intent in the
database, handles in a runtime session.

`RoomSnapshot` / `RoomStore.load` / room settings submit must carry it.
Viewport persist path should not wipe it.

### 2. Runtime session

`RoomMusicSession` (name as you like) next to `RainAmbiencePlayer` /
`WindowStreamSessionStore`:

- Only the **open** room plays.
- Switch room / quit / Lock Mosaic → pause Music.
- Reuse the spike’s open-URL + one space. Keep MusicKit search in
  Features (or a small client), not in Canvas.
- Protocol + fake for tests. CI cannot hit the catalog.

Rain / white-noise tiles may mix. Do not auto-stop them in v1.

### 3. Human bind UI

Room settings sheet (or a small sibling sheet): search + pick + clear.
Cancel = binding unchanged. No new tile. No **Bind** submenu.

Agent/MCP can wait. If added later: `mosaic_set_room_soundtrack` with
catalog id, not a generic bind tool.

### 4. Canvas poster (after 1–3)

Atmosphere, not a spatial object.

- New layer **under** the grid, **above** the floor fill, in
  `InfiniteCanvasNSView` (`backgroundLayer` is z = −1 today).
- **Viewport-locked.** Do not put artwork in world coordinates (infinite
  canvas: pan away and it vanishes, or it fights workspaces).
- Very faint: aspect-fill, heavy blur, low opacity, no title/progress
  on the floor. Hide when a tile/workspace is maximized (same as grid).
- Transport lives in chrome (tiny now-playing), not on the canvas.
- Canvas takes an `NSImage` (or nil). It must not import MusicKit.

---

## Non-goals (still)

- `CanvasNodeKind.music` / Now Playing tile
- Spotify, local arbitrary files, lyrics
- `SystemMusicPlayer` (unavailable on macOS)
- Retrying `ApplicationMusicPlayer` without a new OS / new evidence
- Plugin SDK, recipe engine expansion
- Folding this into User-bound Surfaces PR1/PR2
- Writing playhead or artwork pixels into SQLite

---

## Portal leftover

Release bundle `com.stareraadaspace.mosaic` may still lack an App ID /
MusicKit checkbox. Debug is enough until a Release install needs
soundtrack. Same team; App Services → MusicKit; no JWT, no Media
Identifier.

---

## Suggested first commit in the next session

`RoomSoundtrack` + v6 column + load/save on room open/settings. Spike
menu can stay DEBUG until the settings sheet replaces it.
