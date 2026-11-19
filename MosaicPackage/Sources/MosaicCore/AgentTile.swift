import Darwin
import Foundation

/// Durable state of an agent tile, riding in `content`.
///
/// Legacy tiles store just the CLI name (`claude`). A session UUID is stored
/// only when it differs from the tile's own id — Codex assigns its own, and a
/// tile that adopted an existing conversation keeps that id.
public struct AgentTileConfiguration: Equatable, Sendable, Codable {
  public var tool: AgentTool
  public var sessionID: UUID?
  /// Grok keys transcripts by this folder, which can differ from the tile's
  /// room/workspace path when the session was started after `cd` or relocated.
  public var workingDirectory: String?
  public var profile: AgentProfile?
  public var requiresExplicitResume: Bool?
  public var sessionFile: String?
  /// The user-named CLI line of a `.generic` Task owner (see `GenericTaskCommand`).
  public var command: String?

  public init(tool: AgentTool, sessionID: UUID? = nil, workingDirectory: String? = nil,
    profile: AgentProfile? = nil, requiresExplicitResume: Bool? = nil, sessionFile: String? = nil,
    command: String? = nil) {
    self.tool = tool
    self.sessionID = sessionID
    self.workingDirectory = AgentSessionLocator.trimmedPath(workingDirectory)
    self.profile = profile
    self.requiresExplicitResume = requiresExplicitResume == true ? true : nil
    self.sessionFile = sessionFile
    self.command = command
  }

  public static func parse(content: String) -> AgentTileConfiguration? {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let tool = AgentTool(rawValue: trimmed) {
      return AgentTileConfiguration(tool: tool)
    }
    guard let data = trimmed.data(using: .utf8),
      let configuration = try? JSONDecoder().decode(AgentTileConfiguration.self, from: data)
    else { return nil }
    return AgentTileConfiguration(
      tool: configuration.tool,
      sessionID: configuration.sessionID,
      workingDirectory: configuration.workingDirectory,
      profile: configuration.profile,
      requiresExplicitResume: configuration.requiresExplicitResume,
      sessionFile: configuration.sessionFile,
      command: configuration.command
    )
  }

  public var contentValue: String {
    guard sessionID != nil || sessionFile != nil || workingDirectory != nil || profile != nil
      || requiresExplicitResume == true || command != nil else { return tool.rawValue }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(self) else { return tool.rawValue }
    return String(decoding: data, as: UTF8.self)
  }

  public func forgettingSession() -> AgentTileConfiguration {
    AgentTileConfiguration(tool: tool, profile: profile, command: command)
  }

  public func preservingProfile(from existing: AgentTileConfiguration?) -> Self {
    var result = self
    result.profile = existing?.profile ?? profile
    return result
  }

  enum CodingKeys: String, CodingKey {
    case tool
    case sessionID
    case workingDirectory
    case profile
    case requiresExplicitResume
    case sessionFile
    case command
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(tool, forKey: .tool)
    try container.encodeIfPresent(sessionID, forKey: .sessionID)
    try container.encodeIfPresent(workingDirectory, forKey: .workingDirectory)
    try container.encodeIfPresent(profile, forKey: .profile)
    try container.encodeIfPresent(requiresExplicitResume, forKey: .requiresExplicitResume)
    try container.encodeIfPresent(sessionFile, forKey: .sessionFile)
    try container.encodeIfPresent(command, forKey: .command)
  }
}

