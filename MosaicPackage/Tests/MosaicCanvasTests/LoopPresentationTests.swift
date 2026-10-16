import AppKit
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct LoopPresentationTests {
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
    let codeAccept = try #require(visibleButtons(code).first { $0.title == "带限制接受" })
    #expect(visibleButtons(code).contains { $0.title == "重做这一步" })
    _ = codeAccept.sendAction(codeAccept.action, to: codeAccept.target)
    window.contentView = verification
    let verificationAccept = try #require(visibleButtons(verification).first { $0.title == "带限制接受" })
    #expect(visibleButtons(verification).contains { $0.title == "记录人工观察" })
    _ = verificationAccept.sendAction(verificationAccept.action, to: verificationAccept.target)
    #expect(decisions.count == 2)
    #expect(decisions.allSatisfy { $0.taskID == task.id && $0.planRevision == task.activeRevision })
  }

  @Test func outputZonesStackUntilTheCardIsWideEnough() throws {
    let task = reviewTask()
    let narrow = try presentedCode(task, width: 440)
    defer { narrow.window.close() }
    let stacked = visibleText(in: narrow.view)
    #expect(stacked.count == 1)
    let text = try #require(stacked.first)
    let change = try #require(text.range(of: "改动"))
    let verify = try #require(text.range(of: "验证"))
    #expect(text.contains("人工观察未完成"))
    #expect(change.lowerBound < verify.lowerBound)
    #expect(labeledScroll("改动", in: narrow.view)?.isHiddenOrHasHiddenAncestor == true)

    let wideWidth = LoopZoneLayout.sideBySideMinimum + TileChrome.padding * 2 + 8
    let wide = try presentedCode(task, width: wideWidth)
    defer { wide.window.close() }
    let columns = visibleText(in: wide.view)
    #expect(columns.count == 3)
    #expect(columns.joined().components(separatedBy: "人工观察未完成").count == 2)
    let header = try #require(labeledText("步骤判断", in: wide.view))
    let changeScroll = try #require(labeledScroll("改动", in: wide.view))
    let verifyScroll = try #require(labeledScroll("验证", in: wide.view))
    #expect(header.string.contains("人工观察未完成"))
    #expect(!header.string.contains("结论"))
    let changeText = try #require((changeScroll.documentView as? NSTextView)?.string)
    let verifyText = try #require((verifyScroll.documentView as? NSTextView)?.string)
    #expect(changeText.contains("接入画布刷新。"))
    #expect(!changeText.contains("结论"))
    #expect(verifyText.contains("结论"))
    #expect(verifyText.contains("缺口：创建后隐藏引导仍待观察"))
    #expect(!verifyText.contains("人工观察未完成"))
    #expect(changeScroll.frame.minX < verifyScroll.frame.minX)
    #expect(changeScroll.frame.width > verifyScroll.frame.width)
    #expect(abs(changeScroll.frame.minY - verifyScroll.frame.minY) < 1)
    let headerScroll = try #require(header.enclosingScrollView)
    #expect(headerScroll.frame.maxY <= changeScroll.frame.minY + 1)
  }

  @Test func readingFocusKeepsTheSameCard() throws {
    let task = reviewTask()
    let wideWidth = LoopZoneLayout.sideBySideMinimum + TileChrome.padding * 2 + 8
    let wide = try presentedCode(task, width: wideWidth)
    defer { wide.window.close() }
    var selectedAttempts: [Int] = []
    wide.view.onSelectAttempt = { _, index in selectedAttempts.append(index) }
    let focus = try #require(segmentedControl("阅读", in: wide.view))
    #expect(focus.label(forSegment: 0) == "总览")
    #expect(focus.label(forSegment: 1) == "改动")
    #expect(focus.label(forSegment: 2) == "验证")
    #expect(visibleText(in: wide.view).count == 3)

    focus.selectedSegment = 1
    _ = focus.sendAction(focus.action, to: focus.target)
    wide.view.layoutSubtreeIfNeeded()
    let changeVisible = visibleText(in: wide.view).joined()
    #expect(visibleText(in: wide.view).count == 2)
    #expect(changeVisible.components(separatedBy: "人工观察未完成").count == 2)
    #expect(changeVisible.contains("接入画布刷新。"))
    #expect(!changeVisible.contains("结论"))
    let changeScroll = try #require(labeledScroll("改动", in: wide.view))
    let headerScroll = try #require(labeledText("步骤判断", in: wide.view)?.enclosingScrollView)
    #expect(changeScroll.isHidden == false)
    #expect(labeledScroll("验证", in: wide.view)?.isHidden == true)
    #expect(abs(changeScroll.frame.width - headerScroll.frame.width) < 1)
    #expect(abs(changeScroll.frame.minX - headerScroll.frame.minX) < 1)
    #expect(selectedAttempts.isEmpty)
    #expect(task.phase == .awaitingReview)
    #expect(task.selectedAttempt == 0)

    wide.view.apply(node: wide.node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    wide.view.layoutSubtreeIfNeeded()
    #expect(focus.selectedSegment == 1)
    #expect(!visibleText(in: wide.view).joined().contains("结论"))

    focus.selectedSegment = 2
    _ = focus.sendAction(focus.action, to: focus.target)
    wide.view.layoutSubtreeIfNeeded()
    let verifyVisible = visibleText(in: wide.view).joined()
    #expect(visibleText(in: wide.view).count == 2)
    #expect(verifyVisible.contains("人工观察未完成"))
    #expect(verifyVisible.contains("结论"))
    #expect(verifyVisible.contains("缺口：创建后隐藏引导仍待观察"))
    #expect(!verifyVisible.contains("接入画布刷新。"))
    let verifyScroll = try #require(labeledScroll("验证", in: wide.view))
    #expect(verifyScroll.isHidden == false)
    #expect(labeledScroll("改动", in: wide.view)?.isHidden == true)
    #expect(abs(verifyScroll.frame.width - headerScroll.frame.width) < 1)
    #expect(selectedAttempts.isEmpty)
    #expect(task.selectedAttempt == 0)

    focus.selectedSegment = 0
    _ = focus.sendAction(focus.action, to: focus.target)
    wide.view.layoutSubtreeIfNeeded()
    #expect(visibleText(in: wide.view).count == 3)
    let overviewChange = try #require(labeledScroll("改动", in: wide.view))
    let overviewVerify = try #require(labeledScroll("验证", in: wide.view))
    #expect(overviewChange.isHidden == false)
    #expect(overviewVerify.isHidden == false)
    #expect(overviewChange.frame.minX < overviewVerify.frame.minX)
    #expect(overviewChange.frame.width > overviewVerify.frame.width)

    focus.selectedSegment = 1
    _ = focus.sendAction(focus.action, to: focus.target)
    var other = wide.node
    other.id = CanvasNodeID()
    wide.view.apply(node: other, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    wide.view.layoutSubtreeIfNeeded()
    #expect(focus.selectedSegment == 0)
    #expect(visibleText(in: wide.view).count == 3)
    #expect(selectedAttempts.isEmpty)

    let narrow = try presentedCode(task, width: 440)
    defer { narrow.window.close() }
    let narrowFocus = try #require(segmentedControl("阅读", in: narrow.view))
    #expect(visibleText(in: narrow.view).count == 1)
    narrowFocus.selectedSegment = 1
    _ = narrowFocus.sendAction(narrowFocus.action, to: narrowFocus.target)
    narrow.view.layoutSubtreeIfNeeded()
    #expect(visibleText(in: narrow.view).count == 2)
    let narrowChange = try #require(labeledScroll("改动", in: narrow.view))
    let narrowHeader = try #require(labeledText("步骤判断", in: narrow.view)?.enclosingScrollView)
    #expect(narrowChange.isHidden == false)
    #expect(labeledScroll("验证", in: narrow.view)?.isHidden == true)
    #expect(abs(narrowChange.frame.width - narrowHeader.frame.width) < 1)
    #expect(visibleText(in: narrow.view).joined().contains("接入画布刷新。"))
    #expect(!visibleText(in: narrow.view).joined().contains("结论"))
  }

  @Test func scrolledPlanKeepsItsPlaceWhenANewPlanArrives() throws {
    let long = String(repeating: "计划正文需要超出窗口。\n", count: 40)
    var task = reviewTask()
    task.phase = .planReady
    task.revisions[0].understanding = long
    let frame = NSRect(x: 0, y: 0, width: 420, height: 220)
    let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let node = CanvasNode(kind: .loopDoc, title: "Goal", frame: .init(x: 0, y: 0, width: 420, height: 220),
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
      goal: task.revisions[0].goal, understanding: "第二版才写到这里。", acceptance: "仍要隐藏。",
      stepTitle: "接入画布空态", steps: ["接入画布空态", "核对创建与隐藏"]
    ))
    followed.activeRevision = 1
    followed.selectedRevision = 1
    view.apply(node: node, tier: .preview, theme: .standard, task: followed, isSelected: false, isMaximized: false)
    #expect(held == 0)
    let stayed = followed.stayingOnRevision(0)
    view.apply(node: node, tier: .preview, theme: .standard, task: stayed, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    #expect(abs(scroll.contentView.bounds.origin.y - place) < 24)
    #expect(visibleText(in: view).joined().contains("新版本可看。"))
    #expect(!visibleText(in: view).joined().contains("第二版才写到这里。"))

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
    #expect(visibleText(in: view).joined().contains("第二版才写到这里。"))
  }

  @Test func planningDoesNotOfferStart() throws {
    var task = reviewTask()
    task.phase = .planning
    task.revisions = [
      LoopRevision(
        goal: "为空房间增加清楚的开始引导。", understanding: "尚未写下理解。",
        acceptance: "尚未写下验收。", stepTitle: "尚未分步", steps: ["尚未分步"]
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
    let blocked = try #require(visibleButtons(view).first { $0.title == "还不能开始" })
    #expect(blocked.isEnabled == false)
    #expect(visibleButtons(view).contains { $0.title == "开始这一步" } == false)
    let text = visibleText(in: view).joined()
    #expect(text.contains("正在规划"))
    #expect(text.contains("这是草稿，还不能开始。"))
    #expect(text.contains("为空房间增加清楚的开始引导。"))
    #expect(!text.contains("尚未写下理解。"))
  }

  @Test func oldPlanCannotApproveThePageOnScreen() throws {
    var task = reviewTask()
    task.phase = .planReady
    task.revisions.append(LoopRevision(
      goal: "第二版目标。", understanding: "改了范围。", acceptance: "仍要隐藏。",
      stepTitle: "接入画布空态", steps: ["接入画布空态", "核对创建与隐藏"]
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
    let blocked = try #require(visibleButtons(view).first { $0.title == "不能批准这一页" })
    #expect(blocked.isEnabled == false)
    #expect(visibleButtons(view).contains { $0.title == "开始这一步" } == false)
    let versions = try #require(segmentedControl("计划版本", in: view))
    #expect(versions.label(forSegment: 0) == "v1")
    #expect(versions.label(forSegment: 1) == "v2 · 当前")
    #expect(versions.selectedSegment == 0)
    let text = visibleText(in: view).joined()
    #expect(text.contains("正在查看计划 v1。当前采用计划 v2。这一页不能批准，决定仍绑定当前采用的计划。"))
    #expect(text.contains("为空房间增加清楚的开始引导。"))
    #expect(!text.contains("第二版目标。"))
  }

  @Test func acceptedStepOffersTheNextStep() {
    let task = reviewTask().acceptingLimited()
    let node = CanvasNode(kind: .loopDoc, title: "Goal", frame: .init(x: 0, y: 0, width: 560, height: 480),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let view = LoopNodeView(node: node, tier: .preview, theme: .standard)
    view.apply(node: node, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    #expect(visibleButtons(view).contains { $0.title == "开始下一步" })
    #expect(visibleButtons(view).contains { $0.title == "结束本轮" } == false)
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
    let label = try #require(textField("1. 接入画布空态 · 人工观察未完成", in: view))
    let mid = label.convert(CGPoint(x: label.bounds.midX, y: label.bounds.midY), to: view)
    #expect(abs(mid.y - port.y) < 1)
    #expect(view.outputPort(for: rows[1].id) == nil)
    #expect(textField("2. 核对创建与隐藏 · 未开始", in: view) != nil)
    var readingNode = node
    readingNode.content = LoopTileBinding(taskID: task.id, role: .doc, readingStepID: rows[1].id).contentValue
    view.apply(node: readingNode, tier: .preview, theme: .standard, task: task, isSelected: false, isMaximized: false)
    view.layoutSubtreeIfNeeded()
    #expect(textField("2. 核对创建与隐藏 · 未开始 · 正在阅读", in: view) != nil)
    #expect(view.outputPort(for: rows[0].id) != nil)
    #expect(view.outputPort(for: rows[1].id) == nil)
    #expect(textField("未开始的步骤没有产出。", in: view) != nil)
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
      goal: "为空房间增加清楚的开始引导。", understanding: "普通空房间需要自己的显示条件。",
      acceptance: "空房间显示引导，创建后隐藏。", stepTitle: "接入画布空态",
      steps: ["接入画布空态", "核对创建与隐藏"], observationGap: "创建后隐藏引导仍待观察"
    )],
    snapshot: snapshot,
    groups: [LoopDiffGroup(title: "空态", intent: "接入画布刷新。", files: [])],
    checks: [LoopCheck(
      name: "空态条件测试", command: "swift test", exitCode: 0, evidence: "6 / 6", verdict: "通过", snapshot: snapshot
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
  if let scroll = view as? NSScrollView, !scroll.isHidden { return scroll }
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
