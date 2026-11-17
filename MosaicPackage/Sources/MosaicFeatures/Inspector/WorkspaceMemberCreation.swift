import MosaicCore

enum WorkspaceMemberCreation {
  struct Choice: Equatable, Sendable {
    var kind: CanvasNodeKind
    var agent: AgentTool?
    var title: String
  }

  static var choices: [Choice] {
    [Choice(kind: .note, title: "Note"), Choice(kind: .terminal, title: "Shell"),
      Choice(kind: .files, title: "Files"), Choice(kind: .git, title: "Git")]
      + AgentTool.tileChoices.map { Choice(kind: .agent, agent: $0, title: $0.title) }
  }

  static func frame(kind: CanvasNodeKind, workspace: CanvasWorkspace,
    workspaces: [CanvasWorkspace], nodes: [CanvasNode], near point: CanvasPoint? = nil) -> CanvasRect? {
    guard let anchor = workspace.anchor else { return nil }
    let anchors = workspaces.compactMap(\.anchor)
    guard anchors.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
    let occupied = nodes.map(\.frame) + anchors.map {
      CanvasRect(x: $0.x - 40, y: $0.y - 40, width: 80, height: 80)
    }
    guard occupied.allSatisfy(finite) else { return nil }
    let size = defaultSize(for: kind)
    let center = point ?? CanvasPoint(x: anchor.x + 80 + size.width / 2, y: anchor.y)
    guard center.x.isFinite, center.y.isFinite else { return nil }
    let frame = CanvasFeature.freeFrame(size: size,
      near: center, avoiding: occupied)
    guard finite(frame), !occupied.contains(where: { $0.intersects(frame.expanded(by: 20)) }) else { return nil }
    return frame
  }

  private static func finite(_ frame: CanvasRect) -> Bool {
    frame.minX.isFinite && frame.minY.isFinite && frame.maxX.isFinite && frame.maxY.isFinite
      && frame.width.isFinite && frame.height.isFinite
  }
}
