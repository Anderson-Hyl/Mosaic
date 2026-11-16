import Foundation
import MosaicCore

public enum PrimeReviewExit: Equatable, Sendable {
  case code(Int32)
  case signal(Int32)
  /// The process could not be waited on.
  case lost
}

/// One running `plannotator-prime` child. Tests supply fakes; nothing here
/// knows about Prime itself.
public protocol PrimeReviewProcess: Sendable {
  /// Combined stdout/stderr lines. Finishes when the child's output closes.
  var lines: AsyncStream<String> { get }
  func waitForExit() async -> PrimeReviewExit
  /// Stops the review launcher only. The Prime worker is not ours to stop.
  func terminate()
}

public typealias PrimeReviewLauncher =
  @Sendable (PrimeReviewInvocation, [String: String]) throws -> any PrimeReviewProcess

/// Runs a Task's Prime review: launch `plannotator-prime`, host the URL it
/// prints in the Task review tile, then read its result. Only a complete,
/// current, exit-0 approval is ever an approval.
@MainActor
public final class PrimeTaskReviewCoordinator {
  public enum StartError: Error, Equatable, LocalizedError {
    case notPrimeSession
    case alreadyRunning

    public var errorDescription: String? {
      switch self {
      case .notPrimeSession: "This task's conversation is not a Prime conversation."
      case .alreadyRunning: "This task already has a Prime review open."
      }
    }
  }

  /// Opens the printed URL in the Task review tile (launch ID, capability, URL).
  public typealias Host = @MainActor (UUID, String, PlannotatorReviewURL) async throws -> CanvasNodeID

  private struct Run {
    let process: any PrimeReviewProcess
    var cancelled = false
    var monitor: Task<Void, Never>?
  }

  public private(set) var receipts: [UUID: PrimeReviewReceipt] = [:]
  /// Called on every receipt change, on the main actor.
  public var onReceipt: ((PrimeReviewReceipt) -> Void)?

  private var runs: [UUID: Run] = [:]
  private let router: TaskReviewRouter
  private let resultDirectory: URL
  private let executable: () -> String?
  private let environment: () -> [String: String]
  private let launcher: PrimeReviewLauncher
  private let readFile: (String) -> Data?
  private let delivery: any PrimeReviewResultDelivery
  private let host: Host

  public init(
    router: TaskReviewRouter, resultDirectory: URL, host: @escaping Host,
    executable: @escaping () -> String? = PrimeTaskReviewCoordinator.findLauncher,
    environment: @escaping () -> [String: String] = { ProcessInfo.processInfo.environment },
    launcher: @escaping PrimeReviewLauncher = SystemPrimeReviewProcess.launch,
    readFile: @escaping (String) -> Data? = { try? Data(contentsOf: URL(fileURLWithPath: $0)) },
    delivery: any PrimeReviewResultDelivery = NoOpPrimeReviewResultDelivery()
  ) {
    self.router = router
    self.resultDirectory = resultDirectory
    self.host = host
    self.executable = executable
    self.environment = environment
    self.launcher = launcher
    self.readFile = readFile
    self.delivery = delivery
  }

  public func isReviewing(_ taskID: UUID) -> Bool { runs[taskID] != nil }

