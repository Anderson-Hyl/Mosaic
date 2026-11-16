import Foundation

public enum ClaudeTaskSessionError: Error, Equatable, LocalizedError, Sendable {
  case invalidSessionFile
  case invalidWorkingDirectory
  case sessionFileUnavailable
  case invalidHeader
  case sessionIDMismatch
  case workingDirectoryMismatch

  public var errorDescription: String? {
    "The Claude session does not match this Task conversation. It has not been replaced."
  }
}

/// The exact Claude Code transcript for an id Mosaic chose with `--session-id`:
/// `<config dir>/projects/<slug>/<id>.jsonl`. Every record that names a session
/// names this id, and the first record that carries a `cwd` carries the Task's
/// working directory.
public struct ClaudeTaskSessionReference: Equatable, Sendable {
  public let sessionID: UUID
  public let sessionFile: String
  public let workingDirectory: String

  /// Claude's own default: `$CLAUDE_CONFIG_DIR`, else `~/.claude`. The Mosaic
  /// app often lacks the shell's `CLAUDE_CONFIG_DIR`, so the bridge also
  /// reports the directory its Claude process uses.
  public static func configDirectories(extra: [String] = [], environment: [String: String] = ProcessInfo.processInfo.environment) -> [URL] {
    var paths = extra
    if let configured = environment["CLAUDE_CONFIG_DIR"] { paths.append(configured) }
    paths.append(NSHomeDirectory() + "/.claude")
    var seen = Set<String>()
    return paths.compactMap { path in
      guard path.hasPrefix("/"), !path.contains("\0"), seen.insert(path).inserted else { return nil }
      return URL(fileURLWithPath: path)
    }
  }

  public init(sessionID: UUID, sessionFile file: String, workingDirectory: String) throws {
    guard file.hasPrefix("/"), !file.contains("\0") else { throw ClaudeTaskSessionError.invalidSessionFile }
    guard workingDirectory.hasPrefix("/"), !workingDirectory.contains("\0") else {
      throw ClaudeTaskSessionError.invalidWorkingDirectory
    }
    guard (file as NSString).lastPathComponent.lowercased() == sessionID.uuidString.lowercased() + ".jsonl" else {
      throw ClaudeTaskSessionError.sessionIDMismatch
    }
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: file),
      attributes[.type] as? FileAttributeType == .typeRegular,
      let handle = FileHandle(forReadingAtPath: file)
    else { throw ClaudeTaskSessionError.sessionFileUnavailable }
    defer { try? handle.close() }
    guard let prefix = try? handle.read(upToCount: 1 << 20), !prefix.isEmpty else {
      throw ClaudeTaskSessionError.invalidHeader
    }
    var directory: String?
    for line in prefix.split(separator: 0x0A) {
      guard let record = try? JSONDecoder().decode(Record.self, from: line) else { continue }
      if let named = record.sessionId, UUID(uuidString: named) != sessionID {
        throw ClaudeTaskSessionError.sessionIDMismatch
      }
      if directory == nil, let cwd = record.cwd { directory = cwd }
    }
    guard let directory else { throw ClaudeTaskSessionError.invalidHeader }
    guard Self.canonical(directory) == Self.canonical(workingDirectory) else {
      throw ClaudeTaskSessionError.workingDirectoryMismatch
    }
    self.sessionID = sessionID
    self.sessionFile = file
    self.workingDirectory = workingDirectory
  }

  /// The transcript named exactly `<id>.jsonl` under one of `configDirectories`,
  /// validated against the working directory. Nil when none or more than one validates.
  public static func locate(
    sessionID: UUID, workingDirectory: String, configDirectories: [URL] = configDirectories()
  ) -> ClaudeTaskSessionReference? {
    let name = sessionID.uuidString.lowercased() + ".jsonl"
    var found: [ClaudeTaskSessionReference] = []
    for directory in configDirectories {
      let projects = directory.appendingPathComponent("projects")
      guard let slugs = try? FileManager.default.contentsOfDirectory(atPath: projects.path) else { continue }
      for slug in slugs {
        let file = projects.appendingPathComponent(slug).appendingPathComponent(name).path
        if let reference = try? ClaudeTaskSessionReference(
          sessionID: sessionID, sessionFile: file, workingDirectory: workingDirectory)
        {
          found.append(reference)
        }
      }
    }
    // The same file can be reached through two spellings of one directory.
    var unique: [String: ClaudeTaskSessionReference] = [:]
    for reference in found { unique[canonical(reference.sessionFile)] = reference }
    return unique.count == 1 ? unique.values.first : nil
  }

  private static func canonical(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  private struct Record: Decodable {
    var sessionId: String?
    var cwd: String?
  }
}