extension AgentTool {
  /// The line typed into a fresh shell to enter this agent.
  ///
  /// Claude accepts a predetermined UUID. Grok assigns its own id, so a first
  /// start is just `grok` (with `--cwd` so the transcript lands where we look)
  /// and a later start is `--resume`. Codex is the same shape without `--cwd`.
  /// Pi recovery needs its exact file; missing or mismatched references return nil.
  public func startupCommand(
    sessionID: UUID,
    resuming: Bool,
    workingDirectory: String? = nil,
    sessionFile: String? = nil
  ) -> String? {
    let id = sessionID.uuidString.lowercased()
    switch self {
    case .claude:
      return resuming ? "claude --resume \(id)" : "claude --session-id \(id)"
    case .grok:
      let launch = grokLaunch(workingDirectory: workingDirectory)
      return resuming ? "\(launch) --resume \(id)" : launch
    case .codex:
      return resuming ? "codex resume \(id)" : "codex"
    case .generic:
      // A user-named CLI has no validated session: Mosaic never types a resume line for it.
      return nil
    case .kiro:
      return resuming ? "kiro-cli chat --resume-id \(KiroTaskSessionReference.nativeID(sessionID))" : "kiro-cli chat"
    case .pi:
      guard resuming else { return "pi --session-id \(id)" }
      guard let sessionFile, let workingDirectory,
        (try? PiTaskSessionReference(
          sessionID: sessionID, sessionFile: sessionFile, workingDirectory: workingDirectory
        )) != nil,
        let quoted = AgentLaunch.terminalQuoted(sessionFile)
      else { return nil }
      return "pi --session \(quoted)"
    case .prime:
      // Prime cannot be given a session id on first start. A later start must
      // name the exact saved session file, never "latest" or `--continue`.
      guard resuming else { return "prime-agent" }
      guard let sessionFile, let workingDirectory,
        (try? PrimeTaskSessionReference(
          sessionID: sessionID, sessionFile: sessionFile, workingDirectory: workingDirectory
        )) != nil,
        let quoted = AgentLaunch.terminalQuoted(sessionFile)
      else { return nil }
      return "prime-agent --resume \(quoted)"
    }
  }

  private func grokLaunch(workingDirectory: String?) -> String {
    guard let workingDirectory, let quoted = AgentLaunch.shellQuoted(workingDirectory)
    else { return "grok" }
    return "grok --cwd \(quoted)"
  }
}

/// How Mosaic finds each CLI's on-disk conversation so a tile can resume
/// after the app — and the PTY — went away.
public struct AgentSessionLocator: Equatable, Sendable {
  public var homeDirectory: URL

  /// Codex cannot be given a session id on first start. After a crash we
  /// adopt the newest CLI session in this folder, but only if it is recent
  /// enough to be the one this tile was just running.
  public static let adoptionWindow: TimeInterval = 48 * 60 * 60

