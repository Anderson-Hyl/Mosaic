import Foundation
import MosaicCore

/// Runtime attention keyed by tile id.
///
/// Sibling of `TerminalSessionStore`: lives above the canvas, never touches
/// SQLite or undo. Missing records read as quiet.
@MainActor
public final class TileAttentionStore {
  /// Succeeded / failed drop back to quiet after this. Waiting does not
  /// decay — it waits for input or focus.
  public static let completionLifetime: TimeInterval = 5 * 60

  public struct Record: Equatable, Sendable {
    public var status: TileAttentionStatus
    public var note: String?
    public var exitCode: Int32?
    public var updatedAt: Date

    public init(
      status: TileAttentionStatus,
      note: String? = nil,
      exitCode: Int32? = nil,
      updatedAt: Date = Date()
    ) {
      self.status = status
      self.note = note
      self.exitCode = exitCode
      self.updatedAt = updatedAt
    }
  }

  /// Clock for decay and tag copy. Tests replace it; the live app leaves
  /// wall time.
  public var now: () -> Date = Date.init

  /// First transition into waiting (BEL or MCP). Reports the tile id so
  /// harness can fire a one-shot wire pulse. The app also plays the system
  /// alert; tests leave this nil so the suite stays silent.
  public var onBecameWaiting: ((CanvasNodeID) -> Void)?

  private var records: [CanvasNodeID: Record] = [:]
  private var observers: [CanvasNodeID: () -> Void] = [:]
  private var globalObservers: [UUID: () -> Void] = [:]
  private var decayTimer: Timer?

  public init() {}

  deinit {
    MainActor.assumeIsolated {
      decayTimer?.invalidate()
    }
  }

  public func record(for id: CanvasNodeID) -> Record? {
    records[id]
  }

  public func status(for id: CanvasNodeID) -> TileAttentionStatus {
    records[id]?.status ?? .quiet
  }

  public func allWaitingIDs() -> [CanvasNodeID] {
    waitingIDs(in: records.keys)
  }

  /// Waiting tiles in `ids`, oldest first — the pill's jump order.
  public func waitingIDs(in ids: some Sequence<CanvasNodeID>) -> [CanvasNodeID] {
    ids.filter { records[$0]?.status == .waiting }
      .sorted { lhs, rhs in
        let left = records[lhs]?.updatedAt ?? .distantPast
        let right = records[rhs]?.updatedAt ?? .distantPast
        return left < right
      }
  }

  /// Oldest waiting tile, skipping `current` when another waiter exists so
  /// a second click / ⌥` walks the queue.
  public func nextWaitingID(
    in ids: some Sequence<CanvasNodeID>,
    after current: CanvasNodeID?
  ) -> CanvasNodeID? {
    let waiting = waitingIDs(in: ids)
    if let current, let next = waiting.first(where: { $0 != current }) {
      return next
    }
    return waiting.first
  }

  public func observe(_ id: CanvasNodeID, _ handler: @escaping () -> Void) {
    observers[id] = handler
  }

  public func unobserve(_ id: CanvasNodeID) {
    observers[id] = nil
  }

  @discardableResult
  public func observeAll(_ handler: @escaping () -> Void) -> UUID {
    let token = UUID()
    globalObservers[token] = handler
    return token
  }

  public func unobserveAll(_ token: UUID) {
    globalObservers[token] = nil
  }

  var globalObserverCountForTesting: Int { globalObservers.count }

  /// BEL (or any explicit "this tile wants you"). Does not refresh
  /// `updatedAt` if already waiting, so "oldest waiting" stays stable.
  public func bell(for id: CanvasNodeID) {
    guard records[id]?.status != .waiting else { return }
    apply(id, status: .waiting)
  }

  /// User typed or an agent `send` went into this tile. Waiting is the only
  /// status that yields to input; succeeded / failed wait for focus or decay.
  public func userInput(for id: CanvasNodeID) {
    guard records[id]?.status == .waiting else { return }
    apply(id, status: .quiet)
  }

  /// Camera landed on this tile (pill, ⌘-digit, click-to-focus). Waiting
  /// and the two completion states clear; running stays.
  public func focus(for id: CanvasNodeID) {
    switch records[id]?.status {
    case .waiting, .succeeded, .failed:
      apply(id, status: .quiet)
    default:
      break
    }
  }

