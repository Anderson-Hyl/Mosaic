import AppKit
import MosaicComponents
import MosaicCore
import SwiftTerm
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct TileAttentionStoreTests {
  @Test func onlyProcessTilesCarryAttention() {
    #expect(CanvasNodeKind.terminal.carriesProcess)
    #expect(CanvasNodeKind.agent.carriesProcess)
    #expect(!CanvasNodeKind.web.carriesProcess)
    #expect(!CanvasNodeKind.note.carriesProcess)
  }

  @Test func missingRecordIsQuiet() {
    let store = TileAttentionStore()
    let id = CanvasNodeID()
    #expect(store.status(for: id) == .quiet)
    #expect(store.record(for: id) == nil)
  }

  @Test func bellMarksWaitingAndASecondBellDoesNotRefresh() {
    let store = TileAttentionStore()
    let id = CanvasNodeID()
    store.bell(for: id)
    let first = store.record(for: id)
    #expect(first?.status == .waiting)
    store.bell(for: id)
    #expect(store.record(for: id)?.updatedAt == first?.updatedAt)
  }

  @Test func becomingWaitingAlertsOnceUntilItClears() {
    let store = TileAttentionStore()
    let id = CanvasNodeID()
    var alerts = 0
    var reported: [CanvasNodeID] = []
    store.onBecameWaiting = { nodeID in
      alerts += 1
      reported.append(nodeID)
    }
    store.bell(for: id)
    store.bell(for: id)
    #expect(alerts == 1)
    #expect(reported == [id])
    store.report(.waiting, for: id, note: "still here")
    #expect(alerts == 1)
    store.userInput(for: id)
    store.report(.waiting, for: id)
    #expect(alerts == 2)
    #expect(reported == [id, id])
  }

  @Test func userInputClearsWaitingOnly() {
    let store = TileAttentionStore()
    let waiting = CanvasNodeID()
    let quiet = CanvasNodeID()
    store.bell(for: waiting)
    store.userInput(for: waiting)
    store.userInput(for: quiet)
    #expect(store.status(for: waiting) == .quiet)
    #expect(store.record(for: waiting) == nil)
    #expect(store.status(for: quiet) == .quiet)
  }

  @Test func waitingIDsAreOldestFirst() {
    let store = TileAttentionStore()
    let older = CanvasNodeID()
    let newer = CanvasNodeID()
    store.bell(for: older)
    store.bell(for: newer)
    #expect(store.waitingIDs(in: [newer, older]) == [older, newer])
  }

  @Test func observerFiresOnBellAndClear() {
    let store = TileAttentionStore()
    let id = CanvasNodeID()
    var seen: [TileAttentionStatus] = []
    store.observe(id) {
      seen.append(store.status(for: id))
    }
    store.bell(for: id)
    store.clear(for: id)
    #expect(seen == [.waiting, .quiet])
  }

  @Test func exitZeroIsSucceededAndNonZeroIsFailed() {
    let store = TileAttentionStore()
    let ok = CanvasNodeID()
    let bad = CanvasNodeID()
    store.processExited(for: ok, exitCode: 0)
    store.processExited(for: bad, exitCode: 65)
    #expect(store.status(for: ok) == .succeeded)
    #expect(store.record(for: bad)?.status == .failed)
    #expect(store.record(for: bad)?.exitCode == 65)
  }

  @Test func waitpidStatusIsDecodedToTheExitCode() {
    let store = TileAttentionStore()
    let id = CanvasNodeID()
    store.processExited(for: id, exitCode: 65 << 8)
    #expect(store.record(for: id)?.exitCode == 65)
  }

  @Test func focusClearsWaitingAndCompletionsButNotRunning() {
    let store = TileAttentionStore()
    let waiting = CanvasNodeID()
    let done = CanvasNodeID()
    let running = CanvasNodeID()
    store.bell(for: waiting)
    store.processExited(for: done, exitCode: 0)
    store.markRunning(for: running)
    store.focus(for: waiting)
    store.focus(for: done)
    store.focus(for: running)
    #expect(store.status(for: waiting) == .quiet)
    #expect(store.status(for: done) == .quiet)
    #expect(store.status(for: running) == .running)
  }

  @Test func runningDoesNotOverrideWaiting() {
    let store = TileAttentionStore()
    let id = CanvasNodeID()
    store.bell(for: id)
    store.markRunning(for: id)
    #expect(store.status(for: id) == .waiting)
    store.markIdle(for: id)
    #expect(store.status(for: id) == .waiting)
  }

  @Test func completionsDecayAfterFiveMinutes() {
    let store = TileAttentionStore()
    var now = Date(timeIntervalSince1970: 1_700_000_000)
    store.now = { now }
    let id = CanvasNodeID()
    store.processExited(for: id, exitCode: 0)
    #expect(store.status(for: id) == .succeeded)
    now = now.addingTimeInterval(TileAttentionStore.completionLifetime - 1)
    store.applyDecay()
    #expect(store.status(for: id) == .succeeded)
    now = now.addingTimeInterval(2)
    store.applyDecay()
    #expect(store.status(for: id) == .quiet)
  }

  @Test func mcpReportSetsAndClears() {
    let store = TileAttentionStore()
    let id = CanvasNodeID()
    store.report(.waiting, for: id, note: "Allow?")
    #expect(store.record(for: id)?.note == "Allow?")
    store.report(.failed, for: id, note: " BUILD FAILED ")
    #expect(store.status(for: id) == .failed)
    #expect(store.record(for: id)?.note == "BUILD FAILED")
    store.report(.clear, for: id)
    #expect(store.status(for: id) == .quiet)
  }

  @Test func aWaitingNoteDoesNotRefreshTheQueueStamp() {
    let store = TileAttentionStore()
    let id = CanvasNodeID()
    store.bell(for: id)
    let first = store.record(for: id)?.updatedAt
    store.report(.waiting, for: id, note: "Allow?")
    #expect(store.record(for: id)?.updatedAt == first)
    #expect(store.record(for: id)?.note == "Allow?")
  }

  @Test func nextWaitingSkipsTheCurrentTile() {
    let store = TileAttentionStore()
    let older = CanvasNodeID()
    let newer = CanvasNodeID()
    store.bell(for: older)
    store.bell(for: newer)
    #expect(store.nextWaitingID(in: [older, newer], after: older) == newer)
    #expect(store.nextWaitingID(in: [older], after: older) == older)
  }

  @Test func globalObserverFiresOncePerChange() {
    let store = TileAttentionStore()
    var ticks = 0
    let token = store.observeAll { ticks += 1 }
    store.bell(for: CanvasNodeID())
    store.unobserveAll(token)
    store.bell(for: CanvasNodeID())
    #expect(ticks == 1)
  }
}

