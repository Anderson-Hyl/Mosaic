import Foundation
import MosaicCore
import MusicKit

public enum MusicCatalogStatus: Equatable, Sendable {
  case authorized
  case denied
  case restricted
  case notDetermined
  case privacyAcknowledgementRequired
  case unavailable
}

public enum MusicCatalogClientError: Error, Equatable, Sendable {
  case notFound
  case noPlayableItem
}

public enum SoundtrackBrowse: String, Equatable, Sendable, CaseIterable {
  case albums
  case songs
  case mix

  public var title: String {
    switch self {
    case .albums: "Albums"
    case .songs: "Songs"
    case .mix: "Mix"
    }
  }

  public var emptyStatus: String {
    switch self {
    case .albums: "No albums in your library."
    case .songs: "No songs in your library."
    case .mix: "No Mixes in Apple Music yet."
    }
  }
}

public struct CatalogSongHit: Equatable, Sendable, Identifiable {
  public var id: String
  public var title: String
  public var artistName: String
  public var url: URL?
  public var artworkURL: URL?

  public init(
    id: String,
    title: String,
    artistName: String,
    url: URL? = nil,
    artworkURL: URL? = nil
  ) {
    self.id = id
    self.title = title
    self.artistName = artistName
    self.url = url
    self.artworkURL = artworkURL
  }

  public var displayName: String {
    MusicCatalogFormatting.displayName(title: title, artistName: artistName)
  }

  public func soundtrack() -> RoomSoundtrack? {
    guard let url else { return nil }
    return RoomSoundtrack(
      kind: .song,
      id: id,
      title: title,
      artistName: artistName,
      url: url,
      artworkURL: artworkURL
    )
  }

  public var pick: SoundtrackPick {
    SoundtrackPick(
      id: id,
      kind: .song,
      title: title,
      artistName: artistName,
      artworkURL: artworkURL
    )
  }
}

public struct SoundtrackPick: Equatable, Sendable, Identifiable {
  public var id: String
  public var kind: RoomSoundtrack.Kind
  public var title: String
  public var artistName: String
  public var artworkURL: URL?
  public var addedAt: Date?

  public init(
    id: String,
    kind: RoomSoundtrack.Kind,
    title: String,
    artistName: String,
    artworkURL: URL? = nil,
    addedAt: Date? = nil
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.artistName = artistName
    self.artworkURL = artworkURL
    self.addedAt = addedAt
  }

  public var displayName: String {
    MusicCatalogFormatting.displayName(title: title, artistName: artistName)
  }

  public var kindLabel: String { kind.label }

  public func fallbackSoundtrack() -> RoomSoundtrack? {
    guard !title.isEmpty, let url = MusicCatalogIdentity.playableURL(kind: kind, id: id) else {
      return nil
    }
    return RoomSoundtrack(
      kind: kind,
      id: MusicCatalogIdentity.id(from: url) ?? id,
      title: title,
      artistName: artistName,
      url: url,
      artworkURL: artworkURL
    )
  }
}

public struct SoundtrackTrack: Equatable, Sendable, Identifiable {
  public var id: String
  public var title: String
  public var artistName: String
  public var duration: TimeInterval?
  public var trackNumber: Int

  public init(
    id: String,
    title: String,
    artistName: String,
    duration: TimeInterval? = nil,
    trackNumber: Int
  ) {
    self.id = id
    self.title = title
    self.artistName = artistName
    self.duration = duration
    self.trackNumber = trackNumber
  }

  public var durationText: String {
    guard let duration, duration.isFinite, duration >= 0 else { return "" }
    let total = Int(duration.rounded())
    return String(format: "%d:%02d", total / 60, total % 60)
  }
}

public struct SoundtrackBrowsePage: Equatable, Sendable {
  public var items: [SoundtrackPick]
  public var next: String?

  public init(items: [SoundtrackPick] = [], next: String? = nil) {
    self.items = items
    self.next = next
  }
}

struct SoundtrackBrowseSession: Equatable, Sendable {
  private(set) var pages: [SoundtrackBrowse: SoundtrackBrowsePage] = [:]

  func items(for section: SoundtrackBrowse) -> [SoundtrackPick] {
    pages[section]?.items ?? []
  }

  func hasLoaded(_ section: SoundtrackBrowse) -> Bool {
    pages[section] != nil
  }