  /// Foreground process group has left the login shell. Does not override
  /// waiting / succeeded / failed — those are louder.
  public func markRunning(for id: CanvasNodeID) {
    switch records[id]?.status {
    case .none, .quiet, .running:
      apply(id, status: .running)
    default:
      break
    }
  }

  /// Foreground is the shell again. Only running decays this way.
  public func markIdle(for id: CanvasNodeID) {
    guard records[id]?.status == .running else { return }
    apply(id, status: .quiet)
  }

  /// The PTY child exited. `nil` is an I/O death — treat as failed.
  ///
  /// SwiftTerm's forkpty path hands over the raw `waitpid` status
  /// (`exit 65` arrives as `65 << 8`). Values already in 0...255 are kept.
  public func processExited(for id: CanvasNodeID, exitCode: Int32?) {
    let code = Self.normalizedExitCode(exitCode)
    if let code, code == 0 {
      apply(id, status: .succeeded, exitCode: 0)
    } else {
      apply(id, status: .failed, exitCode: code)
    }
  }

  static func normalizedExitCode(_ waitStatus: Int32?) -> Int32? {
    guard let waitStatus else { return nil }
    if waitStatus > 255 { return (waitStatus >> 8) & 0xff }
    return waitStatus
  }

  /// Agent self-report. Enum is closed; `clear` is quiet.
  public func report(
    _ report: TileAttentionReport,
    for id: CanvasNodeID,
    note: String? = nil
  ) {
    let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
    let note = (trimmed?.isEmpty == false) ? trimmed : nil
    switch report {
    case .waiting:
      apply(id, status: .waiting, note: note)
    case .succeeded:
      apply(id, status: .succeeded, note: note)
    case .failed:
      apply(id, status: .failed, note: note)
    case .clear:
      apply(id, status: .quiet)
    }
  }

  /// Drop succeeded / failed records older than `completionLifetime`.
  public func applyDecay() {
    let moment = now()
    let expired = records.compactMap { id, record -> CanvasNodeID? in
      switch record.status {
      case .succeeded, .failed:
        return moment.timeIntervalSince(record.updatedAt) >= Self.completionLifetime ? id : nil
      default:
        return nil
      }
    }
    for id in expired {
      apply(id, status: .quiet)
    }
    refreshDecayTimer()
  }

  public func clear(for id: CanvasNodeID) {
    apply(id, status: .quiet)
  }

  public func clearAll() {
    let ids = Array(records.keys)
    records.removeAll()
    for id in ids {
      observers[id]?()
    }
    if !ids.isEmpty {
      notifyGlobal()
    }
    refreshDecayTimer()
  }

  private func apply(
    _ id: CanvasNodeID,
    status: TileAttentionStatus,
    note: String? = nil,
    exitCode: Int32? = nil
  ) {
    let wasWaiting = records[id]?.status == .waiting
    if status == .quiet {
      guard records[id] != nil else { return }
      records[id] = nil
    } else {
      let existing = records[id]
      if existing?.status == status,
        existing?.note == note,
        existing?.exitCode == exitCode
      {
        return
      }
      // A second BEL / MCP waiting must not reshuffle the pill's oldest-first
      // queue. Completions may refresh — they just happened.
      let stamped =
        existing?.status == status && status == .waiting
        ? (existing?.updatedAt ?? now())
        : now()
      records[id] = Record(
        status: status,
        note: note,
        exitCode: exitCode,
        updatedAt: stamped
      )
    }
    observers[id]?()
    notifyGlobal()
    refreshDecayTimer()
    if status == .waiting, !wasWaiting {
      onBecameWaiting?(id)
    }
  }

  private func refreshDecayTimer() {
    let needsTimer = records.values.contains {
      $0.status == .succeeded || $0.status == .failed
    }
    if needsTimer {
      guard decayTimer == nil else { return }
      let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
        Task { @MainActor in
          self?.applyDecay()
        }
      }
      timer.tolerance = 2
      RunLoop.main.add(timer, forMode: .common)
      decayTimer = timer
    } else {
      decayTimer?.invalidate()
      decayTimer = nil
    }
  }

  private func notifyGlobal() {
    for handler in globalObservers.values {
      handler()
    }
  }
}
