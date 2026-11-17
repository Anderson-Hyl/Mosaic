import AppKit
import Foundation
import MosaicCore
import SwiftTerm

/// Owns terminal sessions independently of the views that display them.
///
/// A terminal's `TerminalView` carries the emulator state — screen buffer,
/// scrollback, cursor — and SwiftTerm offers no way to attach a fresh view to an
/// existing `Terminal` engine. So the view itself has to outlive the canvas
/// recycling it, otherwise panning a tile off screen loses the session (proven
/// in `ViewportCullingTests`).
///
/// A session ends only when its tile is deleted or the app exits. It must *not*
/// end because the tile was culled, dropped a render tier, or its Room was
/// switched away from — which is why this is deliberately not garbage-collected
/// against the current canvas snapshot.
///
/// Lives above the canvas: `MosaicRootViewController` rebuilds its canvas
/// controller wholesale, so a store owned by the canvas would die with it.
///
/// Runtime I/O for agents (`start` / `send` / `read`) is deliberately bounded
/// text — not a byte-stream pipe and never persisted to SQLite.
@MainActor
public final class TerminalSessionStore {
  /// Hard cap on a single `sendInput` payload (UTF-8 byte length of `text`
  /// before an optional trailing CR).
  public static let maxInputBytes = 16 * 1024
  /// Default bound for `readScreen`.
  public static let defaultReadBytes = 16 * 1024
  /// Absolute ceiling for `readScreen` — callers may not exceed this.
  public static let maxReadBytes = 64 * 1024

  public struct Configuration: Equatable, Sendable {
    public var executable: String
    public var arguments: [String]
    public var workingDirectory: String?

    public init(
      executable: String? = nil,
      arguments: [String] = ["-l"],
      workingDirectory: String? = nil
    ) {
      // Login shell, otherwise the child never picks up PATH from the profile.
      self.executable = executable
        ?? ProcessInfo.processInfo.environment["SHELL"]
        ?? "/bin/zsh"
      self.arguments = arguments
      self.workingDirectory = workingDirectory
        ?? FileManager.default.homeDirectoryForCurrentUser.path
    }
  }

  /// Outcome of an idempotent start/reuse for a terminal tile.
  public struct StartResult: Equatable, Sendable {
    public var started: Bool
    public var reused: Bool
    public var isRunning: Bool
    public var workingDirectory: String?

    public init(
      started: Bool,
      reused: Bool,
      isRunning: Bool,
      workingDirectory: String?
    ) {
      self.started = started
      self.reused = reused
      self.isRunning = isRunning
      self.workingDirectory = workingDirectory
    }
  }

  /// Outcome of a bounded text send into a running session.
  public struct SendResult: Equatable, Sendable {
    public var byteCount: Int
    public var submitted: Bool

    public init(byteCount: Int, submitted: Bool) {
      self.byteCount = byteCount
      self.submitted = submitted
    }
  }

  /// Bounded visible-screen read. `text` is a UTF-8-safe tail of the active
  /// screen; it is not a prompt detector.
  public struct ReadResult: Equatable, Sendable {
    public var text: String
    public var isRunning: Bool
    public var truncated: Bool
    public var byteCount: Int

    public init(text: String, isRunning: Bool, truncated: Bool, byteCount: Int) {
      self.text = text
      self.isRunning = isRunning
      self.truncated = truncated
      self.byteCount = byteCount
    }
  }

  public enum RuntimeError: Error, Equatable, Sendable {
    case notStarted
    case notRunning
    case inputTooLarge(byteCount: Int, limit: Int)
    case invalidReadBound(requested: Int, hardMax: Int)
  }

  public var configuration: Configuration

  /// Points new shells at the active workspace's project folder.
  ///
  /// Only affects sessions started from here on — a running shell has its own
  /// working directory and is not disturbed.
  public func useWorkingDirectory(_ path: String?) {
    guard let path, !path.isEmpty else { return }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
      isDirectory.boolValue
    else { return }
    configuration.workingDirectory = path
  }

