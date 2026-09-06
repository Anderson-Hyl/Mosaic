import Foundation
import MosaicCanvas
import MosaicCore

enum WorkspaceRadialLayout {
  static func frames(workspaceID: UUID, nodes: [CanvasNode], workspaces: [CanvasWorkspace]) -> [CanvasNodeFrameUpdate]? {
    let matches = workspaces.filter { $0.id == workspaceID }
    guard matches.count == 1, let anchor = matches.first?.anchor,
      anchor.x.isFinite, anchor.y.isFinite,
      Set(nodes.map(\.id)).count == nodes.count,
      nodes.allSatisfy({ finite($0.frame) }) else { return nil }
    let members = nodes.filter { $0.workspaceID == workspaceID }
    guard !members.isEmpty else { return [] }
    guard members.allSatisfy({ !$0.frame.isEmpty }) else { return nil }
    let otherHubs = workspaces.filter { $0.id != workspaceID }.compactMap { $0.anchor }.map {
      CanvasRect(x: $0.x - 40, y: $0.y - 40, width: 80, height: 80)
    }
    let obstacles = nodes.filter { $0.workspaceID != workspaceID }.map(\.frame) + otherHubs
    guard obstacles.allSatisfy(finite) else { return nil }
    let diameter = members.map { hypot($0.frame.width, $0.frame.height) }.max() ?? 0
    let spacing = 48.0
    let separationRadius = members.count > 1
      ? (diameter + spacing) / (2 * sin(.pi / Double(members.count))) : 0
    let minimumRadius = max(80 + diameter / 2, separationRadius)
    guard minimumRadius.isFinite else { return nil }
    for attempt in 0..<16 {
      let radius = minimumRadius + Double(attempt) * (diameter + spacing)
      let updates = members.enumerated().map { index, member in
        let angle = Double(index) * 2 * .pi / Double(members.count)
        return CanvasNodeFrameUpdate(id: member.id, frame: CanvasRect(
          x: anchor.x + cos(angle) * radius - member.frame.width / 2,
          y: anchor.y + sin(angle) * radius - member.frame.height / 2,
          width: member.frame.width, height: member.frame.height))
      }
      guard updates.allSatisfy({ finite($0.frame) }) else { return nil }
      if updates.allSatisfy({ update in
        !obstacles.contains { $0.intersects(update.frame.expanded(by: spacing / 2)) }
      }) {
        return zip(updates, members).compactMap { update, member in
          update.frame == member.frame ? nil : update
        }
      }
    }
    return nil
  }

  private static func finite(_ frame: CanvasRect) -> Bool {
    [frame.minX, frame.minY, frame.maxX, frame.maxY, frame.width, frame.height].allSatisfy(\.isFinite)
      && frame.width >= 0 && frame.height >= 0
  }
}
