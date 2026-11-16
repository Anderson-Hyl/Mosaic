import Foundation

public enum GrokTaskSessionError: Error, Equatable, LocalizedError, Sendable {
  case invalidSessionFile
  case invalidWorkingDirectory
  case sessionFileUnavailable
  case invalidHeader
  case sessionIDMismatch
  case workingDirectoryMismatch

  public var errorDescription: String? {
    "The Grok session does not match this Task conversation. It has not been replaced."
  }
}

/// The exact Grok session for an id Mosaic chose with `grok -s`: the file is
/// `<sessions>/<encoded cwd>/<id>/summary.json`, and its `info` names the same
/// id and working directory.
public struct GrokTaskSessionReference: Equatable, Sendable {
  public let sessionID: UUID
  public let sessionFile: String
  public let workingDirectory: String

  public static var defaultSessionsRoot: URL {
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".grok/sessions")
  }

  public init(sessionID: UUID, sessionFile file: String, workingDirectory: String) throws {
    guard file.hasPrefix("/"), !file.contains("\0") else { throw GrokTaskSessionError.invalidSessionFile }
    guard workingDirectory.hasPrefix("/"), !workingDirectory.contains("\0") else {
      throw GrokTaskSessionError.invalidWorkingDirectory
    }
    let url = URL(fileURLWithPath: file)
    guard url.lastPathComponent == "summary.json",
      url.deletingLastPathComponent().lastPathComponent.lowercased() == sessionID.uuidString.lowercased()
    else { throw GrokTaskSessionError.sessionIDMismatch }
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: file),
      attributes[.type] as? FileAttributeType == .typeRegular,
      let handle = FileHandle(forReadingAtPath: file)
    else { throw GrokTaskSessionError.sessionFileUnavailable }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: 1 << 20),
      let summary = try? JSONDecoder().decode(Summary.self, from: data)
    else { throw GrokTaskSessionError.invalidHeader }
    guard summary.info.id == sessionID else { throw GrokTaskSessionError.sessionIDMismatch }
    guard Self.canonical(summary.info.cwd) == Self.canonical(workingDirectory) else {
      throw GrokTaskSessionError.workingDirectoryMismatch
    }
    self.sessionID = sessionID
    self.sessionFile = file
    self.workingDirectory = workingDirectory
  }

  /// The `summary.json` of exactly this id, validated against the working
  /// directory. Nil when none or more than one candidate validates.
  public static func locate(
    sessionID: UUID, workingDirectory: String, sessionsRoot: URL = defaultSessionsRoot
  ) -> GrokTaskSessionReference? {
    let id = sessionID.uuidString.lowercased()
    guard let folders = try? FileManager.default.contentsOfDirectory(atPath: sessionsRoot.path) else { return nil }
    var found: [GrokTaskSessionReference] = []
    for folder in folders {
      let file = sessionsRoot.appendingPathComponent(folder).appendingPathComponent(id)
        .appendingPathComponent("summary.json").path
      guard let reference = try? GrokTaskSessionReference(
        sessionID: sessionID, sessionFile: file, workingDirectory: workingDirectory)
      else { continue }
      found.append(reference)
    }
    return found.count == 1 ? found[0] : nil
  }

  private static func canonical(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  private struct Summary: Decodable {
    struct Info: Decodable {
      var id: UUID
      var cwd: String
    }
    var info: Info
  }
}

/// Folders the user has trusted in Grok (`~/.grok/trusted_folders.toml`). Grok
/// does not start a project's MCP servers in an untrusted folder, so a Task
/// refuses to launch there instead of waiting for a bridge that never starts.
public enum GrokTrustedFolders {
  public static var defaultFile: URL {
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".grok/trusted_folders.toml")
  }

  /// True when `directory`, or one of its ancestors, is recorded as trusted.
  public static func isTrusted(_ directory: String, file: URL = defaultFile) -> Bool {
    guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
    let target = canonical(directory)
    var trusted: Set<String> = []
    var current: String?
    for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("[folders.\""), line.hasSuffix("\"]") {
        current = String(line.dropFirst("[folders.\"".count).dropLast(2))
          .replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
      } else if line.hasPrefix("[") {
        current = nil
      } else if let folder = current, line.replacingOccurrences(of: " ", with: "") == "trusted=true" {
        trusted.insert(canonical(folder))
      }
    }
    var path = target
    while true {
      if trusted.contains(path) { return true }
      let parent = (path as NSString).deletingLastPathComponent
      if parent == path || parent.isEmpty { return false }
      path = parent
    }
  }

  private static func canonical(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
  }
}