  /// Runtime attention for these sessions. Owned here so a canvas rebuild
  /// cannot drop "waiting" the way it used to drop a shell.
  public let attention: TileAttentionStore
  public static let recentOutputWindow: TimeInterval = 1.5

  private var sessions: [CanvasNodeID: MosaicTerminalView] = [:]
  private var lastOutputAt: [CanvasNodeID: Date] = [:]
  private var foregroundProbe: Timer?
  /// Directory used when each session was first started (for tooling metadata).
  private var sessionDirectories: [CanvasNodeID: String] = [:]
  private var sessionStartedAt: [CanvasNodeID: Date] = [:]
  private var hostedBindings: [CanvasNodeID: AgentTileConfiguration] = [:]
  /// Session ids already stored on tiles, so a probe does not steal one.
  public var boundAgentSessionIDs: () -> Set<UUID> = { [] }
  /// True for a Prime tile that has not recorded its session file yet.
  public var needsPrimeSession: (CanvasNodeID) -> Bool = { _ in false }
  private var primeListInFlight: Set<CanvasNodeID> = []
  private var primeAttempts: [CanvasNodeID: Int] = [:]
  private var primeNextAttempt: [CanvasNodeID: Date] = [:]
  private static let primeRetryInterval: TimeInterval = 3
  private static let primeMaxAttempts = 30
  /// A shell's process tree is running an agent Mosaic did not launch itself.
  public var onHostedAgent: ((CanvasNodeID, AgentTileConfiguration) -> Void)?
  /// Called when a tile's shell process ends (delegate callback, or when the
  /// finished session is reaped, because SwiftTerm can lose the exit event).
  /// May fire twice for one exit; handlers must be idempotent.
  public var onProcessEnded: ((CanvasNodeID) -> Void)?
  /// Rewrites Shift+Enter for every live session. SwiftTerm cannot be
  /// subclassed for `keyDown`/`doCommand` from outside its module (`public`
  /// overrides, not `open`), so a local event monitor is the seam.
  private var shiftEnterMonitor: Any?

  public init(
    configuration: Configuration = Configuration(),
    attention: TileAttentionStore = TileAttentionStore()
  ) {
    self.configuration = configuration
    self.attention = attention
    installShiftEnterMonitor()
    installForegroundProbe()
  }

  deinit {
    MainActor.assumeIsolated {
      if let shiftEnterMonitor {
        NSEvent.removeMonitor(shiftEnterMonitor)
      }
      foregroundProbe?.invalidate()
    }
  }

  /// Terminal views that currently have a running session.
  public var activeSessionIDs: Set<CanvasNodeID> {
    Set(sessions.keys)
  }

  public func hasSession(for id: CanvasNodeID) -> Bool {
    sessions[id] != nil
  }

  public func session(for id: CanvasNodeID) -> LocalProcessTerminalView? {
    sessions[id]
  }

  /// Returns the running session for `id`, starting one on first use.
  ///
  /// The returned view may currently be detached from any superview — that is
  /// the normal state for a tile that scrolled off screen.
  /// - Parameter initialSize: the size the terminal will actually be displayed
  ///   at. Passing the real size matters: the emulator derives its rows and
  ///   columns from it, so starting at a placeholder size makes the shell lay
  ///   out once and then visibly reflow.
  /// - Parameter workingDirectory: folder for this specific shell, overriding
  ///   the store default. Comes from the workspace region containing the tile.
  /// - Parameter startupCommand: typed into the new shell as if the user had
  ///   entered it — how an agent tile enters its agent. Ignored for a session
  ///   that is already running.
  @discardableResult
  public func session(
    for id: CanvasNodeID,
    initialSize: CGSize = CGSize(width: 400, height: 240),
    workingDirectory: String? = nil,
    startupCommand: String? = nil,
    startingIfNeeded delegate: (any LocalProcessTerminalViewDelegate)?
  ) -> LocalProcessTerminalView {
    if let existing = sessions[id] {
      existing.processDelegate = delegate
      bindAttention(existing, id: id)
      return existing
    }

    let directory = resolvedDirectory(workingDirectory)
    let view = MosaicTerminalView(
      frame: NSRect(origin: .zero, size: initialSize)
    )
    view.processDelegate = delegate
    attention.clear(for: id)
    bindAttention(view, id: id)
    sessions[id] = view
    sessionDirectories[id] = directory
    sessionStartedAt[id] = Date()
    hostedBindings.removeValue(forKey: id)
    view.startProcess(
      executable: configuration.executable,
      args: configuration.arguments,
      environment: nil,
      execName: nil,
      currentDirectory: directory
    )
    if let startupCommand, !startupCommand.isEmpty {
      // The tty buffers it until the shell reads, so it survives dotfile startup.
      view.send(txt: startupCommand + "\n")
    }
    return view
  }

