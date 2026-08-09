import Foundation

public struct CanvasNodeID: Hashable, Sendable, Codable, RawRepresentable {
  public var rawValue: UUID

  public init(rawValue: UUID) {
    self.rawValue = rawValue
  }

  public init() {
    self.rawValue = UUID()
  }
}

public enum CanvasNodeKind: String, Equatable, Sendable, Codable, CaseIterable {
  case note
  case terminal
  case web
  case agent
  /// Another app's window, streamed in as pixels. Not an embed — Mosaic never
  /// owns the window, only a picture of it. See
  /// `Documentation/Mosaic · Window Stream Investigation.md`.
  case windowStream
  case placeholder
}

public enum NodeRenderTier: Equatable, Sendable {
  case thumbnail
  case preview
  case live
}

public struct CanvasNode: Equatable, Identifiable, Sendable {
  /// The digits a camera shortcut can use — the chord is ⌘ plus one key, so
  /// ⌘0 is out and there are nine of them. Every producer of a shortcut (the
  /// tile settings menu, the key monitor, the agent surface) validates here.
  public static let shortcutDigits: ClosedRange<Int> = 1...9

  /// Smallest a tile may be dragged, scaled or set to. Below this a title bar
  /// and its buttons stop fitting.
  public static let minimumSize = CanvasSize(width: 120, height: 80)

  public var id: CanvasNodeID
  public var kind: CanvasNodeKind
  public var title: String
  public var frame: CanvasRect
  /// Plain text body. Deliberately not an archived attributed string: tile
  /// content has to stay legible to the data-layer agent surface.
  public var content: String
  /// The ⌘-digit camera shortcut assigned to this tile (1–9), or nil. Unique
  /// within a room: pressing ⌘N jumps the camera to this tile, or maximizes
  /// it when a fullscreen presentation is already up.
  public var shortcutDigit: Int?

  public init(
    id: CanvasNodeID = CanvasNodeID(),
    kind: CanvasNodeKind = .placeholder,
    title: String,
    frame: CanvasRect,
    content: String = "",
    shortcutDigit: Int? = nil
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.frame = frame
    self.content = content
    self.shortcutDigit = shortcutDigit
  }
}

/// A workspace as the canvas sees it: a rectangle drawn on the room's single
/// canvas, bound to a project folder.
///
/// Membership is geometric — a tile whose centre falls inside the region belongs
/// to it and inherits its directory. Tiles outside every region are free.
public struct CanvasWorkspaceRegion: Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  /// One-line description, shown alongside the name where there is room —
  /// the fullscreen header, not the canvas title strip.
  public var summary: String
  public var directoryPath: String?
  public var frame: CanvasRect
  /// How tiles inside this region are arranged.
  public var layout: WorkspaceLayout
  /// Title-strip fill color.
  public var accent: WorkspaceAccent

  public init(
    id: UUID,
    name: String,
    summary: String = "",
    directoryPath: String? = nil,
    frame: CanvasRect,
    layout: WorkspaceLayout = .freeform,
    accent: WorkspaceAccent = .standard
  ) {
    self.id = id
    self.name = name
    self.summary = summary
    self.directoryPath = directoryPath
    self.frame = frame
    self.layout = layout
    self.accent = accent
  }

  public func contains(_ tileFrame: CanvasRect) -> Bool {
    frame.contains(tileFrame.center)
  }
}

extension Array where Element == CanvasWorkspaceRegion {
  /// Topmost region containing the tile, or nil when the tile is free.
  public func region(containing tileFrame: CanvasRect) -> CanvasWorkspaceRegion? {
    last { $0.contains(tileFrame) }
  }
}

public enum NodeRenderTierResolver {
  public static func tier(
    for node: CanvasNode,
    viewport: CanvasViewport,
    isSelected: Bool,
    isFocused: Bool
  ) -> NodeRenderTier {
    // `.live` means "running the real, expensive view" — for a note that is an
    // NSTextView, for a terminal it will be a PTY. Only the focused tile earns
    // it; selection alone must not, or select-all would spin up one live view
    // per visible tile.
    if isFocused {
      return .live
    }

    let screenHeight = node.frame.height * viewport.zoom
    if viewport.zoom < 0.35 || screenHeight < 48 {
      return .thumbnail
    }
    return .preview
  }
}
