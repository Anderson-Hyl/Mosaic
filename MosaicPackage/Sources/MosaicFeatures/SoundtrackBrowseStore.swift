import AppKit

/// The picker is rebuilt on every open, so what it already fetched lives here
/// instead: reopening shows the same rows immediately and only the sections
/// that were never loaded go back to the network.
@MainActor
public final class SoundtrackBrowseStore {
  public static let shared = SoundtrackBrowseStore()

  public init() {}

  var session = SoundtrackBrowseSession()
  var artwork: [URL: NSImage] = [:]

  var hasAnySection: Bool {
    SoundtrackBrowse.allCases.contains { session.hasLoaded($0) }
  }

  func pending() -> [SoundtrackBrowse] {
    SoundtrackBrowse.allCases.filter { !session.hasLoaded($0) }
  }
}
