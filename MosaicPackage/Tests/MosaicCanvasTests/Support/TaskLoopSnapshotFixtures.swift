import AppKit
import MosaicCore

/// Representative product data, not a replay of a developer's session.
/// All stores live in the test process; no model, PTY, or Mosaic server is started.
enum TaskLoopSnapshotFixtures {
  static let markdown = """
    ## 当前理解

    新建普通 room 后，画布没有内容。引导应回答两件事：**房间已经建好**，以及**接下来可以做什么**。

    现有 `LobbyQuickStart` 只在 `isLobby == true` 时显示。普通空房间需要独立的显示条件，动作继续复用现有入口。

    ### 实施范围

    - 增加普通空房间的屏幕空间引导。
    - 支持拖入文件、粘贴和创建 Tile。
    - 引导不是 Tile，不写入数据库，也不进入 undo。

    ### 建议步骤

    1. 定义显示条件与文案。\n       覆盖普通空房间、已有内容、最大化和总览四种情况。
    2. 接入画布空态，复用创建动作。
    3. 验证显示条件，并人工检查真实窗口。

    ```swift
    let shouldShow = !isLobby
      && nodeCount == 0 && workspaceCount == 0
      && !isMaximized && !isOverviewing
    ```

    | 场景 | 预期 |
    | --- | --- |
    | 普通空房间 | 显示房间引导 |
    | 第一个 Tile 出现 | 隐藏引导 |
    | 门厅 | 保留原来的最近房间 |

    > 边界：单元测试只证明显示条件，不能替代实际窗口与创建动作的验收。

    - [ ] 人工检查首次创建与粘贴。这个 Markdown 勾选框只是正文，不表示 Mosaic 已完成验证。

    更多背景见 [Task Loop 交互提案](../../../Documentation/Mosaic-AI-Development-Loop-Proposal.md)。
    """

  static let goal = "新建 room 后画布完全空白，增加一些内容告知用户正在发生什么，并引导下一步。"
  static let plan = LoopRevision(
    goal: goal,
    understanding: "新建普通房间没有 tile 或 workspace。增加轻量的空房间引导，说明房间已经建好，并给出拖入文件、粘贴和创建内容的入口。门厅继续保留最近房间。",
    acceptance: "普通空房间显示引导；第一个 tile 或 workspace 出现后隐藏。已有内容、最大化和总览时不显示。引导不进入数据库或 undo。",
    stepTitle: "定义空房间的显示条件",
    steps: ["在 MosaicCore 定义空房间引导文案与显示条件。", "在 CanvasWorkspaceNSView 接入引导，复用现有创建动作。", "补充显示条件与视图测试，并手动检查首次创建。"]
  )
  static let longPlan = LoopRevision(
    goal: goal,
    understanding: "侧边栏创建 room 走 AppFeature.createRoomEffect，调用 RoomStore.createRoom(includeStarterWorkspace: false)：只写 room 行，不放 workspace、不放 tile，也不自动跳进新房。用户点开这间房时，节点数和工作区数都是 0。现有空态只有门厅的 LobbyQuickStart（“Drop something to start”、动作行、最近房间），并且 shouldShow 要求 isLobby；测试 anOrdinaryEmptyRoomDoesNotShowQuickStart 把普通空房显式定为不显示。因此新建 room 的画布是真空白。范围只加一层屏幕空间引导，不改夹具，不把引导写成 tile，不自动创建同名 starter workspace，不改创建后的跳转，也不换门厅文案。任何 0 tile、0 workspace 的普通房都显示同一引导，不只限刚创建的那一刻。",
    acceptance: "打开一间 0 tile、0 workspace 的普通 room 时，画布中央出现屏幕空间引导，说明这间房已经建好、画布上还没内容，并给出下一步：拖入文件夹、粘贴，或用与 ⌘N 相同的动作创建 Terminal、Agent、Note、Web、Worktree。门厅空画布仍只显示原来的 Lobby quick start，包括最近房间，不换成房间文案。普通房出现第一个 tile 或 workspace 后引导消失；最大化和总览时也不显示。引导不是节点，不写入数据库，不进 undo。已有内容或带 starter workspace 的房间不显示。MosaicCoreTests 与 MosaicCanvasTests 覆盖显示条件与文案；夹具目录的 room.js 保持不动。",
    stepTitle: "定义普通空房间引导",
    steps: [
      "在 MosaicCore 增加普通空房引导的文案与 shouldShow：非门厅、nodeCount 为 0、workspaceCount 为 0、非最大化、非总览。门厅谓词仍只在 isLobby 时为真。",
      "在 CanvasWorkspaceNSView 的空态刷新处接上这层屏幕空间视图：空的普通房显示房间引导，空门厅继续走 LobbyQuickStartView。动作复用现有 quick start action id，点击仍走 handleQuickStartAction。",
      "房间引导不包含 Recent rooms。文案说明这间房是空的、画布上还没有 tile，并保留拖放、粘贴和创建的下一步。",
      "更新 LobbyQuickStartTests 与 LobbyQuickStartViewTests：空的非门厅房间不显示门厅引导，但显示房间引导；为视图加可访问性标识，并覆盖第一个 tile 或 workspace 出现后隐藏。",
      "跑 MosaicCoreTests 里的引导测试和 MosaicCanvasTests 里的视图测试。不修改临时夹具，也不把夹具测试当作产品验收。",
    ]
  )
  static let groups = [LoopDiffGroup(
    title: "空房间的显示条件",
    intent: "将普通空房间和门厅分开；引导随内容出现而消失。",
    files: [LoopDiffFile(path: "MosaicPackage/Sources/MosaicCore/RoomEmptyGuidance.swift", patch: """
      @@ -4,5 +4,10 @@ public enum RoomEmptyGuidance {
      -  static func shouldShow(isLobby: Bool) -> Bool { false }
      +  static func shouldShow(isLobby: Bool, nodeCount: Int,
      +    workspaceCount: Int, isMaximized: Bool, isOverviewing: Bool
      +  ) -> Bool {
      +    !isLobby && nodeCount == 0 && workspaceCount == 0
      +      && !isMaximized && !isOverviewing
      +  }
       }
      """, noise: false)]
  ), LoopDiffGroup(title: "显示条件测试", intent: "覆盖空房间、已有内容与总览状态。", files: [
    LoopDiffFile(path: "MosaicPackage/Tests/MosaicCoreTests/RoomEmptyGuidanceTests.swift", patch: """
      @@ -0,0 +1,4 @@
      +@Test func hidesAfterFirstTile() {
      +  #expect(!RoomEmptyGuidance.shouldShow(isLobby: false, nodeCount: 1,
      +    workspaceCount: 0, isMaximized: false, isOverviewing: false))
      +}
      """, noise: false),
  ])]