@MainActor
@Suite
struct MosaicTerminalViewBellTests {
  @Test func feedingBELInvokesOnBellAndDoesNotRequireAProcess() {
    _ = NSApplication.shared
    let view = MosaicTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 240))
    var bells = 0
    view.onBell = { bells += 1 }
    view.getTerminal().feed(text: "\u{7}")
    #expect(bells == 1)
  }

  @Test func sendReportsUserInput() {
    _ = NSApplication.shared
    let view = MosaicTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 240))
    var inputs = 0
    view.onUserInput = { inputs += 1 }
    view.send(txt: "y")
    #expect(inputs == 1)
  }

  @Test func hostOutputReportsOnOutput() {
    _ = NSApplication.shared
    let view = MosaicTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 240))
    var outputs = 0
    view.onOutput = { outputs += 1 }
    view.dataReceived(slice: Array("hi".utf8)[...])
    #expect(outputs == 1)
  }
}

@MainActor
@Suite
struct TerminalRecentOutputTests {
  @Test func outputAtTheShellKeepsRunningUntilTheWindowCloses() {
    let sessions = TerminalSessionStore()
    let id = CanvasNodeID()
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    sessions.noteOutput(for: id, now: t0)
    #expect(sessions.attention.status(for: id) == .running)
    sessions.considerForeground(.atShell, for: id, now: t0.addingTimeInterval(0.4))
    #expect(sessions.attention.status(for: id) == .running)
    sessions.considerForeground(.atShell, for: id, now: t0.addingTimeInterval(2))
    #expect(sessions.attention.status(for: id) == .quiet)
  }

  @Test func recentOutputDoesNotOverrideWaiting() {
    let sessions = TerminalSessionStore()
    let id = CanvasNodeID()
    sessions.attention.bell(for: id)
    sessions.noteOutput(for: id)
    #expect(sessions.attention.status(for: id) == .waiting)
  }
}

@MainActor
@Suite
struct TerminalAttentionChromeTests {
  private func node() -> CanvasNode {
    CanvasNode(
      kind: .agent,
      title: "Claude",
      frame: CanvasRect(x: 0, y: 0, width: 360, height: 240),
      content: AgentTool.claude.rawValue,
      shortcutDigit: 1
    )
  }

  private func firstDot(in view: NSView) -> TileAttentionDot? {
    if let dot = view as? TileAttentionDot { return dot }
    for child in view.subviews {
      if let found = firstDot(in: child) { return found }
    }
    return nil
  }

  private func firstTag(in view: NSView) -> TileAttentionTag? {
    if let tag = view as? TileAttentionTag { return tag }
    for child in view.subviews {
      if let found = firstTag(in: child) { return found }
    }
    return nil
  }

