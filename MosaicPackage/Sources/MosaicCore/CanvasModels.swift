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
  case placeholder
}

public enum NodeRenderTier: Equatable, Sendable {
  case thumbnail
  case preview
  case live
}

public struct CanvasNode: Equatable, Identifiable, Sendable {
  public var id: CanvasNodeID
  public var kind: CanvasNodeKind
  public var title: String
  public var frame: CanvasRect
  /// Plain text body. Deliberately not an archived attributed string: tile
  /// content has to stay legible to the data-layer agent surface.
  public var content: String

  public init(
    id: CanvasNodeID = CanvasNodeID(),
    kind: CanvasNodeKind = .placeholder,
    title: String,
    frame: CanvasRect,
    content: String = ""
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.frame = frame
    self.content = content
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