  /// Launches the review. The result and any hosting failure arrive later as receipts.
  public func startReview(task: MosaicTask, owner: CanvasNode?, planPath: String) throws {
    let configuration = try TaskSessionBinding.configuration(for: owner)
    guard configuration.tool == .prime else { throw StartError.notPrimeSession }
    guard let session = TaskSessionBinding.primeReference(for: configuration) else {
      throw TaskSessionError.sessionUnavailable
    }
    guard runs[task.id] == nil else { throw StartError.alreadyRunning }
    guard let executable = executable() else { throw PrimeTaskError.launcherUnavailable }
    try FileManager.default.createDirectory(
      at: resultDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let invocation = try PrimeReviewInvocation(
      executable: executable, session: session, planPath: planPath,
      resultFile: resultDirectory.appendingPathComponent(UUID().uuidString + ".json").path)
    let launch = try router.prepareHosted(task: task, owner: owner)
    let process = try launcher(invocation, PrimeReviewInvocation.sanitizedEnvironment(environment()))
    var run = Run(process: process)
    publish(PrimeReviewReceipt(taskID: task.id, planPath: planPath, state: .starting))
    run.monitor = Task { @MainActor [weak self] in
      await self?.monitor(
        task: task, session: session, invocation: invocation, process: process,
        launchID: launch.id, capability: launch.capability)
    }
    runs[task.id] = run
  }

  /// Ends the launcher. The result is then never approval.
  public func cancel(taskID: UUID) {
    guard var run = runs[taskID] else { return }
    run.cancelled = true
    runs[taskID] = run
    run.process.terminate()
  }

  public func cancelAll() {
    for id in Array(runs.keys) { cancel(taskID: id) }
  }

  /// Resolves once the review for this task has produced its final receipt.
  public func waitUntilFinished(taskID: UUID) async {
    await runs[taskID]?.monitor?.value
  }

  private func monitor(
    task: MosaicTask, session: PrimeTaskSessionReference, invocation: PrimeReviewInvocation,
    process: any PrimeReviewProcess, launchID: UUID, capability: String
  ) async {
    var hosted = false
    var hostingFailure: String?
    for await line in process.lines {
      guard !hosted, hostingFailure == nil, let url = Self.reviewURL(in: line) else { continue }
      do {
        _ = try await host(launchID, capability, url)
        hosted = true
        // A review that already ended must not be shown as open.
        if runs[task.id] != nil {
          publish(PrimeReviewReceipt(
            taskID: task.id, planPath: invocation.planPath, state: .reviewing(url)))
        }
      } catch {
        hostingFailure = error.localizedDescription
        process.terminate()
      }
    }
    let exit = await process.waitForExit()
    let cancelled = runs[task.id]?.cancelled == true
    let state: PrimeReviewReceiptState
    if let hostingFailure {
      state = .notApproved(.hostingFailed(hostingFailure))
    } else if cancelled {
      state = .notApproved(.disconnected)
    } else if !hosted {
      state = .notApproved(.hostingFailed("The review page was never opened in Mosaic."))
    } else {
      state = Self.evaluate(
        exit: exit, invocation: invocation, resultData: readFile(invocation.resultFile),
        planData: readFile(invocation.planPath))
    }
    var receipt = PrimeReviewReceipt(taskID: task.id, planPath: invocation.planPath, state: state)
    let outcome: PrimeReviewOutcome? = switch state {
    case let .approved(snapshot, feedback): .approved(snapshot, feedback: feedback)
    case let .feedback(text): .annotated(feedback: text)
    default: nil
    }
    if let outcome {
      receipt.delivery = await delivery.deliver(PrimeReviewDeliveryRequest(
        taskID: task.id, session: session, planPath: invocation.planPath, outcome: outcome,
        resultFile: invocation.resultFile))
    }
    runs[task.id] = nil
    publish(receipt)
  }

  private func publish(_ receipt: PrimeReviewReceipt) {
    receipts[receipt.taskID] = receipt
    onReceipt?(receipt)
  }

  /// Pure: maps the launcher's exit and result file to a receipt state. Missing,
  /// partial, inconsistent or stale input is never approval.
  nonisolated static func evaluate(
    exit: PrimeReviewExit, invocation: PrimeReviewInvocation, resultData: Data?, planData: Data?
  ) -> PrimeReviewReceiptState {
    let code: Int32
    switch exit {
    case .signal, .lost: return .notApproved(.disconnected)
    case let .code(value): code = value
    }
    if code == 2 { return .notApproved(.gateError) }
    if code >= 128 { return .notApproved(.disconnected) }
    guard code == 0 || code == 1 else { return .notApproved(.processFailed(code)) }
    guard let resultData else { return .notApproved(.missingResult) }
    let outcome: PrimeReviewOutcome
    do {
      outcome = try PrimeReviewResult.parse(resultData, expectedPlanPath: invocation.planPath)
    } catch {
      return .notApproved(.malformedResult(error.localizedDescription))
    }
    switch (code, outcome) {
    case let (0, .approved(snapshot, feedback)):
      guard let planData, PrimeReviewResult.isCurrent(snapshot, planFileContents: planData) else {
        return .notApproved(.staleSnapshot)
      }
      return .approved(snapshot, feedback: feedback)
    case let (1, .annotated(feedback)): return .feedback(feedback)
    case (1, .dismissed): return .dismissed
    default: return .notApproved(.inconsistentResult)
    }
  }

  /// The first loopback review URL in a launcher output line. JSON lines are
  /// the decision record, whose plan text may mention other URLs.
  nonisolated static func reviewURL(in line: String) -> PlannotatorReviewURL? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard !trimmed.hasPrefix("{"), !trimmed.hasPrefix("[") else { return nil }
    for token in trimmed.split(whereSeparator: \.isWhitespace) where token.hasPrefix("http://") {
      let candidate = String(token).trimmingCharacters(in: CharacterSet(charactersIn: ".,;)\"'>"))
      if let url = PlannotatorReviewURL(candidate) { return url }
    }
    return nil
  }

  nonisolated public static func findLauncher() -> String? {
    let directories = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
      + ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin"]
    return directories.map { URL(fileURLWithPath: $0).appendingPathComponent("plannotator-prime").path }
      .first { FileManager.default.isExecutableFile(atPath: $0) }
  }
}

/// Foundation `Process` launcher for the real `plannotator-prime`.
public final class SystemPrimeReviewProcess: PrimeReviewProcess, @unchecked Sendable {
  public let lines: AsyncStream<String>
  private let exits: AsyncStream<PrimeReviewExit>
  private let process: Process

  public static let launch: PrimeReviewLauncher = { invocation, environment in
    try SystemPrimeReviewProcess(invocation: invocation, environment: environment)
  }

  init(invocation: PrimeReviewInvocation, environment: [String: String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: invocation.executable)
    process.arguments = invocation.arguments
    process.currentDirectoryURL = URL(fileURLWithPath: invocation.workingDirectory)
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    let (lines, lineContinuation) = AsyncStream<String>.makeStream()
    let (exits, exitContinuation) = AsyncStream<PrimeReviewExit>.makeStream()
    process.terminationHandler = { finished in
      exitContinuation.yield(
        finished.terminationReason == .uncaughtSignal
          ? .signal(finished.terminationStatus) : .code(finished.terminationStatus))
      exitContinuation.finish()
    }
    self.lines = lines
    self.exits = exits
    self.process = process
    try process.run()
    let reader = pipe.fileHandleForReading
    DispatchQueue.global(qos: .utility).async {
      var buffer = Data()
      while true {
        let chunk = reader.availableData
        if chunk.isEmpty { break }
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 0x0A) {
          lineContinuation.yield(String(decoding: buffer[..<newline], as: UTF8.self))
          buffer.removeSubrange(...newline)
        }
      }
      if !buffer.isEmpty { lineContinuation.yield(String(decoding: buffer, as: UTF8.self)) }
      lineContinuation.finish()
    }
  }

  public func waitForExit() async -> PrimeReviewExit {
    for await exit in exits { return exit }
    return .lost
  }

  public func terminate() {
    if process.isRunning { process.terminate() }
  }
}
