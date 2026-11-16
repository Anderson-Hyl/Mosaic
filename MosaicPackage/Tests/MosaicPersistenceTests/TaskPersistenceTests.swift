import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import SQLiteData
import Testing

@testable import MosaicPersistence

@Suite(.dependencies {
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct TaskPersistenceTests {
  @Test func newPiOwnerAndTaskAreInsertedInOneTransaction() async throws {
    @Dependency(\.defaultDatabase) var database
    let source = node(kind: .terminal)
    try await insert([source])
    let sourceRow = try await database.read { db in try #require(try Tile.find(source.id.rawValue).fetchOne(db)) }
    let owner = node(kind: .agent, configuration: AgentTileConfiguration(
      tool: .pi, sessionID: UUID(), workingDirectory: "/tmp/project", requiresExplicitResume: true
    ))
    let task = MosaicTask(title: "Pi", goal: "Plan", sourceTileID: source.id, sessionTileID: owner.id, createdAt: Date(timeIntervalSince1970: 1_700_000_000))
    try await TaskStore.createPi(task, roomID: sourceRow.roomID, owner: owner)
    #expect(try await TaskStore.load(id: task.id) == task)
    let persisted = try await database.read { db in try #require(try Tile.find(owner.id.rawValue).fetchOne(db)) }
    #expect(persisted.canvasNode == owner)
    await #expect(throws: TaskSessionError.ownerAlreadyBound) {
      let other = MosaicTask(title: "Other", goal: "No duplicate", sourceTileID: source.id, sessionTileID: owner.id)
      try await TaskStore.createPi(other, roomID: sourceRow.roomID, owner: owner)
    }
    let missing = MosaicTask(title: "Missing", goal: "No partial owner", sourceTileID: CanvasNodeID(), sessionTileID: CanvasNodeID())
    await #expect(throws: (any Error).self) {
      try await TaskStore.createPi(missing, roomID: sourceRow.roomID, owner: owner)
    }
    #expect(try await TaskStore.list() == [task])
  }

  @Test func codexOwnerStartsUnboundAndAdoptsOneExactIdAndRollout() async throws {
    @Dependency(\.defaultDatabase) var database
    let owner = node(kind: .agent, configuration: .init(
      tool: .codex, workingDirectory: "/tmp/project", requiresExplicitResume: true
    ))
    let task = MosaicTask(title: "Codex", goal: "Plan", sourceTileID: owner.id, sessionTileID: owner.id,
      createdAt: Date(timeIntervalSince1970: 1_700_000_000))
    try await TaskStore.createCodex(task, roomID: Room.lobbyID, owner: owner)
    #expect(try await TaskStore.sessionOwner(taskID: task.id)?.agentConfiguration?.sessionID == nil)
    // Pi's creation path still refuses an owner without its own id.
    await #expect(throws: (any Error).self) {
      try await TaskStore.createPi(
        MosaicTask(title: "x", goal: "y", sourceTileID: owner.id, sessionTileID: owner.id),
        roomID: Room.lobbyID, owner: owner)
    }
    let id = UUID()
    let file = "/tmp/rollout-2026-11-15T20-25-07-" + id.uuidString.lowercased() + ".jsonl"
    let configuration = try await TaskStore.bindCodexSession(
      taskID: task.id, sessionID: id, sessionFile: file, workingDirectory: "/tmp/project")
    #expect(configuration.sessionID == id)
    #expect(configuration.sessionFile == file)
    #expect(configuration.requiresExplicitResume == true)
    #expect(try await TaskStore.sessionOwner(taskID: task.id)?.agentConfiguration == configuration)
    // Idempotent for the same id, refused for another id, file or folder.
    _ = try await TaskStore.bindCodexSession(taskID: task.id, sessionID: id, sessionFile: file, workingDirectory: "/tmp/project")
    await #expect(throws: TaskSessionError.sessionUnavailable) {
      try await TaskStore.bindCodexSession(taskID: task.id, sessionID: UUID(), sessionFile: file, workingDirectory: "/tmp/project")
    }
    await #expect(throws: TaskSessionError.sessionUnavailable) {
      try await TaskStore.bindCodexSession(taskID: task.id, sessionID: id, sessionFile: file + "2", workingDirectory: "/tmp/project")
    }
    await #expect(throws: TaskSessionError.sessionUnavailable) {
      try await TaskStore.bindCodexSession(taskID: task.id, sessionID: id, sessionFile: file, workingDirectory: "/tmp/other")
    }
    // A Pi owner is never rebound by the Codex path.
    let pi = node(kind: .agent, configuration: .init(tool: .pi, sessionID: UUID(), workingDirectory: "/tmp/project", requiresExplicitResume: true))
    let piTask = MosaicTask(title: "Pi", goal: "Plan", sourceTileID: pi.id, sessionTileID: pi.id)
    try await TaskStore.createPi(piTask, roomID: Room.lobbyID, owner: pi)
    await #expect(throws: TaskSessionError.sessionUnavailable) {
      try await TaskStore.bindCodexSession(taskID: piTask.id, sessionID: UUID(), sessionFile: file, workingDirectory: "/tmp/project")
    }
    _ = database
  }

  @Test func emptyCanvasPiTaskRoundTripsWithOnlyItsSessionOwner() async throws {
    @Dependency(\.defaultDatabase) var database
    #expect(try await database.read { db in try Tile.fetchAll(db).isEmpty })
    let owner = node(kind: .agent, configuration: .init(
      tool: .pi, sessionID: UUID(), workingDirectory: "/tmp/project", requiresExplicitResume: true
    ))
    let task = MosaicTask(
      title: "Canvas task", goal: "Start without a source tile",
      sourceTileID: owner.id, sessionTileID: owner.id,
      createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    try await TaskStore.createPi(task, roomID: Room.lobbyID, owner: owner)

    #expect(try await TaskStore.load(id: task.id) == task)
    #expect(try await TaskStore.list() == [task])
    #expect(try await TaskStore.sessionOwner(taskID: task.id) == owner)
    let tiles = try await database.read { db in try Tile.fetchAll(db) }
    #expect(tiles.map(\.canvasNode) == [owner])
    #expect(tiles.first?.roomID == Room.lobbyID)
  }

  @Test func directPiCreationRejectsAMissingRoomWithoutPartialRows() async throws {
    @Dependency(\.defaultDatabase) var database
    let roomID = UUID()
    let owner = node(kind: .agent, configuration: .init(
      tool: .pi, sessionID: UUID(), requiresExplicitResume: true
    ))
    let task = MosaicTask(title: "Missing room", goal: "Do not create a room",
      sourceTileID: owner.id, sessionTileID: owner.id)

    await #expect(throws: TaskPersistenceError.invalidSource(owner.id)) {
      try await TaskStore.createPi(task, roomID: roomID, owner: owner)
    }

    #expect(try await TaskStore.list().isEmpty)
    #expect(try await database.read { db in try Tile.fetchAll(db).isEmpty })
    #expect(try await database.read { db in try Room.find(roomID).fetchOne(db) == nil })
  }

  @Test func directPiCreationStillRequiresAValidExplicitPiOwner() async throws {
    @Dependency(\.defaultDatabase) var database
    let sessionID = UUID()
    let invalidOwners: [(CanvasNode, TaskSessionError)] = [
      (node(kind: .terminal, configuration: .init(tool: .pi, sessionID: sessionID,
        requiresExplicitResume: true)), .unconfirmedSession),
      (node(kind: .agent, configuration: .init(tool: .pi,
        requiresExplicitResume: true)), .unconfirmedSession),
      (node(kind: .agent, configuration: .init(tool: .claude, sessionID: sessionID,
        requiresExplicitResume: true)), .sessionUnavailable),
      (node(kind: .agent, configuration: .init(tool: .pi,
        sessionID: sessionID)), .sessionUnavailable),
      (node(kind: .agent, configuration: .init(tool: .pi, sessionID: sessionID,
        requiresExplicitResume: true, sessionFile: "/tmp/existing.jsonl")), .sessionUnavailable),
    ]
    for (owner, expectedError) in invalidOwners {
      let task = MosaicTask(title: "Invalid owner", goal: "Do not insert an owner",
        sourceTileID: owner.id, sessionTileID: owner.id)
      await #expect(throws: expectedError) {
        try await TaskStore.createPi(task, roomID: Room.lobbyID, owner: owner)
      }
    }
    #expect(try await TaskStore.list().isEmpty)
    #expect(try await database.read { db in try Tile.fetchAll(db).isEmpty })
  }

  @Test func newPiCreationKeepsExternalSourceValidation() async throws {
    @Dependency(\.defaultDatabase) var database
    let source = node(kind: .terminal)
    let note = node(kind: .note)
    try await insert([source, note])
    let otherRoomID = UUID()
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    try await database.write { db in
      try Room.insert {
        Room(id: otherRoomID, name: "Other room", createdAt: now, updatedAt: now)
      }.execute(db)
    }
    let owner = node(kind: .agent, configuration: .init(
      tool: .pi, sessionID: UUID(), requiresExplicitResume: true
    ))
    for (sourceID, roomID) in [(CanvasNodeID(), Room.lobbyID), (note.id, Room.lobbyID), (source.id, otherRoomID)] {
      let task = MosaicTask(title: "Invalid source", goal: "No fallback to the owner",
        sourceTileID: sourceID, sessionTileID: owner.id)
      await #expect(throws: TaskPersistenceError.invalidSource(sourceID)) {
        try await TaskStore.createPi(task, roomID: roomID, owner: owner)
      }
    }
    #expect(try await TaskStore.list().isEmpty)
    let saved = try await database.read { db in try Tile.order(by: \.zIndex).fetchAll(db).map(\.canvasNode) }
    #expect(saved == [source, note])
  }

  @Test func piFileAcknowledgementSurvivesStaleCanvasSaves() async throws {
    @Dependency(\.defaultDatabase) var database
    let source = node(kind: .terminal)
    let sessionID = UUID()
    let owner = node(kind: .agent, configuration: AgentTileConfiguration(
      tool: .pi, sessionID: sessionID, workingDirectory: "/tmp/task", requiresExplicitResume: true
    ))
    try await insert([source, owner])
    let task = MosaicTask(title: "Pi", goal: "Review", sourceTileID: source.id, sessionTileID: owner.id)
    try await TaskStore.create(task)
    let confirmed = try await TaskStore.confirmSession(
      taskID: task.id, sessionID: sessionID, sessionFile: "/tmp/pi-exact.jsonl", workingDirectory: "/tmp/task"
    )
    #expect(confirmed.sessionFile == "/tmp/pi-exact.jsonl")
    let row = try await database.read { db in try #require(try Tile.find(owner.id.rawValue).fetchOne(db)) }
    try await RoomStore.persistCanvas(
      roomID: row.roomID, viewport: .init(), backgroundStyle: .blank, workspaces: [], nodes: [source, owner]
    )
    let saved = try await database.read { db in try #require(try Tile.find(owner.id.rawValue).fetchOne(db)) }
    #expect(saved.canvasNode.agentConfiguration?.sessionFile == "/tmp/pi-exact.jsonl")
    await #expect(throws: TaskSessionError.sessionUnavailable) {
      _ = try await TaskStore.confirmSession(
        taskID: task.id, sessionID: UUID(), sessionFile: "/tmp/wrong.jsonl", workingDirectory: "/tmp/task"
      )
    }
  }

  @Test func tasksRoundTripGloballyAndMarkTheirOnlySessionOwner() async throws {
    @Dependency(\.defaultDatabase) var database
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let roomID = UUID()
    let source = node(kind: .terminal)
    let profile = AgentProfile.examples[0]
    let conversationID = UUID()
    let owner = node(
      kind: .agent,
      configuration: AgentTileConfiguration(
        tool: .codex, sessionID: conversationID, workingDirectory: "/tmp/task",
        profile: profile
      ),
      profile: profile
    )
    try await insert([source])
    try await database.write { db in
      try Room.insert {
        Room(id: roomID, name: "Another room", createdAt: now, updatedAt: now)
      }.execute(db)
    }
    try await insert([owner], roomID: roomID)
    let task = MosaicTask(
      title: "Check persistence", goal: "Keep only a reference to the conversation owner",
      sourceTileID: source.id, sessionTileID: owner.id, createdAt: now
    )

    try await TaskStore.create(task)

    #expect(try await TaskStore.load(id: task.id) == task)
    #expect(try await TaskStore.list() == [task])
    let stored = try await database.read { db in
      try #require(try Tile.find(owner.id.rawValue).fetchOne(db))
    }
    let configuration = try #require(stored.canvasNode.agentConfiguration)
    #expect(configuration.tool == .codex)
    #expect(configuration.sessionID == conversationID)
    #expect(configuration.workingDirectory == "/tmp/task")
    #expect(configuration.requiresExplicitResume == true)
    #expect(stored.canvasNode.profile == profile)
    #expect(AgentTileConfiguration.parse(content: stored.content)?.profile == nil)
    await #expect(throws: TaskPersistenceError.duplicateTask(task.id)) {
      try await TaskStore.create(task)
    }
    #expect(try await TaskStore.list() == [task])
  }

  @Test func deletingSourceAndOwnerRetainsTaskWithoutReplacement() async throws {
    @Dependency(\.defaultDatabase) var database
    let source = node(kind: .terminal)
    let owner = node(kind: .agent, configuration: .init(tool: .claude, sessionID: UUID()))
    try await insert([source, owner])
    let task = MosaicTask(
      title: "Durable task", goal: "Survive missing tiles",
      sourceTileID: source.id, sessionTileID: owner.id,
      createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    try await TaskStore.create(task)

    try await database.write { db in
      try Tile.find(source.id.rawValue).delete().execute(db)
    }
    #expect(try await TaskStore.load(id: task.id) == task)
    try await database.write { db in
      try Tile.find(owner.id.rawValue).delete().execute(db)
    }
    let loaded = try #require(try await TaskStore.load(id: task.id))
    #expect(loaded == task)
    #expect(try await TaskStore.list() == [task])
    let missingOwner = try await database.read { db in
      try Tile.find(loaded.sessionTileID.rawValue).fetchOne(db)?.canvasNode
    }
    #expect(throws: TaskSessionError.missingOwner) {
      try TaskSessionBinding.configuration(for: missingOwner)
    }
  }

  @Test func creationRejectsAChangedConversationInsteadOfBindingTheReplacement() async throws {
    let source = node(kind: .terminal)
    let selected = AgentTileConfiguration(tool: .codex, sessionID: UUID())
    let changed = AgentTileConfiguration(tool: .codex, sessionID: UUID())
    let owner = node(kind: .agent, configuration: changed)
    try await insert([source, owner])
    let task = MosaicTask(title: "Pinned", goal: "Use only the selected conversation",
      sourceTileID: source.id, sessionTileID: owner.id)
    await #expect(throws: TaskSessionError.sessionUnavailable) {
      try await TaskStore.create(task, expectedConfiguration: selected)
    }
    #expect(try await TaskStore.list().isEmpty)
  }

  @Test func duplicateOwnerFailsWithoutReplacingTheFirstTask() async throws {
    @Dependency(\.defaultDatabase) var database
    let source = node(kind: .agent, configuration: .init(tool: .grok))
    let owner = node(kind: .agent, configuration: .init(tool: .grok, sessionID: UUID()))
    try await insert([source, owner])
    let first = MosaicTask(
      title: "First", goal: "Original task", sourceTileID: source.id, sessionTileID: owner.id,
      createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    let second = MosaicTask(
      title: "Second", goal: "Must not steal the conversation",
      sourceTileID: source.id, sessionTileID: owner.id
    )
    try await TaskStore.create(first)
    let originalOwner = try await database.read { db in
      try Tile.find(owner.id.rawValue).fetchOne(db)
    }

    await #expect(throws: TaskSessionError.ownerAlreadyBound) {
      try await TaskStore.create(second)
    }

    #expect(try await TaskStore.list() == [first])
    #expect(try await TaskStore.load(id: second.id) == nil)
    let unchangedOwner = try await database.read { db in
      try Tile.find(owner.id.rawValue).fetchOne(db)
    }
    #expect(unchangedOwner == originalOwner)
  }

  @Test func creationRequiresAnExistingTerminalOrAgentSource() async throws {
    @Dependency(\.defaultDatabase) var database
    let source = node(kind: .note)
    let owner = node(kind: .agent, configuration: .init(tool: .claude, sessionID: UUID()))
    try await insert([source, owner])
    let task = MosaicTask(
      title: "Invalid", goal: "Reject this source", sourceTileID: source.id,
      sessionTileID: owner.id
    )
    await #expect(throws: TaskPersistenceError.invalidSource(source.id)) {
      try await TaskStore.create(task)
    }
    try await database.write { db in
      try Tile.find(source.id.rawValue).delete().execute(db)
    }
    await #expect(throws: TaskPersistenceError.invalidSource(source.id)) {
      try await TaskStore.create(task)
    }
    #expect(try await TaskStore.list().isEmpty)
    let configuration = try await database.read { db in
      try Tile.find(owner.id.rawValue).fetchOne(db)?.canvasNode.agentConfiguration
    }
    #expect(configuration?.requiresExplicitResume == nil)
  }

  @Test func creationRejectsImplicitNonAgentAndMissingOwners() async throws {
    @Dependency(\.defaultDatabase) var database
    let source = node(kind: .terminal)
    let owner = node(kind: .agent, configuration: .init(tool: .claude))
    try await insert([source, owner])
    let task = MosaicTask(
      title: "No implicit session", goal: "Require an explicit conversation ID",
      sourceTileID: source.id, sessionTileID: owner.id,
      createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    await #expect(throws: TaskSessionError.unconfirmedSession) {
      try await TaskStore.create(task)
    }
    try await database.write { db in
      try Tile.find(owner.id.rawValue).update { $0.kindRaw = "terminal" }.execute(db)
    }
    await #expect(throws: TaskSessionError.unconfirmedSession) {
      try await TaskStore.create(task)
    }
    try await database.write { db in
      try Tile.find(owner.id.rawValue).delete().execute(db)
    }
    await #expect(throws: TaskSessionError.missingOwner) {
      try await TaskStore.create(task)
    }
    #expect(try await TaskStore.list().isEmpty)
  }

  @Test func reviewBindingRoundTripsWithOnlyItsTaskID() async throws {
    @Dependency(\.defaultDatabase) var database
    let binding = TaskReviewBinding(taskID: UUID())
    let review = CanvasNode(
      kind: .web, title: "Review",
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 240),
      taskReview: binding
    )
    try await insert([review])
    let stored = try await database.read { db in
      try #require(try Tile.find(review.id.rawValue).fetchOne(db))
    }
    #expect(stored.canvasNode == review)
    let raw = try #require(stored.taskReviewRaw)
    let payload = try #require(
      try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: String]
    )
    #expect(Set(payload.keys) == ["taskID"])
    let taskID = try #require(payload["taskID"])
    #expect(UUID(uuidString: taskID) == binding.taskID)
    #expect(stored.content.isEmpty)
    var cleared = stored
    cleared.taskReview = nil
    #expect(cleared.taskReviewRaw == nil)
    #expect(node(kind: .web).taskReview == nil)
    #expect(Tile.from(
      node: node(kind: .web), roomID: Room.lobbyID, zIndex: 0,
      createdAt: Date(), updatedAt: Date()
    ).taskReviewRaw == nil)
  }

  @Test func v13MigrationAndReopenPreserveExistingTilesAndTaskBindings() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("task-\(UUID()).sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let database = try DatabaseQueue(path: url.path)
    let migrator = makeMosaicMigrator()
    try migrator.migrate(database, upTo: "Add tile profiles v13")
    let sourceID = CanvasNodeID()
    let ownerID = CanvasNodeID()
    let content = AgentTileConfiguration(tool: .claude, sessionID: UUID()).contentValue
    try await database.write { db in
      try #sql(
        "INSERT INTO tiles (id, roomID, kindRaw, title, content) VALUES (\(bind: sourceID.rawValue), \(bind: Room.lobbyID), 'terminal', 'Source', 'keep this content')"
      ).execute(db)
      try #sql(
        "INSERT INTO tiles (id, roomID, kindRaw, title, content) VALUES (\(bind: ownerID.rawValue), \(bind: Room.lobbyID), 'agent', 'Owner', \(bind: content))"
      ).execute(db)
    }
    try migrator.migrate(database)
    let task = MosaicTask(
      title: "Reopen", goal: "Keep the task across launches", sourceTileID: sourceID,
      sessionTileID: ownerID, createdAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    let reviewBinding = TaskReviewBinding(taskID: task.id)
    let reviewNode = CanvasNode(
      kind: .web, title: "Review",
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 240),
      taskReview: reviewBinding
    )
    try await withDependencies {
      $0.defaultDatabase = database
    } operation: {
      try await TaskStore.create(task)
      try await database.write { db in
        try Tile.insert {
          Tile.from(
            node: reviewNode, roomID: Room.lobbyID, zIndex: 2,
            createdAt: task.createdAt, updatedAt: task.createdAt
          )
        }.execute(db)
      }
    }
    let reopened = try DatabaseQueue(path: url.path)
    try migrator.migrate(reopened)
    try await withDependencies {
      $0.defaultDatabase = reopened
    } operation: {
      let tasks = try await TaskStore.list()
      let loaded = try await TaskStore.load(id: task.id)
      #expect(tasks == [task])
      #expect(loaded == task)
    }
    try await reopened.read { db in
      let source = try #require(try Tile.find(sourceID.rawValue).fetchOne(db))
      #expect(source.title == "Source")
      #expect(source.content == "keep this content")
      #expect(source.taskReviewRaw == nil)
      let owner = try #require(try Tile.find(ownerID.rawValue).fetchOne(db))
      #expect(owner.canvasNode.agentConfiguration?.requiresExplicitResume == true)
      #expect(owner.canvasNode.agentConfiguration?.sessionID == AgentTileConfiguration.parse(content: content)?.sessionID)
      let review = try #require(try Tile.find(reviewNode.id.rawValue).fetchOne(db))
      #expect(review.canvasNode.taskReview == reviewBinding)
    }
  }

  private func node(
    kind: CanvasNodeKind, configuration: AgentTileConfiguration? = nil,
    profile: AgentProfile? = nil
  ) -> CanvasNode {
    CanvasNode(
      kind: kind, title: kind.rawValue,
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 240),
      content: configuration?.contentValue ?? "", profile: profile
    )
  }

  private func insert(_ nodes: [CanvasNode], roomID: UUID = Room.lobbyID) async throws {
    @Dependency(\.defaultDatabase) var database
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    try await database.write { db in
      for (index, node) in nodes.enumerated() {
        try Tile.insert {
          Tile.from(node: node, roomID: roomID, zIndex: index, createdAt: now, updatedAt: now)
        }.execute(db)
      }
    }
  }
}
