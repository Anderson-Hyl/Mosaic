import Foundation
import MosaicGeometry

/// What a window-stream tile remembers about its source between launches.
///
/// Deliberately not a window id: those are handed out per session, so a stored
/// one names nothing after a relaunch — often nothing even after the source app
/// is quit and reopened. The bundle id plus the title the window carried is
/// enough to find it again, and enough to say what the tile is bound to while
/// it is not streaming.
public struct WindowStreamBinding: Equatable, Sendable, Codable {
  public var bundleIdentifier: String
  public var applicationName: String
  /// Title at the moment the user picked the window. Apps rewrite titles as
  /// documents change, so this is a hint for re-resolution, never an identity.
  public var windowTitle: String

  public init(
    bundleIdentifier: String,
    applicationName: String,
    windowTitle: String = ""
  ) {
    self.bundleIdentifier = bundleIdentifier
    self.applicationName = applicationName
    self.windowTitle = windowTitle
  }

  /// What the tile says it is bound to — "Xcode — Mosaic.xcodeproj".
  public var displayName: String {
    let title = windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    let app = applicationName.isEmpty ? bundleIdentifier : applicationName
    if title.isEmpty { return app }
    return "\(app) — \(title)"
  }
}

extension WindowStreamBinding {
  /// Reads a binding back out of `CanvasNode.content`.
  ///
  /// A window-stream tile has no body of its own, so it borrows the text column
  /// every tile already has rather than adding one only this kind would use.
  /// JSON keeps the value legible to the agent surface and to anyone reading
  /// the database, which is the rule that column is held to.
  public init?(content: String) {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty,
      let data = trimmed.data(using: .utf8),
      let decoded = try? JSONDecoder().decode(Self.self, from: data),
      !decoded.bundleIdentifier.isEmpty
    else { return nil }
    self = decoded
  }

  /// The string to store in `CanvasNode.content`. Keys are sorted so an
  /// unchanged binding never produces a different string and spuriously dirties
  /// the tile.
  public var contentValue: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(self),
      let text = String(data: data, encoding: .utf8)
    else { return "" }
    return text
  }
}

/// A capturable window, as the picker and the session store see it.
///
/// Plain data on purpose: ScreenCaptureKit's own types are not usable from a
/// test, and the picker's filtering and the store's re-resolution are the parts
/// worth testing.
public struct WindowStreamSource: Equatable, Sendable, Identifiable {
  /// `CGWindowID`. Valid only for this login session — never persisted.
  public var id: UInt32
  public var bundleIdentifier: String
  public var applicationName: String
  public var windowTitle: String
  public var width: Double
  public var height: Double
  /// Process owning the window, so the tile can bring it to the front.
  public var processIdentifier: Int32

  public init(
    id: UInt32,
    bundleIdentifier: String,
    applicationName: String,
    windowTitle: String,
    width: Double = 0,
    height: Double = 0,
    processIdentifier: Int32 = 0
  ) {
    self.id = id
    self.bundleIdentifier = bundleIdentifier
    self.applicationName = applicationName
    self.windowTitle = windowTitle
    self.width = width
    self.height = height
    self.processIdentifier = processIdentifier
  }

  public var displayName: String { binding.displayName }

  /// What gets stored on the tile when this window is picked.
  public var binding: WindowStreamBinding {
    WindowStreamBinding(
      bundleIdentifier: bundleIdentifier,
      applicationName: applicationName,
      windowTitle: windowTitle
    )
  }

  /// Width over height, falling back to 16:10 for a window that reported no
  /// size — the picker still has to draw a card for it.
  public var aspectRatio: Double {
    guard width > 0, height > 0 else { return 16.0 / 10.0 }
    return width / height
  }
}

/// One app's windows, as the picker groups them.
public struct WindowStreamGroup: Equatable, Sendable, Identifiable {
  public var id: String
  public var applicationName: String
  public var windows: [WindowStreamSource]

  public init(id: String, applicationName: String, windows: [WindowStreamSource]) {
    self.id = id
    self.applicationName = applicationName
    self.windows = windows
  }
}

