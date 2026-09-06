import Foundation
import MosaicCore

enum WorkspaceQuickCreation {
  static func defaults(
    nodes: [CanvasNode], workspaces: [CanvasWorkspace], roomDirectory: String?
  ) -> (name: String, directory: String?) {
    let paths = nodes.map {
      TileDirectory.resolvedLaunch(node: $0, workspaces: workspaces, room: roomDirectory)
    }
    let common = paths.first.flatMap { $0 }.flatMap { first in
      paths.allSatisfy { $0 == first } ? first : nil
    }
    let leaf = common.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
    let base = leaf.isEmpty || leaf == "/" ? "New Workspace" : leaf
    let names = Set(workspaces.map(\.name))
    var name = base
    var suffix = 2
    while names.contains(name) {
      name = "\(base) \(suffix)"
      suffix += 1
    }
    // Never borrow the active workspace's directory for an unrelated selection.
    return (name, common ?? roomDirectory)
  }
}