  func next(for section: SoundtrackBrowse) -> String? {
    pages[section]?.next
  }

  mutating func apply(_ page: SoundtrackBrowsePage, to section: SoundtrackBrowse) {
    if var existing = pages[section] {
      var seen = Set(existing.items.map(\.id))
      for item in page.items where seen.insert(item.id).inserted {
        existing.items.append(item)
      }
      existing.next = page.items.isEmpty ? nil : page.next
      pages[section] = existing
    } else {
      pages[section] = page
    }
  }

  mutating func finish(_ section: SoundtrackBrowse) {
    pages[section]?.next = nil
  }
}

public enum MusicCatalogIdentity {
  public static func id(from url: URL) -> String? {
    let last = url.lastPathComponent
    guard !last.isEmpty else { return nil }
    if last.allSatisfy(\.isNumber) || isLibraryID(last) || last.hasPrefix("pl.") {
      return last
    }
    return nil
  }

  public static func isLibraryID(_ id: String) -> Bool {
    let lower = id.lowercased()
    return lower.hasPrefix("i.") || lower.hasPrefix("l.")
      || (lower.hasPrefix("p.") && !lower.hasPrefix("pl."))
  }

  public static func playableURL(kind: RoomSoundtrack.Kind, id: String) -> URL? {
    if isLibraryID(id) { return libraryURL(kind: kind, id: id) }
    return catalogURL(kind: kind, id: id)
  }

  public static func libraryURL(kind: RoomSoundtrack.Kind, id: String) -> URL? {
    let path: String
    switch kind {
    case .song: path = "library/songs"
    case .album: path = "library/albums"
    case .playlist: path = "library/playlist"
    }
    return URL(string: "https://music.apple.com/\(path)/\(id)")
  }

  public static func catalogURL(kind: RoomSoundtrack.Kind, id: String) -> URL? {
    switch kind {
    case .song, .album:
      guard id.allSatisfy(\.isNumber) else { return nil }
      let kindPath = kind == .song ? "song" : "album"
      return URL(string: "https://music.apple.com/\(kindPath)/\(id)")
    case .playlist:
      guard id.hasPrefix("pl.") else { return nil }
      return URL(string: "https://music.apple.com/playlist/\(id)")
    }
  }
}

enum MusicCatalogFormatting {
  static func displayName(title: String, artistName: String) -> String {
    let artist = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
    if artist.isEmpty { return title }
    return "\(title)  ·  \(artist)"
  }
}

public struct MusicCatalogClient: Sendable {
  public var requestAuthorization: @Sendable () async -> MusicCatalogStatus
  public var search: @Sendable (String) async throws -> [SoundtrackPick]
  public var resolve: @Sendable (CatalogSongHit) async throws -> CatalogSongHit
  public var recentlyAdded: @Sendable () async throws -> [SoundtrackPick]
  public var browse: @Sendable (SoundtrackBrowse, String?) async throws -> SoundtrackBrowsePage
  public var resolvePick: @Sendable (SoundtrackPick) async throws -> RoomSoundtrack
  public var tracks: @Sendable (SoundtrackPick) async throws -> [SoundtrackTrack]

  public static let browsePageSize = 10

  public init(
    requestAuthorization: @escaping @Sendable () async -> MusicCatalogStatus,
    search: @escaping @Sendable (String) async throws -> [SoundtrackPick],
    resolve: @escaping @Sendable (CatalogSongHit) async throws -> CatalogSongHit,
    recentlyAdded: @escaping @Sendable () async throws -> [SoundtrackPick],
    browse: @escaping @Sendable (SoundtrackBrowse, String?) async throws -> SoundtrackBrowsePage,
    resolvePick: @escaping @Sendable (SoundtrackPick) async throws -> RoomSoundtrack,
    tracks: @escaping @Sendable (SoundtrackPick) async throws -> [SoundtrackTrack] = { _ in [] }
  ) {
    self.requestAuthorization = requestAuthorization
    self.search = search
    self.resolve = resolve
    self.recentlyAdded = recentlyAdded
    self.browse = browse
    self.resolvePick = resolvePick
    self.tracks = tracks
  }

  public static let unavailable = MusicCatalogClient(
    requestAuthorization: { .unavailable },
    search: { _ in [] },
    resolve: { $0 },
    recentlyAdded: { [] },
    browse: { _, _ in SoundtrackBrowsePage() },
    resolvePick: { _ in throw MusicCatalogClientError.notFound }
  )

