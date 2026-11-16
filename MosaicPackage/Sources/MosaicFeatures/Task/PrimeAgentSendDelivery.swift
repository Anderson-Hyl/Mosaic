import Foundation
import MosaicCore

/// Outcome of one `prime-agent send` run.
public enum PrimeSendResult: Equatable, Sendable {
  case exited(Int32, output: String)
  /// The process could not be started. Nothing was sent.
  case launchFailed(String)
  /// The process was still running at the deadline and was stopped. Unknown outcome.
  case timedOut
}

/// The two `prime-agent` calls delivery needs. Tests supply a fake; nothing
/// here starts or attaches to a real Prime session.
public protocol PrimeAgentSendRunner: Sendable {
  /// Read-only `list --json`. nil when it failed.
  func listSessions() async -> [PrimeSessionDiscovery.ListedSession]?
  /// `prime-agent send --follow-up <agent> <message>`, arguments passed directly.
  func send(agent: String, message: String) async -> PrimeSendResult
}

/// Durable record of review results already sent (or started). One JSON file.
public final class PrimeDeliveryLedger: @unchecked Sendable {
  public struct Record: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case sending, delivered, failed }
    public var phase: Phase
    public var detail: String?
  }

  private let url: URL
  private let lock = NSLock()
  private var records: [String: Record]

  public init(url: URL) {
    self.url = url
    records = (try? Data(contentsOf: url)).flatMap {
      try? JSONDecoder().decode([String: Record].self, from: $0)
    } ?? [:]
  }

  public func record(for key: String) -> Record? { lock.withLock { records[key] } }

  /// Claims `key` for one send. Returns the existing record when the key was
  /// already claimed, or nil after durably recording `sending`. A failed write
  /// reports `.failed`, so nothing is sent without a durable claim.
  func claim(_ key: String) -> Record? {
    lock.withLock {
      if let existing = records[key] { return existing }
      records[key] = Record(phase: .sending)
      if let failure = persist() {
        records[key] = nil
        return Record(phase: .failed, detail: failure)
      }
      return nil
    }
  }

  func finish(_ key: String, _ record: Record) {
    lock.withLock {
      records[key] = record
      _ = persist()
    }
  }

  private func persist() -> String? {
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      try JSONEncoder().encode(records).write(to: url, options: .atomic)
      return nil
    } catch {
      return "Could not record the send: " + error.localizedDescription
    }
  }
}

/// Delivers a review result to the bound Prime conversation with
/// `prime-agent send --follow-up <agent> <message>`, at most once per review
/// result. A key that was ever claimed is never sent again, including after a
/// relaunch: a send whose outcome was not recorded is reported as unconfirmed.
public struct PrimeAgentSendDelivery: PrimeReviewResultDelivery {
  private let runner: any PrimeAgentSendRunner
  private let ledger: PrimeDeliveryLedger

  public init(runner: any PrimeAgentSendRunner, ledger: PrimeDeliveryLedger) {
    self.runner = runner
    self.ledger = ledger
  }

  public func deliver(_ request: PrimeReviewDeliveryRequest) async -> PrimeReviewDeliveryState {
    switch request.outcome {
    case .dismissed: return .notApplicable
    default: break
    }
    let key = request.idempotencyKey
    if let existing = ledger.claim(key) {
      switch existing.phase {
      case .delivered: return .delivered
      case .failed: return .failed(existing.detail ?? "An earlier send failed and was not retried.")
      case .sending:
        return .unconfirmed("An earlier send was started and its result is unknown. It was not resent.")
      }
    }
    // The conversation must still be exactly this one, live, and unambiguous.
    guard let listed = await runner.listSessions() else {
      return fail(key, "Could not list Prime agents.")
    }
    let matches = listed.filter {
      $0.sessionID == request.session.sessionID && !$0.isChild && $0.lifecycle == "live"
        && $0.sessionFile == request.session.sessionFile
    }
    guard matches.count == 1, let agent = matches[0].agentID, !agent.isEmpty,
      !agent.hasPrefix("-"), !agent.contains("\0")
    else { return fail(key, "This conversation is not running in Prime.") }
    let message = request.message
    guard !message.contains("\0") else { return fail(key, "The message could not be sent.") }
    switch await runner.send(agent: agent, message: message) {
    case let .exited(code, output):
      if code == 0 {
        ledger.finish(key, .init(phase: .delivered))
        return .delivered
      }
      let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
      return fail(key, detail.isEmpty ? "prime-agent send failed (exit \(code))." : "prime-agent send failed: " + detail.prefix(200))
    case let .launchFailed(message):
      return fail(key, message)
    case .timedOut:
      // The send may have landed. Leave the claim as `sending` so it is never resent.
      return .unconfirmed("prime-agent send did not finish. It was not resent.")
    }
  }

  private func fail(_ key: String, _ message: String) -> PrimeReviewDeliveryState {
    ledger.finish(key, .init(phase: .failed, detail: message))
    return .failed(message)
  }
}

/// Runs the real `prime-agent`. Arguments go straight to the process, never a shell.
public struct SystemPrimeAgentSendRunner: PrimeAgentSendRunner {
  private let timeout: TimeInterval

  public init(timeout: TimeInterval = 30) { self.timeout = timeout }

  static func executable() -> String? {
    let home = NSHomeDirectory()
    return [home + "/.local/bin/prime-agent", "/opt/homebrew/bin/prime-agent", "/usr/local/bin/prime-agent"]
      .first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  public func listSessions() async -> [PrimeSessionDiscovery.ListedSession]? {
    guard case let .exited(0, output) = await run(["list", "--json"]) else { return nil }
    return PrimeSessionDiscovery.parse(Data(output.utf8))
  }

  public func send(agent: String, message: String) async -> PrimeSendResult {
    await run(["send", "--follow-up", agent, message])
  }

  private func run(_ arguments: [String]) async -> PrimeSendResult {
    guard let executable = Self.executable() else { return .launchFailed("prime-agent was not found.") }
    let timeout = timeout
    return await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = PrimeReviewInvocation.sanitizedEnvironment(ProcessInfo.processInfo.environment)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch {
          continuation.resume(returning: .launchFailed(error.localizedDescription))
          return
        }
        let box = Box()
        let read = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
          box.data = pipe.fileHandleForReading.readDataToEndOfFile()
          read.signal()
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
          process.terminate()
          continuation.resume(returning: .timedOut)
          return
        }
        read.wait()
        continuation.resume(returning: .exited(process.terminationStatus, output: String(decoding: box.data, as: UTF8.self)))
      }
    }
  }

  private final class Box: @unchecked Sendable { var data = Data() }
}