  /// Idempotent start/reuse for agent and demo control. Reuses a *running*
  /// session without restarting its shell; starts one when absent. A session
  /// whose process has already exited is reaped and replaced with a fresh
  /// shell rather than returned as `reused` with `is_running: false` forever.
  ///
  /// `startupCommand` is what an agent tile enters — passed on every call and
  /// used only when a shell is actually started, so reusing a running agent
  /// never types its own name into it.
  @discardableResult
  public func startOrReuse(
    for id: CanvasNodeID,
    workingDirectory: String? = nil,
    initialSize: CGSize = CGSize(width: 400, height: 240),
    startupCommand: String? = nil
  ) -> StartResult {
    if let existing = sessions[id] {
      if existing.process?.running == true {
        return StartResult(
          started: false,
          reused: true,
          isRunning: true,
          workingDirectory: sessionDirectories[id] ?? resolvedDirectory(workingDirectory)
        )
      }
      // Finished (or never-running) shell: drop without SIGTERM and start again.
      _ = reapFinishedSession(for: id)
    }
    let directory = resolvedDirectory(workingDirectory)
    _ = session(
      for: id,
      initialSize: initialSize,
      workingDirectory: workingDirectory,
      startupCommand: startupCommand,
      startingIfNeeded: nil
    )
    return StartResult(
      started: true,
      reused: false,
      isRunning: isRunning(id),
      workingDirectory: directory
    )
  }

  /// Sends UTF-8 text to a running session. When `submit` is true a CR is
  /// appended so the shell treats the line as entered. Does not echo the
  /// payload back through any agent surface — callers must not log it either
  /// when it may contain secrets.
  public func sendInput(
    for id: CanvasNodeID,
    text: String,
    submit: Bool
  ) throws -> SendResult {
    guard sessions[id] != nil else { throw RuntimeError.notStarted }
    guard isRunning(id), let view = sessions[id] else { throw RuntimeError.notRunning }

    let inputByteCount = text.utf8.count
    guard inputByteCount <= Self.maxInputBytes else {
      throw RuntimeError.inputTooLarge(byteCount: inputByteCount, limit: Self.maxInputBytes)
    }

    let payload = submit ? text + "\r" : text
    view.send(txt: payload)
    return SendResult(byteCount: payload.utf8.count, submitted: submit)
  }

  /// Reads the visible active screen (not full scrollback), taking a UTF-8-safe
  /// tail of at most `maxBytes` (clamped to `maxReadBytes`).
  public func readScreen(
    for id: CanvasNodeID,
    maxBytes: Int = TerminalSessionStore.defaultReadBytes
  ) throws -> ReadResult {
    guard maxBytes > 0, maxBytes <= Self.maxReadBytes else {
      throw RuntimeError.invalidReadBound(requested: maxBytes, hardMax: Self.maxReadBytes)
    }
    guard let view = sessions[id] else { throw RuntimeError.notStarted }

    let terminal = view.getTerminal()
    var lines: [String] = []
    lines.reserveCapacity(terminal.rows)
    for row in 0..<terminal.rows {
      if let line = terminal.getLine(row: row) {
        lines.append(line.translateToString(trimRight: true))
      } else {
        lines.append("")
      }
    }
    // Drop trailing empty rows so a mostly-blank screen is not a wall of newlines.
    while lines.last?.isEmpty == true {
      lines.removeLast()
    }
    let full = lines.joined(separator: "\n")
    let (text, truncated) = Self.utf8Suffix(full, maxBytes: maxBytes)
    return ReadResult(
      text: text,
      isRunning: isRunning(id),
      truncated: truncated,
      byteCount: text.utf8.count
    )
  }

