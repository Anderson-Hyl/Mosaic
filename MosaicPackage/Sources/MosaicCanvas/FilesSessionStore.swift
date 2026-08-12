import Foundation
import MosaicCore

/// Runtime state of files tiles that must survive a canvas rebuild: which
/// folders the user has expanded, and the room's directory fallback.
///
/// Nothing here is durable — the configured root and the selected file ride in
/// the tile's content — and unlike a terminal there is no process to keep
/// alive, so the store is a plain dictionary with the same close-on-delete
/// wiring as the other session stores.
@MainActor
public final class FilesSessionStore {
  /// The loaded room's directory: the base for tiles outside every workspace.
  public var defaultDirectory: String?

  private var expanded: [CanvasNodeID: Set<String>] = [:]

  public init() {}

  public func expandedPaths(for id: CanvasNodeID) -> Set<String> {
    expanded[id] ?? []
  }

  public func setExpanded(_ path: String, _ isExpanded: Bool, for id: CanvasNodeID) {
    var paths = expanded[id] ?? []
    if isExpanded {
      paths.insert(path)
    } else {
      paths.remove(path)
    }
    expanded[id] = paths
  }

  public func close(_ id: CanvasNodeID) {
    expanded[id] = nil
  }

  public func closeSessions(for ids: some Collection<CanvasNodeID>) {
    for id in ids { close(id) }
  }

  public func closeAll() {
    expanded = [:]
  }
}
