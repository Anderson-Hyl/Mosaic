import Foundation
import MosaicGeometry

/// The file the user just pointed at, shared across tiles in the loaded room.
///
/// Runtime only — not persisted, not undoable. A relaunch and a room switch
/// both clear it. Agents read it from `mosaic_read_canvas`.
public struct RoomPathFocus: Equatable, Sendable {
  public var path: String
  public var displayName: String
  public var sourceTileID: CanvasNodeID?

  public init(path: String, displayName: String, sourceTileID: CanvasNodeID? = nil) {
    self.path = path
    self.displayName = displayName
    self.sourceTileID = sourceTileID
  }

  public static func make(
    path: String,
    relativeTo roots: [String],
    sourceTileID: CanvasNodeID? = nil
  ) -> RoomPathFocus? {
    let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let standardized = (trimmed as NSString).standardizingPath
    return RoomPathFocus(
      path: standardized,
      displayName: displayName(for: standardized, relativeTo: roots),
      sourceTileID: sourceTileID
    )
  }

  public static func displayName(for path: String, relativeTo roots: [String]) -> String {
    let standardized = (path as NSString).standardizingPath
    for root in roots {
      let trimmed = root.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { continue }
      let base = (trimmed as NSString).standardizingPath
      if standardized == base {
        return (standardized as NSString).lastPathComponent
      }
      let prefix = base.hasSuffix("/") ? base : base + "/"
      if standardized.hasPrefix(prefix) {
        return String(standardized.dropFirst(prefix.count))
      }
    }
    return (standardized as NSString).lastPathComponent
  }
}