  /// Falls back to the store default when the tile is free or the folder has
  /// gone missing.
  private func resolvedDirectory(_ path: String?) -> String? {
    guard let path, !path.isEmpty else { return configuration.workingDirectory }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
      isDirectory.boolValue
    else { return configuration.workingDirectory }
    return path
  }

  /// True while the session's shell is still running.
  public func isRunning(_ id: CanvasNodeID) -> Bool {
    sessions[id]?.process?.running ?? false
  }

  /// `pid` and its ancestors up to and including this session's shell, read
  /// from the process table. Nil when the session has no shell or `pid` does
  /// not descend from it, so a process outside the tile's PTY is never matched.
  public func ancestorPids(of pid: Int32, inSessionFor id: CanvasNodeID) -> Set<Int32>? {
    guard let shellPid = sessions[id]?.process?.shellPid, shellPid > 0, pid > 1 else { return nil }
    let table = ProcessTable.load()
    var chain: Set<Int32> = []
    var current = pid
    while current > 1, chain.insert(current).inserted {
      if current == shellPid { return chain }
      guard let parent = table.ppid[current] else { return nil }
      current = parent
    }
    return nil
  }

  public func workingDirectory(for id: CanvasNodeID) -> String? {
    sessionDirectories[id]
  }

  @discardableResult
  public func restart(
    for id: CanvasNodeID,
    workingDirectory: String? = nil,
    initialSize: CGSize = CGSize(width: 400, height: 240),
    startupCommand: String? = nil
  ) -> StartResult {
    if hasSession(for: id) {
      closeSession(for: id)
    }
    return startOrReuse(
      for: id,
      workingDirectory: workingDirectory,
      initialSize: initialSize,
      startupCommand: startupCommand
    )
  }

  /// Drops a session whose shell has already exited, so the tile can start a
  /// fresh one.
  ///
  /// Deliberately *not* `closeSession`: that sends SIGTERM, and the pid of a
  /// process the kernel has already reaped may since have been recycled onto
  /// something else. A finished session only needs forgetting.
  ///
  /// - Returns: true if a finished session was dropped.
  @discardableResult
  public func reapFinishedSession(for id: CanvasNodeID) -> Bool {
    guard let view = sessions[id], !(view.process?.running ?? false) else { return false }
    view.processDelegate = nil
    view.removeFromSuperview()
    sessions.removeValue(forKey: id)
    sessionDirectories.removeValue(forKey: id)
    sessionStartedAt.removeValue(forKey: id)
    hostedBindings.removeValue(forKey: id)
    lastOutputAt.removeValue(forKey: id)
    onProcessEnded?(id)
    return true
  }

  /// Ends a session for good. Called when its tile is deleted.
  public func closeSession(for id: CanvasNodeID) {
    guard let view = sessions.removeValue(forKey: id) else { return }
    sessionDirectories.removeValue(forKey: id)
    sessionStartedAt.removeValue(forKey: id)
    hostedBindings.removeValue(forKey: id)
    lastOutputAt.removeValue(forKey: id)
    view.processDelegate = nil
    view.terminate()
    view.removeFromSuperview()
    attention.clear(for: id)
  }

  public func closeSessions(for ids: some Sequence<CanvasNodeID>) {
    for id in ids {
      closeSession(for: id)
    }
  }

  public func closeAll() {
    closeSessions(for: Array(sessions.keys))
    attention.clearAll()
  }

