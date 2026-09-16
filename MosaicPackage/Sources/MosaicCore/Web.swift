import Foundation
import MosaicGeometry

/// The page a web tile opens.
///
/// A tile stores where it *starts*, not where it currently is. Following a link
/// moves the session and leaves the tile's address alone, so a page cannot
/// rewrite durable state, undo cannot yank a live page backwards, and reopening
/// the app puts every tile back where its owner pointed it.
public struct WebAddress: Equatable, Sendable {
  public let url: URL

  public init?(_ text: String) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }

    let candidate: String
    if let separator = trimmed.range(of: "://") {
      let scheme = trimmed[trimmed.startIndex..<separator.lowerBound].lowercased()
      guard scheme == "http" || scheme == "https" else { return nil }
      candidate = trimmed
    } else {
      guard Self.carriesNoForeignScheme(trimmed) else { return nil }
      candidate = "https://" + trimmed
    }

    guard let url = URL(string: candidate),
      let host = url.host(),
      !host.isEmpty
    else { return nil }
    self.url = url
  }

  /// `example.com:3000` is a host and a port; `javascript:alert(1)` is a scheme
  /// Mosaic will not open. Both lack `://`, and only the digits tell them apart.
  private static func carriesNoForeignScheme(_ text: String) -> Bool {
    guard let colon = text.firstIndex(of: ":") else { return true }
    if let slash = text.firstIndex(of: "/"), slash < colon { return true }
    let port = text[text.index(after: colon)...].prefix { $0 != "/" }
    return !port.isEmpty && port.allSatisfy(\.isNumber)
  }

  /// What the tile calls itself — the host, not the whole URL.
  public var displayName: String { url.host() ?? url.absoluteString }

  public var isSecure: Bool { url.scheme?.lowercased() == "https" }
}

extension WebAddress {
  /// Reads the address back out of `CanvasNode.content`.
  ///
  /// Stored bare rather than as JSON: it is one field, and a URL in the text
  /// column reads the same to the agent surface, to SQLite, and to a person —
  /// which is the rule that column is held to.
  public init?(content: String) {
    self.init(content)
  }

  /// The string to store in `CanvasNode.content`. Normalization is idempotent,
  /// so re-saving an unchanged tile never looks like an edit.
  public var contentValue: String { url.absoluteString }
}

/// How hard a web tile works at each render tier, and how many pages may stay
/// loaded at once.
///
/// A page is not a stream: closing one loses scroll position, form text and
/// whatever the user was part-way through. So tiers gate *input and rendering*,
/// never the session — a tile that drops out of view is suspended, and a tile
/// that never opened a page stays empty rather than being what triggers a load.
public enum WebPolicy {
  public static func takesInput(for tier: NodeRenderTier) -> Bool {
    tier == .live
  }

  public static func rendersPage(for tier: NodeRenderTier) -> Bool {
    tier != .thumbnail
  }

  /// Editable address bar. Below `.live` the address is a label: a tile you are
  /// not using must not hold a caret.
  public static func editsAddress(for tier: NodeRenderTier) -> Bool {
    tier == .live
  }

  /// Most pages resident at once. A guess, like `maxConcurrentStreams` — a
  /// canvas holds far more tiles than a Mac should keep web content processes
  /// for, and the cap belongs somewhere testable rather than in a comment.
  public static let maxLoadedPages = 6

  /// Which of the loaded pages keep their web content process.
  ///
  /// - Parameter wanted: candidates, least recently activated first.
  /// - Parameter focused: the tile being used, which always wins a slot.
  public static func admitted(
    wanted: [CanvasNodeID],
    focused: CanvasNodeID?,
    limit: Int = maxLoadedPages
  ) -> Set<CanvasNodeID> {
    guard limit > 0 else { return [] }
    guard wanted.count > limit else { return Set(wanted) }
    var admitted: Set<CanvasNodeID> = []
    if let focused, wanted.contains(focused) {
      admitted.insert(focused)
    }
    for id in wanted.reversed() where admitted.count < limit {
      admitted.insert(id)
    }
    return admitted
  }
}
