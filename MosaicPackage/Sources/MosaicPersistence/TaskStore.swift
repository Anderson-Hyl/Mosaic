import Dependencies
import Foundation
import MosaicCore
import SQLiteData

public enum TaskPersistenceError: Error, Equatable, Sendable {
  case invalidSource(CanvasNodeID)
  case duplicateTask(UUID)
}

public enum TaskStore {
  /// Global tasks retain their original references even when either tile is missing.
  public static func list() async throws -> [MosaicTask] {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      try MosaicTaskRecord
        .order(by: \.createdAt)
        .fetchAll(db)
        .map(\.mosaicTask)
    }
  }

  public static func load(id: UUID) async throws -> MosaicTask? {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      try MosaicTaskRecord.find(id).fetchOne(db)?.mosaicTask
    }
  }

  public static func sessionOwner(taskID: UUID) async throws -> CanvasNode? {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      guard let task = try MosaicTaskRecord.find(taskID).fetchOne(db) else { return nil }
      return try Tile.find(task.sessionTileID).fetchOne(db)?.canvasNode
    }
  }

  public static func reviewContext(taskID: UUID) async throws -> (roomID: UUID, owner: CanvasNode, nodes: [CanvasNode]) {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      guard let task = try MosaicTaskRecord.find(taskID).fetchOne(db),
        let owner = try Tile.find(task.sessionTileID).fetchOne(db)
      else { throw TaskSessionError.missingOwner }
      let nodes = try Tile.where { $0.roomID.eq(owner.roomID) }.order(by: \.zIndex).fetchAll(db).map(\.canvasNode)
      return (owner.roomID, owner.canvasNode, nodes)
    }
  }

  public static func insertReview(_ review: CanvasNode, task: MosaicTask, expectedOwner: CanvasNode) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try await database.write { db in
      guard review.kind == .web, review.taskReview?.taskID == task.id,
        let storedTask = try MosaicTaskRecord.find(task.id).fetchOne(db),
        storedTask.sessionTileID == expectedOwner.id.rawValue,
        let owner = try Tile.find(storedTask.sessionTileID).fetchOne(db),
        owner.canvasNode.agentConfiguration == expectedOwner.agentConfiguration,
        review.workspaceID == owner.canvasNode.workspaceID
      else { throw TaskSessionError.sessionUnavailable }
      guard try Tile.find(review.id.rawValue).fetchOne(db) == nil else { return }
      let count = try Tile.where { $0.roomID.eq(owner.roomID) }.fetchAll(db).count
      try Tile.insert {
        Tile.from(node: review, roomID: owner.roomID, zIndex: count, createdAt: now, updatedAt: now)
      }.execute(db)
    }
  }

  public static func insertExplanation(_ page: CanvasNode, task: MosaicTask, expectedOwner: CanvasNode) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try await database.write { db in
      guard page.kind == .web, page.taskReview == nil, WebAddress(page.content) != nil,
        let storedTask = try MosaicTaskRecord.find(task.id).fetchOne(db),
        storedTask.sessionTileID == expectedOwner.id.rawValue,
        let owner = try Tile.find(storedTask.sessionTileID).fetchOne(db),
        owner.canvasNode.agentConfiguration == expectedOwner.agentConfiguration,
        page.workspaceID == owner.canvasNode.workspaceID
      else { throw TaskSessionError.sessionUnavailable }
      guard try Tile.find(page.id.rawValue).fetchOne(db) == nil else { return }
      let count = try Tile.where { $0.roomID.eq(owner.roomID) }.fetchAll(db).count
      try Tile.insert {
        Tile.from(node: page, roomID: owner.roomID, zIndex: count, createdAt: now, updatedAt: now)
      }.execute(db)
    }
  }

  public static func isReview(_ id: CanvasNodeID, taskID: UUID) async throws -> Bool {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      try Tile.find(id.rawValue).fetchOne(db)?.canvasNode.taskReview?.taskID == taskID
    }
  }

  @discardableResult
  public static func removeCompletedReview(_ completion: TaskReviewCompletion) async throws -> Bool {
    @Dependency(\.defaultDatabase) var database
    return try await database.write { db in
      guard let task = try MosaicTaskRecord.find(completion.taskID).fetchOne(db),
        task.sessionTileID == completion.ownerTileID.rawValue
      else { throw TaskSessionError.sessionUnavailable }
      guard let review = try Tile.find(completion.reviewTileID.rawValue).fetchOne(db) else { return false }
      guard review.canvasNode.taskReview?.taskID == completion.taskID else {
        throw TaskSessionError.sessionUnavailable
      }
      try Tile.find(completion.reviewTileID.rawValue).delete().execute(db)
      return true
    }
  }

  public static func create(
    _ task: MosaicTask, expectedConfiguration: AgentTileConfiguration? = nil
  ) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try await database.write { db in
      guard try MosaicTaskRecord.find(task.id).fetchOne(db) == nil else {
        throw TaskPersistenceError.duplicateTask(task.id)
      }
      guard let source = try Tile.find(task.sourceTileID.rawValue).fetchOne(db),
        source.kind == .terminal || source.kind == .agent
      else { throw TaskPersistenceError.invalidSource(task.sourceTileID) }

      guard var owner = try Tile.find(task.sessionTileID.rawValue).fetchOne(db) else {
        throw TaskSessionError.missingOwner
      }
      var configuration = try TaskSessionBinding.configuration(for: owner.canvasNode)
      if let expectedConfiguration {
        guard configuration.tool == expectedConfiguration.tool,
          configuration.sessionID == expectedConfiguration.sessionID,
          configuration.workingDirectory == expectedConfiguration.workingDirectory,
          configuration.sessionFile == expectedConfiguration.sessionFile
        else { throw TaskSessionError.sessionUnavailable }
      }
      guard try MosaicTaskRecord
        .where({ $0.sessionTileID.eq(task.sessionTileID.rawValue) })
        .fetchOne(db) == nil
      else { throw TaskSessionError.ownerAlreadyBound }

      configuration.requiresExplicitResume = true
      if owner.canvasNode.profile != nil { configuration.profile = nil }
      owner.content = configuration.contentValue
      owner.updatedAt = now
      try Tile.upsert { owner }.execute(db)
      try MosaicTaskRecord.insert { MosaicTaskRecord(task: task) }.execute(db)
    }
  }

  public static func createPi(
    _ task: MosaicTask, roomID: UUID, owner: CanvasNode
  ) async throws {
    try await createOwned(task, roomID: roomID, owner: owner, tool: .pi)
  }

  /// A fresh Grok owner already has the id Mosaic chose with `grok -s`; its
  /// session file is recorded when the bridge confirms the launch.
  public static func createGrok(
    _ task: MosaicTask, roomID: UUID, owner: CanvasNode
  ) async throws {
    try await createOwned(task, roomID: roomID, owner: owner, tool: .grok)
  }

  /// A fresh Codex owner has no session id yet; it is adopted from Codex's own
  /// first tool call by `bindCodexSession`.
  public static func createCodex(
    _ task: MosaicTask, roomID: UUID, owner: CanvasNode
  ) async throws {
    try await createOwned(task, roomID: roomID, owner: owner, tool: .codex)
  }

  /// A fresh Claude owner already has the id Mosaic chose with `--session-id`;
  /// its transcript path is recorded when the bridge confirms the launch.
  public static func createClaude(
    _ task: MosaicTask, roomID: UUID, owner: CanvasNode
  ) async throws {
    try await createOwned(task, roomID: roomID, owner: owner, tool: .claude)
  }

  /// A fresh Kiro owner has no session id yet; it is adopted from Kiro's own
  /// session lock when the bridge's first bind succeeds.
  public static func createKiro(
    _ task: MosaicTask, roomID: UUID, owner: CanvasNode
  ) async throws {
    try await createOwned(task, roomID: roomID, owner: owner, tool: .kiro)
  }

  /// A fresh generic-CLI owner carries the id Mosaic minted and the command the
  /// user named; no session file exists for it.
  public static func createGeneric(
    _ task: MosaicTask, roomID: UUID, owner: CanvasNode
  ) async throws {
    try await createOwned(task, roomID: roomID, owner: owner, tool: .generic)
  }

  private static func createOwned(
    _ task: MosaicTask, roomID: UUID, owner: CanvasNode, tool: AgentTool
  ) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try await database.write { db in
      guard try MosaicTaskRecord.find(task.id).fetchOne(db) == nil else {
        throw TaskPersistenceError.duplicateTask(task.id)
      }
      if task.sourceTileID == task.sessionTileID {
        guard try Room.find(roomID).fetchOne(db) != nil else {
          throw TaskPersistenceError.invalidSource(task.sourceTileID)
        }
      } else {
        guard let source = try Tile.find(task.sourceTileID.rawValue).fetchOne(db),
          source.roomID == roomID, source.kind == .terminal || source.kind == .agent
        else { throw TaskPersistenceError.invalidSource(task.sourceTileID) }
      }
      let configuration: AgentTileConfiguration
      if tool.taskCapability?.idSource == .adoptedFromFirstToolCall {
        guard let fresh = owner.agentConfiguration, fresh.sessionID == nil else {
          throw TaskSessionError.sessionUnavailable
        }
        configuration = fresh
      } else {
        configuration = try TaskSessionBinding.configuration(for: owner)
      }
      guard owner.id == task.sessionTileID, configuration.tool == tool,
        configuration.requiresExplicitResume == true, configuration.sessionFile == nil
      else { throw TaskSessionError.sessionUnavailable }
      if let existing = try Tile.find(owner.id.rawValue).fetchOne(db) {
        guard existing.roomID == roomID, existing.canvasNode.agentConfiguration == configuration else {
          throw TaskSessionError.sessionUnavailable
        }
      } else {
        if let workspaceID = owner.workspaceID {
          guard let workspace = try Workspace.find(workspaceID).fetchOne(db), workspace.roomID == roomID else {
            throw TaskSessionError.sessionUnavailable
          }
        }
        let count = try Tile.where { $0.roomID.eq(roomID) }.fetchAll(db).count
        try Tile.insert {
          Tile.from(node: owner, roomID: roomID, zIndex: count, createdAt: now, updatedAt: now)
        }.execute(db)
      }
      guard try MosaicTaskRecord.where({ $0.sessionTileID.eq(owner.id.rawValue) }).fetchOne(db) == nil else {
        throw TaskSessionError.ownerAlreadyBound
      }
      try MosaicTaskRecord.insert { MosaicTaskRecord(task: task) }.execute(db)
    }
  }

  /// Puts a pre-Task conversation back on its owner after a failed creation.
  /// A newer Task on the same owner wins; this never steals its binding.
  public static func restoreOwner(_ ownerID: CanvasNodeID, originalOwner: CanvasNode) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try await database.write { db in
      let replacement = try MosaicTaskRecord.where {
        $0.sessionTileID.eq(ownerID.rawValue)
      }.fetchOne(db)
      guard replacement == nil, var owner = try Tile.find(ownerID.rawValue).fetchOne(db) else {
        return
      }
      owner.content = originalOwner.content
      owner.profileRaw = encodedProfile(originalOwner.profile)
      owner.updatedAt = now
      try Tile.upsert { owner }.execute(db)
    }
  }

  /// Removes a Task whose creation completed after its request was cancelled
  /// or left the room. A fresh owner disappears with it; an existing owner
  /// gets its pre-Task conversation back. Never touches a newer Task on the
  /// same owner.
  public static func cancelCreation(
    taskID: UUID, ownerID: CanvasNodeID, originalOwner: CanvasNode?
  ) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try await database.write { db in
      guard let task = try MosaicTaskRecord.find(taskID).fetchOne(db) else { return }
      guard task.sessionTileID == ownerID.rawValue else {
        throw TaskSessionError.sessionUnavailable
      }
      let replacement = try MosaicTaskRecord.where {
        $0.sessionTileID.eq(ownerID.rawValue) && $0.id.neq(taskID)
      }.fetchOne(db)
      if replacement == nil {
        if let originalOwner {
          if var owner = try Tile.find(ownerID.rawValue).fetchOne(db) {
            owner.content = originalOwner.content
            owner.profileRaw = encodedProfile(originalOwner.profile)
            owner.updatedAt = now
            try Tile.upsert { owner }.execute(db)
          }
        } else {
          try Tile.find(ownerID.rawValue).delete().execute(db)
        }
      }
      try MosaicTaskRecord.find(taskID).delete().execute(db)
    }
  }

  public static func confirmSession(
    taskID: UUID, sessionID: UUID, sessionFile: String, workingDirectory: String
  ) async throws -> AgentTileConfiguration {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard let task = try MosaicTaskRecord.find(taskID).fetchOne(db),
        var owner = try Tile.find(task.sessionTileID).fetchOne(db),
        var configuration = owner.canvasNode.agentConfiguration,
        configuration.tool == .pi, configuration.sessionID == sessionID,
        configuration.workingDirectory == workingDirectory,
        configuration.sessionFile == nil || configuration.sessionFile == sessionFile
      else { throw TaskSessionError.sessionUnavailable }
      configuration.sessionFile = sessionFile
      configuration.requiresExplicitResume = true
      owner.content = configuration.contentValue
      owner.updatedAt = now
      try Tile.upsert { owner }.execute(db)
      return configuration
    }
  }

  /// Records the id and rollout file Codex reported. A second, different id is refused.
  public static func bindCodexSession(
    taskID: UUID, sessionID: UUID, sessionFile: String, workingDirectory: String
  ) async throws -> AgentTileConfiguration {
    try await bindBridgeSession(
      tool: .codex, taskID: taskID, sessionID: sessionID, sessionFile: sessionFile, workingDirectory: workingDirectory)
  }

  /// Records the session file a blocking-MCP bridge confirmed for `tool`.
  public static func bindBridgeSession(
    tool: AgentTool, taskID: UUID, sessionID: UUID, sessionFile: String, workingDirectory: String
  ) async throws -> AgentTileConfiguration {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard let task = try MosaicTaskRecord.find(taskID).fetchOne(db),
        var owner = try Tile.find(task.sessionTileID).fetchOne(db),
        var configuration = owner.canvasNode.agentConfiguration,
        configuration.tool == tool,
        configuration.sessionID == nil || configuration.sessionID == sessionID,
        configuration.sessionFile == nil || configuration.sessionFile == sessionFile,
        configuration.workingDirectory == workingDirectory
      else { throw TaskSessionError.sessionUnavailable }
      configuration.sessionID = sessionID
      configuration.sessionFile = sessionFile
      configuration.requiresExplicitResume = true
      owner.content = configuration.contentValue
      owner.updatedAt = now
      try Tile.upsert { owner }.execute(db)
      return configuration
    }
  }

  private static func encodedProfile(_ profile: AgentProfile?) -> String? {
    profile.map { String(decoding: try! JSONEncoder().encode($0), as: UTF8.self) }
  }
}
