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

  public init(
    id: CanvasNodeID = CanvasNodeID(),
    kind: CanvasNodeKind = .placeholder,
    title: String,
    frame: CanvasRect
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.frame = frame
  }
}

public enum NodeRenderTierResolver {
  public static func tier(
    for node: CanvasNode,
    viewport: CanvasViewport,
    isSelected: Bool,
    isFocused: Bool
  ) -> NodeRenderTier {
    if isFocused || isSelected {
      return .live
    }

    let screenHeight = node.frame.height * viewport.zoom
    if viewport.zoom < 0.35 || screenHeight < 48 {
      return .thumbnail
    }
    return .preview
  }
}