  private func bindAttention(_ view: MosaicTerminalView, id: CanvasNodeID) {
    view.onBell = { [weak self] in
      self?.attention.bell(for: id)
    }
    view.onUserInput = { [weak self] in
      self?.attention.userInput(for: id)
    }
    view.onProcessTerminated = { [weak self] code in
      self?.attention.processExited(for: id, exitCode: code)
      self?.onProcessEnded?(id)
    }
    view.onOutput = { [weak self] in
      self?.noteOutput(for: id)
    }
  }

  func noteOutput(for id: CanvasNodeID, now: Date = Date()) {
    lastOutputAt[id] = now
    attention.markRunning(for: id)
  }

  func hasRecentOutput(for id: CanvasNodeID, now: Date = Date()) -> Bool {
    guard let at = lastOutputAt[id] else { return false }
    return now.timeIntervalSince(at) < Self.recentOutputWindow
  }

  func considerForeground(
    _ foreground: ProcessAttention.Foreground,
    for id: CanvasNodeID,
    now: Date = Date()
  ) {
    switch foreground {
    case .awayFromShell:
      attention.markRunning(for: id)
    case .atShell:
      if hasRecentOutput(for: id, now: now) {
        attention.markRunning(for: id)
      } else {
        attention.markIdle(for: id)
      }
    case .unknown:
      if hasRecentOutput(for: id, now: now) {
        attention.markRunning(for: id)
      }
    }
  }

