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
| Mix / `pl.pm-` playlist binds but chrome says Couldn't play | `Queue(for: [playlist])` and playlist-track `Song` values can throw `MPMusicPlayerControllerErrorDomain` 6. A newly assigned container queue may also report `currentEntry=nil` / `entries=0` until playback starts. | Try the complete native `Queue(playlist:startingAt: entry)` (or `Queue(album:startingAt: track)`) at most twice. Each attempt calls `prepareToPlay()` / `play()` and waits for post-play materialization. Match the **current** `Queue.Entry.item` Song ID first and exact title second; a matching non-current entry is not a started queue, and a stale entry after `stop()` is not a match. After two failed native attempts, assign exactly one selected/first playable `Song` queue. Do not synthesize additional queue entries. Check `/tmp/mosaic-soundtrack.log` for `queue after play/materialize` and `queue before skip next`. |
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
| Settings chrome | Dedicated Soundtrack sheet from the chrome pill: a search field over one grouped list. Controls use the app accent (`MosaicBrand.tint`); brand red (`MosaicBrand.appleMusicTint` `#EA4359`) is the header note only — do not `replacingTint` the whole sheet. The header is an `NSStackView` of search / now-playing / breadcrumb: a row leaves the stack when it has nothing to say, so there is no second layout to keep in step. Maximizing changes insets (28) and the list's height, nothing else. Rows are 42pt with a 34pt thumbnail; a container shows a chevron and hover-play on its thumbnail, a song shows neither. The kind column appears only under Recent, where kinds mix. Sections page with a *More …* row. Loading uses skeleton rows. Clicking the dimmed area outside any Mosaic sheet dismisses it. |
| Canvas poster | Viewport-locked, z = −1.5, hidden when maximized. |
| Chrome transport | Pill left of the room button. Always visible except when maximized. Empty state is the Apple Music mark plus Soundtrack. A bound song keeps that mark shape and fills it with artwork. While audio is loading or playing, the mark shows equalizer bars and the title stays at full text color — collapsed play/pause is gone; hover is the transport. Hover expands a bound pill into an artwork-tinted now-playing card (square art, title, artist, previous / pause / next, scrubber, Playing / Apple Music). Empty does not expand. Click still opens the picker. ⌘U / View ▸ Soundtrack… opens the picker. The card repaints on every player tick, so the scrubber runs and the title follows the queue when a container moves to its next track. The collapsed pill and the mark's artwork follow it too: both read the current entry, not the row that was picked at bind time. Next and previous read `progress.canSkip…` from the live MusicKit queue. A one-entry queue dims Next instead of swallowing the click. Previous stays available to restart the current entry. |
| Picker interaction | Opens focused on search; typing searches Apple Music and groups the hits by kind rather than filtering to one segment. ↑↓ walk the rows past headers and stop at the ends, ⏎ plays a song or opens a record, → enters a record and ← leaves it (both only while the field is empty — otherwise they belong to the caret), esc backs out one level then closes. Inside a record the cursor starts on the record itself, so ⏎⏎ binds the whole album. The last 8 bindings are kept in `soundtrack-recents.json` under Application Support and lead the list. |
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

### Header and popover alignment (2026-09-08)

The picker's media header aligns its 32pt artwork, title/subtitle group, and
Clear / maximize / close controls on one vertical center. Header leading and
trailing edges follow the content inset, including the maximized 28pt inset.
Ordinary sheet controls retain their title-line alignment.

The toolbar music popover uses a separated, quiet footer action:
`music.note.list` + “Change Soundtrack…” with a trailing ⌘U hint. It uses the
existing plain MosaicButton with intrinsic width; there is no full-width raised
button plate. The action still closes the popover and opens the picker.

---

## Play recipe (do not open Music.app)

Resolve the bound `Song` / `Album` / `Playlist` through MusicKit
(catalog first for catalog ids, library first for `i.` / `l.` / `p.`).
`stop()` the player, wait briefly for the previous queue to settle, and
assign the new queue. Container queues are validated only after
`prepareToPlay()` / `play()`: an empty pre-play queue is normal, and a
stale entry left by `stop()` cannot validate the replacement. Match the
materialized `Queue.Entry.item` Song ID first, with exact title as the
bounded library/catalog fallback. The match must be the queue's
`currentEntry`; seeing the selected song in a non-current entry does not
prove that playback started at that song.

Albums use `Queue(album:startingAt: track)`; mixes use
`Queue(playlist:startingAt: entry)`. Give each native container at most two
complete attempts. After a native start, if MusicKit has not materialized a
successor, append the remaining playable `Song`s with `queue.insert(_:position:
.tail)`. If both native attempts fail, assign `Queue(for: songs, startingAt:)`
for the playable container songs, then the same post-play current validation.
A picker song row seeds that same `Queue(for:)` with the visible song run.
Next is enabled when the live queue has a materialized successor. Previous
is enabled whenever a skippable queue is playing or paused: it calls
`restartCurrentEntry()` on the first track or after 3 seconds, otherwise
`skipToPreviousEntry()`. Non-live stations with a materialized Song / MusicVideo
use native queue neighbors too; Previous requires a real predecessor and skips
directly without restarting. Live stations and stations without a current track
disable both directions. Loading, ended, failed, stopped, and
unvalidated queues disable both. Then `play()`, and if the player comes
back `paused` at `rate == 0`, set `playbackRate = 1` and `play()` once more.
Chrome `isPlaying` is the real player state, not “the room has a binding”.

Progress reads `ApplicationMusicPlayer.playbackTime` and prefers the current
queue item's Song / MusicVideo duration over Now Playing metadata or the loaded
item's duration. Station duration is the stream duration, not the current song:
both live and programmed stations can have no duration. Live stations keep the
scrubber unavailable; a non-live station's materialized song supplies its own
duration. Non-finite playhead and duration values must not reach the controls.

Lifting a pause never goes back through `play`. `RoomMusicSession`
remembers which binding the player's queue holds, and a resume on that
same binding calls `resume()` — a bare `ApplicationMusicPlayer.play()`
that keeps the playhead. A different binding, a failed load, or a
finished queue loads again. Lock/unlock takes the same path.

Switching songs stops the previous play and drops stale `play()` work
with a generation token. Queue starts capture a queue-assignment identity and
re-check it after every await. Saving the same binding again calls `replay()`.

A picker row pick binds immediately. Done dismisses. Hover-play on a
cover is the same bind. Room switch does not call `observe` with a new
value.

Load vs play failures are written to `/tmp/mosaic-soundtrack.log`
(`LOAD FAILED` / `PLAY FAILED` / `PLAY OK` after current materialization). A dead Next is read there
too: `queue before skip next` / `after skip next` print `entries=` for the
native queue that was actually assigned.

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
