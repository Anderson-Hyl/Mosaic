import Foundation

public enum CodexTaskSessionError: Error, Equatable, LocalizedError, Sendable {
  case invalidSessionFile
  case invalidWorkingDirectory
  case sessionFileUnavailable
  case invalidHeader
  case sessionIDMismatch
  case workingDirectoryMismatch

  public var errorDescription: String? {
    "The Codex session file does not match this Task conversation. It has not been replaced."
  }
}

/// The exact Codex rollout file for a session id: name `rollout-<stamp>-<uuid>.jsonl`,
/// first line `session_meta` with the same id and working directory.
public struct CodexTaskSessionReference: Equatable, Sendable {
  public let sessionID: UUID
  public let sessionFile: String
  public let workingDirectory: String

  public static var defaultSessionsRoot: URL {
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex/sessions")
  }

  public init(sessionID: UUID, sessionFile file: String, workingDirectory: String) throws {
    guard file.hasPrefix("/"), !file.contains("\0") else { throw CodexTaskSessionError.invalidSessionFile }
    guard workingDirectory.hasPrefix("/"), !workingDirectory.contains("\0") else {
      throw CodexTaskSessionError.invalidWorkingDirectory
    }
    let name = (file as NSString).lastPathComponent.lowercased()
    guard name.hasPrefix("rollout-"), name.hasSuffix("-" + sessionID.uuidString.lowercased() + ".jsonl") else {
      throw CodexTaskSessionError.sessionIDMismatch
    }
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: file),
      attributes[.type] as? FileAttributeType == .typeRegular,
      let handle = FileHandle(forReadingAtPath: file)
    else { throw CodexTaskSessionError.sessionFileUnavailable }
    defer { try? handle.close() }
    // The header carries the base instructions (about 22 KB today). Bound the read.
    guard let prefix = try? handle.read(upToCount: 1 << 20), let newline = prefix.firstIndex(of: 0x0A),
      let header = try? JSONDecoder().decode(Header.self, from: prefix[..<newline]),
      header.type == "session_meta"
    else { throw CodexTaskSessionError.invalidHeader }
    guard header.payload.id == sessionID else { throw CodexTaskSessionError.sessionIDMismatch }
    guard Self.canonical(header.payload.cwd) == Self.canonical(workingDirectory) else {
      throw CodexTaskSessionError.workingDirectoryMismatch
    }
    self.sessionID = sessionID
    self.sessionFile = file
    self.workingDirectory = workingDirectory
  }

  /// The rollout whose file name carries exactly this id, validated against the
  /// working directory. Nil when none or more than one candidate validates.
  public static func locate(
    sessionID: UUID, workingDirectory: String, sessionsRoot: URL = defaultSessionsRoot
  ) -> CodexTaskSessionReference? {
    let suffix = "-" + sessionID.uuidString.lowercased() + ".jsonl"
    // Relative paths keep the caller's spelling of the root (the URL walker
    // would resolve `/var` to `/private/var`, so the stored path would drift).
    guard let walker = FileManager.default.enumerator(atPath: sessionsRoot.path) else { return nil }
    var found: [CodexTaskSessionReference] = []
    for case let relative as String in walker {
      let name = (relative as NSString).lastPathComponent.lowercased()
      guard name.hasPrefix("rollout-"), name.hasSuffix(suffix),
        let reference = try? CodexTaskSessionReference(
          sessionID: sessionID, sessionFile: sessionsRoot.appendingPathComponent(relative).path,
          workingDirectory: workingDirectory)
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

  private struct Header: Decodable {
    struct Payload: Decodable {
      var id: UUID
      var cwd: String
    }
    var type: String
    var payload: Payload
  }
}

/// What the Codex MCP bridge reports after a blocking review returns.
public struct CodexReviewDelivery: Equatable, Sendable {
  public let handoff: TaskReviewHandoff
  public let decision: TaskReviewDecision
  public let planPath: String
  public let sha256: String
  public let feedback: String

  public init(
    handoff: TaskReviewHandoff, decision: TaskReviewDecision, planPath: String,
    sha256: String, feedback: String
  ) {
    self.handoff = handoff
    self.decision = decision
    self.planPath = planPath
    self.sha256 = sha256
    self.feedback = feedback
  }
}
