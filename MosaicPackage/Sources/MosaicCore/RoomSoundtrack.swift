import Foundation

public struct RoomSoundtrack: Equatable, Hashable, Sendable, Codable {
  public enum Kind: String, Equatable, Hashable, Sendable, Codable, CaseIterable {
    case song
    case album
    case playlist

    public var label: String {
      switch self {
      case .song: "Song"
      case .album: "Album"
      case .playlist: "Playlist"
      }
    }
  }

  public var kind: Kind
  public var id: String
  public var title: String
  public var artistName: String
  public var url: URL
  public var artworkURL: URL?
  public var startSongID: String?
  public var startSongTitle: String?

  public init(
    kind: Kind = .song,
    id: String,
    title: String,
    artistName: String,
    url: URL,
    artworkURL: URL? = nil,
    startSongID: String? = nil,
    startSongTitle: String? = nil
  ) {
    self.kind = kind
    self.id = id
    self.title = title
    self.artistName = artistName
    self.url = url
    self.artworkURL = artworkURL
    self.startSongID = Self.nonEmpty(startSongID)
    self.startSongTitle = Self.nonEmpty(startSongTitle)
  }

  public var displayName: String {
    let start = startSongTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let artist = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
    if !start.isEmpty {
      if artist.isEmpty { return "\(start)  ·  \(title)" }
      return "\(start)  ·  \(artist)"
    }
    if artist.isEmpty { return title }
    return "\(title)  ·  \(artist)"
  }

  public func startingAt(songID: String, title: String) -> RoomSoundtrack {
    var next = self
    next.startSongID = Self.nonEmpty(songID)
    next.startSongTitle = Self.nonEmpty(title)
    return next
  }

  private static func nonEmpty(_ raw: String?) -> String? {
    let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
  }

  public var kindLabel: String { kind.label }

  public init?(raw: String) {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty,
      let data = trimmed.data(using: .utf8),
      let decoded = try? JSONDecoder().decode(Self.self, from: data),
      !decoded.id.isEmpty
    else { return nil }
    self = decoded
  }

  public var rawValue: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(self),
      let text = String(data: data, encoding: .utf8)
    else { return "" }
    return text
  }
}
