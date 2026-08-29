import Foundation

public struct RoomSoundtrack: Equatable, Hashable, Sendable, Codable {
  public enum Kind: String, Equatable, Hashable, Sendable, Codable, CaseIterable {
    case song
    case album
    case playlist
    case station

    public var label: String {
      switch self {
      case .song: "Song"
      case .album: "Album"
      case .playlist: "Playlist"
      case .station: "Station"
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
  /// Station.isLive is part of the binding intent, not a player heuristic.
  /// Older app-settings rows do not contain this key and decode as false.
  public var isLive: Bool

  private enum CodingKeys: String, CodingKey {
    case kind
    case id
    case title
    case artistName
    case url
    case artworkURL
    case startSongID
    case startSongTitle
    case isLive
  }

  public init(
    kind: Kind = .song,
    id: String,
    title: String,
    artistName: String,
    url: URL,
    artworkURL: URL? = nil,
    startSongID: String? = nil,
    startSongTitle: String? = nil,
    isLive: Bool = false
  ) {
    self.kind = kind
    self.id = id
    self.title = title
    self.artistName = artistName
    self.url = url
    self.artworkURL = artworkURL
    self.startSongID = Self.nonEmpty(startSongID)
    self.startSongTitle = Self.nonEmpty(startSongTitle)
    self.isLive = isLive
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.kind = try container.decode(Kind.self, forKey: .kind)
    self.id = try container.decode(String.self, forKey: .id)
    self.title = try container.decode(String.self, forKey: .title)
    self.artistName = try container.decode(String.self, forKey: .artistName)
    self.url = try container.decode(URL.self, forKey: .url)
    self.artworkURL = try container.decodeIfPresent(URL.self, forKey: .artworkURL)
    self.startSongID = Self.nonEmpty(
      try container.decodeIfPresent(String.self, forKey: .startSongID)
    )
    self.startSongTitle = Self.nonEmpty(
      try container.decodeIfPresent(String.self, forKey: .startSongTitle)
    )
    self.isLive = try container.decodeIfPresent(Bool.self, forKey: .isLive) ?? false
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(kind, forKey: .kind)
    try container.encode(id, forKey: .id)
    try container.encode(title, forKey: .title)
    try container.encode(artistName, forKey: .artistName)
    try container.encode(url, forKey: .url)
    try container.encodeIfPresent(artworkURL, forKey: .artworkURL)
    try container.encodeIfPresent(startSongID, forKey: .startSongID)
    try container.encodeIfPresent(startSongTitle, forKey: .startSongTitle)
    try container.encode(isLive, forKey: .isLive)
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
