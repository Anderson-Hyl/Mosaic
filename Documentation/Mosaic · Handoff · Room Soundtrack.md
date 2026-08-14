# Handoff · Room soundtrack (MusicKit)

> **Session 2026-08-14 (chrome).** Tiny now-playing transport sits left of the
> room pill. Play/pause is a session toggle; the binding stays a Room
> property. Bind + play, persistence v6, poster, and Music.app playback
> shipped earlier today. Spike menu remains DEBUG.

**Branch:** `room-music`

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

How to try: Debug build (`./Scripts/run` or DerivedData `Mosaic.app`).
**Room Settings → Soundtrack**: search, pick, Save. A now-playing pill
appears top-right, left of the room name — play/pause there, or click the
title to reopen settings. First launch may ask Media & Apple Music and
Automation. Open Music once, sign in, accept the latest privacy policy if
`MusicSubscription.current` throws `privacyAcknowledgementRequired`. DEBUG
menu **Try Room Soundtrack…** still plays without saving.

---

## Do not re-do

| Item | Status |
| --- | --- |
| Product shape | **Settled.** Soundtrack is a **Room** property, like `backgroundStyle`. Not a `CanvasNodeKind`. Not a user-bound surface. |
| Portal (Debug) | **Done by owner.** App ID `com.stareraadaspace.mosaic.debug` has **App Services → MusicKit**. Team `J24ZKG6Q2X`. |
| Usage strings | **In tree.** `NSAppleMusicUsageDescription`, `NSAppleEventsUsageDescription` in `project.yml` / `Info.plist`. No `com.apple.developer.musickit` entitlement (that breaks Automatic signing). |
| Catalog search | **Works.** `MusicAuthorization` + `MusicCatalogSearchRequest` in Features. |
| In-app player | **Failed on this Mac.** `ApplicationMusicPlayer` → `MPMusicPlayerControllerErrorDomain` 6. Can crash or flash-quit Music.app. **Do not retry it** without new evidence. |
| Play path | **Works, background.** Open the catalog URL in Music.app without activating; one space to Music’s pid. Mosaic keeps key. |
| Durable binding | **Shipped.** `RoomSoundtrack` + `rooms.soundtrackRaw` (migration v6). `persistCanvas` does not touch the column. |
| Runtime session | **Shipped.** Only the open room plays. Chrome toggle / switch / lock / quit pauses. |
| Settings UI | **Shipped.** Search + pick + clear. Empty state is just the search field — no None/Clear row. Cancel leaves the stored binding. 48pt artwork thumb once a song is picked. |
| Canvas poster | **Shipped.** Viewport-locked layer under the grid. Hidden when maximized. |
| Chrome transport | **Shipped.** Top-right pill left of the room button. Hidden with no binding or when maximized. Title opens Room Settings; play/pause toggles the session. |

---

## Map

```text
MosaicCore/RoomSoundtrack.swift              ids, title, artist, url, artworkURL
MosaicPersistence/Records.swift              Room.soundtrackRaw
MosaicPersistence/Schema.swift               migration v6
MosaicPersistence/RoomStore.swift            RoomSnapshot.soundtrack
MosaicPersistence/RoomOutline.swift          outline + updateRoom(.set / .unchanged)
MosaicCanvas/RoomMusicSession.swift          MainActor session + user pause + RoomMusicPlaying
MosaicCanvas/InfiniteCanvasNSView.swift      soundtrackPoster layer (z = −1.5)
MosaicCanvas/SoundtrackTransportView.swift   chrome now-playing pill
MosaicFeatures/MusicAppPlayback.swift        silent open URL + one space
MosaicFeatures/MusicCatalogClient.swift      MusicKit search / resolve
MosaicFeatures/SoundtrackPosterLoader.swift  fetch + CI blur → CGImage-backed NSImage
MosaicFeatures/RoomSettingsViewController.swift
MosaicFeatures/AppFeature.swift              load / settings submit
Mosaic/MusicKitSpike.swift                   DEBUG-only; keep until chrome exists
```

MusicKit stays out of `MosaicCore` / `MosaicCanvas`. Models are ids and
strings; the player is a session.

---

## Play recipe (do not “improve” it back to AppleScript `play` / `search`)

1. Resolve `Song` with `MusicCatalogResourceRequest` (need `url`).
2. `NSWorkspace.open([songURL], withApplicationAt: Music.app)` with
   `activates = false`. If Music was not already running, also `hides = true`.
   Wait ~2.4s. Music must stay running.
3. Do **not** `activate` Music. If it steals key, `hide()` it and
   `NSApp.activate()`.
4. Post **one** space (`CGEvent` virtual key `0x31`) to Music’s pid.
5. Do not loop `play` / `play current track` / `search library`. Do not walk
   AX Play as a fallback (it can raise Music).

Why: the store page has its own preview transport. Scripted `play` does
not bind to that item; it clears the scrubber. Space on that page starts
the preview. Owner feedback: Music.app must stay out of the way — other
apps do not bring it forward. True in-process playback is
`ApplicationMusicPlayer`, which still fails on this Mac.

Pause with AppleScript `pause` only if Music is already running, then
yield key back to Mosaic. Product pause is: the chrome transport, leave
the room, lock, or quit — not sheet dismiss. Settings pick previews via
`onDraftChange`; Save persists. A new binding clears a user pause.

Music may still appear in the Dock as running. That is expected on this
path.

---

## Persistence

`RoomSoundtrack`: `kind` (song), catalog `id`, `title`, `artistName`,
`url`, optional `artworkURL` (template URL, not pixels). JSON TEXT column
`soundtrackRaw`, keys sorted. New migration **v6** — do not edit v1.

`RoomStore.updateRoom(..., soundtrack:)` takes `.unchanged` or `.set(…)`.
Agent/git-bind name+directory updates must stay `.unchanged`. Viewport
saves must not wipe the binding (`persistCanvas` fetches the room and
only writes viewport / background style).

---

## Poster

Atmosphere, not a spatial object.

- Layer **under** the grid (`backgroundLayer` z = −1), **above** the floor
  fill, `z = −1.5`. Opacity ~0.42.
- **Viewport-locked.** Do not put artwork in world coordinates.
- Features downloads `artworkURL`, blurs with `CIContext.createCGImage`
  (an `NSCIImageRep` NSImage often has no `cgImage`, so the layer stayed
  empty). Canvas takes `NSImage` / `CGImage` only — no MusicKit.
- Hide when a tile or workspace is maximized (same as the grid).
- Settings sheet shows a 48pt thumb so the bind is obvious before the
  floor paint lands.

---

## Other fix this session

`RainAmbiencePlayer` no longer uses `NSLock`. Control is `@MainActor`;
the audio render callback holds a handed-off `RenderSource` (realtime
threads cannot hop to an actor). Swift 6: prefer `async/await` and actor
isolation over `NSLock`.

---

## Still open

- `mosaic_set_room_soundtrack` (catalog id) if an agent needs it.
- Release App ID `com.stareraadaspace.mosaic` MusicKit checkbox.
- If background play is silent after a hide, the store page may not be
  Music’s key window — tune wait / hide, do not switch to scripted `play`.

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