  public static var live: MusicCatalogClient {
    MusicCatalogClient(
      requestAuthorization: {
        let status = await MusicAuthorization.request()
        switch status {
        case .authorized:
          do {
            _ = try await MusicSubscription.current
            return .authorized
          } catch {
            if Self.isPrivacyAcknowledgement(error) {
              return .privacyAcknowledgementRequired
            }
            return .authorized
          }
        case .denied:
          return .denied
        case .restricted:
          return .restricted
        case .notDetermined:
          return .notDetermined
        @unknown default:
          return .unavailable
        }
      },
      search: { term in
        var request = MusicCatalogSearchRequest(
          term: term,
          types: [Album.self, Playlist.self, Song.self]
        )
        request.limit = 25
        let response = try await request.response()
        return response.albums.map(Self.pick(from:))
          + response.playlists.map(Self.pick(from:))
          + response.songs.map { Self.hit(from: $0).pick }
      },
      resolve: { hit in
        try await Self.resolveCatalogSong(id: hit.id) ?? hit
      },
      recentlyAdded: {
        try await Self.collectLibrary(
          path: "/v1/me/library/recently-added",
          kinds: [.album, .playlist],
          pageSize: Self.browsePageSize,
          maxItems: Self.browsePageSize
        )
      },
      browse: { section, cursor in
        try await Self.loadBrowse(section, cursor: cursor)
      },
      resolvePick: { pick in
        try await Self.resolvePick(pick)
      },
      tracks: { pick in
        try await Self.loadTracks(pick)
      }
    )
  }

  private static func hit(from song: Song) -> CatalogSongHit {
    CatalogSongHit(
      id: song.id.rawValue,
      title: song.title,
      artistName: song.artistName,
      url: song.url,
      artworkURL: song.artwork?.url(width: 1400, height: 1400)
    )
  }

  private static func pick(from album: Album) -> SoundtrackPick {
    SoundtrackPick(
      id: album.id.rawValue,
      kind: .album,
      title: album.title,
      artistName: album.artistName,
      artworkURL: album.artwork?.url(width: 1400, height: 1400),
      addedAt: album.libraryAddedDate
    )
  }

  private static func pick(from playlist: Playlist) -> SoundtrackPick {
    SoundtrackPick(
      id: playlist.id.rawValue,
      kind: .playlist,
      title: playlist.name,
      artistName: playlist.curatorName ?? "",
      artworkURL: playlist.artwork?.url(width: 1400, height: 1400),
      addedAt: playlist.libraryAddedDate
    )
  }

  private static func isPrivacyAcknowledgement(_ error: Error) -> Bool {
    if let subscriptionError = error as? MusicSubscription.Error,
      subscriptionError == .privacyAcknowledgementRequired
    {
      return true
    }
    return error.localizedDescription.lowercased().contains("privacy acknowledgement")
  }

  private static func loadBrowse(
    _ section: SoundtrackBrowse,
    cursor: String?
  ) async throws -> SoundtrackBrowsePage {
    switch section {
    case .albums:
      return try await loadLibraryPage(
        path: cursor ?? "/v1/me/library/albums",
        kinds: [.album],
        sort: cursor == nil ? "dateAdded" : nil
      )
    case .songs:
      return try await loadLibraryPage(
        path: cursor ?? "/v1/me/library/songs",
        kinds: [.song],
        sort: cursor == nil ? "dateAdded" : nil
      )
    case .mix:
      return try await loadMixPage(cursor: cursor)
    }
  }

  private static func collectLibrary(
    path: String,
    kinds: Set<RoomSoundtrack.Kind>,
    pageSize: Int,
    maxItems: Int
  ) async throws -> [SoundtrackPick] {
    var cursor: String? = path
    var collected: [SoundtrackPick] = []
    var seen = Set<String>()
    for _ in 0..<4 {
      guard let current = cursor else { break }
      let page = try await loadLibraryPage(
        path: current,
        kinds: kinds,
        limit: pageSize
      )
      for item in page.items where seen.insert(item.id).inserted {
        collected.append(item)
        if collected.count >= maxItems { return collected }
      }
      cursor = page.next
    }
    return collected
  }

