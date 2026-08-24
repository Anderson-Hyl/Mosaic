# Handoff · Room soundtrack (MusicKit)

> **PR (2026-08-17).** Soundtrack is an app property. Playback is
> in-process `ApplicationMusicPlayer` (queue + `play()`, then
> `playbackRate = 1` if it returns paused). The chrome pill opens a
> dedicated picker; a cover click binds Mosaic and starts the player.

**Branch:** `music-redesign`

**Read in order when resuming:** `Agents.md` → this file →
[`Mosaic · Decisions & Open Questions.md`](./Mosaic%20%C2%B7%20Decisions%20%26%20Open%20Questions.md)
→ [`Mosaic · Architecture & Data Model.md`](./Mosaic%20%C2%B7%20Architecture%20%26%20Data%20Model.md)
(persist intent, not the player).

Soundtrack is an **app** property. Do not add `CanvasNodeKind.music`. Do
not fold this into `createBoundSurface`. Playback is in-process
`ApplicationMusicPlayer`; do not bring Music.app forward.

How to try: Debug build (`./Scripts/run` or DerivedData `Mosaic.app`).
Chrome pill (always visible, left of the room name) opens **Soundtrack**.
The pill uses the Apple Music mark; a bound song fills that same mark
with artwork. Playing audio puts equalizer bars on that mark. Hover a
bound pill to expand the now-playing card.
Albums / Songs / Mix. Click a cover — or hover the
bottom-right ringed play — to bind Mosaic and start playback. Maximize
the sheet to see more covers. **Done** dismisses. Switching rooms
does not change the song. First launch may ask Media & Apple Music.
Sign in and accept the latest privacy policy if
`MusicSubscription.current` throws `privacyAcknowledgementRequired`.

---

## List loading notes

Reproduce from the chrome soundtrack pill after a Debug rebuild.

| Symptom to watch | Likely cause | Where to look |
| --- | --- | --- |
| Opening settings used to crash | `MusicLibraryRequest.sort(by:)` → `-[NSSortDescriptor keyPath]` abort in `MPModeliTunesLibraryRequestOperation` | **Do not** sort a `MusicLibraryRequest`. Lists use `MusicDataRequest`. |
| Albums request 400 / status error | Recently-added official page is **10**; `limit=100` + 4-page prefetch failed the whole browse | Albums are `/v1/me/library/albums?limit=10`. First-page retries drop `sort`, then `include`. |
| Switching Albums / Songs / Mix reloaded | Settings called `browse` on every segment change | `SoundtrackBrowseSession` keeps pages; empty search restores cache |
| One shot dumped 100 rows | `browsePageSize` / `browseMaxItems` = 100 | `browsePageSize` = 10; scroll near the end loads `next` |
| Songs empty | `/v1/me/library/songs?sort=dateAdded` may 400, ignore `sort`, or return library ids with no catalog | Decode errors surface in the status line; check HTTP body. Library ids still bind via `fallbackSoundtrack`. |
| Mix empty or all “playlists” | Mix **is** playlists (`personalMix` / Replay / name contains “Mix” or “Replay”). Playlists segment was removed because of that | `loadMixes()` tries recommendations, then library playlists with `onlyMixes` |
| Row has no artwork | Feed used `{w}x{h}` template but catalog include missing; or fetch failed | `RecentlyAddedFeed` fills `{w}` `{h}` `{c}` `{f}`; library artwork is enough without catalog include |
| Clicking a cover plays / paints the floor | Intended. A pick binds Mosaic and starts playback | Cover hover-play is the same bind. Done only dismisses. |
| Mix / `pl.pm-` playlist binds but chrome says Couldn't play | `Queue(for: [playlist])` and playlist-track `Song` values throw `MPMusicPlayerControllerErrorDomain` 6. Assigning `Queue(for: [catalogSong])` can also leave the previous entry or an empty queue. | Primary queue is `Queue(playlist:startingAt: entry)`. Wait for that entry, not any leftover track. Catalog-song queue and a single-song retry are fallbacks. `stop()` before replacing the queue. Check `/tmp/mosaic-soundtrack.log` for `queue after enqueue` / `playlist queued via entries`. |
| Bind works, list id is `l.…` / `i.…` | No `include=catalog` on that page | `loadLibraryPage` adds `include=catalog`; id prefers catalog, then `playParams.catalogId`. Resolve falls back to a `music.apple.com/library/…` URL. |

