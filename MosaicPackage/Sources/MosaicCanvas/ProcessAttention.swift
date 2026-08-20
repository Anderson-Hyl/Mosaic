import Darwin
import Foundation

/// Foreground-process-group probe for a PTY (iTerm's `tcgetpgrp` test).
enum ProcessAttention {
  enum Foreground: Equatable {
    case atShell
    case awayFromShell
    case unknown
  }

  static func foreground(fd: Int32, shellPid: pid_t) -> Foreground {
    guard fd >= 0, shellPid > 0 else { return .unknown }
    let fg = tcgetpgrp(fd)
    let shell = getpgid(shellPid)
    guard fg >= 0, shell >= 0 else { return .unknown }
    return fg == shell ? .atShell : .awayFromShell
  }
}