  private static func loadLibraryPage(
    path: String,
    kinds: Set<RoomSoundtrack.Kind>,
    sort: String? = nil,
    limit: Int = browsePageSize,
    excludingMixes: Bool = false,
    onlyMixes: Bool = false
  ) async throws -> SoundtrackBrowsePage {
    let following = path.contains("?")
    let attempts: [(sort: String?, include: Bool, limit: Int?)]
    if following {
      attempts = [(nil, true, limit)]
    } else if sort == nil {
      attempts = [
        (nil, true, limit),
        (nil, false, limit),
        (nil, false, nil),
      ]
    } else {
      attempts = [
        (sort, true, limit),
        (nil, true, limit),
        (nil, false, limit),
        (nil, false, nil),
      ]
    }

    var lastError: Error?
    for attempt in attempts {
      guard let url = musicURL(
        path: path,
        limit: attempt.limit,
        includeCatalog: attempt.include,
        sort: attempt.sort
      ) else { continue }
      do {
        let feed = try await fetchFeed(url: url)
        return SoundtrackBrowsePage(
          items: feed.picks(
            kinds: kinds,
            excludingMixes: excludingMixes,
            onlyMixes: onlyMixes
          ),
          next: feed.next
        )
      } catch {
        lastError = error
      }
    }
    throw lastError ?? MusicCatalogClientError.notFound
  }

  private static func musicURL(
    path: String,
    limit: Int?,
    includeCatalog: Bool,
    sort: String?
  ) -> URL? {
    guard var components = URLComponents(
      string: path.hasPrefix("http") ? path : "https://api.music.apple.com\(path)"
    ) else { return nil }
    var items = components.queryItems ?? []
    if let limit, items.contains(where: { $0.name == "limit" }) == false {
      items.append(URLQueryItem(name: "limit", value: String(limit)))
    }
    if includeCatalog, items.contains(where: { $0.name == "include" }) == false {
      items.append(URLQueryItem(name: "include", value: "catalog"))
    }
    if let sort, items.contains(where: { $0.name == "sort" }) == false {
      items.append(URLQueryItem(name: "sort", value: sort))
    }
    components.queryItems = items.isEmpty ? nil : items
    return components.url
  }

  private static func fetchFeed(url: URL) async throws -> RecentlyAddedFeed {
    let response = try await MusicDataRequest(urlRequest: URLRequest(url: url)).response()
    return try JSONDecoder().decode(RecentlyAddedFeed.self, from: response.data)
  }

  private static func loadMixPage(cursor: String?) async throws -> SoundtrackBrowsePage {
    let all = try await loadMixes()
    let offset = cursor.flatMap(Int.init) ?? 0
    let items = Array(all.dropFirst(offset).prefix(browsePageSize))
    let nextOffset = offset + items.count
    return SoundtrackBrowsePage(
      items: items,
      next: nextOffset < all.count ? String(nextOffset) : nil
    )
  }

  private static func loadMixes() async throws -> [SoundtrackPick] {
    var lastError: Error?
    do {
      let recommended = try await loadRecommendedMixes()
      if !recommended.isEmpty { return recommended }
    } catch {
      lastError = error
    }
    do {
      let page = try await loadLibraryPage(
        path: "/v1/me/library/playlists",
        kinds: [.playlist],
        onlyMixes: true
      )
      if !page.items.isEmpty { return page.items }
    } catch {
      lastError = error
    }
    if let lastError { throw lastError }
    return []
  }

  private static func loadRecommendedMixes() async throws -> [SoundtrackPick] {
    let response = try await MusicPersonalRecommendationsRequest().response()
    var seen = Set<String>()
    var picks: [SoundtrackPick] = []
    for recommendation in response.recommendations {
      for playlist in recommendation.playlists {
        guard isMix(name: playlist.name, kind: playlist.kind) else {
          continue
        }
        let pick = pick(from: playlist)
        guard seen.insert(pick.id).inserted else { continue }
        picks.append(pick)
      }
    }
    return picks
  }

  static func isMix(name: String, kind: Playlist.Kind? = nil, playlistType: String? = nil) -> Bool {
    if kind == .personalMix || kind == .replay {
      return true
    }
    if let playlistType {
      let type = playlistType.lowercased()
      if type == "personal-mix" || type == "personalmix" || type == "replay" {
        return true
      }
    }
    return name.range(of: "mix", options: .caseInsensitive) != nil
      || name.range(of: "replay", options: .caseInsensitive) != nil
  }

