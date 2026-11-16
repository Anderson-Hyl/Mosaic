import AppKit
import MosaicComponents
import MosaicCore
import Testing
import WebKit

@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct TaskImmersionViewTests {
  private func makeCanvas(
    factory: DefaultCanvasNodeContentFactory = DefaultCanvasNodeContentFactory()
  ) -> (TaskImmersionFocusWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = TaskImmersionFocusWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 650),
      styleMask: [.titled], backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 650))
    canvas.sceneAnimationDuration = 0
    canvas.contentFactory = factory
    window.contentView = canvas
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    return (window, canvas)
  }

  private func descendants<T: NSView>(_ view: NSView, as type: T.Type) -> [T] {
    let current = (view as? T).map { [$0] } ?? []
    return current + view.subviews.flatMap { descendants($0, as: type) }
  }

  private func owner() -> CanvasNode {
    CanvasNode(
      kind: .terminal, title: "Task session",
      frame: CanvasRect(x: -230, y: -160, width: 460, height: 320)
    )
  }

  private func immersion(for owner: CanvasNode, taskID: UUID = UUID()) -> TaskImmersion {
    TaskImmersion(
      taskID: taskID, title: "Inspect the task", sessionTileID: owner.id,
      originViewport: CanvasViewport(center: .zero, zoom: 0.6),
      originSelection: [owner.id], originFocusedNodeID: nil
    )
  }

  private func review(taskID: UUID, title: String = "Task Review") -> CanvasNode {
    CanvasNode(
      kind: .web, title: title,
      frame: CanvasRect(x: 310, y: -160, width: 460, height: 320),
      taskReview: TaskReviewBinding(taskID: taskID)
    )
  }

  private func snapshot(
    nodes: [CanvasNode], immersion: TaskImmersion?, focused: CanvasNodeID? = nil
  ) -> CanvasSceneSnapshot {
    CanvasSceneSnapshot(
      nodes: nodes, viewport: CanvasViewport(center: .zero, zoom: 0.6),
      selection: focused.map { [$0] } ?? [], focusedNodeID: focused,
      taskImmersion: immersion,
      taskSessionTileIDs: immersion.map { [$0.sessionTileID] } ?? []
    )
  }

  @Test func onlyTaskOwnersOfferEnterTaskAndMaximizeStaysSeparate() throws {
    let factory = DefaultCanvasNodeContentFactory()
    let (window, canvas) = makeCanvas(factory: factory)
    defer { window.orderOut(nil) }
    let owner = owner()
    let other = CanvasNode(
      kind: .terminal, title: "Unbound shell",
      frame: CanvasRect(x: 270, y: -160, width: 320, height: 240)
    )
    var scene = CanvasSceneSnapshot(nodes: [owner, other])
    canvas.apply(snapshot: scene, forceViewport: true)
    #expect(canvas.chromeButton(matching: ["Enter Task"], tileTitle: owner.title) == nil)
    scene.taskSessionTileIDs = [owner.id]
    canvas.apply(snapshot: scene)
    let entry = try #require(
      canvas.chromeButton(matching: ["Enter Task"], tileTitle: owner.title) as? TileTitleBarButton
    )
    #expect(canvas.chromeButton(matching: ["Enter Task"], tileTitle: other.title) == nil)
    var entered: CanvasNodeID?
    var maximized: CanvasNodeID?
    canvas.callbacks.taskImmersionRequested = { entered = $0 }
    canvas.callbacks.maximizeToggleRequested = { maximized = $0 }
    entry.onActivate?()
    #expect(entered == owner.id)
    #expect(maximized == nil)
    let maximize = try #require(
      canvas.chromeButton(matching: ["Maximize"], tileTitle: owner.title) as? TileTitleBarButton
    )
    maximize.onActivate?()
    #expect(maximized == owner.id)
    #expect(factory.terminalSessions.activeSessionIDs.isEmpty)
    scene.taskSessionTileIDs = []
    canvas.apply(snapshot: scene)
    #expect(canvas.chromeButton(matching: ["Enter Task"], tileTitle: owner.title) == nil)
  }

  @Test func taskUsesOneToOneContentWithoutChangingTheWorldOrGenericMaximize() throws {
    let factory = DefaultCanvasNodeContentFactory()
    let (window, canvas) = makeCanvas(factory: factory)
    defer { window.orderOut(nil) }
    let owner = owner()
    let task = immersion(for: owner)
    let review = review(taskID: task.taskID)
    var scene = snapshot(nodes: [owner, review], immersion: task)
    canvas.apply(snapshot: scene, forceViewport: true)
    let host = try #require(descendants(canvas, as: CanvasNodeHostView.self).first)
    #expect(canvas.attachedHostCount == 1)
    #expect(host.nodeID == owner.id)
    #expect(host.frame == NSRect(x: 0, y: 88, width: 900, height: 562))
    #expect(host.contentView?.frame.size == host.frame.size)
    #expect(canvas.currentSnapshot.nodes == [owner, review])
    #expect(canvas.currentSnapshot.viewport == task.originViewport)
    let genericHeaderHidden = descendants(canvas, as: MaximizeHeaderView.self).allSatisfy { $0.isHidden }
    #expect(genericHeaderHidden)
    let header = try #require(descendants(canvas, as: TaskImmersionHeaderView.self).first)
    #expect(!header.isHidden)
    #expect(factory.terminalSessions.activeSessionIDs.isEmpty)

    scene.taskImmersion?.reviewTileID = review.id
    canvas.apply(snapshot: scene)
    #expect(canvas.attachedHostCount == 1)
    #expect(descendants(canvas, as: CanvasNodeHostView.self).first?.nodeID == review.id)
    #expect(descendants(canvas, as: TaskImmersionHeaderView.self).first === header)
    scene.taskImmersion = nil
    scene.maximizedNodeID = owner.id
    canvas.apply(snapshot: scene)
    #expect(header.isHidden)
    let maximized = try #require(descendants(canvas, as: CanvasNodeHostView.self).first)
    #expect(maximized.frame.minY == 38)
    let genericHeaderRestored = descendants(canvas, as: MaximizeHeaderView.self).contains { !$0.isHidden }
    #expect(genericHeaderRestored)
    #expect(canvas.currentSnapshot.nodes == [owner, review])
  }

  @Test func headerKeepsSeparateReviewIdentitiesAndExplicitNavigation() throws {
    let header = TaskImmersionHeaderView(frame: NSRect(x: 0, y: 0, width: 900, height: 88))
    let owner = owner()
    var task = immersion(for: owner)
    let first = review(taskID: task.taskID, title: "Plan review")
    let second = review(taskID: task.taskID, title: "Plan review")
    let unrelated = review(taskID: UUID())
    task.receipt = "Delivery unconfirmed"
    header.apply(immersion: task, nodes: [first, second, unrelated], theme: .standard)
    header.layoutSubtreeIfNeeded()
    let menu = header.makeReviewMenu()
    #expect(menu.items.count == 2)
    #expect(Set(menu.items.compactMap { $0.representedObject as? CanvasNodeID }) == [first.id, second.id])
    #expect(Set(menu.items.map(\.title)).count == 2)
    let buttons = descendants(header, as: MosaicButton.self)
    let session = try #require(buttons.first { $0.title == "Session" })
    let reviews = try #require(buttons.first { $0.title.hasPrefix("Reviews ready") })
    #expect(reviews.frame.maxX <= 720)
    var destinations: [CanvasNodeID?] = []
    var exits = 0
    var jumps = 0
    header.onSurfaceRequested = { destinations.append($0) }
    header.onExit = { exits += 1 }
    header.onJump = { jumps += 1 }
    session.onActivate?()
    #expect(destinations.count == 1 && destinations[0] == nil)
    let item = try #require(menu.items.last)
    _ = header.perform(try #require(item.action), with: item)
    #expect(destinations.last == second.id)
    buttons.first { $0.title == "Back to Canvas" }?.onActivate?()
    buttons.first { $0.title == "Jump" }?.onActivate?()
    #expect(exits == 1 && jumps == 1)
    #expect(descendants(header, as: NSTextField.self).contains { $0.stringValue == task.receipt })
  }

  @Test func headerSaysWhenACodexOwnerHasNotConfirmedItsSessionID() {
    let header = TaskImmersionHeaderView(frame: NSRect(x: 0, y: 0, width: 900, height: 88))
    var codex = owner()
    codex.kind = .agent
    codex.content = AgentTileConfiguration(tool: .codex, requiresExplicitResume: true).contentValue
    let task = immersion(for: codex)
    let labels = { descendants(header, as: NSTextField.self).map(\.stringValue) }
    header.apply(immersion: task, nodes: [codex], theme: .standard)
    #expect(labels().contains("Session id not confirmed yet"))
    codex.content = AgentTileConfiguration(tool: .codex, sessionID: UUID(), requiresExplicitResume: true).contentValue
    header.apply(immersion: task, nodes: [codex], theme: .standard)
    #expect(labels().contains("Same session"))
    #expect(!labels().contains("Session id not confirmed yet"))
  }

  @Test func arrivalsAndReceiptsDoNotStealTypingFromAnotherControl() throws {
    let sessions = TerminalSessionStore(configuration: .init(
      executable: "/bin/sh", arguments: ["-i"], workingDirectory: NSTemporaryDirectory()
    ))
    let factory = DefaultCanvasNodeContentFactory(terminalSessions: sessions)
    let (window, canvas) = makeCanvas(factory: factory)
    defer { sessions.closeAll(); window.orderOut(nil) }
    let owner = owner()
    var task = immersion(for: owner)
    canvas.apply(snapshot: snapshot(nodes: [owner], immersion: task, focused: owner.id))
    let terminal = try #require(sessions.session(for: owner.id))
    #expect(window.firstResponder === terminal)
    let typing = TaskImmersionFocusKeeper(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
    canvas.addSubview(typing)
    #expect(window.makeFirstResponder(typing))
    let first = review(taskID: task.taskID)
    canvas.apply(snapshot: snapshot(nodes: [owner, first], immersion: task, focused: owner.id))
    #expect(window.firstResponder === typing)
    task.receipt = "Sent to this session"
    canvas.apply(snapshot: snapshot(nodes: [owner, first], immersion: task, focused: owner.id))
    #expect(window.firstResponder === typing)
    #expect(sessions.session(for: owner.id) === terminal)
    #expect(sessions.activeSessionIDs == [owner.id])
  }

  @Test func switchingSurfacesAndExitingBorrowTheExactSessionAndWebView() throws {
    let sessions = TerminalSessionStore(configuration: .init(
      executable: "/bin/sh", arguments: ["-i"], workingDirectory: NSTemporaryDirectory()
    ))
    let web = WebSessionStore(dataStore: { .nonPersistent() })
    let factory = DefaultCanvasNodeContentFactory(terminalSessions: sessions, webSessions: web)
    let (window, canvas) = makeCanvas(factory: factory)
    defer { sessions.closeAll(); web.closeAll(); window.orderOut(nil) }
    let owner = owner()
    var task = immersion(for: owner)
    let review = review(taskID: task.taskID)
    let url = try #require(PlannotatorReviewURL("http://127.0.0.1:49321/review?token=one"))
    let page = try web.openReview(review.id, url: url)
    page.stopLoading()
    web.webView(page, didFinish: nil)
    let nodes = [owner, review]
    canvas.apply(snapshot: snapshot(nodes: nodes, immersion: task, focused: owner.id))
    let terminal = try #require(sessions.session(for: owner.id))
    task.reviewTileID = review.id
    canvas.apply(snapshot: snapshot(nodes: nodes, immersion: task, focused: review.id))
    #expect(window.firstResponder === page)
    #expect(page.window === window)
    #expect(sessions.session(for: owner.id) === terminal)
    #expect(terminal.superview == nil)
    let focusRequests = window.focusRequests
    task.receipt = "Delivery unconfirmed"
    canvas.apply(snapshot: snapshot(nodes: nodes, immersion: task, focused: review.id))
    #expect(window.focusRequests == focusRequests)
    task.reviewTileID = nil
    canvas.apply(snapshot: snapshot(nodes: nodes, immersion: task, focused: owner.id))
    #expect(sessions.session(for: owner.id) === terminal)
    #expect(window.firstResponder === terminal)
    #expect(web.page(for: review.id) === page)
    #expect(page.superview == nil)
    #expect(web.status(for: review.id) == .suspended)
    task.reviewTileID = review.id
    canvas.apply(snapshot: snapshot(nodes: nodes, immersion: task, focused: review.id))
    #expect(web.page(for: review.id) === page)
    #expect(web.status(for: review.id) == .loaded)
    canvas.apply(snapshot: snapshot(nodes: nodes, immersion: nil))
    #expect(web.page(for: review.id) === page)
    #expect(web.reviewURL(for: review.id) == url)
    #expect(sessions.activeSessionIDs == [owner.id])
    #expect(canvas.currentSnapshot.nodes == nodes)
  }

  @Test func overviewCancelRestoresTheCurrentReviewEditorWithoutChangingSurface() throws {
    let web = WebSessionStore(dataStore: { .nonPersistent() })
    let factory = DefaultCanvasNodeContentFactory(webSessions: web)
    let (window, canvas) = makeCanvas(factory: factory)
    defer { web.closeAll(); window.orderOut(nil) }
    let owner = owner()
    var task = immersion(for: owner)
    let review = review(taskID: task.taskID)
    let url = try #require(PlannotatorReviewURL("http://127.0.0.1:49321/review?token=overview"))
    let page = try web.openReview(review.id, url: url)
    page.stopLoading()
    web.webView(page, didFinish: nil)
    task.reviewTileID = review.id
    let immersed = snapshot(nodes: [owner, review], immersion: task, focused: review.id)
    canvas.apply(snapshot: immersed)
    #expect(window.firstResponder === page)
    var overview = immersed
    overview.isOverviewing = true
    overview.focusedNodeID = nil
    canvas.apply(snapshot: overview)
    #expect(window.makeFirstResponder(canvas))
    canvas.apply(snapshot: immersed)
    #expect(window.firstResponder === page)
    #expect(web.page(for: review.id) === page)
    #expect(canvas.currentSnapshot.taskImmersion == task)
  }

  @Test func confirmedRecallPreservesSuspendedInputAndCancelRestoresSession() throws {
    let sessions = TerminalSessionStore(configuration: .init(
      executable: "/bin/sh", arguments: ["-i"], workingDirectory: NSTemporaryDirectory()
    ))
    let factory = DefaultCanvasNodeContentFactory(terminalSessions: sessions)
    let (window, canvas) = makeCanvas(factory: factory)
    defer { sessions.closeAll(); window.orderOut(nil) }
    let owner = owner()
    var task = immersion(for: owner)
    let review = review(taskID: task.taskID)
    task.reviewTileID = review.id
    canvas.apply(snapshot: snapshot(nodes: [owner, review], immersion: task, focused: review.id))
    let search = TaskImmersionFocusKeeper(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
    canvas.addSubview(search)
    #expect(window.makeFirstResponder(search))
    var scene = snapshot(nodes: [owner, review], immersion: task, focused: review.id)
    scene.suspendsTaskInputFocus = true
    canvas.apply(snapshot: scene)
    scene.taskImmersion?.reviewTileID = nil
    scene.taskImmersion?.receipt = "Sent to this session"
    scene.focusedNodeID = owner.id
    canvas.apply(snapshot: scene)
    #expect(window.firstResponder === search)
    let terminal = try #require(sessions.session(for: owner.id))
    scene.suspendsTaskInputFocus = false
    canvas.apply(snapshot: scene)
    #expect(window.firstResponder === terminal)
    #expect(canvas.currentSnapshot.taskImmersion?.reviewTileID == nil)
    let focusRequests = window.focusRequests
    canvas.apply(snapshot: scene)
    #expect(window.focusRequests == focusRequests)
  }

  @Test func exitingTaskRestoresTheSurvivingOriginalReviewEditor() throws {
    let web = WebSessionStore(dataStore: { .nonPersistent() })
    let factory = DefaultCanvasNodeContentFactory(webSessions: web)
    let (window, canvas) = makeCanvas(factory: factory)
    defer { web.closeAll(); window.orderOut(nil) }
    let owner = owner()
    var task = immersion(for: owner)
    let review = review(taskID: task.taskID)
    let url = try #require(PlannotatorReviewURL("http://127.0.0.1:49321/review?token=exit"))
    let page = try web.openReview(review.id, url: url)
    page.stopLoading()
    web.webView(page, didFinish: nil)
    task.originFocusedNodeID = review.id
    task.originSelection = [review.id]
    canvas.apply(snapshot: snapshot(nodes: [owner, review], immersion: task))
    let restored = snapshot(nodes: [owner, review], immersion: nil, focused: review.id)
    canvas.apply(snapshot: restored)
    #expect(window.firstResponder === page)
    #expect(web.page(for: review.id) === page)
    #expect(canvas.currentSnapshot.focusedNodeID == review.id)
  }

  @Test func dumpNativeTaskImmersionProof() async throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_TASK_IMMERSION"] else {
      return
    }
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    for (name, appearanceName) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
      for width in [900.0, 560.0] {
        let size = NSSize(width: width, height: 650)
        let window = NSWindow(
          contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
          backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearanceName)
        defer { window.orderOut(nil) }
        let workspace = CanvasWorkspaceNSView(frame: NSRect(origin: .zero, size: size))
        window.contentView = workspace
        workspace.canvasView.sceneAnimationDuration = 0
        let owner = CanvasNode(
          kind: .agent, title: "Pi session",
          frame: CanvasRect(x: -230, y: -160, width: 460, height: 320),
          content: AgentTileConfiguration(
            tool: .pi, sessionID: UUID(), requiresExplicitResume: true
          ).contentValue
        )
        var task = immersion(for: owner)
        let first = review(taskID: task.taskID)
        let second = review(taskID: task.taskID, title: "Plan discussion")
        task.receipt = "Sent to this session"
        workspace.apply(snapshot: snapshot(nodes: [owner, first, second], immersion: task))
        workspace.applyAttention(count: 3, titles: ["Another task — waiting"])
        let header = try #require(descendants(workspace, as: TaskImmersionHeaderView.self).first)
        let titleLabel = try #require(descendants(header, as: NSTextField.self).first { $0.stringValue == task.title })
        let receiptLabel = try #require(descendants(header, as: NSTextField.self).first { $0.stringValue == task.receipt })
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        repeat {
          try await Task.sleep(for: .milliseconds(20))
          window.layoutIfNeeded()
          workspace.layoutSubtreeIfNeeded()
          if header.frame.width == width && titleLabel.frame.width > 30 && titleLabel.frame.minX > 100
            && receiptLabel.frame.minX > 100 { break }
        } while ContinuousClock.now < deadline
        let buttons = descendants(header, as: MosaicButton.self)
        #expect(titleLabel.frame.width > 30 && titleLabel.frame.minX > 100)
        #expect(receiptLabel.frame.minX > 100 && receiptLabel.frame.minY >= 50)
        for button in buttons where !button.isHidden {
          #expect(header.bounds.contains(button.frame))
          #expect(button.frame.width >= 60)
        }
        #expect(workspace.attentionPill.frame.width <= 180)
        #expect(!workspace.attentionPill.isHidden)
        #expect(workspace.canvasView.terminalSessions.activeSessionIDs.isEmpty)
        try writeProof(workspace, path: "\(directory)/task-session-\(name)-\(Int(width)).png")

        let factory = TaskImmersionProofFactory()
        workspace.canvasView.contentFactory = factory
        task.reviewTileID = first.id
        workspace.apply(snapshot: snapshot(nodes: [owner, first, second], immersion: task))
        window.layoutIfNeeded()
        workspace.layoutSubtreeIfNeeded()
        try writeProof(workspace, path: "\(directory)/task-review-fixture-\(name)-\(Int(width)).png")
      }
    }
  }

  private func writeProof(_ view: NSView, path: String) throws {
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    CATransaction.flush()
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let png = try #require(bitmap.representation(using: .png, properties: [:]))
    try png.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
  }

  @Test func escapeNeverLeavesTaskOrChangesItsFocus() throws {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }
    let owner = owner()
    let task = immersion(for: owner)
    canvas.apply(snapshot: snapshot(nodes: [owner], immersion: task))
    var exits = 0
    canvas.callbacks.taskImmersionExitRequested = { exits += 1 }
    canvas.callbacks.exitMaximizedRequested = { exits += 1 }
    let escape = try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil,
      characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
    ))
    canvas.keyDown(with: escape)
    canvas.keyDown(with: escape)
    #expect(exits == 0)
    #expect(canvas.currentSnapshot.taskImmersion == task)
  }
}

