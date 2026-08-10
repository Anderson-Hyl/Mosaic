import AppKit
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
@MainActor
public final class TerminalSessionStore {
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

  private var sessions: [CanvasNodeID: LocalProcessTerminalView] = [:]

  public init(configuration: Configuration = Configuration()) {
    self.configuration = configuration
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
      return existing
    }

    let view = LocalProcessTerminalView(
      frame: NSRect(origin: .zero, size: initialSize)
    )
    view.processDelegate = delegate
    sessions[id] = view
    view.startProcess(
      executable: configuration.executable,
      args: configuration.arguments,
      environment: nil,
      execName: nil,
      currentDirectory: resolvedDirectory(workingDirectory)
    )
    if let startupCommand, !startupCommand.isEmpty {
      // The tty buffers it until the shell reads, so it survives dotfile startup.
      view.send(txt: startupCommand + "\n")
    }
    return view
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
    return true
  }

  /// Ends a session for good. Called when its tile is deleted.
  public func closeSession(for id: CanvasNodeID) {
    guard let view = sessions.removeValue(forKey: id) else { return }
    view.processDelegate = nil
    view.terminate()
    view.removeFromSuperview()
  }

  public func closeSessions(for ids: some Sequence<CanvasNodeID>) {
    for id in ids {
      closeSession(for: id)
    }
  }

  public func closeAll() {
    closeSessions(for: Array(sessions.keys))
  }
}