  private static func resolvePick(_ pick: SoundtrackPick) async throws -> RoomSoundtrack {
    let resolved: RoomSoundtrack?
    switch pick.kind {
    case .song:
      resolved = await songSoundtrack(id: pick.id)
    case .album:
      resolved = try? await resolveAlbum(id: pick.id)
    case .playlist:
      resolved = try? await resolvePlaylist(id: pick.id)
    }
    if let resolved {
      return preferringArtwork(resolved, pick.artworkURL)
    }
    if let fallback = pick.fallbackSoundtrack() {
      return fallback
    }
    throw MusicCatalogClientError.notFound
  }

  private static func songSoundtrack(id: String) async -> RoomSoundtrack? {
    if !MusicCatalogIdentity.isLibraryID(id),
      let catalog = try? await resolveCatalogSong(id: id),
      let soundtrack = catalog.soundtrack()
    {
      return soundtrack
    }
    return try? await resolveLibrarySong(id: id)
  }

  private static func preferringArtwork(_ soundtrack: RoomSoundtrack, _ fallback: URL?)
    -> RoomSoundtrack
  {
    var next = soundtrack
    if next.artworkURL == nil {
      next.artworkURL = fallback
    }
    return next
  }

  private static func resolveCatalogSong(id: String) async throws -> CatalogSongHit? {
    let itemID = MusicItemID(id)
    var request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: itemID)
    request.limit = 1
    let response = try await request.response()
    return response.items.first.map(Self.hit(from:))
  }

  private static func resolveLibrarySong(id: String) async throws -> RoomSoundtrack {
    var request = MusicLibraryRequest<Song>()
    request.filter(matching: \.id, equalTo: MusicItemID(id))
    request.limit = 1
    guard let song = try await request.response().items.first,
      let hit = try await catalogHit(from: song),
      let soundtrack = hit.soundtrack()
    else {
      throw MusicCatalogClientError.notFound
    }
    return soundtrack
  }

  private static func resolveAlbum(id: String) async throws -> RoomSoundtrack {
    var library = MusicLibraryRequest<Album>()
    library.filter(matching: \.id, equalTo: MusicItemID(id))
    library.limit = 1
    if let album = try await library.response().items.first,
      let soundtrack = try await albumSoundtrack(album)
    {
      return soundtrack
    }

    var catalog = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: MusicItemID(id))
    catalog.limit = 1
    if let album = try await catalog.response().items.first,
      let soundtrack = try await albumSoundtrack(album)
    {
      return soundtrack
    }
    throw MusicCatalogClientError.noPlayableItem
  }

  private static func resolvePlaylist(id: String) async throws -> RoomSoundtrack {
    var library = MusicLibraryRequest<Playlist>()
    library.filter(matching: \.id, equalTo: MusicItemID(id))
    library.limit = 1
    if let playlist = try await library.response().items.first,
      let soundtrack = playlistSoundtrack(playlist)
    {
      return soundtrack
    }

    var catalog = MusicCatalogResourceRequest<Playlist>(matching: \.id, equalTo: MusicItemID(id))
    catalog.limit = 1
    if let playlist = try await catalog.response().items.first,
      let soundtrack = playlistSoundtrack(playlist)
    {
      return soundtrack
    }
    throw MusicCatalogClientError.noPlayableItem
  }

  private static func loadTracks(_ pick: SoundtrackPick) async throws -> [SoundtrackTrack] {
    switch pick.kind {
    case .song:
      return []
    case .album:
      return try await songs(fromAlbum: pick.id)
    case .playlist:
      return try await songs(fromPlaylist: pick.id)
    }
  }

  private static func songs(fromAlbum id: String) async throws -> [SoundtrackTrack] {
    var library = MusicLibraryRequest<Album>()
    library.filter(matching: \.id, equalTo: MusicItemID(id))
    library.limit = 1
    if let album = try await library.response().items.first {
      let tracks = try await tracks(from: album)
      if !tracks.isEmpty { return tracks }
    }

    var catalog = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: MusicItemID(id))
    catalog.limit = 1
    if let album = try await catalog.response().items.first {
      let tracks = try await tracks(from: album)
      if !tracks.isEmpty { return tracks }
    }
    return []
  }

  private static func songs(fromPlaylist id: String) async throws -> [SoundtrackTrack] {
    var library = MusicLibraryRequest<Playlist>()
    library.filter(matching: \.id, equalTo: MusicItemID(id))
    library.limit = 1
    if let playlist = try await library.response().items.first {
      let tracks = try await tracks(from: playlist)
      if !tracks.isEmpty { return tracks }
    }

    var catalog = MusicCatalogResourceRequest<Playlist>(matching: \.id, equalTo: MusicItemID(id))
    catalog.limit = 1
    if let playlist = try await catalog.response().items.first {
      let tracks = try await tracks(from: playlist)
      if !tracks.isEmpty { return tracks }
    }
    return []
  }

  private static func tracks(from album: Album) async throws -> [SoundtrackTrack] {
    let detailed = try await album.with([.tracks])
    return numberedTracks(songs(from: detailed.tracks))
  }

  private static func tracks(from playlist: Playlist) async throws -> [SoundtrackTrack] {
    let detailed = try await playlist.with([.tracks])
    return numberedTracks(songs(from: detailed.tracks))
  }

  private static func songs(from tracks: MusicItemCollection<Track>?) -> [Song] {
    guard let tracks else { return [] }
    return tracks.compactMap { track in
      if case .song(let song) = track { return song }
      return nil
    }
  }

  private static func numberedTracks(_ songs: [Song]) -> [SoundtrackTrack] {
    songs.enumerated().map { index, song in
      SoundtrackTrack(
        id: song.id.rawValue,
        title: song.title,
        artistName: song.artistName,
        duration: song.duration,
        trackNumber: song.trackNumber ?? index + 1
      )
    }
  }

  private static func albumSoundtrack(_ album: Album) async throws -> RoomSoundtrack? {
    if let soundtrack = soundtrack(
      kind: .album,
      id: album.id.rawValue,
      title: album.title,
      artistName: album.artistName,
      url: album.url,
      artworkURL: album.artwork?.url(width: 1400, height: 1400)
    ) {
      return soundtrack
    }

    let catalogSide = try await album.with([.tracks], preferredSource: .catalog)
    if let soundtrack = soundtrack(
      kind: .album,
      id: catalogSide.id.rawValue,
      title: catalogSide.title,
      artistName: catalogSide.artistName,
      url: catalogSide.url,
      artworkURL: catalogSide.artwork?.url(width: 1400, height: 1400)
    ) {
      return soundtrack
    }

    guard let upc = album.upc else { return nil }
    var request = MusicCatalogResourceRequest<Album>(matching: \.upc, equalTo: upc)
    request.limit = 1
    guard let catalog = try await request.response().items.first else { return nil }
    return soundtrack(
      kind: .album,
      id: catalog.id.rawValue,
      title: catalog.title,
      artistName: catalog.artistName,
      url: catalog.url,
      artworkURL: catalog.artwork?.url(width: 1400, height: 1400)
    )
  }

  private static func playlistSoundtrack(_ playlist: Playlist) -> RoomSoundtrack? {
    soundtrack(
      kind: .playlist,
      id: playlist.id.rawValue,
      title: playlist.name,
      artistName: playlist.curatorName ?? "",
      url: playlist.url,
      artworkURL: playlist.artwork?.url(width: 1400, height: 1400)
    )
  }

  private static func soundtrack(
    kind: RoomSoundtrack.Kind,
    id: String,
    title: String,
    artistName: String,
    url: URL?,
    artworkURL: URL?
  ) -> RoomSoundtrack? {
    guard let url else { return nil }
    return RoomSoundtrack(
      kind: kind,
      id: MusicCatalogIdentity.id(from: url) ?? id,
      title: title,
      artistName: artistName,
      url: url,
      artworkURL: artworkURL
    )
  }

  private static func catalogHit(from song: Song) async throws -> CatalogSongHit? {
    if let isrc = song.isrc, !isrc.isEmpty {
      var request = MusicCatalogResourceRequest<Song>(matching: \.isrc, equalTo: isrc)
      request.limit = 1
      if let catalog = try await request.response().items.first {
        return hit(from: catalog)
      }
    }
    guard let url = song.url else { return nil }
    return CatalogSongHit(
      id: MusicCatalogIdentity.id(from: url) ?? song.id.rawValue,
      title: song.title,
      artistName: song.artistName,
      url: url,
      artworkURL: song.artwork?.url(width: 1400, height: 1400)
    )
  }
}

