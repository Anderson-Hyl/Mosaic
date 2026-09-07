import Foundation

public enum WorkspacePortLampKind: Equatable, Sendable {
  case waiting
  case lagging
  case exited
  case running
  case idle
}

public enum WorkspacePortLamp {
  public static func resolve(
    status: TileAttentionStatus,
    isDirectoryLagging: Bool,
    carriesProcess: Bool = true
  ) -> WorkspacePortLampKind {
    if status == .waiting { return .waiting }
    if isDirectoryLagging { return .lagging }
    guard carriesProcess else { return .idle }
    switch status {
    case .succeeded, .failed:
      return .exited
    case .running:
      return .running
    case .quiet, .waiting:
      return .idle
    }
  }

  public static func resolve(
    status: TileAttentionStatus?,
    isDirectoryLagging: Bool,
    kind: CanvasNodeKind
  ) -> WorkspacePortLampKind {
    resolve(
      status: status ?? .quiet,
      isDirectoryLagging: isDirectoryLagging,
      carriesProcess: kind.carriesProcess
    )
  }
}