Do **not** switch album/song play back to AppleScript `play` / `search`
or Music.app space-to-play while debugging lists.

Useful filters:

```sh
swift test --package-path MosaicPackage --filter MusicCatalogClientTests
swift test --package-path MosaicPackage --filter SoundtrackPickerTests
swift test --package-path MosaicPackage --filter MosaicSegmentedControlTests
swift test --package-path MosaicPackage --filter setSoundtrack
swift test --package-path MosaicPackage --filter soundtrackSetPersists
```

---

## Do not re-do

| Item | Status |
| --- | --- |
| Product shape | **Settled.** App property. Chrome pill, not Room Settings. |
| Portal (Debug) | App ID `com.stareraadaspace.mosaic.debug`, MusicKit, team `J24ZKG6Q2X`. |
| Usage strings | `NSAppleMusicUsageDescription`, `NSAppleEventsUsageDescription`. No `com.apple.developer.musickit` entitlement. |
| In-app player | **Works on this Mac.** `ApplicationMusicPlayer` loads the item, `play()`, then `playbackRate = 1` if status is paused / rate is 0. |
| Play path | MusicKit queue in-process. Do not activate Music.app. Do not AX-click Play. `SystemMusicPlayer` is unavailable on macOS. |
| Persistence | `RoomSoundtrack` + `appSettings.soundtrackRaw` (v7). `rooms.soundtrackRaw` dropped. `kind`: `song` / `album` / `playlist`. |
| Runtime session | App-wide. Room switch does not change the song. Chrome / lock / quit pauses. A row pick or cover play binds and starts play. |
| Settings chrome | Dedicated Soundtrack sheet from the chrome pill. Controls use the app accent (`MosaicBrand.tint`). Brand red (`MosaicBrand.appleMusicTint` `#EA4359`) is only the header note and the hero play badge — do not `replacingTint` the whole sheet. Full width is only for bands (now-playing bar, cover grid, footer). Compact hero is a 480pt card (art 72); maximized is a 60pt full-width bar (art 40, Clear on the right rail). Toolbar is Finder-style: segments hug left (≤160pt each), search is a fixed 380pt field on the right. Maximized content/footer inset is 28. Loading uses skeleton covers plus a centered pill, not a bare spinner. Cover hover play is a `#474746` circle with a centered white triangle. Album/mix track hover is owned by the page: scroll syncs from the mouse location so only one row shows play. Clicking the dimmed area outside any Mosaic sheet dismisses it. Playlists segment removed. |
| Canvas poster | Viewport-locked, z = −1.5, hidden when maximized. |
| Chrome transport | Pill left of the room button. Always visible except when maximized. Empty state is the Apple Music mark plus Soundtrack. A bound song keeps that mark shape and fills it with artwork. While audio is loading or playing, the mark shows equalizer bars and the title stays at full text color — collapsed play/pause is gone; hover is the transport. Hover expands a bound pill into an artwork-tinted now-playing card (square art, title, artist, previous / pause / next, scrubber, Playing / Apple Music). Empty does not expand. Click still opens the picker. ⌘U / View ▸ Soundtrack… opens the picker. |
| MCP | `mosaic_list_soundtracks`, `mosaic_set_soundtrack` (`catalog_id` + `kind`). Overview / `read_canvas` report the binding at the top level. |

---

## How the list loads