  private func installForegroundProbe() {
    guard foregroundProbe == nil else { return }
    let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
      Task { @MainActor in
        self?.probeForeground()
      }
    }
    timer.tolerance = 0.2
    RunLoop.main.add(timer, forMode: .common)
    foregroundProbe = timer
  }

  public func hostedAgent(
    for id: CanvasNodeID,
    excluding bound: Set<UUID> = [],
    locator: AgentSessionLocator = AgentSessionLocator()
  ) -> AgentTileConfiguration? {
    hostedAgent(for: id, excluding: bound, locator: locator, table: nil)
  }

  func hostedAgent(
    for id: CanvasNodeID,
    excluding bound: Set<UUID>,
    locator: AgentSessionLocator,
    table: ProcessTable.Image?
  ) -> AgentTileConfiguration? {
    guard let view = sessions[id], view.process?.running == true else { return nil }
    let shellPid = view.process.shellPid
    guard shellPid > 0 else { return nil }
    let image = table ?? ProcessTable.load()
    let pids = image.relatedPids(
      shellPid: shellPid,
      foregroundGroup: ProcessAttention.foregroundGroup(fd: view.process.childfd)
    )
    return AgentHostDiscovery.configuration(
      processes: image.snapshots(in: pids),
      locator: locator,
      workingDirectory: sessionDirectories[id],
      excluding: bound,
      createdAfter: sessionStartedAt[id] ?? .distantPast
    )
  }

  /// Prime cannot be given a session id, so a fresh start is unbound until its
  /// process tree shows up in `prime-agent list --json`. Runs off the main
  /// thread, at most one list per tile in flight, and only for tiles that ask.
  private func discoverPrimeSession(for id: CanvasNodeID, view: MosaicTerminalView, table: ProcessTable.Image) {
    guard needsPrimeSession(id), !primeListInFlight.contains(id) else {
      primeAttempts[id] = nil
      return
    }
    let shellPid = view.process.shellPid
    guard shellPid > 0 else { return }
    let pids = table.relatedPids(
      shellPid: shellPid,
      foregroundGroup: ProcessAttention.foregroundGroup(fd: view.process.childfd))
    guard table.snapshots(in: pids).contains(where: { AgentTool.hosted(in: $0) == .prime }) else {
      primeAttempts[id] = nil
      return
    }
    let now = Date()
    if let next = primeNextAttempt[id], next > now { return }
    let attempts = primeAttempts[id, default: 0]
    guard attempts < Self.primeMaxAttempts else { return }
    primeAttempts[id] = attempts + 1
    primeNextAttempt[id] = now.addingTimeInterval(Self.primeRetryInterval)
    primeListInFlight.insert(id)
    let directory = sessionDirectories[id]
    let bound = boundAgentSessionIDs()
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let listed = PrimeSessionLister.list()
      DispatchQueue.main.async {
        guard let self else { return }
        self.primeListInFlight.remove(id)
        guard let listed, self.needsPrimeSession(id) else { return }
        // Re-read the tree: the list is a moment old and the tile may have moved on.
        guard let view = self.sessions[id], view.process.running, view.process.shellPid > 0 else { return }
        let fresh = ProcessTable.load().relatedPids(
          shellPid: view.process.shellPid,
          foregroundGroup: ProcessAttention.foregroundGroup(fd: view.process.childfd))
        guard case let .bound(reference) = PrimeSessionDiscovery.match(
          treePids: fresh, sessions: listed, tileWorkingDirectory: directory,
          boundElsewhere: bound.union(self.boundAgentSessionIDs()))
        else { return }
        self.primeAttempts[id] = nil
        self.onHostedAgent?(id, AgentTileConfiguration(tool: .prime).bindingPrimeSession(reference))
      }
    }
  }

  private func probeForeground() {
    let discoverHosts = onHostedAgent != nil && !sessions.isEmpty
    let table = discoverHosts ? ProcessTable.load() : nil
    let locator = discoverHosts ? AgentSessionLocator() : nil
    var bound = discoverHosts ? boundAgentSessionIDs() : []
    for (id, view) in sessions {
      guard view.process.running else { continue }
      considerForeground(
        ProcessAttention.foreground(
          fd: view.process.childfd,
          shellPid: view.process.shellPid
        ),
        for: id
      )
      if let table, let locator {
        discoverPrimeSession(for: id, view: view, table: table)
        guard
          let hosted = hostedAgent(
            for: id,
            excluding: bound,
            locator: locator,
            table: table
          )
        else { continue }
        if hostedBindings[id] != hosted {
          hostedBindings[id] = hosted
          if let sessionID = hosted.sessionID {
            bound.insert(sessionID)
          }
          onHostedAgent?(id, hosted)
        }
      }
    }
    attention.applyDecay()
  }

  /// UTF-8-safe suffix of at most `maxBytes`. Trims back to a code-point
  /// boundary when the cut would land mid-sequence.
  public static func utf8Suffix(_ string: String, maxBytes: Int) -> (text: String, truncated: Bool) {
    let data = Data(string.utf8)
    if data.count <= maxBytes {
      return (string, false)
    }
    var start = data.count - maxBytes
    while start < data.count && (data[start] & 0xC0) == 0x80 {
      start += 1
    }
    let slice = data.subdata(in: start..<data.count)
    return (String(data: slice, encoding: .utf8) ?? "", true)
  }

  // MARK: - Shift+Enter

  private func installShiftEnterMonitor() {
    guard shiftEnterMonitor == nil else { return }
    // Local monitors run on the main thread. Avoid MainActor.assumeIsolated
    // around the NSEvent return — NSEvent is not Sendable.
    shiftEnterMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
      [weak self] event in
      guard let self else { return event }
      return self.rewriteShiftEnterIfNeeded(event)
    }
  }

  /// When a Mosaic terminal is first responder and the user presses
  /// Shift+Enter, send the Kitty CSI-u sequence agents expect for newline and
  /// swallow the event so SwiftTerm does not also emit plain CR.
  private func rewriteShiftEnterIfNeeded(_ event: NSEvent) -> NSEvent? {
    guard TerminalKeyEncoding.shouldRewriteAsShiftEnter(
      keyCode: event.keyCode,
      modifierFlags: event.modifierFlags
    ) else { return event }

    guard let terminal = focusedSessionTerminal() else { return event }

    terminal.send(txt: TerminalKeyEncoding.shiftEnter)
    return nil
  }

  private func focusedSessionTerminal() -> LocalProcessTerminalView? {
    guard let responder = NSApp.keyWindow?.firstResponder as? LocalProcessTerminalView
    else { return nil }
    guard sessions.values.contains(where: { $0 === responder }) else { return nil }
    return responder
  }
}