  @Test func chromeShowsAQuietDotOnAnAgentTile() {
    let view = TerminalNodeView(
      node: node(),
      tier: .preview,
      theme: .standard,
      sessions: TerminalSessionStore()
    )
    view.frame = NSRect(x: 0, y: 0, width: 360, height: 240)
    view.layoutSubtreeIfNeeded()
    let dot = firstDot(in: view)
    #expect(dot != nil)
    #expect(dot?.isHidden == false)
    #expect(dot?.status == .quiet)
  }

  @Test func thumbnailKeepsTheDotWhenWaiting() {
    let sessions = TerminalSessionStore()
    let node = node()
    sessions.attention.bell(for: node.id)
    let view = TerminalNodeView(
      node: node,
      tier: .thumbnail,
      theme: .standard,
      sessions: sessions
    )
    view.frame = NSRect(x: 0, y: 0, width: 160, height: 110)
    view.layoutSubtreeIfNeeded()
    let dot = firstDot(in: view)
    #expect(dot?.isHidden == false)
    #expect(dot?.status == .waiting)
  }

  @Test func thumbnailHidesTheTagButKeepsTheDot() {
    let sessions = TerminalSessionStore()
    let node = node()
    sessions.attention.bell(for: node.id)
    let view = TerminalNodeView(
      node: node,
      tier: .thumbnail,
      theme: .standard,
      sessions: sessions
    )
    view.frame = NSRect(x: 0, y: 0, width: 160, height: 110)
    view.layoutSubtreeIfNeeded()
    #expect(firstDot(in: view)?.status == .waiting)
    #expect(firstTag(in: view)?.isHidden == true)
  }

  @Test func waitingPaintsATagBetweenTheTitleAndTheBadge() {
    let sessions = TerminalSessionStore()
    let node = node()
    sessions.attention.bell(for: node.id)
    let view = TerminalNodeView(
      node: node,
      tier: .preview,
      theme: .standard,
      sessions: sessions
    )
    view.frame = NSRect(x: 0, y: 0, width: 360, height: 240)
    view.layoutSubtreeIfNeeded()
    let tag = firstTag(in: view)
    #expect(tag?.isHidden == false)
    #expect(tag?.labelTextForTesting.contains("waiting") == true)
  }

  @Test func aBellOnTheSessionPaintsTheDotWaiting() {
    let sessions = TerminalSessionStore()
    let node = node()
    let view = TerminalNodeView(
      node: node,
      tier: .preview,
      theme: .standard,
      sessions: sessions
    )
    view.frame = NSRect(x: 0, y: 0, width: 360, height: 240)
    view.layoutSubtreeIfNeeded()
    sessions.attention.bell(for: node.id)
    #expect(firstDot(in: view)?.status == .waiting)
  }
}

@MainActor
@Suite(.serialized)
struct TerminalSessionAttentionTests {
  @Test func aChildWritingBELMarksWaiting() async {
    let sessions = TerminalSessionStore(
      configuration: .init(
        executable: "/bin/zsh",
        arguments: ["-c", "printf '\\a'; exec cat"],
        workingDirectory: NSTemporaryDirectory()
      )
    )
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    _ = sessions.session(for: id, startingIfNeeded: nil)
    let deadline = Date(timeIntervalSinceNow: 5)
    while Date() < deadline {
      if sessions.attention.status(for: id) == .waiting { break }
      try? await Task.sleep(for: .milliseconds(50))
    }
    #expect(
      sessions.attention.status(for: id) == .waiting,
      "BEL written to the PTY must reach MosaicTerminalView.bell"
    )
  }

  @Test func storeWiresBELAndInputOnASession() {
    let sessions = TerminalSessionStore()
    let id = CanvasNodeID()
    let view = sessions.session(for: id, startingIfNeeded: nil)
    view.getTerminal().feed(text: "\u{7}")
    #expect(sessions.attention.status(for: id) == .waiting)
    view.send(txt: "y")
    #expect(sessions.attention.status(for: id) == .quiet)
    sessions.closeAll()
  }

  @Test func closingASessionClearsWaiting() {
    let sessions = TerminalSessionStore()
    let id = CanvasNodeID()
    _ = sessions.session(for: id, startingIfNeeded: nil)
    sessions.attention.bell(for: id)
    sessions.closeSession(for: id)
    #expect(sessions.attention.status(for: id) == .quiet)
  }

  @Test func aChildExitingZeroMarksSucceeded() async {
    let sessions = TerminalSessionStore(
      configuration: .init(
        executable: "/bin/zsh",
        arguments: ["-c", "exit 0"],
        workingDirectory: NSTemporaryDirectory()
      )
    )
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    _ = sessions.session(for: id, startingIfNeeded: nil)
    let deadline = Date(timeIntervalSinceNow: 5)
    while Date() < deadline {
      if sessions.attention.status(for: id) == .succeeded { break }
      try? await Task.sleep(for: .milliseconds(50))
    }
    #expect(sessions.attention.status(for: id) == .succeeded)
    #expect(sessions.attention.record(for: id)?.exitCode == 0)
  }

  @Test func aChildExitingNonZeroMarksFailed() async {
    let sessions = TerminalSessionStore(
      configuration: .init(
        executable: "/bin/zsh",
        arguments: ["-c", "exit 65"],
        workingDirectory: NSTemporaryDirectory()
      )
    )
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    _ = sessions.session(for: id, startingIfNeeded: nil)
    let deadline = Date(timeIntervalSinceNow: 5)
    while Date() < deadline {
      if sessions.attention.status(for: id) == .failed { break }
      try? await Task.sleep(for: .milliseconds(50))
    }
    #expect(sessions.attention.status(for: id) == .failed)
    #expect(sessions.attention.record(for: id)?.exitCode == 65)
  }
}