  public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
    self.homeDirectory = homeDirectory
  }

  public func transcriptExists(
    tool: AgentTool,
    sessionID: UUID,
    workingDirectory: String?
  ) -> Bool {
    let id = sessionID.uuidString.lowercased()
    let cwd = resolvedWorkingDirectory(workingDirectory)
    switch tool {
    case .claude:
      return claudeTranscriptExists(sessionID: id, workingDirectory: cwd)
    case .grok:
      return grokTranscriptExists(sessionID: id, workingDirectory: cwd)
    case .codex:
      return codexTranscriptExists(sessionID: id)
    case .pi, .prime, .kiro, .generic:
      return false
    }
  }

  public func runningGrokSessionID(
    workingDirectory: String?,
    excluding bound: Set<UUID> = []
  ) -> UUID? {
    guard let cwd = resolvedWorkingDirectory(workingDirectory) else { return nil }
    let rows = grokActiveSessions()
    let matches = rows.compactMap { row -> (UUID, String)? in
      guard Self.normalizedPath(row.cwd) == cwd else { return nil }
      guard let id = UUID(uuidString: row.sessionID), !bound.contains(id) else { return nil }
      return (id, row.openedAt ?? "")
    }
    return matches.max(by: { $0.1 < $1.1 })?.0
  }

  public func grokSessionID(matchingPids pids: Set<Int32>) -> UUID? {
    grokSession(matchingPids: pids)?.sessionID
  }

  /// Every distinct Grok session id whose active-session row names one of
  /// `pids`. More than one means the process cannot be tied to a single
  /// conversation; callers that need exactness must treat that as unknown.
  public func grokSessionIDs(matchingPids pids: Set<Int32>) -> Set<UUID> {
    guard !pids.isEmpty else { return [] }
    return Set(grokActiveSessions().compactMap { row in
      pids.contains(row.pid) ? UUID(uuidString: row.sessionID) : nil
    })
  }

  public func grokSession(matchingPids pids: Set<Int32>) -> LocatedAgentSession? {
    guard !pids.isEmpty else { return nil }
    let matches = grokActiveSessions().compactMap { row -> (UUID, String, String?)? in
      guard pids.contains(row.pid) else { return nil }
      guard let id = UUID(uuidString: row.sessionID) else { return nil }
      return (id, row.openedAt ?? "", Self.trimmedPath(row.cwd))
    }
    guard let best = matches.max(by: { $0.1 < $1.1 }) else { return nil }
    return LocatedAgentSession(sessionID: best.0, workingDirectory: best.2)
  }

  public func grokWorkingDirectory(containing sessionID: UUID) -> String? {
    let id = sessionID.uuidString.lowercased()
    if let cwd = grokActiveSessions().first(where: { $0.sessionID.lowercased() == id }).flatMap({
      Self.trimmedPath($0.cwd)
    }) {
      return cwd
    }
    for rootName in ["sessions", "archived_sessions"] {
      let root = homeDirectory.appendingPathComponent(".grok/\(rootName)", isDirectory: true)
      guard
        let folders = try? FileManager.default.contentsOfDirectory(
          at: root,
          includingPropertiesForKeys: [.isDirectoryKey],
          options: [.skipsHiddenFiles]
        )
      else { continue }
      for folder in folders {
        let values = try? folder.resourceValues(forKeys: [.isDirectoryKey])
        guard values?.isDirectory == true else { continue }
        let candidate = folder.appendingPathComponent(id, isDirectory: true)
        guard FileManager.default.fileExists(atPath: candidate.path) else { continue }
        if let decoded = folder.lastPathComponent.removingPercentEncoding {
          return Self.trimmedPath(decoded)
        }
      }
    }
    return nil
  }

  public func newestGrokSessionID(
    workingDirectory: String?,
    excluding bound: Set<UUID> = [],
    createdAfter: Date
  ) -> UUID? {
    grokSessionID(
      workingDirectory: workingDirectory,
      excluding: bound,
      createdAfter: createdAfter,
      skipLive: false
    )
  }

  public func latestAdoptableGrokSessionID(
    workingDirectory: String?,
    excluding bound: Set<UUID>,
    now: Date = Date()
  ) -> UUID? {
    grokSessionID(
      workingDirectory: workingDirectory,
      excluding: bound,
      createdAfter: now.addingTimeInterval(-Self.adoptionWindow),
      skipLive: true
    )
  }

  public func latestAdoptableCodexSessionID(
    workingDirectory: String?,
    excluding bound: Set<UUID>,
    now: Date = Date()
  ) -> UUID? {
    newestCodexSessionID(
      workingDirectory: workingDirectory,
      excluding: bound,
      createdAfter: now.addingTimeInterval(-Self.adoptionWindow)
    )
  }

  public func newestClaudeSessionID(
    workingDirectory: String?,
    excluding bound: Set<UUID> = [],
    createdAfter: Date
  ) -> UUID? {
    guard let cwd = resolvedWorkingDirectory(workingDirectory) else { return nil }
    let project = homeDirectory
      .appendingPathComponent(".claude/projects", isDirectory: true)
      .appendingPathComponent(Self.claudeProjectSlug(cwd), isDirectory: true)
    guard let contents = try? FileManager.default.contentsOfDirectory(
      at: project,
      includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
      options: [.skipsHiddenFiles]
    ) else { return nil }

    var best: (id: UUID, modified: Date)?
    for url in contents {
      guard url.pathExtension == "jsonl" else { continue }
      let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
      guard values?.isRegularFile == true else { continue }
      guard let modified = values?.contentModificationDate, modified >= createdAfter else {
        continue
      }
      guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else {
        continue
      }
      guard !bound.contains(id) else { continue }
      if best == nil || modified > best!.modified {
        best = (id, modified)
      }
    }
    return best?.id
  }

  public func newestCodexSessionID(
    workingDirectory: String?,
    excluding bound: Set<UUID> = [],
    createdAfter: Date
  ) -> UUID? {
    guard let cwd = resolvedWorkingDirectory(workingDirectory) else { return nil }
    let root = homeDirectory.appendingPathComponent(".codex/sessions", isDirectory: true)
    guard let enumerator = FileManager.default.enumerator(
      at: root,
      includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
      options: [.skipsHiddenFiles]
    ) else { return nil }

    var best: (id: UUID, modified: Date)?
    for case let url as URL in enumerator {
      guard url.pathExtension == "jsonl" else { continue }
      let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
      guard values?.isRegularFile == true else { continue }
      guard let modified = values?.contentModificationDate, modified >= createdAfter else {
        continue
      }
      guard let meta = Self.codexMeta(at: url) else { continue }
      guard meta.originator == "codex-tui" else { continue }
      guard Self.normalizedPath(meta.cwd) == cwd else { continue }
      guard let id = UUID(uuidString: meta.sessionID), !bound.contains(id) else { continue }
      if best == nil || modified > best!.modified {
        best = (id, modified)
      }
    }
    return best?.id
  }

  private func grokSessionID(
    workingDirectory: String?,
    excluding bound: Set<UUID>,
    createdAfter: Date,
    skipLive: Bool
  ) -> UUID? {
    guard let cwd = resolvedWorkingDirectory(workingDirectory) else { return nil }
    let live = skipLive ? liveGrokSessionIDs() : []
    let encoded = Self.grokDirectoryName(cwd)
    let folders = [
      homeDirectory.appendingPathComponent(".grok/sessions/\(encoded)", isDirectory: true),
      homeDirectory.appendingPathComponent(".grok/archived_sessions/\(encoded)", isDirectory: true),
    ]
    var best: (id: UUID, modified: Date)?
    for folder in folders {
      guard let contents = try? FileManager.default.contentsOfDirectory(
        at: folder,
        includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
        options: [.skipsHiddenFiles]
      ) else { continue }
      for url in contents {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
        guard values?.isDirectory == true else { continue }
        guard let modified = values?.contentModificationDate, modified >= createdAfter else {
          continue
        }
        guard let id = UUID(uuidString: url.lastPathComponent), !bound.contains(id) else {
          continue
        }
        if skipLive, live.contains(id.uuidString.lowercased()) { continue }
        if best == nil || modified > best!.modified {
          best = (id, modified)
        }
      }
    }
    return best?.id
  }

  private func resolvedWorkingDirectory(_ path: String?) -> String? {
    Self.normalizedPath(path) ?? Self.normalizedPath(homeDirectory.path)
  }

  private func liveGrokSessionIDs() -> Set<String> {
    Set(
      grokActiveSessions().compactMap { row -> String? in
        guard row.pid > 0, kill(row.pid, 0) == 0 else { return nil }
        return row.sessionID.lowercased()
      }
    )
  }

  private func grokActiveSessions() -> [GrokActiveSession] {
    let url = homeDirectory.appendingPathComponent(".grok/active_sessions.json")
    guard let data = try? Data(contentsOf: url),
      let rows = try? JSONDecoder().decode([GrokActiveSession].self, from: data)
    else { return [] }
    return rows
  }

  private struct GrokActiveSession: Decodable {
    var sessionID: String
    var pid: Int32
    var cwd: String?
    var openedAt: String?

    enum CodingKeys: String, CodingKey {
      case sessionID = "session_id"
      case pid
      case cwd
      case openedAt = "opened_at"
    }
  }

  private func claudeTranscriptExists(sessionID: String, workingDirectory: String?) -> Bool {
    guard let cwd = workingDirectory else { return false }
    let project = homeDirectory
      .appendingPathComponent(".claude/projects", isDirectory: true)
      .appendingPathComponent(Self.claudeProjectSlug(cwd), isDirectory: true)
    let jsonl = project.appendingPathComponent("\(sessionID).jsonl")
    if FileManager.default.fileExists(atPath: jsonl.path) { return true }
    var isDirectory: ObjCBool = false
    let folder = project.appendingPathComponent(sessionID, isDirectory: true)
    return FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory)
      && isDirectory.boolValue
  }

  private func grokTranscriptExists(sessionID: String, workingDirectory: String?) -> Bool {
    if let cwd = workingDirectory {
      let encoded = Self.grokDirectoryName(cwd)
      let live = homeDirectory
        .appendingPathComponent(".grok/sessions", isDirectory: true)
        .appendingPathComponent(encoded, isDirectory: true)
        .appendingPathComponent(sessionID, isDirectory: true)
      if FileManager.default.fileExists(atPath: live.path) { return true }
      let archived = homeDirectory
        .appendingPathComponent(".grok/archived_sessions", isDirectory: true)
        .appendingPathComponent(encoded, isDirectory: true)
        .appendingPathComponent(sessionID, isDirectory: true)
      if FileManager.default.fileExists(atPath: archived.path) { return true }
    }
    guard let id = UUID(uuidString: sessionID) else { return false }
    return grokWorkingDirectory(containing: id) != nil
  }

  private func codexTranscriptExists(sessionID: String) -> Bool {
    let root = homeDirectory.appendingPathComponent(".codex/sessions", isDirectory: true)
    guard let enumerator = FileManager.default.enumerator(
      at: root,
      includingPropertiesForKeys: [.isRegularFileKey],
      options: [.skipsHiddenFiles]
    ) else { return false }
    let needle = "-\(sessionID).jsonl"
    for case let url as URL in enumerator {
      if url.lastPathComponent.lowercased().hasSuffix(needle) { return true }
    }
    return false
  }

  public static func claudeProjectSlug(_ path: String) -> String {
    path.replacingOccurrences(of: "/", with: "-")
  }

  public static func grokDirectoryName(_ path: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
  }

  public static func normalizedPath(_ path: String?) -> String? {
    guard let path = trimmedPath(path) else { return nil }
    let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
    if standardized.count > 1, standardized.hasSuffix("/") {
      return String(standardized.dropLast())
    }
    return standardized
  }

  public static func trimmedPath(_ path: String?) -> String? {
    guard let path else { return nil }
    let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed.count > 1, trimmed.hasSuffix("/") {
      return String(trimmed.dropLast())
    }
    return trimmed
  }

  private struct CodexMeta {
    var sessionID: String
    var cwd: String
    var originator: String
  }

  private static func codexMeta(at url: URL) -> CodexMeta? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: 8 * 1024) else { return nil }
    guard let line = String(data: data, encoding: .utf8)?
      .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
      .first,
      let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
      let payload = json["payload"] as? [String: Any],
      let sessionID = payload["session_id"] as? String,
      let cwd = payload["cwd"] as? String
    else { return nil }
    let originator = payload["originator"] as? String ?? ""
    return CodexMeta(sessionID: sessionID, cwd: cwd, originator: originator)
  }
}