/// Pure list handling for the window picker and for re-binding a tile after a
/// relaunch. No ScreenCaptureKit here on purpose: this is the part with rules
/// in it, and rules deserve tests that run headless.
public enum WindowStreamCatalog {
  /// Windows matching `query` against the app name or the window title,
  /// ignoring case and accents. An empty query keeps everything.
  public static func filter(
    _ sources: [WindowStreamSource],
    query: String
  ) -> [WindowStreamSource] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return sources }
    return sources.filter { source in
      matches(source.applicationName, trimmed) || matches(source.windowTitle, trimmed)
    }
  }

  private static func matches(_ haystack: String, _ needle: String) -> Bool {
    haystack.range(
      of: needle,
      options: [.caseInsensitive, .diacriticInsensitive]
    ) != nil
  }

  /// Windows grouped by owning app: apps in alphabetical order, and each app's
  /// windows in the order they were listed so the picker is stable between
  /// refreshes.
  public static func grouped(_ sources: [WindowStreamSource]) -> [WindowStreamGroup] {
    var order: [String] = []
    var byApp: [String: WindowStreamGroup] = [:]
    for source in sources {
      // Bundle id can be empty for a helper process; fall back to the name so
      // two nameless owners do not collapse into one group.
      let key = source.bundleIdentifier.isEmpty
        ? "name:\(source.applicationName)"
        : source.bundleIdentifier
      if byApp[key] == nil {
        order.append(key)
        byApp[key] = WindowStreamGroup(
          id: key,
          applicationName: source.applicationName,
          windows: []
        )
      }
      byApp[key]?.windows.append(source)
    }
    return order
      .compactMap { byApp[$0] }
      .sorted {
        $0.applicationName.localizedCaseInsensitiveCompare($1.applicationName)
          == .orderedAscending
      }
  }

  /// The live window a stored binding names, or nil when it is gone.
  ///
  /// Same app *and* same title first. Then the app's only window — reopening an
  /// app that has exactly one window is the common case, and the title often
  /// changed on the way. Never an arbitrary window of the right app: a tile
  /// silently showing something the user did not choose is worse than a tile
  /// that says the source is missing.
  public static func resolve(
    _ binding: WindowStreamBinding,
    among sources: [WindowStreamSource]
  ) -> WindowStreamSource? {
    let ofApp = sources.filter { $0.bundleIdentifier == binding.bundleIdentifier }
    if let exact = ofApp.first(where: { $0.windowTitle == binding.windowTitle }) {
      return exact
    }
    return ofApp.count == 1 ? ofApp.first : nil
  }
}

/// How hard a window-stream tile works at each render tier, and how many tiles
/// may work at once.
///
/// A stream is not a shell. Nothing is lost by stopping one — the state lives
/// in the other app — so tiers map to capture rates rather than to "keep the
/// session alive whatever the cost", and a tile the viewport has left stops
/// entirely.
public enum WindowStreamPolicy {
  /// Frames per second at a tier, or nil to stop capturing and freeze on the
  /// last frame.
  public static func framesPerSecond(for tier: NodeRenderTier) -> Int? {
    switch tier {
    case .thumbnail:
      // Too small to read motion in; the still says which window it is.
      nil
    case .preview:
      // Has to read as live, not as a slideshow: a tile you are watching
      // rather than clicking is the whole point of this kind. Half rate is a
      // cheaper decode, and costs nothing at all while the source window is
      // not changing — ScreenCaptureKit only sends frames when it does.
      15
    case .live:
      30
    }
  }

  /// Most streams decoding at once. The spike left multi-stream cost as the
  /// open question; a canvas holds far more tiles than a Mac should be
  /// decoding, so the cap is here rather than in a comment.
  public static let maxConcurrentStreams = 4

  /// Which of the tiles that want to stream actually get to.
  ///
  /// - Parameter wanted: candidates, least recently activated first.
  /// - Parameter focused: the tile being used, which always wins a slot.
  public static func admitted(
    wanted: [CanvasNodeID],
    focused: CanvasNodeID?,
    limit: Int = maxConcurrentStreams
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
