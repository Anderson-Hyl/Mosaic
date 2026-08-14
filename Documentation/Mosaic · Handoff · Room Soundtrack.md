# Handoff · Room soundtrack (MusicKit)

> **PR (2026-08-14).** Room Settings browses Apple Music in Albums / Songs
> / Mix, 10 items per page, cached in the sheet. A row is a draft. **Save**
> or **hover-play on a cover** binds the room and starts Music.app. Albums
> use `/v1/me/library/albums` (recently-added `limit=100` 400s).

**Branch:** `music`

**Read in order when resuming:** `Agents.md` → this file →
[`Mosaic · Decisions & Open Questions.md`](./Mosaic%20%C2%B7%20Decisions%20%26%20Open%20Questions.md)
→ [`Mosaic · Architecture & Data Model.md`](./Mosaic%20%C2%B7%20Architecture%20%26%20Data%20Model.md)
(persist intent, not the player).

Soundtrack is a **Room** property. Do not add `CanvasNodeKind.music`. Do
not fold this into `createBoundSurface`. Do not retry
`ApplicationMusicPlayer` on this Mac without new evidence.

How to try: Debug build (`./Scripts/run` or DerivedData `Mosaic.app`).
**Room Settings → Soundtrack**: Albums / Songs / Mix. Click a row to
draft, or hover a cover and click play to save immediately. **Save**
also persists and plays. Chrome pill is top-right, left of the room
name. First launch may ask Media & Apple Music and Automation. Open
Music once, sign in, accept the latest privacy policy if
`MusicSubscription.current` throws `privacyAcknowledgementRequired`.

---

## List loading notes

Reproduce from Room Settings after a Debug rebuild.

| Symptom to watch | Likely cause | Where to look |
| --- | --- | --- |
| Opening settings used to crash | `MusicLibraryRequest.sort(by:)` → `-[NSSortDescriptor keyPath]` abort in `MPModeliTunesLibraryRequestOperation` | **Do not** sort a `MusicLibraryRequest`. Lists use `MusicDataRequest`. |
| Albums request 400 / status error | Recently-added official page is **10**; `limit=100` + 4-page prefetch failed the whole browse | Albums are `/v1/me/library/albums?limit=10`. First-page retries drop `sort`, then `include`. |
| Switching Albums / Songs / Mix reloaded | Settings called `browse` on every segment change | `SoundtrackBrowseSession` keeps pages; empty search restores cache |
| One shot dumped 100 rows | `browsePageSize` / `browseMaxItems` = 100 | `browsePageSize` = 10; scroll near the end loads `next` |
| Songs empty | `/v1/me/library/songs?sort=dateAdded` may 400, ignore `sort`, or return library ids with no catalog | Decode errors surface in the status line; check HTTP body. Library ids still bind via `fallbackSoundtrack`. |
| Mix empty or all “playlists” | Mix **is** playlists (`personalMix` / Replay / name contains “Mix” or “Replay”). Playlists segment was removed because of that | `loadMixes()` tries recommendations, then library playlists with `onlyMixes` |
| Row has no artwork | Feed used `{w}x{h}` template but catalog include missing; or fetch failed | `RecentlyAddedFeed` fills `{w}` `{h}` `{c}` `{f}`; library artwork is enough without catalog include |
| Clicking a row plays / paints the floor | Old `onDraftChange` preview | Removed. Row click is draft. Hover play on the cover is Save. |
| Bind works, list id is `l.…` / `i.…` | No `include=catalog` on that page | `loadLibraryPage` adds `include=catalog`; id prefers catalog, then `playParams.catalogId`. Resolve falls back to a `music.apple.com/library/…` URL. |

Do **not** switch album/song play back to AppleScript `play` / `search`
while debugging lists. Play recipe is still: open Music URL, one space.

Useful filters:

```sh
swift test --package-path MosaicPackage --filter MusicCatalogClientTests
swift test --package-path MosaicPackage --filter setRoomSoundtrack
swift test --package-path MosaicPackage --filter roomSettingsSoundtrack
```

---

## Do not re-do

| Item | Status |
| --- | --- |
| Product shape | **Settled.** Room property, like `backgroundStyle`. |
| Portal (Debug) | App ID `com.stareraadaspace.mosaic.debug`, MusicKit, team `J24ZKG6Q2X`. |
| Usage strings | `NSAppleMusicUsageDescription`, `NSAppleEventsUsageDescription`. No `com.apple.developer.musickit` entitlement. |
| In-app player | **Failed on this Mac.** `ApplicationMusicPlayer` → `MPMusicPlayerControllerErrorDomain` 6. Do not retry. |
| Play path | Music.app, catalog URL, `activates = false`, one space to Music’s pid. |
| Persistence | `RoomSoundtrack` + `rooms.soundtrackRaw` (v6). `kind`: `song` / `album` / `playlist`. |
| Runtime session | Only the open room. Chrome / switch / lock / quit pauses. Save or cover play starts play; a row pick does not. |
| Settings chrome | `MosaicSegmentedControl`: Albums, Songs, Mix. Artwork in rows. Hover play on a cover saves and starts Music.app. Playlists segment removed. |
| Canvas poster | Viewport-locked, z = −1.5, hidden when maximized. |
| Chrome transport | Pill left of the room button. Hidden with no binding or when maximized. |
| MCP | `mosaic_list_soundtracks`, `mosaic_set_room_soundtrack` (`catalog_id` + `kind`). Overview / `read_canvas` report the binding. |