public struct LocatedAgentSession: Equatable, Sendable {
  public var sessionID: UUID
  public var workingDirectory: String?

  public init(sessionID: UUID, workingDirectory: String? = nil) {
    self.sessionID = sessionID
    self.workingDirectory = workingDirectory
  }
}

/// The command a fresh shell should enter, and any content rewrite needed to
/// remember a session Mosaic did not choose itself.
public struct AgentLaunchPlan: Equatable, Sendable {
  public var tool: AgentTool
  public var sessionID: UUID
  public var command: String
  public var content: String
  public var isResuming: Bool

  public init(
    tool: AgentTool,
    sessionID: UUID,
    command: String,
    content: String,
    isResuming: Bool
  ) {
    self.tool = tool
    self.sessionID = sessionID
    self.command = command
    self.content = content
    self.isResuming = isResuming
  }
}

public enum AgentLaunch {
  public static func plan(
    node: CanvasNode,
    workingDirectory: String?,
    boundSessionIDs: Set<UUID> = [],
    locator: AgentSessionLocator = AgentSessionLocator()
  ) -> AgentLaunchPlan? {
    guard var configuration = node.agentConfiguration else { return nil }
    guard configuration.requiresExplicitResume != true else { return nil }
    if configuration.tool == .pi,
      configuration.sessionID != nil || configuration.sessionFile != nil
    {
      return nil
    }
    let implicitID = node.id.rawValue
    let sessionID: UUID
    var content: String
    if let stored = configuration.sessionID {
      sessionID = stored
      content = node.content
    } else if locator.transcriptExists(
      tool: configuration.tool,
      sessionID: implicitID,
      workingDirectory: configuration.workingDirectory ?? workingDirectory
    ) {
      sessionID = implicitID
      content = node.content
    } else if configuration.profile == nil, let adopted = Self.adoptableSessionID(
      for: configuration.tool,
      workingDirectory: configuration.workingDirectory ?? workingDirectory,
      excluding: boundSessionIDs.union([implicitID]),
      locator: locator
    ) {
      configuration.sessionID = adopted
      sessionID = adopted
      content = configuration.contentValue
    } else {
      sessionID = implicitID
      content = node.content
    }

    var directory = configuration.workingDirectory ?? workingDirectory
    if configuration.tool == .grok, let found = locator.grokWorkingDirectory(containing: sessionID) {
      directory = found
      let inherited = AgentSessionLocator.trimmedPath(workingDirectory)
      if found != inherited, configuration.workingDirectory != found {
        configuration.workingDirectory = found
        content = configuration.contentValue
      }
    }

    let resuming =
      configuration.sessionID != nil
      || locator.transcriptExists(
        tool: configuration.tool,
        sessionID: sessionID,
        workingDirectory: directory
      )
    guard var command = configuration.tool.startupCommand(
      sessionID: sessionID, resuming: resuming, workingDirectory: directory,
      sessionFile: configuration.sessionFile
    ) else { return nil }
    if configuration.tool == .claude, let profile = configuration.profile,
      let quoted = terminalQuoted(profile.launchInstructions)
    {
      command += " --append-system-prompt \(quoted)"
    }
    return AgentLaunchPlan(
      tool: configuration.tool,
      sessionID: sessionID,
      command: command,
      content: content,
      isResuming: resuming
    )
  }

