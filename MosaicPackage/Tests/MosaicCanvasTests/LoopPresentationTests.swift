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
