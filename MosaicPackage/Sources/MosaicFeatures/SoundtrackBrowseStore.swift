import AppKit

/// The picker is rebuilt on every open, so what it already fetched lives here
/// instead: reopening shows the same rows immediately and only feeds that were
/// never loaded go back to the network.
@MainActor
public final class SoundtrackBrowseStore {
  public static let shared = SoundtrackBrowseStore()

  public init() {}

  var session = SoundtrackBrowseSession()
  var artwork: [URL: NSImage] = [:]

  var hasAnySection: Bool {
    SoundtrackBrowse.allCases.contains { session.hasLoaded($0) }
  }

  var hasAnyFeed: Bool {
    SoundtrackDestination.allCases.contains { destination in
      destination.feeds.contains { session.hasLoaded($0) }
    }
  }

  func pending() -> [SoundtrackBrowse] {
    SoundtrackBrowse.allCases.filter { !session.hasLoaded($0) }
  }

  func pending(for destination: SoundtrackDestination) -> [SoundtrackFeed] {
    destination.feeds.filter { !session.hasLoaded($0) && !$0.isLocal }
  }
}
