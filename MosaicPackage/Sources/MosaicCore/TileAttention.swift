import Foundation

/// Runtime attention for a process tile (terminal / agent).
///
/// Not persisted, not undoable. Restart is quiet — a "waiting" that survives
/// launch is a lie. Only tiles that host a PTY have a status; web / note /
/// sticky / files / git / rain / windowStream stay out.
public enum TileAttentionStatus: String, Equatable, Sendable {
  /// Default, and the sink of every decay. A login shell sitting at a
  /// prompt is quiet — waiting needs an explicit signal.
  case quiet
  /// Foreground process has left the shell (tcgetpgrp) or recent output.
  case running
  /// BEL, MCP self-report, or (opt-in) heuristic. Leaves on user input.
  case waiting
  /// Process exited 0. Leaves on focus or a short decay.
  case succeeded
  /// Process exited non-zero. Leaves on focus or a short decay.
  case failed
}

/// Closed write set for `mosaic_set_tile_status`. Agents report on themselves;
/// they cannot paint `running` (that is the PTY's job).
public enum TileAttentionReport: String, Equatable, Sendable, CaseIterable {
  case waiting
  case succeeded
  case failed
  case clear
}

extension CanvasNodeKind {
  /// Kinds that can carry a PTY, and therefore an attention status.
  public var carriesProcess: Bool {
    self == .terminal || self == .agent
  }
}
