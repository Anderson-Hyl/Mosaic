import Foundation

public enum LobbyGraduate {
  public static let splitRoomItemID = "mosaic.graduate.split-room"
  public static let encloseWorkspaceItemID = "mosaic.graduate.enclose-workspace"
  public static let enclosePadding: Double = 12

  public static func encloseFrame<S: Sequence>(
    tiles: S,
    padding: Double = enclosePadding,
    titleInset: Double = WorkspaceLayout.titleInset
  ) -> CanvasRect? where S.Element == CanvasRect {
    var union: CanvasRect?
    for frame in tiles {
      union = union.map { $0.union(frame) } ?? frame
    }
    guard let union, !union.isEmpty else { return nil }
    return CanvasRect(
      x: union.minX - padding,
      y: union.minY - titleInset - padding,
      width: union.width + padding * 2,
      height: union.height + titleInset + padding * 2
    )
  }
}
