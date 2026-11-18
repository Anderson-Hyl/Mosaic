import CryptoKit
import Darwin
import Foundation

public enum KiroTaskSessionError: Error, Equatable, LocalizedError, Sendable {
  case invalidSessionFile
  case invalidWorkingDirectory
  case sessionFileUnavailable
  case invalidHeader
  case sessionIDMismatch
  case workingDirectoryMismatch

  public var errorDescription: String? {
    "The Kiro session does not match this Task conversation. It has not been replaced."
  }
}

/// The exact Kiro CLI session for a Task owner:
/// `~/.kiro/sessions/<first 16 hex of sha256(realpath cwd)>/sess_<uuid>/session.json`.
/// The folder name, the file's `id` and `workspacePaths` must all agree.
public struct KiroTaskSessionReference: Equatable, Sendable {
  public let sessionID: UUID
  /// Absolute path of the session's `session.json`.
  public let sessionFile: String
  public let workingDirectory: String

  public static var defaultSessionsRoot: URL {
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".kiro/sessions")
  }

  /// Kiro's id as it appears on disk and after `--resume-id`.
  public static func nativeID(_ id: UUID) -> String { "sess_" + id.uuidString.lowercased() }

  public static func sessionID(native: String) -> UUID? {
    guard native.hasPrefix("sess_") else { return nil }
    return UUID(uuidString: String(native.dropFirst(5)))
  }

  /// The folder name Kiro uses for a working directory.
  public static func directoryName(workingDirectory: String) -> String {
    let digest = SHA256.hash(data: Data(canonical(workingDirectory).utf8))
    return String(digest.map { String(format: "%02x", $0) }.joined().prefix(16))
  }

  public init(sessionID: UUID, sessionFile file: String, workingDirectory: String) throws {
    guard file.hasPrefix("/"), !file.contains("\0") else { throw KiroTaskSessionError.invalidSessionFile }
    guard workingDirectory.hasPrefix("/"), !workingDirectory.contains("\0") else {
      throw KiroTaskSessionError.invalidWorkingDirectory
    }
    let native = Self.nativeID(sessionID)
    let folder = (file as NSString).deletingLastPathComponent
    guard (file as NSString).lastPathComponent == "session.json",
      (folder as NSString).lastPathComponent == native
    else { throw KiroTaskSessionError.sessionIDMismatch }
    guard ((folder as NSString).deletingLastPathComponent as NSString).lastPathComponent
      == Self.directoryName(workingDirectory: workingDirectory)
    else { throw KiroTaskSessionError.workingDirectoryMismatch }
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: file),
      attributes[.type] as? FileAttributeType == .typeRegular,
      let data = FileManager.default.contents(atPath: file), data.count <= 1 << 20
    else { throw KiroTaskSessionError.sessionFileUnavailable }
    guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
      throw KiroTaskSessionError.invalidHeader
    }
    guard header.id == native else { throw KiroTaskSessionError.sessionIDMismatch }
    guard header.workspacePaths.contains(where: { Self.canonical($0) == Self.canonical(workingDirectory) }) else {
      throw KiroTaskSessionError.workingDirectoryMismatch
    }
    self.sessionID = sessionID
    self.sessionFile = file
    self.workingDirectory = workingDirectory
  }

  /// The one session of this folder whose `.lock` names a process in `pids`
  /// (the bridge's ancestors inside the owner's terminal) and whose
  /// `session.json` validates. Sessions without a readable lock are skipped.
  /// Nil when none or more than one qualifies: a kiro-cli holding several
  /// sessions in one folder cannot be told apart.
  public static func locate(
    pids: Set<Int32>, workingDirectory: String,
    sessionsRoot: URL = defaultSessionsRoot
  ) -> KiroTaskSessionReference? {
    let folder = sessionsRoot.appendingPathComponent(directoryName(workingDirectory: workingDirectory))
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
    var found: [KiroTaskSessionReference] = []
    for name in names.sorted() {
      guard let id = sessionID(native: name) else { continue }
      let directory = folder.appendingPathComponent(name)
      guard let lock = FileManager.default.contents(atPath: directory.appendingPathComponent(".lock").path),
        let pid = (try? JSONDecoder().decode(Lock.self, from: lock))?.pid,
        pids.contains(pid),
        let reference = try? KiroTaskSessionReference(
          sessionID: id, sessionFile: directory.appendingPathComponent("session.json").path,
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
    var id: String
    var workspacePaths: [String]
  }

  private struct Lock: Decodable {
    var pid: Int32
  }
}
