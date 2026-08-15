import MosaicCore

/// Layout for the tiles Worktree… drops after `git worktree add`.
///
/// Files and Git sit on top as a pair; the shell (agent, or a terminal when
/// no agent was chosen) spans the row beneath. The frames belong inside a
/// workspace bound to the checkout — that region is what gives the shell
/// its working directory.
public enum WorktreeCluster: Sendable {
  public static let padding: Double = 16
  public static let gap: Double = 12
  public static let columnWidth: Double = 500
  public static let inspectHeight: Double = 310
  public static let shellHeight: Double = 250

  public static var workspaceSize: CanvasSize {
    CanvasSize(
      width: padding * 2 + columnWidth * 2 + gap,
      height: WorkspaceLayout.titleInset + padding * 2 + inspectHeight + gap + shellHeight
    )
  }

  public struct Plan: Equatable, Sendable {
    public var workspaceFrame: CanvasRect
    public var filesFrame: CanvasRect
    public var gitFrame: CanvasRect
    public var shellFrame: CanvasRect
  }

  /// Place the cluster near `center`, walking off anything already on the
  /// canvas so the new area does not bury existing work.
  public static func plan(
    near center: CanvasPoint,
    avoiding occupied: [CanvasRect]
  ) -> Plan {
    let workspaceFrame = CanvasFeature.freeFrame(
      size: workspaceSize,
      near: center,
      avoiding: occupied
    )
    return plan(in: workspaceFrame)
  }

  public static func plan(in workspaceFrame: CanvasRect) -> Plan {
    let top = workspaceFrame.minY + WorkspaceLayout.titleInset + padding
    let left = workspaceFrame.minX + padding
    let files = CanvasRect(
      x: left,
      y: top,
      width: columnWidth,
      height: inspectHeight
    )
    let git = CanvasRect(
      x: left + columnWidth + gap,
      y: top,
      width: columnWidth,
      height: inspectHeight
    )
    let shell = CanvasRect(
      x: left,
      y: top + inspectHeight + gap,
      width: columnWidth * 2 + gap,
      height: shellHeight
    )
    return Plan(
      workspaceFrame: workspaceFrame,
      filesFrame: files,
      gitFrame: git,
      shellFrame: shell
    )
  }
}