```text
Soundtrack picker authorized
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
  → SoundtrackBrowseSession (per segment, in the picker sheet)
  → cover grid (3 columns, more when maximized)
  → maximized: now-playing bar + Finder toolbar (segments hug, search 380 right)
  → scroll near end → browse(section, next)
  → click a cover or its title → catalog.resolvePick → bind + play
  → hover play (ringed, bottom-right) → resolve + bind + play
  → AppFeature.soundtrackSet → AppSettingsStore.setSoundtrack
         → Root observes store.soundtrack → poster + transport + player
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
MosaicPersistence/Records.swift              AppSettings.soundtrackRaw
MosaicPersistence/Schema.swift               migration v7 (drop rooms.soundtrackRaw)
MosaicPersistence/AppSettingsStore.swift     load / set soundtrack
MosaicCanvas/RoomMusicSession.swift          session + user pause
MosaicCanvas/InfiniteCanvasNSView.swift      soundtrackPoster (z = −1.5)
MosaicCanvas/SoundtrackTransportView.swift   chrome pill; hover expands a now-playing card
MosaicComponents/AppleMusicMarkView.swift    Apple Music icon + bound-artwork fill
MosaicComponents/MosaicSheet.swift           optional maximize (soundtrack picker)
MosaicFeatures/MusicAppPlayback.swift        ApplicationMusicPlayer queue + play
MosaicFeatures/MusicCatalogClient.swift      browse / search / resolve / RecentlyAddedFeed
MosaicFeatures/SoundtrackPosterLoader.swift  blur poster + thumb cache
MosaicFeatures/SoundtrackPickerViewController.swift  header brand red, accent controls, maximize toolbar
MosaicFeatures/SoundtrackBrowseViews.swift   cover grid + ringed hover play
MosaicFeatures/AppFeature.swift              soundtrackSet / soundtrackPickerTapped
MosaicFeatures/Agent/MosaicAgentServer.swift mosaic_list_soundtracks / mosaic_set_soundtrack
```

MusicKit stays out of `MosaicCore` / `MosaicCanvas`.

---

## Play recipe (do not open Music.app)

Resolve the bound `Song` / `Album` / `Playlist` through MusicKit
(catalog first for catalog ids, library first for `i.` / `l.` / `p.`).
`stop()` the player and wait for an empty queue before replacing it.
Mixes use `Queue(playlist:startingAt: entry)`; if that entry never
arrives, fall back to catalog songs, then a single-song retry. Then
`play()`, and if the player comes back `paused` at `rate == 0`, set
`playbackRate = 1` and `play()` once more. Chrome `isPlaying` is the
real player state, not “the room has a binding”.

Switching songs stops the previous play and drops stale `play()` work
with a generation token. Saving the same binding again calls `replay()`.

A picker row pick binds immediately. Done dismisses. Hover-play on a
cover is the same bind. Room switch does not call `observe` with a new
value.

Load vs play failures are written to `/tmp/mosaic-soundtrack.log`
(`LOAD FAILED` / `PLAY FAILED` / `PLAY OK`).

---

## Persistence

`RoomSoundtrack`: `kind`, catalog `id`, `title`, `artistName`, `url`,
optional `artworkURL` (template, not pixels). JSON TEXT
`appSettings.soundtrackRaw`, keys sorted. Migration **v7** creates the
singleton row and drops `rooms.soundtrackRaw`. Do not edit v1 or v6.

`AppSettingsStore.setSoundtrack` writes the singleton. Room name /
directory updates must not touch it. `persistCanvas` must not touch it.

---

## Still open

- Release App ID `com.stareraadaspace.mosaic` MusicKit checkbox on the
  developer portal (Debug is already ticked). Not an entitlement; not
  something this repo can flip.
- Album and playlist queues still need a sit-down if a specific
  container stays silent after `play()` + `playbackRate = 1`.

---

## Non-goals (still)

- `CanvasNodeKind.music` / Now Playing tile
- Spotify, local files, lyrics
- `SystemMusicPlayer` (unavailable on macOS)
- Bringing Music.app forward or AX-clicking its Play button
- `MusicLibraryRequest.sort(by:)` (crashes this OS)
- A fourth Playlists segment (Mix already is those playlists)
- Folding this into User-bound Surfaces
- Writing playhead or artwork pixels into SQLite
