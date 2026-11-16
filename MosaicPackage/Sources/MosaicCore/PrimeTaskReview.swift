import CryptoKit
import Foundation

/// The exact, durable Prime conversation a Task is bound to. The durable UUID
/// is the session's identity; it is not the daemon's live-instance ID and not a
/// terminal/PTY ID. Nothing here selects "latest", continues or forks.
public struct PrimeTaskSessionReference: Equatable, Sendable {
  public let sessionID: UUID
  public let sessionFile: String
  public let workingDirectory: String

  /// - Parameter sessionFile: absolute `<store>/<lowercase uuid>.jsonl`.
  public init(sessionID: UUID, sessionFile: String, workingDirectory: String) throws {
    guard URL(fileURLWithPath: sessionFile).lastPathComponent
      == sessionID.uuidString.lowercased() + ".jsonl"
    else { throw PrimeTaskError.sessionFileNameMismatch }
    do {
      // Prime's v3 session header has the same shape as Pi's: type / id / cwd.
      let validated = try PiTaskSessionReference(
        sessionID: sessionID, sessionFile: sessionFile, workingDirectory: workingDirectory)
      self.sessionID = validated.sessionID
      self.sessionFile = validated.sessionFile
      self.workingDirectory = validated.workingDirectory
    } catch let error as PiTaskSessionError {
      throw PrimeTaskError.session(error)
    }
  }
}

/// The only invocation Mosaic builds for a Prime plan review. The browser never
/// chooses the session, executable or result path.
public struct PrimeReviewInvocation: Equatable, Sendable {
  public let executable: String
  public let arguments: [String]
  public let workingDirectory: String
  public let planPath: String
  public let resultFile: String

  /// - Parameters:
  ///   - executable: absolute path of `plannotator-prime`.
  ///   - planPath: absolute path of one existing `.md` file.
  ///   - resultFile: absolute path whose parent exists and which must not exist yet.
  public init(
    executable: String, session: PrimeTaskSessionReference, planPath: String, resultFile: String
  ) throws {
    let fileManager = FileManager.default
    guard executable.hasPrefix("/"), !executable.contains("\0"),
      fileManager.isExecutableFile(atPath: executable)
    else { throw PrimeTaskError.launcherUnavailable }
    guard planPath.hasPrefix("/"), !planPath.contains("\0"),
      URL(fileURLWithPath: planPath).pathExtension.lowercased() == "md",
      (try? fileManager.attributesOfItem(atPath: planPath))?[.type] as? FileAttributeType == .typeRegular
    else { throw PrimeTaskError.invalidPlan }
    var isDirectory: ObjCBool = false
    guard resultFile.hasPrefix("/"), !resultFile.contains("\0"),
      fileManager.fileExists(
        atPath: URL(fileURLWithPath: resultFile).deletingLastPathComponent().path,
        isDirectory: &isDirectory), isDirectory.boolValue,
      (try? fileManager.destinationOfSymbolicLink(atPath: resultFile)) == nil,
      !fileManager.fileExists(atPath: resultFile)
    else { throw PrimeTaskError.invalidResultFile }
    self.executable = executable
    self.arguments = [
      "--session", session.sessionID.uuidString.lowercased(),
      "annotate", planPath, "--result-file", resultFile,
    ]
    self.workingDirectory = session.workingDirectory
    self.planPath = planPath
    self.resultFile = resultFile
  }

  /// Drops Prime's private runtime variables. The launcher strips them as well;
  /// Mosaic does not hand them to it in the first place.
  public static func sanitizedEnvironment(_ environment: [String: String]) -> [String: String] {
    environment.filter { key, _ in
      !(key.hasPrefix("PRIME_AGENT_INTERNAL_") || key == "PRIME_AGENT_KERNEL_OWNER_PID"
        || key == "PRIME_AGENT_SESSION_DIR")
    }
  }
}

/// Immutable approval input pinned from a completed result file.
public struct PrimeApprovedSnapshot: Equatable, Sendable {
  public let path: String
  public let hash: String
  public let text: String
}

public enum PrimeReviewOutcome: Equatable, Sendable {
  case approved(PrimeApprovedSnapshot, feedback: String?)
  case annotated(feedback: String)
  case dismissed
}

public enum PrimeReviewResult {
  /// Parses the strict gate record. Missing, partial or inconsistent results are
  /// errors, never approval. A snapshot must name `expectedPlanPath` and its
  /// hash must be `sha256:` over the exact approved text.
  public static func parse(_ data: Data, expectedPlanPath: String) throws -> PrimeReviewOutcome {
    guard let record = try? JSONDecoder().decode(Record.self, from: data) else {
      throw PrimeTaskError.malformedResult
    }
    switch record.decision {
    case "dismissed":
      guard record.approvedSnapshot == nil else { throw PrimeTaskError.malformedResult }
      return .dismissed
    case "annotated":
      guard record.approvedSnapshot == nil, let feedback = record.feedback else {
        throw PrimeTaskError.malformedResult
      }
      return .annotated(feedback: feedback)
    case "approved":
      guard let snapshot = record.approvedSnapshot else { throw PrimeTaskError.approvalWithoutSnapshot }
      guard snapshot.path == expectedPlanPath else { throw PrimeTaskError.snapshotPathMismatch }
      let digest = SHA256.hash(data: Data(snapshot.text.utf8)).map { String(format: "%02x", $0) }.joined()
      guard snapshot.hash == "sha256:" + digest else { throw PrimeTaskError.snapshotHashMismatch }
      return .approved(
        PrimeApprovedSnapshot(path: snapshot.path, hash: snapshot.hash, text: snapshot.text),
        feedback: record.feedback)
    default:
      throw PrimeTaskError.malformedResult
    }
  }

  /// Approval is for the snapshot only. A later edit of the same filename is not approved.
  public static func isCurrent(_ snapshot: PrimeApprovedSnapshot, planFileContents: Data) -> Bool {
    planFileContents == Data(snapshot.text.utf8)
  }

  private struct Record: Decodable {
    var decision: String
    var feedback: String?
    var approvedSnapshot: Snapshot?
  }

  private struct Snapshot: Decodable {
    var path: String
    var hash: String
    var text: String
  }
}

public enum PrimeTaskError: Error, Equatable, LocalizedError, Sendable {
  case session(PiTaskSessionError)
  case sessionFileNameMismatch
  case launcherUnavailable
  case invalidPlan
  case invalidResultFile
  case malformedResult
  case approvalWithoutSnapshot
  case snapshotPathMismatch
  case snapshotHashMismatch

  public var errorDescription: String? {
    switch self {
    case let .session(error): error.errorDescription
    case .sessionFileNameMismatch:
      "The Prime session file name does not match its durable ID. The conversation has not been replaced."
    case .launcherUnavailable: "plannotator-prime is not installed. Nothing was installed."
    case .invalidPlan: "Choose one existing absolute Markdown file."
    case .invalidResultFile: "The review result path must be a new file in an existing folder."
    case .malformedResult: "The review result is incomplete or unrecognized. It was not treated as approval."
    case .approvalWithoutSnapshot: "The approval has no snapshot of the reviewed text. It was not accepted."
    case .snapshotPathMismatch: "The approval names a different file than the one reviewed."
    case .snapshotHashMismatch: "The approved text does not match its hash. It was not accepted."
    }
  }
}
