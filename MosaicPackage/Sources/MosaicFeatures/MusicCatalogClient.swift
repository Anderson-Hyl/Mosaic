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
    let artist = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
    if artist.isEmpty { return title }
    return "\(title)  ·  \(artist)"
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
}

public struct MusicCatalogClient: Sendable {
  public var requestAuthorization: @Sendable () async -> MusicCatalogStatus
  public var searchSongs: @Sendable (String) async throws -> [CatalogSongHit]
  public var resolve: @Sendable (CatalogSongHit) async throws -> CatalogSongHit

  public init(
    requestAuthorization: @escaping @Sendable () async -> MusicCatalogStatus,
    searchSongs: @escaping @Sendable (String) async throws -> [CatalogSongHit],
    resolve: @escaping @Sendable (CatalogSongHit) async throws -> CatalogSongHit
  ) {
    self.requestAuthorization = requestAuthorization
    self.searchSongs = searchSongs
    self.resolve = resolve
  }

  public static let unavailable = MusicCatalogClient(
    requestAuthorization: { .unavailable },
    searchSongs: { _ in [] },
    resolve: { $0 }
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
      searchSongs: { term in
        var request = MusicCatalogSearchRequest(term: term, types: [Song.self])
        request.limit = 20
        let response = try await request.response()
        return response.songs.map(Self.hit(from:))
      },
      resolve: { hit in
        let itemID = MusicItemID(hit.id)
        var request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: itemID)
        request.limit = 1
        let response = try await request.response()
        guard let song = response.items.first else { return hit }
        return Self.hit(from: song)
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

  private static func isPrivacyAcknowledgement(_ error: Error) -> Bool {
    if let subscriptionError = error as? MusicSubscription.Error,
      subscriptionError == .privacyAcknowledgementRequired
    {
      return true
    }
    return error.localizedDescription.lowercased().contains("privacy acknowledgement")
  }
}