@MainActor
@Suite
struct TileAttentionCopyTests {
  @Test func waitingTagUsesAgeAndNoteOverridesIt() {
    let start = Date(timeIntervalSince1970: 1_000)
    let record = TileAttentionStore.Record(
      status: .waiting,
      updatedAt: start
    )
    #expect(
      TileAttentionCopy.tag(for: record, now: start.addingTimeInterval(26)) == "waiting · 26s"
    )
    let noted = TileAttentionStore.Record(
      status: .waiting,
      note: "Allow?",
      updatedAt: start
    )
    #expect(TileAttentionCopy.tag(for: noted, now: start) == "Allow?")
  }

  @Test func failedTagCarriesTheExitCode() {
    let record = TileAttentionStore.Record(
      status: .failed,
      exitCode: 65,
      updatedAt: Date()
    )
    #expect(TileAttentionCopy.tag(for: record, now: Date()) == "exit 65")
  }

  @Test func ageTicksOnTheDisplayedBoundary() {
    let start = Date(timeIntervalSince1970: 1_000)
    #expect(
      abs(TileAttentionCopy.nextUpdateDelay(since: start, now: start) - 1) < 0.001
    )
    #expect(
      abs(
        TileAttentionCopy.nextUpdateDelay(since: start, now: start.addingTimeInterval(26.2)) - 0.8
      ) < 0.001
    )
    #expect(
      abs(TileAttentionCopy.nextUpdateDelay(since: start, now: start.addingTimeInterval(60)) - 60)
        < 0.001
    )
    #expect(
      abs(TileAttentionCopy.nextUpdateDelay(since: start, now: start.addingTimeInterval(90)) - 30)
        < 0.001
    )
    #expect(
      abs(
        TileAttentionCopy.nextUpdateDelay(since: start, now: start.addingTimeInterval(3_600))
          - 3_600
      ) < 0.001
    )
  }
}

@MainActor
@Suite
struct TileAttentionTagTests {
  @Test func waitingWithoutANoteSchedulesASecondTick() {
    let tag = TileAttentionTag(frame: .zero)
    let start = Date(timeIntervalSince1970: 1_000)
    tag.apply(
      record: TileAttentionStore.Record(status: .waiting, updatedAt: start),
      now: start,
      theme: .standard
    )
    #expect(tag.labelTextForTesting == "waiting · 1s")
    let first = tag.ageTimerIntervalForTesting
    #expect(first != nil)
    #expect(first! <= 1.01)
    #expect(first! >= 0.05)
    tag.apply(
      record: TileAttentionStore.Record(status: .waiting, updatedAt: start),
      now: start.addingTimeInterval(0.4),
      theme: .standard
    )
    #expect(tag.ageTimerIntervalForTesting == first)
  }

  @Test func aNoteStopsTheAgeTimer() {
    let tag = TileAttentionTag(frame: .zero)
    let start = Date()
    tag.apply(
      record: TileAttentionStore.Record(status: .waiting, note: "Allow?", updatedAt: start),
      now: start,
      theme: .standard
    )
    #expect(tag.labelTextForTesting == "Allow?")
    #expect(tag.ageTimerIntervalForTesting == nil)
  }
}

@MainActor
@Suite
struct AttentionPillTests {
  @Test func thePillHidesWhenNothingIsWaiting() {
    let pill = AttentionPillView(frame: .zero)
    pill.apply(count: 0, titles: [], theme: .standard)
    #expect(pill.isHidden)
    #expect(pill.count == 0)
    pill.apply(count: 2, titles: ["Agent", "Build"], theme: .standard)
    #expect(!pill.isHidden)
    #expect(pill.count == 2)
  }
}