  public static func shellQuoted(_ string: String) -> String? {
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    return "'" + trimmed.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// Bash/zsh ANSI-C quoting escapes user control bytes. Bounded continuation
  /// lines avoid the PTY's canonical input limit and reconstruct one argument.
  static func terminalQuoted(_ string: String) -> String? {
    guard !string.contains("\0") else { return nil }
    var chunks: [String] = []
    var chunk = ""
    for scalar in string.unicodeScalars {
      let escaped: String
      switch scalar.value {
      case 39: escaped = "\\'"
      case 92: escaped = "\\\\"
      case 0...31, 127:
        escaped = String(format: "\\x%02x", scalar.value)
      default: escaped = String(scalar)
      }
      if chunk.utf8.count + escaped.utf8.count > 400 {
        chunks.append("$'" + chunk + "'")
        chunk = ""
      }
      chunk += escaped
    }
    chunks.append("$'" + chunk + "'")
    return chunks.joined(separator: "\\\n")
  }

  private static func adoptableSessionID(
    for tool: AgentTool,
    workingDirectory: String?,
    excluding: Set<UUID>,
    locator: AgentSessionLocator
  ) -> UUID? {
    switch tool {
    case .grok:
      nil
    case .codex:
      locator.latestAdoptableCodexSessionID(
        workingDirectory: workingDirectory,
        excluding: excluding
      )
    case .claude, .pi, .prime, .kiro, .generic:
      nil
    }
  }
}
