import Foundation

/// Which conversation a running agent process is using, read only from what
/// the process itself shows: its arguments, the session files it holds open,
/// or a session store row keyed by its pid. Never a folder or recency guess.
///
/// Continue in Task resumes the conversation it names, so a wrong answer would
/// stop the user's live work and attach the Task to another transcript. Any
/// doubt (no evidence, or more than one id) is `nil`.
public enum LiveSessionEvidence {
  /// The one session id the processes show for `tool`, or nil.
  /// - Parameters:
  ///   - processes: the tile's PTY process tree.
  ///   - openFiles: absolute paths of files those processes hold open.
  ///   - grokSessionIDs: ids from Grok's active-session rows whose pid is in the tree.
  public static func sessionID(
    tool: AgentTool,
    processes: [AgentHostDiscovery.ProcessSnapshot],
    openFiles: [String],
    grokSessionIDs: Set<UUID> = []
  ) -> UUID? {
    var found: Set<UUID> = []
    for process in processes where AgentTool.hosted(in: process) == tool {
      if let id = argumentSessionID(tool: tool, arguments: process.arguments) { found.insert(id) }
    }
    for path in openFiles {
      if let id = fileSessionID(tool: tool, path: path) { found.insert(id) }
    }
    if tool == .grok { found.formUnion(grokSessionIDs) }
    return found.count == 1 ? found.first : nil
  }

  static func argumentSessionID(tool: AgentTool, arguments: [String]) -> UUID? {
    if let id = AgentTool.sessionID(inArguments: arguments) { return id }
    guard tool == .grok else { return nil }
    // Grok's short forms: `-s <id>` (fresh, Mosaic-chosen) and `-r <id>` (resume).
    for (index, argument) in arguments.enumerated() where argument == "-s" || argument == "-r" {
      let next = arguments.index(after: index)
      if next < arguments.endIndex, let id = UUID(uuidString: arguments[next]) { return id }
    }
    return nil
  }

  /// A session file that names its own id: Codex `rollout-<time>-<uuid>.jsonl`,
  /// Claude `<uuid>.jsonl` under `.claude/projects`, Grok `<uuid>/…` under
  /// `.grok/sessions`.
  static func fileSessionID(tool: AgentTool, path: String) -> UUID? {
    let url = URL(fileURLWithPath: path)
    let name = url.lastPathComponent
    switch tool {
    case .codex:
      guard name.hasPrefix("rollout-"), name.hasSuffix(".jsonl"), path.contains("/.codex/") else { return nil }
      let stem = name.dropLast(".jsonl".count)
      guard stem.count >= 36 else { return nil }
      return UUID(uuidString: String(stem.suffix(36)))
    case .claude:
      guard name.hasSuffix(".jsonl"), path.contains("/projects/") else { return nil }
      return UUID(uuidString: String(name.dropLast(".jsonl".count)))
    case .grok:
      guard path.contains("/.grok/sessions/") else { return nil }
      return UUID(uuidString: url.deletingLastPathComponent().lastPathComponent)
    default:
      return nil
    }
  }
}