@MainActor
private final class TaskImmersionFocusKeeper: NSView {
  override var acceptsFirstResponder: Bool { true }
}

@MainActor
private final class TaskImmersionFocusWindow: NSWindow {
  private(set) var focusRequests = 0

  override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
    focusRequests += 1
    return super.makeFirstResponder(responder)
  }
}

@MainActor
private final class TaskImmersionProofFactory: CanvasNodeContentFactory {
  func makeContentView(for node: CanvasNode, tier: NodeRenderTier) -> NSView {
    let content = NSView()
    content.wantsLayer = true
    let title = NSTextField(labelWithString: "Review fixture · no server or model")
    title.font = MosaicTheme.standard.fontTitle
    title.translatesAutoresizingMaskIntoConstraints = false
    let copy = NSTextField(wrappingLabelWithString:
      "The native header keeps this review separate from the session. Review content here is a visual fixture, not a connected Plannotator page.")
    copy.font = MosaicTheme.standard.fontRegular
    copy.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(title)
    content.addSubview(copy)
    NSLayoutConstraint.activate([
      title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
      title.topAnchor.constraint(equalTo: content.topAnchor, constant: 28),
      title.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -28),
      copy.leadingAnchor.constraint(equalTo: title.leadingAnchor),
      copy.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 16),
      copy.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
    ])
    updateContentView(content, node: node, tier: tier)
    return content
  }

  func updateContentView(_ view: NSView, node: CanvasNode, tier: NodeRenderTier) {
    view.withEffectiveAppearance {
      view.layer?.backgroundColor = MosaicTheme.standard.colors.background.cgColor
    }
    for label in view.subviews.compactMap({ $0 as? NSTextField }) {
      label.textColor = MosaicTheme.standard.colors.text
    }
  }
}
