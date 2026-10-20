import AppKit
import MosaicComponents
import MosaicCore
import Testing
import WebKit
@testable import MosaicCanvas

@MainActor
struct LoopPresentationTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["MOSAIC_LOOP_REVIEW_IMAGES"] != nil))
  func exportReadingReview() async throws {
    _ = NSApplication.shared
    let destination = try #require(ProcessInfo.processInfo.environment["MOSAIC_LOOP_REVIEW_IMAGES"])
    let output = URL(fileURLWithPath: destination)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let oldAppearance = NSApp.appearance
    defer { NSApp.appearance = oldAppearance }
    for appearance in ["dark", "light"] {
      NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
      let recorder = TaskLoopSnapshotTests.Recorder(output: output, appearance: appearance)
      var task = reviewTask()
      task.attempts[0].groups = TaskLoopSnapshotFixtures.groups
      task.attempts[0].prompt = "Show guidance only in an ordinary empty room. Preserve the lobby."
      for role: LoopTileBinding.Role in [.doc, .code] {
        let node = TaskLoopSnapshotFixtures.node(task, role: role, size: .init(width: 560, height: 460))
        let view = recorder.themed {
          let view = LoopNodeView(node: node, tier: .live, theme: .standard)
          view.apply(node: node, tier: .live, theme: .standard, task: task, isSelected: true, isMaximized: false)
          return view
        }
        if role == .code, let control = segmentedControl("Reading", in: view) {
          control.selectedSegment = 1
          _ = control.sendAction(control.action, to: control.target)
        }
        _ = try await recorder.capture(view, role.rawValue, role.rawValue, "Actual native component", size: .init(width: 560, height: 460))
      }
      let node = TaskLoopSnapshotFixtures.node(task, role: .code, size: .init(width: 560, height: 460))
      let context = LoopFeedbackContext(task: task, tileID: node.id.rawValue, role: .code)
      task.feedbackMessages = [LoopFeedbackMessage(context: context, intent: .ask,
        text: "为什么这里需要同时判断 tile 和 workspace？", reply: "空房间需要同时满足两个条件：\n\n- 没有 tile\n- 没有 workspace\n\n这次回答只解释当前改动，没有开始新步骤。", status: .answered)]
      let thread = recorder.themed {
        let thread = LoopNodeView(node: node, tier: .live, theme: .standard)
        thread.apply(node: node, tier: .live, theme: .standard, task: task, isSelected: true, isMaximized: false)
        return thread
      }
      let button = try #require(descendants(thread).compactMap { $0 as? NSButton }.first { $0.title == "Conversation" })
      _ = button.sendAction(button.action, to: button.target)
      _ = try await recorder.capture(thread, "conversation", "Conversation", "Fixture reply; not a real model run", size: .init(width: 560, height: 460))
      for role: LoopTileBinding.Role in [.doc, .code] {
        let size = NSSize(width: 1080, height: 820)
        let node = TaskLoopSnapshotFixtures.node(task, role: role, size: size)
        let expanded = recorder.themed {
          let expanded = LoopNodeView(node: node, tier: .live, theme: .standard)
          expanded.appearance = NSApp.appearance
          expanded.frame = NSRect(origin: .zero, size: size)
          expanded.apply(node: node, tier: .live, theme: .standard, task: task, isSelected: true, isMaximized: true)
          return expanded
        }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSApp.appearance
        window.contentView = expanded
        window.layoutIfNeeded()
        expanded.layoutSubtreeIfNeeded()
        let web = try #require(descendants(expanded).compactMap { $0 as? WKWebView }.first)
        let deadline = Date().addingTimeInterval(8)
        var ready = false
        while Date() < deadline {
          let content = try? await web.evaluateJavaScript("document.body.innerText") as? String
          if content?.contains(role == .doc ? "Acceptance" : "Verification") == true { ready = true; break }
          try await Task.sleep(for: .milliseconds(40))
        }
        #expect(ready)
        let background = try await web.evaluateJavaScript("getComputedStyle(document.body).backgroundColor") as? String
        if appearance == "light" { #expect(background == "rgb(255, 255, 255)") }
        let image = try await web.takeSnapshot(configuration: nil)
        let tiff = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: output.appendingPathComponent("\(role.rawValue)-expanded-\(appearance).png"))
        window.contentView = nil
        window.close()
      }
    }
  }

  @Test func actualSwitchUsesRequestedStateAndSurvivesHeartbeat() async throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let node = CanvasNode(kind: .terminal, title: "Loop probe", frame: .init(x: 0, y: 0, width: 500, height: 350))
    let connection = LoopConnectionState.shared
    connection.register(tileID: node.id.rawValue)
    connection.sessionStarted(tileID: node.id.rawValue, sessionID: "test-session", directory: "/tmp")
    let bridge = UUID()
    connection.bridgeConnected(tileID: node.id.rawValue, bridgeID: bridge, listed: true)
    defer { connection.remove(tileID: node.id.rawValue); window.close() }
    let factory = DefaultCanvasNodeContentFactory()
    let host = CanvasNodeHostView(node: node, tier: .preview, contentFactory: factory)
    window.contentView = host
    func refresh() { host.update(node: node, tier: .preview, isSelected: false, zoom: 1) }
    var requests: [Bool] = []
    factory.onLoopArmToggled = { id, enabled in
      requests.append(enabled)
      if enabled { factory.loopArmed.insert(id.rawValue) }
      else { factory.loopArmed.remove(id.rawValue) }
      refresh()
    }
    refresh()
    func findSwitch(_ view: NSView) -> NSSwitch? {
      if let value = view as? NSSwitch { return value }
      return view.subviews.lazy.compactMap(findSwitch).first
    }
    let control = try #require(findSwitch(host))
    #expect(control.isEnabled)
    for _ in 0..<2 {
      control.state = .on
      _ = control.sendAction(control.action, to: control.target)
      connection.bridgeConnected(tileID: node.id.rawValue, bridgeID: bridge, listed: false)
      await Task.yield()
      await Task.yield()
      #expect(control.state == .on)
    }
    #expect(requests == [true, true])
    #expect(factory.loopArmed.contains(node.id.rawValue))
    #expect(factory.terminalSessions.activeSessionIDs.isEmpty)
  }

  final class Factory: CanvasNodeContentFactory {
    var state = CanvasNodeSupplementaryState()
    var applied: [CanvasNodeSupplementaryState] = []
    var made = 0
    func supplementaryState(for node: CanvasNode) -> CanvasNodeSupplementaryState { state }
    func makeContentView(for node: CanvasNode, tier: NodeRenderTier) -> NSView {
      made += 1
      return NSView()
    }
    func updateContentView(_ view: NSView, node: CanvasNode, tier: NodeRenderTier) {
      applied.append(state)
    }
  }

  @Test func armAndTaskUpdatesReachUnchangedHostWithoutRecreatingContent() {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let factory = Factory()
    let node = CanvasNode(kind: .terminal, title: "Grok", frame: .init(x: 0, y: 0, width: 400, height: 300))
    let host = CanvasNodeHostView(node: node, tier: .preview, contentFactory: factory)
    window.contentView = host
    func refresh() { host.update(node: node, tier: .preview, isSelected: false, zoom: 1) }
    refresh()
    let content = host.contentView
    let count = factory.applied.count
    refresh()
    #expect(factory.applied.count == count)
    factory.state.loopArmed = true
    refresh()
    #expect(factory.applied.last?.loopArmed == true)
    factory.state.loopArmed = false
    refresh()
    #expect(factory.applied.last?.loopArmed == false)
    var task = LoopTask(id: UUID(), roomID: UUID(), sourceTileID: node.id.rawValue,
      directory: "/tmp", revisions: [], snapshot: .make(head: "", status: "", diff: ""),
      groups: [], checks: [], docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID())
    factory.state.loopTask = task
    refresh()
    task.phase = .planReady
    factory.state.loopTask = task
    refresh()
    #expect(factory.applied.last?.loopTask?.phase == .planReady)
    #expect(factory.made == 1)
    #expect(host.contentView === content)
  }

  @Test func readingTilesExposeTheSameLimitedAccept() throws {
    let task = reviewTask()
    var decisions: [LoopDecisionContext] = []
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    func presented(_ role: LoopTileBinding.Role, kind: CanvasNodeKind) -> LoopNodeView {
      let node = CanvasNode(kind: kind, title: role.rawValue, frame: .init(x: 0, y: 0, width: 560, height: 420),
        content: LoopTileBinding(taskID: task.id, role: role).contentValue)
      let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
      view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
      view.onLimitedAccept = { decisions.append($0) }
      return view
    }
    let code = presented(.code, kind: .loopCode)
    let verification = presented(.verification, kind: .loopVerification)
    window.contentView = code
    let codeAccept = try #require(visibleButtons(code).first { $0.title == "Accept with limit" })
    #expect(descendants(code).compactMap { $0 as? NSPopUpButton }.contains { $0.itemTitles.contains("Refine") && $0.itemTitles.contains("Rewrite") })
    _ = codeAccept.sendAction(codeAccept.action, to: codeAccept.target)
    window.contentView = verification
    let verificationAccept = try #require(visibleButtons(verification).first { $0.title == "Accept with limit" })
    #expect(visibleButtons(verification).contains { $0.title == "Record observation…" })
    _ = verificationAccept.sendAction(verificationAccept.action, to: verificationAccept.target)
    #expect(decisions.count == 2)
    #expect(decisions.allSatisfy { $0.taskID == task.id && $0.planRevision == task.activeRevision })
  }

  @Test func compactOutputHasStableOverviewAndDedicatedSourceReader() throws {
    let task = reviewTask()
    for width: CGFloat in [440, 900] {
      let card = try presentedCode(task, width: width)
      defer { card.window.close() }
      let before = visibleText(in: card.view).joined()
      #expect(before.contains("Intent"))
      #expect(!before.contains("@@"))
      #expect(before.contains("human observation still open"))
      card.view.apply(node: card.node, tier: .live, theme: .standard, task: task,
        isSelected: true, isMaximized: false)
      card.view.layoutSubtreeIfNeeded()
      #expect(visibleText(in: card.view).joined() == before)
      #expect(descendants(card.view).allSatisfy { !($0 is LoopHTMLReadingView) })
      let control = try #require(segmentedControl("Reading", in: card.view))
      control.selectedSegment = 1
      _ = control.sendAction(control.action, to: control.target)
      card.view.layoutSubtreeIfNeeded()
      let source = try #require(descendants(card.view).compactMap { $0 as? LoopDiffReadingView }.first)
      #expect(!source.isHiddenOrHasHiddenAncestor)
      #expect(visibleText(in: card.view).joined().contains("@@"))
    }
  }

  @Test func readingFocusKeepsTheSameAttemptAndSurvivesHostUpdates() throws {
    let task = reviewTask()
    let card = try presentedCode(task, width: 560)
    defer { card.window.close() }
    var selectedAttempts: [Int] = []
    card.view.onSelectAttempt = { _, index in selectedAttempts.append(index) }
    let control = try #require(segmentedControl("Reading", in: card.view))
    control.selectedSegment = 1
    _ = control.sendAction(control.action, to: control.target)
    card.view.apply(node: card.node, tier: .live, theme: .standard, task: task,
      isSelected: true, isMaximized: false)
    card.view.layoutSubtreeIfNeeded()
    #expect(control.selectedSegment == 1)
    #expect(visibleText(in: card.view).joined().contains("@@"))
    control.selectedSegment = 2
    _ = control.sendAction(control.action, to: control.target)
    card.view.layoutSubtreeIfNeeded()
    let checks = visibleText(in: card.view).joined()
    #expect(checks.contains("Verdict"))
    #expect(checks.contains("Gap: guidance hiding after a create still to observe"))
    #expect(!checks.contains("@@"))
    #expect(selectedAttempts.isEmpty)
    #expect(task.selectedAttempt == 0)
    #expect(task.phase == .awaitingReview)
  }

  @Test func scrolledPlanKeepsItsPlaceWhenANewPlanArrives() throws {
    let long = String(repeating: "Plan body needs to exceed the window.\n", count: 40)
    var task = reviewTask()
    task.phase = .planReady
    task.revisions[0].goal = long
    let frame = NSRect(x: 0, y: 0, width: 420, height: 460)
    let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let node = CanvasNode(kind: .loopDoc, title: "Goal", frame: .init(x: 0, y: 0, width: 420, height: 460),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
    view.frame = frame
    window.contentView = view
    view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    let scroll = try #require(bodyScroll(in: view))
    let document = try #require(scroll.documentView)
    #expect(document.frame.height > scroll.contentView.bounds.height + 8)
    let place = document.frame.height * 0.35
    scroll.contentView.scroll(to: NSPoint(x: 0, y: place))
    scroll.reflectScrolledClipView(scroll.contentView)
    var held: Int?
    view.onHoldRevision = { _, index in held = index }
    var followed = task
    followed.revisions.append(LoopRevision(
      goal: "The second revision only got this far.", understanding: "A revised understanding.", acceptance: "It still hides.",
      stepTitle: "Wire up the empty canvas state", steps: ["Wire up the empty canvas state", "Check create and hide"]
    ))
    followed.activeRevision = 1
    followed.selectedRevision = 1
    view.apply(node: node, tier: .preview, theme: .standard, task: followed, isSelected: false, isMaximized: false)
    #expect(held == 0)
    let stayed = followed.stayingOnRevision(0)
    view.apply(node: node, tier: .preview, theme: .standard, task: stayed, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    #expect(abs(scroll.contentView.bounds.origin.y - place) < 24)
    #expect(visibleText(in: view).joined().contains("A newer version is available."))
    #expect(!visibleText(in: view).joined().contains("The second revision only got this far."))

    view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    let currentScroll = try #require(bodyScroll(in: view))
    let currentDocument = try #require(currentScroll.documentView)
    let bottom = max(0, currentDocument.frame.height - currentScroll.contentView.bounds.height)
    currentScroll.contentView.scroll(to: NSPoint(x: 0, y: bottom))
    currentScroll.reflectScrolledClipView(currentScroll.contentView)
    held = nil
    view.apply(node: node, tier: .preview, theme: .standard, task: followed, isSelected: false, isMaximized: false)
    #expect(held == nil)
    view.layoutSubtreeIfNeeded()
    #expect(visibleText(in: view).joined().contains("The second revision only got this far."))
  }

  @Test func goalStaysAboveABoundedLongPlanWhenFocused() throws {
    var task = reviewTask()
    task.revisions[0].planSteps = (0..<12).map { index in
      LoopPlanStep(id: index == 0 ? task.id : UUID(), name: "Step \(index + 1)", relation: .carried)
    }
    let frame = NSRect(x: 0, y: 0, width: 560, height: 460)
    let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let node = CanvasNode(kind: .loopDoc, title: "Goal", frame: .init(x: 0, y: 0, width: 560, height: 460),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
    window.contentView = view
    view.frame = frame
    view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    let summary = try #require(descendants(view).compactMap { $0 as? NSTextView }.first { $0.string.contains(task.revisions[0].goal) })
    let plan = try #require(descendants(view).compactMap { $0 as? NSScrollView }.first {
      !($0.documentView is NSTextView) && ($0.documentView?.frame.height ?? 0) > 200
    })
    #expect(view.convert(summary.enclosingScrollView!.bounds, from: summary.enclosingScrollView).maxY <= view.convert(plan.bounds, from: plan).minY)
    #expect(plan.frame.height <= 112)
    let text = summary.string
    view.apply(node: node, tier: .live, theme: .standard, task: task, isSelected: true, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    #expect(summary.string == text)
    #expect(descendants(view).allSatisfy { !($0 is LoopHTMLReadingView) })
  }

  @Test func failedFeedbackKeepsDraftAndDoesNotChangeExecution() async throws {
    let task = reviewTask()
    let card = try presentedCode(task, width: 560)
    defer { card.window.close() }
    let field = try #require(descendants(card.view).compactMap { $0 as? NSTextField }.first {
      $0.accessibilityLabel() == "Message to the agent about this step"
    })
    let send = try #require(descendants(card.view).compactMap { $0 as? NSButton }.first { $0.title == "Send" })
    var sentContext: LoopFeedbackContext?
    card.view.onFeedback = { context, intent, text in
      sentContext = context
      #expect(intent == .ask)
      #expect(text == "Why this condition?")
      throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Agent is busy. Draft kept."])
    }
    field.stringValue = "Why this condition?"
    _ = send.sendAction(send.action, to: send.target)
    for _ in 0..<10 { await Task.yield() }
    #expect(field.stringValue == "Why this condition?")
    #expect(sentContext?.attemptID == task.attempts[task.selectedAttempt].id)
    #expect(task.phase == .awaitingReview)
    #expect(descendants(card.view).compactMap { $0 as? NSTextField }.contains { $0.stringValue == "Agent is busy. Draft kept." })
  }

  @Test func conversationReturnsToTheSameAttemptControls() throws {
    var task = reviewTask()
    var second = task.attempts[0]
    second.id = UUID()
    task.attempts.append(second)
    task.selectedAttempt = 1
    let card = try presentedCode(task, width: 560)
    defer { card.window.close() }
    let attempts = try #require(segmentedControl("Attempt", in: card.view))
    #expect(!attempts.isHiddenOrHasHiddenAncestor)
    let toggle = try #require(descendants(card.view).compactMap { $0 as? NSButton }.first { $0.title == "Conversation" })
    _ = toggle.sendAction(toggle.action, to: toggle.target)
    #expect(attempts.isHiddenOrHasHiddenAncestor)
    _ = toggle.sendAction(toggle.action, to: toggle.target)
    #expect(!attempts.isHiddenOrHasHiddenAncestor)
    #expect(attempts.selectedSegment == 1)
    #expect(segmentedControl("Reading", in: card.view)?.isHidden == false)
  }

  @Test func quotedDraftCannotSilentlyMoveToANewerAttempt() async throws {
    let task = reviewTask()
    let card = try presentedCode(task, width: 560)
    defer { card.window.close() }
    let field = try #require(descendants(card.view).compactMap { $0 as? NSTextField }.first {
      $0.accessibilityLabel() == "Message to the agent about this step"
    })
    let reader = try #require(descendants(card.view).compactMap { $0 as? LoopDiffReadingView }.first)
    reader.onQuoteSelection?("Canvas.swift", "correctCondition")
    field.stringValue += "Why this condition?"
    let draft = field.stringValue
    var updated = task
    var next = task.attempts[0]
    next.id = UUID()
    updated.attempts.append(next)
    updated.selectedAttempt = 1
    var submitted = false
    card.view.onFeedback = { _, _, _ in submitted = true }
    card.view.apply(node: card.node, tier: .live, theme: .standard, task: updated,
      isSelected: true, isMaximized: false)
    let send = try #require(descendants(card.view).compactMap { $0 as? NSButton }.first { $0.title == "Send" })
    #expect(!send.isEnabled)
    _ = send.sendAction(send.action, to: send.target)
    for _ in 0..<10 { await Task.yield() }
    #expect(!submitted)
    #expect(field.stringValue == draft)
    updated.selectedAttempt = 0
    card.view.apply(node: card.node, tier: .live, theme: .standard, task: updated,
      isSelected: true, isMaximized: false)
    #expect(send.isEnabled)
  }

  @Test func combinedOutputCanRecordHumanObservationWithoutAnotherTile() throws {
    let task = reviewTask()
    let card = try presentedCode(task, width: 560)
    defer { card.window.close() }
    let action = try #require(descendants(card.view).compactMap { $0 as? NSButton }.first { $0.title == "Record observation…" })
    let field = try #require(descendants(card.view).compactMap { $0 as? NSTextField }.first {
      $0.accessibilityLabel() == "Message to the agent about this step"
    })
    var observed: String?
    card.view.onObserve = { context, text in
      #expect(context.taskID == task.id)
      observed = text
      return true
    }
    _ = action.sendAction(action.action, to: action.target)
    field.stringValue = "The first create hides the guidance."
    let send = try #require(descendants(card.view).compactMap { $0 as? NSButton }.first { $0.title == "Send" })
    _ = send.sendAction(send.action, to: send.target)
    #expect(observed == "The first create hides the guidance.")
    #expect(field.stringValue.isEmpty)
    #expect(task.phase == .awaitingReview)
  }

  @Test func observationDraftSurvivesTheReportBeingAcceptedElsewhere() throws {
    let task = reviewTask()
    let card = try presentedCode(task, width: 560)
    defer { card.window.close() }
    let field = try #require(descendants(card.view).compactMap { $0 as? NSTextField }.first {
      $0.accessibilityLabel() == "Message to the agent about this step"
    })
    let intent = try #require(descendants(card.view).compactMap { $0 as? NSPopUpButton }.first {
      $0.accessibilityLabel() == "Message intent"
    })
    intent.selectItem(withTitle: "Observation")
    field.stringValue = "I still need to check the first create."
    card.view.apply(node: card.node, tier: .live, theme: .standard, task: task.acceptingLimited(),
      isSelected: true, isMaximized: false)
    #expect(intent.titleOfSelectedItem == "Observation")
    #expect(intent.item(withTitle: "Observation")?.isEnabled == false)
    #expect(field.stringValue == "I still need to check the first create.")
    let send = try #require(descendants(card.view).compactMap { $0 as? NSButton }.first { $0.title == "Send" })
    #expect(!send.isEnabled)
  }

  @Test func planningDoesNotOfferStart() throws {
    var task = reviewTask()
    task.phase = .planning
    task.revisions = [
      LoopRevision(
        goal: "Add clear start guidance to an empty room.", understanding: "No understanding written yet.",
        acceptance: "No acceptance written yet.", stepTitle: "No steps yet", steps: ["No steps yet"]
      ),
    ]
    let frame = NSRect(x: 0, y: 0, width: 560, height: 420)
    let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let node = CanvasNode(kind: .loopDoc, title: "Goal", frame: .init(x: 0, y: 0, width: 560, height: 420),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
    view.frame = frame
    window.contentView = view
    view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    let blocked = try #require(visibleButtons(view).first { $0.title == "Not ready to start" })
    #expect(blocked.isEnabled == false)
    #expect(visibleButtons(view).contains { $0.title == "Start this step" } == false)
    let text = visibleText(in: view).joined()
    #expect(text.contains("Planning"))
    #expect(text.contains("This is a draft; implementation cannot start yet."))
    #expect(text.contains("Add clear start guidance to an empty room."))
    #expect(!text.contains("No understanding written yet."))
  }

  @Test func oldPlanCannotApproveThePageOnScreen() throws {
    var task = reviewTask()
    task.phase = .planReady
    task.revisions.append(LoopRevision(
      goal: "Second revision goal.", understanding: "Changed the scope.", acceptance: "It still hides.",
      stepTitle: "Wire up the empty canvas state", steps: ["Wire up the empty canvas state", "Check create and hide"]
    ))
    task.activeRevision = 1
    let frame = NSRect(x: 0, y: 0, width: 560, height: 480)
    let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let node = CanvasNode(kind: .loopDoc, title: "Goal", frame: .init(x: 0, y: 0, width: 560, height: 480),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
    view.frame = frame
    window.contentView = view
    view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    let blocked = try #require(visibleButtons(view).first { $0.title == "Cannot approve this page" })
    #expect(blocked.isEnabled == false)
    #expect(visibleButtons(view).contains { $0.title == "Start this step" } == false)
    let versions = try #require(segmentedControl("Plan version", in: view))
    #expect(versions.label(forSegment: 0) == "v1")
    #expect(versions.label(forSegment: 1) == "v2 · current")
    #expect(versions.selectedSegment == 0)
    let text = visibleText(in: view).joined()
    #expect(text.contains("Viewing plan v1. The adopted plan is v2. This page cannot approve anything; decisions stay bound to the adopted plan."))
    #expect(text.contains("Add clear start guidance to an empty room."))
    #expect(!text.contains("Second revision goal."))
  }

  @Test func acceptedStepOffersTheNextStep() {
    let task = reviewTask().acceptingLimited()
    let node = CanvasNode(kind: .loopDoc, title: "Goal", frame: .init(x: 0, y: 0, width: 560, height: 480),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
    view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    #expect(visibleButtons(view).contains { $0.title == "Review next step" })
    #expect(visibleButtons(view).contains { $0.title == "End this round" } == false)
  }

  @Test func outputRowOwnsThePort() throws {
    let task = reviewTask()
    let rows = LoopStepProjection.rows(task)
    let node = CanvasNode(kind: .loopDoc, title: "Goal", frame: .init(x: 0, y: 0, width: 560, height: 480),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: 560, height: 480)
    let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    defer { window.close() }
    view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    let port = try #require(view.outputPort(for: rows[0].id))
    #expect(port.x == view.bounds.width)
    let label = try #require(textField("1. Wire up the empty canvas state · human observation still open", in: view))
    let mid = label.convert(CGPoint(x: label.bounds.midX, y: label.bounds.midY), to: view)
    #expect(abs(mid.y - port.y) < 1)
    #expect(view.outputPort(for: rows[1].id) == nil)
    #expect(textField("2. Check create and hide · Not started", in: view) != nil)
    var readingNode = node
    readingNode.content = LoopTileBinding(taskID: task.id, role: .doc, readingStepID: rows[1].id).contentValue
    view.apply(node: readingNode, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    #expect(textField("2. Check create and hide · Not started · reading", in: view) != nil)
    #expect(view.outputPort(for: rows[0].id) != nil)
    #expect(view.outputPort(for: rows[1].id) == nil)
    #expect(textField("Steps that have not started have no output.", in: view) == nil)
  }

  @Test func defaultFactoryProjectsOnlyTheBoundTask() {
    let factory = DefaultCanvasNodeContentFactory()
    let source = CanvasNode(kind: .terminal, title: "Agent", frame: .zero)
    let task = LoopTask(id: UUID(), roomID: UUID(), sourceTileID: source.id.rawValue,
      directory: "/tmp", revisions: [], snapshot: .make(head: "", status: "", diff: ""),
      groups: [], checks: [], docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID())
    let doc = CanvasNode(kind: .loopDoc, title: "Goal", frame: .zero,
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    factory.loopArmed = [source.id.rawValue]
    factory.loopTasks = [task.id: task]
    #expect(factory.supplementaryState(for: source) == .init(loopArmed: true))
    #expect(factory.supplementaryState(for: doc) == .init(loopTask: task))
  }
}

private func reviewTask() -> LoopTask {
  let snapshot = LoopSnapshot.make(head: "abc1234", status: " M Canvas.swift", diff: "workspaceCount == 0")
  var task = LoopTask(
    id: UUID(), roomID: UUID(), sourceTileID: UUID(), directory: "/tmp/empty-room",
    revisions: [LoopRevision(
      goal: "Add clear start guidance to an empty room.", understanding: "A plain empty room needs its own display condition.",
      acceptance: "An empty room shows the guidance; hidden after a create.", stepTitle: "Wire up the empty canvas state",
      steps: ["Wire up the empty canvas state", "Check create and hide"], observationGap: "guidance hiding after a create still to observe"
    )],
    snapshot: snapshot,
    groups: [LoopDiffGroup(title: "Empty state", intent: "Wire up the canvas refresh.", files: [LoopDiffFile(path: "Canvas.swift", patch: "@@ -1 +1 @@\n-oldCondition\n+correctCondition", noise: false)])],
    checks: [LoopCheck(
      name: "Empty-state condition test", command: "swift test", exitCode: 0, evidence: "6 / 6", verdict: "Passed", snapshot: snapshot
    )],
    docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID()
  )
  task.phase = .awaitingReview
  task.showsChange = true
  task.showsVerification = true
  return task
}

@MainActor
private func presentedCode(_ task: LoopTask, width: CGFloat) throws -> (window: NSWindow, view: LoopNodeView, node: CanvasNode) {
  let frame = NSRect(x: 0, y: 0, width: width, height: 520)
  let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
  window.isReleasedWhenClosed = false
  let node = CanvasNode(kind: .loopCode, title: "Change", frame: .init(x: 0, y: 0, width: width, height: 520),
    content: LoopTileBinding(taskID: task.id, role: .code).contentValue)
  let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
  view.frame = frame
  window.contentView = view
  view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
  view.layoutSubtreeIfNeeded()
  return (window, view, node)
}

@MainActor
private func bodyScroll(in view: NSView) -> NSScrollView? {
  if let scroll = view as? NSScrollView, !scroll.isHiddenOrHasHiddenAncestor, scroll.documentView is NSTextView { return scroll }
  for child in view.subviews {
    if let found = bodyScroll(in: child) { return found }
  }
  return nil
}

@MainActor
private func segmentedControl(_ label: String, in view: NSView) -> NSSegmentedControl? {
  if let control = view as? NSSegmentedControl, control.accessibilityLabel() == label {
    return control
  }
  for child in view.subviews {
    if let found = segmentedControl(label, in: child) { return found }
  }
  return nil
}

@MainActor
private func visibleText(in view: NSView) -> [String] {
  var found: [String] = []
  if let text = view as? NSTextView, !text.isHiddenOrHasHiddenAncestor {
    found.append(text.string)
  }
  for child in view.subviews {
    found.append(contentsOf: visibleText(in: child))
  }
  return found
}

@MainActor
private func descendants(_ view: NSView) -> [NSView] {
  view.subviews.flatMap { [$0] + descendants($0) }
}

@MainActor
private func labeledText(_ label: String, in view: NSView) -> NSTextView? {
  if let text = view as? NSTextView, text.accessibilityLabel() == label, !text.isHiddenOrHasHiddenAncestor {
    return text
  }
  for child in view.subviews {
    if let found = labeledText(label, in: child) { return found }
  }
  return nil
}

@MainActor
private func labeledScroll(_ label: String, in view: NSView) -> NSScrollView? {
  if let scroll = view as? NSScrollView, scroll.accessibilityLabel() == label {
    return scroll
  }
  for child in view.subviews {
    if let found = labeledScroll(label, in: child) { return found }
  }
  return nil
}

@MainActor
private func textField(_ text: String, in view: NSView) -> NSTextField? {
  if let field = view as? NSTextField, field.stringValue == text { return field }
  for child in view.subviews {
    if let found = textField(text, in: child) { return found }
  }
  return nil
}

@MainActor
private func visibleButtons(_ view: NSView) -> [NSButton] {
  var found: [NSButton] = []
  if let button = view as? NSButton, !button.isHidden, !button.title.isEmpty { found.append(button) }
  for child in view.subviews { found.append(contentsOf: visibleButtons(child)) }
  return found
}