  static func task(snapshot: LoopSnapshot, directory: String = "/Projects/Mosaic") -> LoopTask {
    var task = LoopTask(id: UUID(), roomID: UUID(), sourceTileID: UUID(), directory: directory,
      revisions: [plan], snapshot: snapshot, groups: groups, checks: checks(snapshot),
      docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID())
    task.phase = .planReady
    return task
  }

  static func checks(_ snapshot: LoopSnapshot) -> [LoopCheck] {
    [.init(name: "显示条件", command: "swift test --filter RoomEmptyGuidanceTests", exitCode: 0,
      evidence: "示例输出：6 tests passed。只覆盖显示谓词；真实窗口与创建动作仍需人工检查。",
      verdict: "通过", snapshot: snapshot)]
  }

  static func node(_ task: LoopTask, role: LoopTileBinding.Role, size: NSSize) -> CanvasNode {
    let id = role == .doc ? task.docTileID : role == .code ? task.codeTileID : task.verificationTileID
    return CanvasNode(id: .init(rawValue: id),
      kind: role == .doc ? .loopDoc : role == .code ? .loopCode : .loopVerification,
      title: role == .doc ? "Goal" : role == .code ? "Code" : "Verification",
      frame: .init(x: 0, y: 0, width: size.width, height: size.height),
      content: LoopTileBinding(taskID: task.id, role: role).contentValue)
  }

  /// A real, isolated Git tree makes the current-tree comparison deterministic.
  /// No live working copy, task archive, or developer Git configuration is mutated.
  static func repository() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-loop-snapshots-\(UUID())")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    do {
      try "Task Loop visual fixture\n".write(to: url.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
      try git(["init", "-b", "main"], in: url)
      try git(["add", "README.md"], in: url)
      try git(["-c", "user.name=Snapshot", "-c", "user.email=snapshot@example.invalid",
        "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", "commit", "-m", "Visual fixture"], in: url)
      return url
    } catch {
      try? FileManager.default.removeItem(at: url)
      throw error
    }
  }

  private static func git(_ arguments: [String], in directory: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", directory.path] + arguments
    process.environment = ProcessInfo.processInfo.environment.merging([
      "GIT_AUTHOR_DATE": "2026-10-15T00:00:00Z", "GIT_COMMITTER_DATE": "2026-10-15T00:00:00Z",
      "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
    ]) { _, fixture in fixture }
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
  }
}
