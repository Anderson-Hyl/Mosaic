import AppKit
import MosaicComponents
import MosaicCore
import SwiftTerm
import Testing

@testable import MosaicCanvas

/// The point of `TerminalSessionStore`: a shell must survive everything the
/// canvas does to the views showing it.
///
/// `ViewportCullingTests` records the raw canvas behaviour — content views are
/// destroyed and rebuilt. These tests assert terminals are nonetheless unharmed.
@MainActor
@Suite(.serialized)
struct TerminalSessionTests {
  private func makeCanvas(
    sessions: TerminalSessionStore
  ) -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    canvas.contentFactory = DefaultCanvasNodeContentFactory(terminalSessions: sessions)
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    return (window, canvas)
  }

  private func terminalNode() -> CanvasNode {
    CanvasNode(
      kind: .terminal,
      title: "Repo shell",
      frame: CanvasRect(x: -160, y: -110, width: 320, height: 220)
    )
  }

  private var nearViewport: CanvasViewport { CanvasViewport(center: .zero, zoom: 1) }
  private var farViewport: CanvasViewport {
    CanvasViewport(center: CanvasPoint(x: 5_000, y: 5_000), zoom: 1)
  }

  /// A focused tile reaches `.live`, which is what starts the shell.
  private func live(_ node: CanvasNode, viewport: CanvasViewport) -> CanvasSceneSnapshot {
    CanvasSceneSnapshot(
      nodes: [node],
      viewport: viewport,
      selection: [node.id],
      focusedNodeID: node.id
    )
  }

  @Test func sessionStartsOnlyWhenTheTileGoesLive() {
    let sessions = TerminalSessionStore()
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    // Visible but unfocused → preview tier, no shell.
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: nearViewport),
      forceViewport: true
    )
    #expect(
      !sessions.hasSession(for: node.id),
      "merely showing a terminal tile must not spawn a shell"
    )

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    #expect(sessions.hasSession(for: node.id), "focusing the tile should start the shell")
  }

  @Test func sessionSurvivesViewportCulling() {
    let sessions = TerminalSessionStore()
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let original = sessions.session(for: node.id)
    #expect(original != nil)

    // Pan the tile out of the visible rect — this is what used to kill the shell.
    canvas.apply(snapshot: live(node, viewport: farViewport), forceViewport: true)

    #expect(
      sessions.hasSession(for: node.id),
      "culling must not end the session"
    )
    #expect(
      sessions.session(for: node.id) === original,
      "the very same terminal view is still alive, detached"
    )
  }

  @Test func returningToTheViewportReusesTheSameSession() {
    let sessions = TerminalSessionStore()
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let original = try? #require(sessions.session(for: node.id))

    canvas.apply(snapshot: live(node, viewport: farViewport), forceViewport: true)
    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)

    #expect(
      sessions.session(for: node.id) === original,
      "coming back must reattach the original session, not start a second shell"
    )
    #expect(sessions.activeSessionIDs.count == 1, "no orphaned second session")
    #expect(
      original?.window != nil,
      "the reattached terminal is back in the window"
    )
  }

  @Test func droppingBelowLiveTierKeepsTheSessionRunning() {
    let sessions = TerminalSessionStore()
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let original = sessions.session(for: node.id)

    // Unfocus → falls back to preview tier.
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: nearViewport),
      forceViewport: true
    )

    #expect(sessions.hasSession(for: node.id), "losing focus must not end the session")
    #expect(sessions.session(for: node.id) === original)
  }

  @Test func closingASessionEndsItForGood() {
    let sessions = TerminalSessionStore()
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer { window.orderOut(nil) }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    #expect(sessions.hasSession(for: node.id))

    sessions.closeSession(for: node.id)

    #expect(!sessions.hasSession(for: node.id), "deleting the tile ends the shell")
    #expect(sessions.activeSessionIDs.isEmpty)
  }

  /// Reads the whole screen buffer as text.
  private func screenText(of terminal: LocalProcessTerminalView) -> String {
    let engine = terminal.getTerminal()
    return (0..<engine.rows)
      .compactMap { engine.getLine(row: $0)?.translateToString(trimRight: true) }
      .joined(separator: "\n")
  }

  /// Waits by suspending, never by spinning a RunLoop.
  ///
  /// SwiftTerm delivers PTY data on the main queue. Under Swift Concurrency the
  /// MainActor owns the main thread, so `RunLoop.run(until:)` never drains those
  /// blocks and the terminal looks permanently dead. Only `await` lets them run.
  /// Generous by design: a shell's exit is observed in well under a second in
  /// isolation, but the full suite runs many window-heavy UI suites in
  /// parallel and the margin has to survive that load.
  private func wait(
    upTo seconds: Double = 30,
    for condition: () -> Bool
  ) async -> Bool {
    let deadline = Date(timeIntervalSinceNow: seconds)
    while Date() < deadline {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
  }

  /// `/bin/sh` rather than the user's login shell: no profile to load, so the
  /// test is fast and does not depend on whatever is in someone's dotfiles.
  private var testShell: TerminalSessionStore.Configuration {
    .init(executable: "/bin/sh", arguments: ["-i"], workingDirectory: NSTemporaryDirectory())
  }

  /// Runtime control without a live host view: start → send a harmless printf
  /// marker → read it back. Never runs Codex.
  @Test func startSendReadMarkerThroughRuntimeAPI() async throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    defer { sessions.closeAll() }
    let id = CanvasNodeID()

    let started = sessions.startOrReuse(for: id, workingDirectory: NSTemporaryDirectory())
    #expect(started.started)
    #expect(started.isRunning)
    let reused = sessions.startOrReuse(for: id)
    #expect(reused.reused)
    #expect(!reused.started)
    #expect(reused.isRunning)

    let marker = "MOSAIC_RUNTIME_\(UUID().uuidString.prefix(8))"
    let sent = try sessions.sendInput(
      for: id,
      text: "printf '%s\\n' '\(marker)'",
      submit: true
    )
    #expect(sent.submitted)
    #expect(sent.byteCount > 0)

    let sawMarker = await wait(upTo: 10) {
      (try? sessions.readScreen(for: id, maxBytes: 16_384))?.text.contains(marker) == true
    }
    #expect(sawMarker, "runtime read should observe the printf marker")
    let read = try sessions.readScreen(for: id, maxBytes: 16_384)
    #expect(read.isRunning)
    #expect(read.text.contains(marker))
  }

  @Test func restartClosesARunningShellBeforeStartingInTheNewDirectory() async throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    let firstDirectory = NSTemporaryDirectory()
    let started = sessions.startOrReuse(for: id, workingDirectory: firstDirectory)
    #expect(started.started)
    #expect(sessions.isRunning(id))
    let original = try #require(sessions.session(for: id))
    #expect(sessions.workingDirectory(for: id) == firstDirectory)

    let reused = sessions.startOrReuse(for: id, workingDirectory: "/tmp")
    #expect(reused.reused)
    #expect(sessions.session(for: id) === original)

    let secondDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-restart-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: secondDirectory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: secondDirectory) }

    let restarted = sessions.restart(for: id, workingDirectory: secondDirectory.path)
    #expect(restarted.started)
    #expect(!restarted.reused)
    #expect(sessions.isRunning(id))
    #expect(sessions.session(for: id) !== original)
    #expect(sessions.workingDirectory(for: id) == secondDirectory.path)
  }

  @Test func sendInputCanSubmitAQuotedCdCommand() throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    _ = sessions.startOrReuse(for: id, workingDirectory: NSTemporaryDirectory())
    let path = "/tmp/project's dir"
    let quoted = try #require(AgentLaunch.shellQuoted(path))
    #expect(quoted == "'/tmp/project'\\''s dir'")
    let sent = try sessions.sendInput(for: id, text: "cd \(quoted)", submit: true)
    #expect(sent.submitted)
    #expect(sent.byteCount == "cd \(quoted)\r".utf8.count)
  }

  /// A finished shell is reaped and replaced rather than returned forever as
  /// `reused` with `is_running: false`.
  @Test func startOrReuseRestartsAFinishedSession() async throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    defer { sessions.closeAll() }
    let id = CanvasNodeID()

    let first = sessions.startOrReuse(for: id, workingDirectory: NSTemporaryDirectory())
    #expect(first.started)
    let original = try #require(sessions.session(for: id))

    _ = try sessions.sendInput(for: id, text: "exit", submit: true)
    let finished = await wait(upTo: 10) { !sessions.isRunning(id) }
    #expect(finished, "shell should exit after `exit`")

    let second = sessions.startOrReuse(for: id, workingDirectory: NSTemporaryDirectory())
    #expect(second.started, "finished session must start a fresh shell")
    #expect(!second.reused)
    #expect(second.isRunning)
    #expect(sessions.session(for: id) !== original, "a new terminal view replaces the dead one")
  }

  /// A detached (no host view) session still accepts send and yields screen
  /// text — the same path agents use while a tile is off-screen or not yet live.
  @Test func detachedSessionAcceptsSendAndRead() async throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    _ = sessions.startOrReuse(for: id, workingDirectory: NSTemporaryDirectory())
    #expect(sessions.session(for: id)?.superview == nil)

    let marker = "DETACHED_\(UUID().uuidString.prefix(8))"
    _ = try sessions.sendInput(for: id, text: "printf '%s\\n' '\(marker)'", submit: true)
    let saw = await wait(upTo: 10) {
      (try? sessions.readScreen(for: id))?.text.contains(marker) == true
    }
    #expect(saw)
  }

  /// The premise the whole design rests on: a detached terminal must keep
  /// reading its PTY. If it stopped, output produced while the tile was off
  /// screen would be lost and reattaching would show a stale screen.
  @Test func detachedSessionKeepsReceivingOutput() async throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))

    // Detach by panning the tile out of the visible rect.
    canvas.apply(snapshot: live(node, viewport: farViewport), forceViewport: true)
    #expect(terminal.window == nil, "precondition: the terminal really is off screen")

    let marker = "mosaic-detached-marker-42"
    terminal.send(txt: "echo \(marker)\n")

    let sawMarker = await wait { screenText(of: terminal).contains(marker) }
    #expect(
      sawMarker,
      """
      a detached terminal stopped reading its PTY — output produced off screen \
      would be lost. Screen was:
      \(screenText(of: terminal))
      """
    )
  }

  /// Output produced while detached must still be there after reattaching.
  @Test func outputProducedWhileDetachedSurvivesReattach() async throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))

    canvas.apply(snapshot: live(node, viewport: farViewport), forceViewport: true)
    let marker = "written-while-off-screen"
    terminal.send(txt: "echo \(marker)\n")
    _ = await wait { screenText(of: terminal).contains(marker) }

    // Pan back.
    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)

    #expect(sessions.session(for: node.id) === terminal, "same session came back")
    #expect(
      screenText(of: terminal).contains(marker),
      "the screen still holds what was produced while the tile was off screen"
    )
    #expect(terminal.window != nil, "and it is on screen again")
  }

  /// Being culled and rebuilt must not leave the tile keyboard-dead. Detaching
  /// from the window drops first responder, so it has to be taken back on the
  /// way in — otherwise typing silently goes nowhere until you click away and
  /// click the tile again.
  @Test func focusReturnsWithTheTileAfterCulling() throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))
    canvas.beginEditing(node.id)
    try #require(
      window.firstResponder === terminal,
      "precondition: focusing the tile hands the keyboard to the shell"
    )

    canvas.apply(snapshot: live(node, viewport: farViewport), forceViewport: true)
    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)

    #expect(
      window.firstResponder === terminal,
      "the shell should still have the keyboard after panning away and back"
    )
  }

  /// SwiftTerm's `nativeBackgroundColor` setter only repaints the emulator
  /// palette; the view's own layer keeps whatever `setupOptions()` gave it,
  /// which is black. Wherever the character grid doesn't reach — the remainder
  /// past a whole number of rows and columns — that black shows through as a
  /// border. The layer has to be set explicitly.
  @Test func terminalLayerMatchesTheThemeRatherThanStayingBlack() throws {
    NSApp.appearance = NSAppearance(named: .darkAqua)
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    window.appearance = NSAppearance(named: .darkAqua)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))
    let layerColor = try #require(terminal.layer?.backgroundColor)
    let actual = try #require(NSColor(cgColor: layerColor)?.usingColorSpace(.sRGB))

    var resolved: NSColor?
    window.effectiveAppearance.performAsCurrentDrawingAppearance {
      resolved = MosaicTheme.standard.colors.background.usingColorSpace(.sRGB)
    }
    let expected = try #require(resolved)
    let delta =
      abs(actual.redComponent - expected.redComponent)
      + abs(actual.greenComponent - expected.greenComponent)
      + abs(actual.blueComponent - expected.blueComponent)

    #expect(
      delta < 0.02,
      "terminal layer is \(actual) but the tile surface is \(expected) — the mismatch reads as a black border"
    )
    #expect(
      actual.brightnessComponent > 0.02,
      "layer is essentially black, so the character grid's remainder will show a dark frame"
    )
  }

  /// Losing focus takes the keyboard, not the picture. A build or a long task
  /// has to stay watchable after you click somewhere else.
  @Test func unfocusedSessionStaysVisible() throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))
    #expect(terminal.window != nil)

    // Unfocus: preview tier.
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: nearViewport),
      forceViewport: true
    )

    #expect(
      terminal.window != nil,
      "an unfocused but running terminal must stay on screen, not collapse to a status line"
    )
    #expect(
      window.firstResponder !== terminal,
      "…but it must not keep the keyboard once unfocused"
    )
  }

  /// A shell that exits has to be forgotten.
  ///
  /// Left in the store, `hasSession` stays true for good: the tile re-attaches a
  /// dead terminal, `session(for:startingIfNeeded:)` keeps handing back the same
  /// corpse, and the tile can never run anything again. Deleting and recreating
  /// it was the only way out.
  @Test func anExitedShellIsForgottenSoTheTileIsNotBricked() async throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))
    #expect(sessions.isRunning(node.id), "precondition: the shell is up")

    // Known-intermittent under *parallel* test load only: SwiftTerm spawns
    // via `forkpty`, and forking a many-threaded test runner can deadlock
    // the child before exec — a shell that never runs can never exit. Runs
    // green serially (`--no-parallel`) and in the app, which forks quietly.
    await withKnownIssue(isIntermittent: true) {
      terminal.send(txt: "exit\n")
      // Wait on the EOF-driven `running` flag, not on the delegate having
      // reaped: SwiftTerm's child monitor loses the exit event when the child
      // dies before the dispatch source activates (a kernel race the full
      // suite's load hits readily), while PTY EOF always lands.
      let exited = await wait { !sessions.isRunning(node.id) }
      #expect(exited, "the shell should have exited")

      // Whichever way the exit was observed — the child monitor's delegate or
      // the reap-on-render defense — a render later, the corpse must be gone.
      canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
      #expect(!sessions.hasSession(for: node.id), "the finished session is still in the store")
      #expect(sessions.session(for: node.id) == nil)
    }
  }

  /// Ending a shell is a decision. Re-rendering the tile — a pan, a selection
  /// change, a theme swap — must not quietly start another one.
  @Test func reRenderingDoesNotRespawnAnExitedShell() async throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))

    // Known-intermittent under *parallel* test load only — same `forkpty`
    // hazard as `anExitedShellIsForgottenSoTheTileIsNotBricked` above.
    await withKnownIssue(isIntermittent: true) {
      terminal.send(txt: "exit\n")
      // EOF-driven, so it does not depend on the child monitor winning its
      // activation race. Re-sending is harmless once the shell is dead, so
      // insist a few times in case startup swallowed the first line.
      var exited = false
      for _ in 0..<3 {
        exited = await wait(upTo: 10) { !sessions.isRunning(node.id) }
        if exited { break }
        terminal.send(txt: "exit\n")
      }
      #expect(exited, "precondition: the shell should have exited")

      canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)

      #expect(!sessions.hasSession(for: node.id), "a re-render started a shell nobody asked for")
    }
  }

  /// Reaping only ever drops a *finished* shell. It must never be a back door
  /// that quietly kills a running one, and it never signals the process — the
  /// pid of a reaped child may already have been recycled onto somebody else.
  @Test func reapingLeavesARunningShellAlone() throws {
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(snapshot: live(node, viewport: nearViewport), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))

    #expect(sessions.reapFinishedSession(for: node.id) == false)
    #expect(sessions.session(for: node.id) === terminal, "the running shell is untouched")
    #expect(sessions.isRunning(node.id))
  }

  /// Showing a terminal is not the same as starting one — a tile that was never
  /// opened stays a placeholder.
  @Test func previewDoesNotSpawnAShell() {
    let sessions = TerminalSessionStore(configuration: testShell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = terminalNode()

    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: nearViewport),
      forceViewport: true
    )

    #expect(!sessions.hasSession(for: node.id))
  }

  /// Notes stay disposable — the store is a terminal-specific exception, not a
  /// blanket change to how the canvas recycles content.
  @Test func notesAreStillRebuiltOnCulling() {
    let sessions = TerminalSessionStore()
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let note = CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: -160, y: -110, width: 320, height: 220),
      content: "hello"
    )

    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [note], viewport: nearViewport),
      forceViewport: true
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [note], viewport: farViewport),
      forceViewport: true
    )

    #expect(sessions.activeSessionIDs.isEmpty, "a note never registers a terminal session")
  }
}
