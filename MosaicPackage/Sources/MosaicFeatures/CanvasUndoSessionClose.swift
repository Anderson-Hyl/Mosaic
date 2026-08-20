import MosaicCanvas
import MosaicCore

enum CanvasUndoSessionClose {
  static func removedSurfaceIDs(
    before: some Sequence<CanvasNode>,
    after: some Sequence<CanvasNode>,
    ignoring: Set<CanvasNodeID> = []
  ) -> Set<CanvasNodeID> {
    let watched = Set(
      before
        .filter { $0.kind == .web || $0.kind == .windowStream }
        .map(\.id)
    )
    let remaining = Set(after.map(\.id))
    return watched.subtracting(remaining).subtracting(ignoring)
  }

  @MainActor
  static func closeRemoved(
    before: some Sequence<CanvasNode>,
    after: some Sequence<CanvasNode>,
    windowStreams: WindowStreamSessionStore,
    webSessions: WebSessionStore,
    ignoring: Set<CanvasNodeID> = []
  ) {
    for id in removedSurfaceIDs(before: before, after: after, ignoring: ignoring) {
      windowStreams.close(id)
      webSessions.close(id)
    }
  }
}