---

## How the list loads

```text
Room Settings authorized
  → catalog.browse(section, cursor)
      albums  → GET /v1/me/library/albums?limit=10&include=catalog&sort=dateAdded
                retry without sort, then without include, if the request 400s
      songs   → GET /v1/me/library/songs?limit=10&include=catalog&sort=dateAdded
                same retries
      mix     → MusicPersonalRecommendationsRequest
                playlists where kind is personalMix / replay
                or the name contains “mix” / “replay”; slice 10
                if empty, `/v1/me/library/playlists` with `onlyMixes`
  → RecentlyAddedFeed.decode (lossy JSON, not MusicLibraryRequest)
  → SoundtrackBrowseSession (per segment, in the settings sheet)
  → table + 32pt artwork
  → scroll near end → browse(section, next)
  → click row → catalog.resolvePick → draft only
  → hover play on cover → resolve + Save
  → Save → AppFeature.roomSettingsSubmitted → RoomStore.updateRoom(.set)
         → Root observes store.soundtrack → poster + transport + Music.app
```

`MusicCatalogClient.browse` is the live hook (`section` + optional `next`
cursor). Tests inject a fake client. `recentlyAdded` still exists for MCP
and pages `/v1/me/library/recently-added` at Apple’s size (10).

Search (`MusicCatalogSearchRequest`, limit 25) is filtered to the current
segment. Empty search restores the cached page; it does not refetch.

---

## Map

```text
MosaicCore/RoomSoundtrack.swift              kind song|album|playlist, ids, url, artworkURL
MosaicPersistence/Records.swift              Room.soundtrackRaw
MosaicPersistence/Schema.swift               migration v6
MosaicPersistence/RoomStore.swift            RoomSnapshot.soundtrack
MosaicPersistence/RoomOutline.swift          updateRoom(.set / .unchanged)
MosaicCanvas/RoomMusicSession.swift          session + user pause
MosaicCanvas/InfiniteCanvasNSView.swift      soundtrackPoster (z = −1.5)
MosaicCanvas/SoundtrackTransportView.swift   chrome pill
MosaicFeatures/MusicAppPlayback.swift        open URL, wait, space, then hide
MosaicFeatures/MusicCatalogClient.swift      browse / search / resolve / RecentlyAddedFeed
MosaicFeatures/SoundtrackPosterLoader.swift  blur poster + thumb cache
MosaicFeatures/RoomSettingsViewController.swift  segments, draft, cover hover-play = Save
MosaicFeatures/AppFeature.swift              roomSettingsSubmitted / roomSoundtrackSet
MosaicFeatures/Agent/MosaicAgentServer.swift mosaic_list_soundtracks / mosaic_set_room_soundtrack
```

MusicKit stays out of `MosaicCore` / `MosaicCanvas`.

---

## Play recipe (do not “improve” it back to AppleScript `play`)

Same as before for **songs**. **Albums and playlists** store the
container URL and open that URL the same way. Do not hide Music on
open. Wait, send space, then hide. Albums and playlists wait longer
than a song so the album page can become the key window. If it is
still silent, tune `MusicAppPlayTiming` only — do not jump to
scripted `play`.

A settings row pick is a draft. Cancel leaves the stored binding. Save
or hover-play on a cover is what calls `observe(store.soundtrack)`.

---

## Persistence

`RoomSoundtrack`: `kind`, catalog `id`, `title`, `artistName`, `url`,
optional `artworkURL` (template, not pixels). JSON TEXT `soundtrackRaw`,
keys sorted. Migration **v6** — do not edit v1.

`RoomStore.updateRoom(..., soundtrack:)` is `.unchanged` or `.set(…)`.
Name/directory agent updates stay `.unchanged`. `persistCanvas` must not
touch the column.

---

## Still open

- Release App ID `com.stareraadaspace.mosaic` MusicKit checkbox on the
  developer portal (Debug is already ticked). Not an entitlement; not
  something this repo can flip.
- Album-page space-to-play on a cold Music.app launch still needs a
  sit-down in a Debug build if a specific album stays silent. Tune
  `MusicAppPlayTiming` only.

---

## Non-goals (still)

- `CanvasNodeKind.music` / Now Playing tile
- Spotify, local files, lyrics
- `SystemMusicPlayer` (unavailable on macOS)
- Retrying `ApplicationMusicPlayer` without new evidence
- `MusicLibraryRequest.sort(by:)` (crashes this OS)
- A fourth Playlists segment (Mix already is those playlists)
- Folding this into User-bound Surfaces
- Writing playhead or artwork pixels into SQLite
