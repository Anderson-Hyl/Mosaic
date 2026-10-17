import AppKit
import MosaicComponents
import MosaicCore
import SnapshotTesting
import Testing
@testable import MosaicCanvas

/// Opt-in design inventory. Uses SnapshotTesting's actual AppKit image strategy,
/// but exports PNGs rather than accepting today's rough UI as regression goldens.
/// Run only this suite: its isolated process sets the global AppKit appearance.
@MainActor
@Suite("TaskLoopSnapshots", .serialized)
struct TaskLoopSnapshotTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["MOSAIC_LOOP_SNAPSHOTS"] != nil))
  func recordCurrentSurfaces() async throws {
    let destination = try #require(ProcessInfo.processInfo.environment["MOSAIC_LOOP_SNAPSHOTS"])
    let output = URL(fileURLWithPath: destination, isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    _ = NSApplication.shared
    let originalAppearance = NSApp.appearance
    defer { NSApp.appearance = originalAppearance }
    let repository = try TaskLoopSnapshotFixtures.repository()
    defer { try? FileManager.default.removeItem(at: repository) }
    let snapshot = try #require(LoopGit.liveSnapshot(directory: repository.path))
    let base = TaskLoopSnapshotFixtures.task(snapshot: snapshot)
    var manifest: [Capture] = []

    for (appearance, name) in [(NSAppearance.Name.darkAqua, "dark"), (.aqua, "light")] {
      NSApp.appearance = NSAppearance(named: appearance)
      let recorder = Recorder(output: output, appearance: name)
      let size = NSSize(width: 560, height: 460)

      func doc(_ suffix: String, _ title: String, _ note: String, task: LoopTask,
        size: NSSize = NSSize(width: 560, height: 460), tier: NodeRenderTier = .preview,
        bottom: Bool = false) async throws {
        manifest.append(try await recorder.loop(suffix, title, note, task: task, role: .doc,
          size: size, tier: tier, bottom: bottom))
      }

      try await doc("doc-plan", "Doc · 计划就绪", "完整计划已发布；等待用户开始首步。", task: base)
      var long = base
      long.revisions = [TaskLoopSnapshotFixtures.longPlan]
      try await doc("doc-long", "Doc · 长中文计划", "根据用户示例构造的长文本；窗口从正文顶部开始。", task: long)
      var markdown = base
      markdown.revisions[0].understanding = TaskLoopSnapshotFixtures.markdown
      try await doc("doc-markdown", "Doc · 输入 Markdown 的现状", "与主题预览使用同一份 Markdown 原文；当前组件将标记直接显示。", task: markdown)
      if name == "dark" {
        try await doc("doc-wide", "Doc · 宽阅读视口", "1080 × 820 pt；检视横向行长，不代表整窗系统截图。",
          task: long, size: .init(width: 1080, height: 820))
        try await doc("doc-long-bottom", "Doc · 长计划滚动到底部", "与长计划完全相同，仅正文滚动位置不同。", task: long, bottom: true)
        var planning = base
        planning.phase = .planning
        planning.revisions = [.init(goal: TaskLoopSnapshotFixtures.goal, understanding: "正在阅读项目，尚未发布完整计划。",
          acceptance: "尚未发布", stepTitle: "尚未发布", steps: [])]
        try await doc("doc-planning", "Doc · 正在规划", "只有输入与规划状态，不代表已采用计划。", task: planning)
        for phase in [LoopPhase.implementing, .awaitingReview, .stopping, .executionUnknown, .completed] {
          var task = base
          task.phase = phase
          try await doc("doc-\(phase.rawValue)", "Doc · \(phase.title)", phase.detail, task: task)
        }
        var paused = long
        paused.phase = .paused
        paused.recordedWhileClosed = true
        paused.failure = "Loop 已关闭，当前回合已停止。已有改动保留。"
        try await doc("doc-paused-late", "Doc · 暂停后的晚到记录", "晚到标记位于正文尾部；截图滚动到底部。", task: paused, bottom: true)
        var history = base
        history.revisions.append(TaskLoopSnapshotFixtures.longPlan)
        history.activeRevision = 1
        history.selectedRevision = 0
        try await doc("doc-history", "Doc · 查看旧计划", "查看 v1，当前采用 v2；旧计划不能批准实施。", task: history)
        try await doc("doc-thumbnail", "Doc · 缩略层内容", "真实 thumbnail 渲染层；这里保持 100% 像素尺寸以观察缺失的信息。",
          task: base, size: .init(width: 320, height: 200), tier: .thumbnail)
      }

      var review = base
      review.phase = .awaitingReview
      review.showsChange = true
      review.showsVerification = true
      manifest.append(try await recorder.loop("code-current", "Code · 当前尝试", "意图、路径与真实格式的示例 diff。样例代码不是本轮实际实现。",
        task: review, role: .code, size: size))
      if name == "dark" {
        let retry = review.aimingRetry(prompt: "总览时仍看到引导，请修正隐藏条件并补检查。", id: UUID())
        manifest.append(try await recorder.loop("code-retry", "Code · 等待重做", "同一个步骤的新尝试，上一版差异保留。", task: retry, role: .code, size: size))
        manifest.append(try await recorder.loop("code-history", "Code · 被拒绝的旧尝试", "选择尝试 1；重做入口应禁用。",
          task: retry.selectingAttempt(0), role: .code, size: size))
      }

      var verified = review
      verified.directory = repository.path
      manifest.append(try await recorder.loop("verification-pass", "Verification · 记录通过", "实际临时 Git 树参与指纹比较；检查结果本身是样例。",
        task: verified, role: .verification, size: size, expectedCurrency: "Matches this snapshot."))
      if name == "dark" {
        var pending = verified
        pending.attempts[0].checks = []
        manifest.append(try await recorder.loop("verification-pending", "Verification · 尚无检查结果", "仅展示现有组件如何渲染无检查数据；不表示真实流程会提前创建此 Tile。",
          task: pending, role: .verification, size: size, expectedCurrency: "Matches this snapshot."))
        var failed = verified
        failed.attempts[0].checks[0].exitCode = 1
        failed.attempts[0].checks[0].verdict = "失败"
        failed.attempts[0].checks[0].evidence = "示例输出：Test hidesInOverview failed. Expected false, got true.\n1 test failed; 5 tests passed."
        manifest.append(try await recorder.loop("verification-failed", "Verification · 检查失败", "失败原因和原始输出的可读性。",
          task: failed, role: .verification, size: size, expectedCurrency: "Matches this snapshot."))
        var unknown = verified
        unknown.attempts[0].checks[0].exitCode = nil
        unknown.attempts[0].checks[0].verdict = "结果未知"
        unknown.attempts[0].checks[0].evidence = "检查被取消，没有可靠的退出状态；不能根据部分日志判定通过。"
        manifest.append(try await recorder.loop("verification-unknown", "Verification · 结果未知", "未知与失败需要有不同的解释。",
          task: unknown, role: .verification, size: size, expectedCurrency: "Matches this snapshot."))
        var stale = verified
        stale.attempts[0].snapshot.fingerprint = "earlier-fixture-tree"
        manifest.append(try await recorder.loop("verification-stale", "Verification · 当前代码已变化", "历史通过仍属于原快照；当前树另行判断。",
          task: stale, role: .verification, size: size, expectedCurrency: "Changed."))
        var missing = verified
        missing.directory = repository.appendingPathComponent("missing").path
        manifest.append(try await recorder.loop("verification-unavailable", "Verification · 当前树不可读", "目录不可访问，不将历史通过当成当前通过。",
          task: missing, role: .verification, size: size, expectedCurrency: "The current tree cannot be read."))
      }

      for phase in name == "dark" ? [ManagedAgentSessionStore.Phase.idle, .preparing, .ready, .running, .stopping, .failed] : [.ready] {
        var entry = ManagedAgentSessionStore.Entry()
        entry.phase = phase
        entry.loopAvailable = phase == .ready || phase == .running
        switch phase {
        case .idle: break
        case .preparing: entry.detail = "正在准备 Codex 适配器，检查连接与可用能力…"
        case .ready: entry.detail = "会话已准备，可以发送任务。"
        case .running:
          entry.detail = "正在处理当前请求。"
          entry.transcript = "你：\(TaskLoopSnapshotFixtures.goal)\n\nAgent：我会先核对普通房间与门厅的显示条件，整理目标、验收和步骤，发布后等待你开始实施。"
        case .stopping: entry.detail = "正在停止当前回合，等待停止回执。"
        case .failed:
          entry.detail = "会话准备失败：需要先完成登录，再重新准备。"
          entry.authentication = [("login", "登录 Codex")]
        }
        manifest.append(try await recorder.agent("agent-\(phase)", "Agent · \(phase)", entry: entry, armed: phase == .ready || phase == .running))
      }
      if name == "dark" {
        var permission = ManagedAgentSessionStore.Entry()
        permission.phase = .running
        permission.loopAvailable = true
        permission.detail = "等待你确认检查命令。"
        permission.transcript = "Agent：首步改动已经记录，接下来运行显示条件测试。"
        permission.permission = .init(id: UUID(), title: "允许运行这项检查？", detail: "用途：验证空房间显示条件\n目录：/Projects/Mosaic\n命令：swift test --filter RoomEmptyGuidanceTests\n代码版本：\(snapshot.label)\n期限：10 分钟")
        manifest.append(try await recorder.agent("agent-permission", "Agent · 检查命令确认", entry: permission, armed: true))
        for (connected, armed, suffix) in [(false, false, "unavailable"), (true, false, "off"), (true, true, "on"), (false, true, "disconnected")] {
          manifest.append(try await recorder.terminal(suffix, connected: connected, armed: armed))
        }
        manifest.append(try await recorder.tree(base, review: false))
        manifest.append(try await recorder.tree(review, review: true))
      }
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(manifest).write(to: output.appendingPathComponent("manifest.json"), options: .atomic)
    try TaskLoopSnapshotFixtures.markdown.write(to: output.appendingPathComponent("sample.md"), atomically: true, encoding: .utf8)
    #expect(manifest.count == 42)
  }

  struct Capture: Encodable {
    var file: String
    var title: String
    var note: String
    var appearance: String
    var width: Int
    var height: Int
    var pixelWidth: Int
    var pixelHeight: Int
  }

  @MainActor
  struct Recorder {
    var output: URL
    var appearance: String

    func themed<Value>(_ build: () -> Value) -> Value {
      var value: Value!
      // CALayer CGColors resolve immediately, before a view is attached to its
      // window. Setting NSApp.appearance alone leaves that resolution implicit.
      NSApp.appearance!.performAsCurrentDrawingAppearance { value = build() }
      return value
    }

    func capture(_ view: NSView, _ id: String, _ title: String, _ note: String, size: NSSize,
      settle: () async throws -> Void = {}) async throws -> Capture {
      let window = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = NSApp.appearance
      view.frame = .init(origin: .zero, size: size)
      view.appearance = NSApp.appearance
      window.contentView = view
      // Never order front or activate: the developer can keep using their app.
      defer { window.contentView = nil; window.close() }
      window.layoutIfNeeded()
      view.layoutSubtreeIfNeeded()
      try await settle()
      // Allow NSHostingView and async layout to publish a complete frame.
      try await Task.sleep(for: .milliseconds(120))
      view.layoutSubtreeIfNeeded()
      view.displayIfNeeded()
      CATransaction.flush()
      let strategy = Snapshotting<NSView, NSImage>.image(size: size)
      let image = await withCheckedContinuation { continuation in
        strategy.snapshot(view).run { continuation.resume(returning: $0) }
      }
      let data = strategy.diffing.toData(image)
      let bitmap = try #require(NSBitmapImageRep(data: data))
      #expect(bitmap.pixelsWide >= Int(size.width))
      #expect(bitmap.pixelsHigh >= Int(size.height))
      let filename = "\(id)-\(appearance).png"
      try data.write(to: output.appendingPathComponent(filename), options: .atomic)
      return Capture(file: filename, title: title, note: note, appearance: appearance,
        width: Int(size.width), height: Int(size.height), pixelWidth: bitmap.pixelsWide, pixelHeight: bitmap.pixelsHigh)
    }

    func loop(_ id: String, _ title: String, _ note: String, task: LoopTask, role: LoopTileBinding.Role,
      size: NSSize, tier: NodeRenderTier = .preview, bottom: Bool = false, expectedCurrency: String? = nil) async throws -> Capture {
      let node = TaskLoopSnapshotFixtures.node(task, role: role, size: size)
      let view = themed {
        let view = LoopNodeView(node: node, tier: tier, theme: .standard)
        view.apply(node: node, tier: tier, theme: .standard, task: task, isSelected: false, isMaximized: size.width > 800)
        return view
      }
      return try await capture(view, id, title, note, size: size) {
        if let expectedCurrency {
          let deadline = Date().addingTimeInterval(5)
          while !Self.text(in: view).contains(expectedCurrency), Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
          }
          #expect(Self.text(in: view).contains(expectedCurrency))
        }
        if bottom, let body = Self.descendants(view).compactMap({ $0 as? NSTextView }).first {
          body.scrollRangeToVisible(NSRange(location: body.string.utf16.count, length: 0))
        }
      }
    }

    func agent(_ id: String, _ title: String, entry: ManagedAgentSessionStore.Entry, armed: Bool) async throws -> Capture {
      let node = CanvasNode(kind: .agent, title: "Codex", frame: .zero,
        content: ManagedAgentConfiguration(adapterID: "codex", directory: "/Projects/Mosaic").contentValue)
      ManagedAgentSessionStore.shared.entries[node.id.rawValue] = entry
      defer { ManagedAgentSessionStore.shared.entries[node.id.rawValue] = nil }
      return try await capture(ManagedAgentNodeView(node: node, armed: armed), id, title,
        "真实受控会话视图＋固定状态；无连接、登录或模型请求。", size: .init(width: 560, height: 460))
    }

    func terminal(_ id: String, connected: Bool, armed: Bool) async throws -> Capture {
      let size = NSSize(width: 560, height: 300)
      let node = CanvasNode(kind: .terminal, title: "Grok terminal", frame: .init(x: 0, y: 0, width: size.width, height: size.height))
      let connection = LoopConnectionState.shared
      connection.register(tileID: node.id.rawValue)
      if connected {
        connection.sessionStarted(tileID: node.id.rawValue, sessionID: "snapshot", directory: "/Projects/Mosaic")
        connection.bridgeConnected(tileID: node.id.rawValue, bridgeID: UUID(), listed: true)
      }
      defer { connection.remove(tileID: node.id.rawValue) }
      let sessions = TerminalSessionStore()
      let view = themed { TerminalNodeView(node: node, tier: .preview, theme: .standard, sessions: sessions) }
      view.loopArmed = armed
      let result = try await capture(view, "terminal-\(id)", "Terminal · Loop \(id)",
        "只取真实开关和提示；正文是未启动 shell 的空态，不是 Grok 终端会话截图。", size: size)
      #expect(sessions.activeSessionIDs.isEmpty)
      return result
    }

    func tree(_ task: LoopTask, review: Bool) async throws -> Capture {
      let source = CanvasNode(id: .init(rawValue: task.sourceTileID), kind: .agent, title: "Codex",
        frame: .init(x: 0, y: 180, width: 400, height: 400),
        content: ManagedAgentConfiguration(adapterID: "codex", directory: "/Projects/Mosaic").contentValue)
      var entry = ManagedAgentSessionStore.Entry()
      entry.phase = .ready; entry.loopAvailable = true; entry.detail = "会话已准备。"
      ManagedAgentSessionStore.shared.entries[source.id.rawValue] = entry
      defer { ManagedAgentSessionStore.shared.entries[source.id.rawValue] = nil }
      var doc = TaskLoopSnapshotFixtures.node(task, role: .doc, size: .init(width: 560, height: 540))
      doc.frame.origin = .init(x: 470, y: 100)
      var nodes = [source, doc]
      if review {
        var code = TaskLoopSnapshotFixtures.node(task, role: .code, size: .init(width: 520, height: 360))
        code.frame.origin = .init(x: 1130, y: 0)
        var verification = TaskLoopSnapshotFixtures.node(task, role: .verification, size: .init(width: 520, height: 330))
        verification.frame.origin = .init(x: 1130, y: 420)
        nodes += [code, verification]
      }
      let size = NSSize(width: 1400, height: 760)
      let canvas = InfiniteCanvasNSView(frame: .init(origin: .zero, size: size))
      canvas.sceneAnimationDuration = 0
      return try await capture(canvas, review ? "tree-review" : "tree-plan", review ? "画布 · 记录产出后的树" : "画布 · 只有目标时",
        "真实画布与连接线；手动安排样例位置，缩放 75%，无 Workspace。不是默认自动布局验收。", size: size) {
        canvas.apply(snapshot: .init(nodes: nodes, viewport: .init(center: .init(x: 825, y: 375), zoom: 0.75),
          loopTasks: [task], loopArmed: [task.sourceTileID]), forceViewport: true)
        #expect(canvas.terminalSessions.activeSessionIDs.isEmpty)
      }
    }

    static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    static func text(in view: NSView) -> String {
      descendants(view).compactMap { ($0 as? NSTextView)?.string }.joined(separator: "\n")
    }
  }
}
