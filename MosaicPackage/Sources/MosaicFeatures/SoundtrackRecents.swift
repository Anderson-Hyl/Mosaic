import Foundation
import MosaicCore

/// The last handful of things bound to a room, so an empty picker opens on what
/// you actually play instead of on a spinner over the whole library.
public struct SoundtrackRecents: Sendable {
  public static let limit = 8

  public var load: @Sendable () -> [SoundtrackPick]
  public var record: @Sendable (SoundtrackPick) -> Void

  public init(
    load: @escaping @Sendable () -> [SoundtrackPick],
    record: @escaping @Sendable (SoundtrackPick) -> Void
  ) {
    self.load = load
    self.record = record
  }

  public static let none = SoundtrackRecents(load: { [] }, record: { _ in })

  public static var file: SoundtrackRecents {
    SoundtrackRecents(
      load: { SoundtrackRecentsFile.load() },
      record: { SoundtrackRecentsFile.record($0) }
    )
  }

  public static func memory(_ seed: [SoundtrackPick] = []) -> SoundtrackRecents {
    let box = RecentsBox(seed)
    return SoundtrackRecents(load: { box.entries }, record: { box.record($0) })
  }
}

private final class RecentsBox: @unchecked Sendable {
  private let lock = NSLock()
  private var storage: [SoundtrackPick]

  init(_ seed: [SoundtrackPick]) {
    storage = seed
  }

  var entries: [SoundtrackPick] {
    lock.lock()
    defer { lock.unlock() }
    return storage
  }

  func record(_ pick: SoundtrackPick) {
    lock.lock()
    defer { lock.unlock() }
    storage = SoundtrackRecentsFile.merge(pick, into: storage)
  }
}

enum SoundtrackRecentsFile {
  nonisolated(unsafe) static var fileURL: URL = defaultFileURL()

  static func defaultFileURL() -> URL {
    if let directory = try? MosaicSupport.directory() {
      return directory.appendingPathComponent("soundtrack-recents.json")
    }
    return URL(fileURLWithPath: MosaicSupport.path(of: "soundtrack-recents.json"))
  }

  static func load() -> [SoundtrackPick] {
    guard let data = try? Data(contentsOf: fileURL),
      let entries = try? JSONDecoder().decode([Entry].self, from: data)
    else { return [] }
    return entries.map(\.pick)
  }

  static func record(_ pick: SoundtrackPick) {
    let merged = merge(pick, into: load())
    let url = fileURL
    guard let data = try? JSONEncoder().encode(merged.map(Entry.init(pick:))) else { return }
    try? FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try? data.write(to: url, options: .atomic)
  }

  static func merge(_ pick: SoundtrackPick, into existing: [SoundtrackPick]) -> [SoundtrackPick] {
    var next = existing.filter { $0.id != pick.id || $0.kind != pick.kind }
    next.insert(pick, at: 0)
    return Array(next.prefix(SoundtrackRecents.limit))
  }

  struct Entry: Codable {
    var id: String
    var kind: String
    var title: String
    var artistName: String
    var artworkURL: URL?
    var isLive: Bool

    private enum CodingKeys: String, CodingKey {
      case id
      case kind
      case title
      case artistName
      case artworkURL
      case isLive
    }

    init(pick: SoundtrackPick) {
      id = pick.id
      kind = pick.kind.rawValue
      title = pick.title
      artistName = pick.artistName
      artworkURL = pick.artworkURL
      isLive = pick.isLive
    }

    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      id = try container.decode(String.self, forKey: .id)
      kind = try container.decode(String.self, forKey: .kind)
      title = try container.decode(String.self, forKey: .title)
      artistName = try container.decode(String.self, forKey: .artistName)
      artworkURL = try container.decodeIfPresent(URL.self, forKey: .artworkURL)
      // Recent files written before station support have no isLive key.
      isLive = try container.decodeIfPresent(Bool.self, forKey: .isLive) ?? false
    }

    var pick: SoundtrackPick {
      SoundtrackPick(
        id: id,
        kind: RoomSoundtrack.Kind(rawValue: kind) ?? .song,
        title: title,
        artistName: artistName,
        artworkURL: artworkURL,
        isLive: isLive
      )
    }
  }
}

extension RoomSoundtrack {
  /// What the picker files away after a bind, so a recent entry can be replayed
  /// through the same resolve path a browsed row uses.
  var recentPick: SoundtrackPick {
    SoundtrackPick(
      id: id,
      kind: kind,
      title: title,
      artistName: artistName,
      artworkURL: artworkURL,
      isLive: isLive
    )
  }
}