struct RecentlyAddedFeed: Decodable {
  var data: [Item]
  var next: String?

  enum CodingKeys: String, CodingKey {
    case data
    case next
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    next = try container.decodeIfPresent(String.self, forKey: .next)
    data = try container.decode([Failable<Item>].self, forKey: .data).compactMap(\.value)
  }

  private struct Failable<Value: Decodable>: Decodable {
    var value: Value?
    init(from decoder: Decoder) throws {
      value = try? Value(from: decoder)
    }
  }

  struct Item: Decodable {
    var id: String
    var type: String
    var attributes: Attributes?
    var relationships: Relationships?

    enum CodingKeys: String, CodingKey {
      case id
      case type
      case attributes
      case relationships
    }

    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
      type = try container.decodeIfPresent(String.self, forKey: .type) ?? ""
      attributes = try container.decodeIfPresent(Attributes.self, forKey: .attributes)
      relationships = try container.decodeIfPresent(Relationships.self, forKey: .relationships)
    }
  }

  struct Attributes: Decodable {
    var name: String?
    var artistName: String?
    var dateAdded: String?
    var artwork: Artwork?
    var playlistType: String?
    var playParams: PlayParams?
  }

  struct PlayParams: Decodable {
    var catalogId: String?
  }

  struct Artwork: Decodable {
    var url: String?
  }

  struct Relationships: Decodable {
    var catalog: Catalog?
  }

  struct Catalog: Decodable {
    var data: [CatalogItem]?
  }

  struct CatalogItem: Decodable {
    var id: String
    var attributes: Attributes?
  }

  static func decode(
    _ data: Data,
    kinds: Set<RoomSoundtrack.Kind> = [.album, .playlist],
    excludingMixes: Bool = false,
    onlyMixes: Bool = false
  ) throws -> [SoundtrackPick] {
    try JSONDecoder().decode(Self.self, from: data).picks(
      kinds: kinds,
      excludingMixes: excludingMixes,
      onlyMixes: onlyMixes
    )
  }

  func picks(
    kinds: Set<RoomSoundtrack.Kind> = [.album, .playlist],
    excludingMixes: Bool = false,
    onlyMixes: Bool = false
  ) -> [SoundtrackPick] {
    data.compactMap { item in
      guard let kind = Self.kind(forType: item.type), kinds.contains(kind) else { return nil }
      let catalog = item.relationships?.catalog?.data?.first
      let title = item.attributes?.name ?? catalog?.attributes?.name ?? ""
      guard !title.isEmpty else { return nil }
      if kind == .playlist {
        let mix = MusicCatalogClient.isMix(
          name: title,
          playlistType: item.attributes?.playlistType ?? catalog?.attributes?.playlistType
        )
        if excludingMixes, mix { return nil }
        if onlyMixes, !mix { return nil }
      }
      return SoundtrackPick(
        id: catalog?.id ?? item.attributes?.playParams?.catalogId ?? item.id,
        kind: kind,
        title: title,
        artistName: item.attributes?.artistName ?? catalog?.attributes?.artistName ?? "",
        artworkURL: Self.artworkURL(
          from: item.attributes?.artwork?.url ?? catalog?.attributes?.artwork?.url
        ),
        addedAt: Self.date(from: item.attributes?.dateAdded)
      )
    }
  }

  private static func kind(forType type: String) -> RoomSoundtrack.Kind? {
    let value = type.lowercased()
    if value.contains("album") { return .album }
    if value.contains("playlist") { return .playlist }
    if value.contains("song") { return .song }
    return nil
  }

  private static func artworkURL(from template: String?) -> URL? {
    guard let template, !template.isEmpty else { return nil }
    let filled = template
      .replacingOccurrences(of: "{w}", with: "1400")
      .replacingOccurrences(of: "{h}", with: "1400")
      .replacingOccurrences(of: "{c}", with: "bb")
      .replacingOccurrences(of: "{f}", with: "jpg")
    return URL(string: filled)
  }

  private static func date(from raw: String?) -> Date? {
    guard let raw else { return nil }
    return ISO8601DateFormatter().date(from: raw)
  }
}
