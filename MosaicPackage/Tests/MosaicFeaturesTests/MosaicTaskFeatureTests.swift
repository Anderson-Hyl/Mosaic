import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCore
import MosaicMCP
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite(.dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
@MainActor
struct MosaicTaskFeatureTests {
  private func owner(id: CanvasNodeID = CanvasNodeID()) -> CanvasNode {
    CanvasNode(
      id: id, kind: .agent, title: "Session", frame: CanvasRect(x: 0, y: 0, width: 400, height: 300),
      content: AgentTileConfiguration(tool: .codex, sessionID: UUID()).contentValue
    )
  }

  @Test
  func newPiTaskUsesItsOwnOwnerAndDoesNotChangeTheSourceOrViewport() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let source = owner()
    try await RoomStore.persistCanvas(roomID: snapshot.roomID, viewport: .default,
      backgroundStyle: .grid, nodes: [source])
    let viewport = CanvasViewport(center: CanvasPoint(x: 40, y: 50), zoom: 0.7)
    let store = Store(initialState: AppFeature.State(
      phase: .ready,
      canvas: CanvasFeature.State(nodes: [source], viewport: viewport, selection: [source.id], focusedNodeID: source.id),
      roomID: snapshot.roomID
    )) { AppFeature() }
    store.send(.taskStartRequested(source.id))
    await store.send(.taskPiSubmitted(title: "Test", goal: "Plan only", workingDirectory: NSHomeDirectory())).finish()
    let task = try #require(store.tasks.first)
    #expect(task.sourceTileID == source.id)
    #expect(task.sessionTileID != source.id)
    let piOwner = try #require(store.canvas.nodes[id: task.sessionTileID])
    #expect(piOwner.agentTool == .pi)
    #expect(piOwner.agentConfiguration?.requiresExplicitResume == true)
    #expect(piOwner.agentConfiguration?.sessionFile == nil)
    #expect(piOwner.agentConfiguration?.sessionID != piOwner.id.rawValue)
    #expect(store.taskLaunchRequested == task.id)
    #expect(store.canvas.nodes[id: source.id] == source)
    #expect(store.canvas.viewport == viewport)
    #expect(store.canvas.selection == [source.id])
    #expect(store.canvas.focusedNodeID == source.id)
    #expect(store.undoStack.isEmpty)
  }

  @Test
  func newCodexTaskCreatesAnUnboundOwnerAndNeverAdoptsASession() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let source = owner()
    try await RoomStore.persistCanvas(roomID: snapshot.roomID, viewport: .default,
      backgroundStyle: .grid, nodes: [source])
    let store = Store(initialState: AppFeature.State(
      phase: .ready,
      canvas: CanvasFeature.State(nodes: [source], viewport: .default, selection: [source.id], focusedNodeID: source.id),
      roomID: snapshot.roomID
    )) { AppFeature() }
    store.send(.taskStartRequested(source.id))
    await store.send(.taskCodexSubmitted(title: "Test", goal: "Plan only", workingDirectory: NSHomeDirectory())).finish()
    let task = try #require(store.tasks.first)
    let codexOwner = try #require(store.canvas.nodes[id: task.sessionTileID])
    #expect(codexOwner.agentTool == .codex)
    #expect(codexOwner.agentConfiguration?.sessionID == nil)
    #expect(codexOwner.agentConfiguration?.sessionFile == nil)
    #expect(codexOwner.agentConfiguration?.requiresExplicitResume == true)
    #expect(codexOwner.agentConfiguration?.workingDirectory == NSHomeDirectory())
    #expect(store.taskLaunchRequested == task.id)
    #expect(store.canvas.nodes[id: source.id] == source)
    // Persisted unbound too, so a restart cannot invent an id.
    let persisted = try #require(try await TaskStore.sessionOwner(taskID: task.id))
    #expect(persisted.agentConfiguration?.sessionID == nil)
    #expect(persisted.agentConfiguration?.requiresExplicitResume == true)
    // The id arrives only through an exact confirmation of this owner.
    var bound = try #require(codexOwner.agentConfiguration)
    let id = UUID()
    bound.sessionID = id
    bound.sessionFile = "/tmp/rollout-2026-11-15T20-25-07-" + id.uuidString.lowercased() + ".jsonl"
    store.send(.taskSessionConfirmed(ownerID: codexOwner.id, configuration: bound))
    #expect(store.canvas.nodes[id: codexOwner.id]?.agentConfiguration?.sessionID == id)
    var other = bound
    other.sessionID = UUID()
    store.send(.taskSessionConfirmed(ownerID: codexOwner.id, configuration: other))
    #expect(store.canvas.nodes[id: codexOwner.id]?.agentConfiguration?.sessionID == id)
  }

  @Test
  func canvasTaskStartCanBeCancelledWithoutCreatingAnything() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let viewport = CanvasViewport(center: CanvasPoint(x: 40, y: 50), zoom: 0.7)
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [], viewport: viewport), roomID: snapshot.roomID
    )) { AppFeature() }
    store.send(.taskStartAtPointRequested(CanvasPoint(x: 120, y: 80), viewport: viewport))
    #expect(store.taskStart?.sourceTileID == nil)
    #expect(store.taskStart != nil)
    #expect(store.canvas.nodes.isEmpty)
    store.send(.taskStartCancelled)
    #expect(store.taskStart == nil)
    #expect(store.canvas.nodes.isEmpty)
    #expect(store.canvas.viewport == viewport)
    #expect(store.canvas.taskImmersion == nil)
    #expect(try await TaskStore.list().isEmpty)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.isEmpty)
  }

  @Test
  func canvasTaskCreatesOneOwnerAndEntersTaskAfterPersistence() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let note = CanvasNode(kind: .note, title: "Keep", frame: CanvasRect(x: 0, y: 0, width: 240, height: 160))
    try await RoomStore.persistCanvas(roomID: snapshot.roomID, viewport: .default,
      backgroundStyle: .grid, nodes: [note])
    let viewport = CanvasViewport(center: CanvasPoint(x: 40, y: 50), zoom: 0.7)
    let point = CanvasPoint(x: 1500, y: 700)
    let store = Store(initialState: AppFeature.State(
      phase: .ready,
      canvas: CanvasFeature.State(nodes: [note], viewport: viewport, selection: [note.id], focusedNodeID: note.id),
      roomID: snapshot.roomID
    )) { AppFeature() }
    store.send(.taskStartAtPointRequested(point, viewport: viewport))
    await store.send(.taskPiSubmitted(title: "Learn", goal: "Understand effects", workingDirectory: NSHomeDirectory())).finish()
    let task = try #require(store.tasks.first)
    let session = try #require(store.canvas.nodes[id: task.sessionTileID])
    #expect(task.sourceTileID == session.id)
    #expect(store.canvas.nodes.count == 2)
    #expect(session.frame.center == point)
    #expect(session.workspaceID == nil)
    #expect(session.agentTool == .pi)
    #expect(store.canvas.nodes[id: note.id] == note)
    #expect(store.taskLaunchRequested == task.id)
    let immersion = try #require(store.canvas.taskImmersion)
    #expect(immersion.taskID == task.id)
    #expect(immersion.originViewport == viewport)
    #expect(immersion.originSelection == [note.id])
    #expect(immersion.originFocusedNodeID == note.id)
    let storedTasks = try await TaskStore.list()
    #expect(storedTasks == [task])
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.count == 2)
    #expect(loaded.nodes.first { $0.id == session.id }?.agentConfiguration == session.agentConfiguration)
    await store.send(.canvas(.taskImmersionExited)).finish()
    #expect(store.canvas.viewport == viewport)
    #expect(store.canvas.selection == [note.id])
    #expect(store.canvas.focusedNodeID == note.id)
  }

  @Test
  func canvasTaskCompletionAfterCancelOrRoomChangeLeavesNoTask() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let session = owner()
    let configuration = try #require(session.agentConfiguration)
    let task = MosaicTask(title: "Learn", goal: "Read", sourceTileID: session.id, sessionTileID: session.id)
    let viewport = CanvasViewport(center: CanvasPoint(x: 70, y: 90), zoom: 0.6)
    let target = TaskStartTarget.canvas(id: UUID(), placement: .zero, viewport: .default)
    let replacement = TaskStartTarget.canvas(id: UUID(), placement: .zero, viewport: .default)
    let replacementRequest = UUID()
    let staleRequests: [(roomID: UUID, nodes: [CanvasNode], request: TaskStartTarget?, requestID: UUID?)] = [
      (snapshot.roomID, [session], nil, nil),
      (snapshot.roomID, [session], replacement, replacementRequest),
      (UUID(), [], nil, nil),
    ]
    for stale in staleRequests {
      let requestID = UUID()
      var state = AppFeature.State(
        phase: .ready, canvas: CanvasFeature.State(nodes: IdentifiedArray(uniqueElements: stale.nodes), viewport: viewport),
        roomID: stale.roomID, taskStart: stale.request
      )
      state.taskStartRequestID = stale.requestID
      state.pendingTaskOwner = session.id
      state.newTaskSessionOwner = session.id
      state.pendingTaskStart = target
      state.pendingTaskRoomID = snapshot.roomID
      state.pendingTaskRequestID = requestID
      let store = Store(initialState: state) { AppFeature() }
      await store.send(.taskCreated(task, configuration)).finish()
      #expect(store.canvas.taskImmersion == nil)
      #expect(store.canvas.viewport == viewport)
      #expect(store.canvas.selection.isEmpty)
      #expect(store.taskLaunchRequested == nil)
      #expect(store.tasks.isEmpty)
      #expect(store.pendingTaskOwner == nil)
      #expect(store.newTaskSessionOwner == nil)
      #expect(store.taskStart == (stale.requestID == nil ? nil : stale.request))
    }
  }

  @Test
  func failedCanvasTaskCleansOnlyItsOwnerAfterCancellation() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let session = owner()
    let configuration = try #require(session.agentConfiguration)
    let old = TaskStartTarget.canvas(id: UUID(), placement: .zero, viewport: .default)
    let replacement = TaskStartTarget.canvas(id: UUID(), placement: .zero, viewport: .default)
    var state = AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [session]),
      roomID: snapshot.roomID, taskStart: replacement
    )
    state.taskStartRequestID = UUID()
    state.pendingTaskOwner = session.id
    state.newTaskSessionOwner = session.id
    state.pendingTaskStart = old
    state.pendingTaskRoomID = snapshot.roomID
    state.pendingTaskRequestID = UUID()
    let store = Store(initialState: state) { AppFeature() }
    await store.send(.taskFailed("Not saved", ownerID: session.id, configuration: configuration)).finish()
    #expect(store.canvas.nodes.isEmpty)
    #expect(store.taskStart == replacement)
    #expect(store.taskError == nil)
    #expect(store.canvas.taskImmersion == nil)
    #expect(store.taskLaunchRequested == nil)
    #expect(try await TaskStore.list().isEmpty)
  }

  @Test
  func cancellingPiTaskCreationRemovesTheTaskAndOwner() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let viewport = CanvasViewport(center: CanvasPoint(x: 40, y: 50), zoom: 0.7)
    let requestID = UUID()
    let ownerID = CanvasNodeID()
    let configuration = AgentTileConfiguration(
      tool: .pi, sessionID: UUID(), workingDirectory: NSHomeDirectory(), requiresExplicitResume: true
    )
    let owner = CanvasNode(
      id: ownerID, kind: .agent, title: "Pi · Learn",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300), content: configuration.contentValue
    )
    let task = MosaicTask(title: "Learn", goal: "Read", sourceTileID: ownerID, sessionTileID: ownerID)
    try await TaskStore.createPi(task, roomID: snapshot.roomID, owner: owner)
    let target = TaskStartTarget.canvas(id: requestID, placement: .zero, viewport: viewport)
    var state = AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [owner], viewport: viewport),
      roomID: snapshot.roomID, taskStart: target
    )
    state.taskStartRequestID = requestID
    state.pendingTaskOwner = ownerID
    state.pendingTaskStart = target
    state.pendingTaskRoomID = snapshot.roomID
    state.pendingTaskRequestID = requestID
    state.newTaskSessionOwner = ownerID
    let store = Store(initialState: state) { AppFeature() }
    store.send(.taskStartCancelled)
    #expect(store.canvas.nodes.isEmpty)
    #expect(store.taskStart == nil)
    await store.send(.taskCreated(task, configuration)).finish()
    #expect(store.tasks.isEmpty)
    #expect(store.pendingTaskOwner == nil)
    #expect(store.newTaskSessionOwner == nil)
    #expect(try await TaskStore.list().isEmpty)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.isEmpty)
  }

  @Test
  func cancellingExistingOwnerBindingRestoresTheConversation() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let configuration = AgentTileConfiguration(
      tool: .pi, sessionID: UUID(), workingDirectory: NSHomeDirectory()
    )
    let original = CanvasNode(
      id: CanvasNodeID(), kind: .agent, title: "Session",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300), content: configuration.contentValue
    )
    try await RoomStore.persistCanvas(
      roomID: snapshot.roomID, viewport: .default, backgroundStyle: .grid,
      nodes: [original]
    )
    let task = MosaicTask(
      title: "Learn", goal: "Read", sourceTileID: original.id, sessionTileID: original.id
    )
    try await TaskStore.create(task, expectedConfiguration: configuration)
    var lockedConfiguration = configuration
    lockedConfiguration.requiresExplicitResume = true
    var locked = original
    locked.content = lockedConfiguration.contentValue
    let requestID = UUID()
    let target = TaskStartTarget(sourceTileID: original.id)
    var state = AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [locked]), roomID: snapshot.roomID,
      taskStart: target
    )
    state.taskStartRequestID = requestID
    state.pendingTaskOwner = original.id
    state.pendingTaskStart = target
    state.pendingTaskRoomID = snapshot.roomID
    state.pendingTaskRequestID = requestID
    state.pendingTaskOriginalOwner = original
    let store = Store(initialState: state) { AppFeature() }
    store.send(.taskStartCancelled)
    #expect(store.canvas.nodes[id: original.id] == original)
    await store.send(.taskCreated(task, lockedConfiguration)).finish()
    #expect(store.tasks.isEmpty)
    #expect(store.pendingTaskOwner == nil)
    #expect(try await TaskStore.list().isEmpty)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.first { $0.id == original.id } == original)
  }

  @Test
  func cancelledPiTaskCreationInAnotherRoomCleansTheOriginalRoom() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let requestID = UUID()
    let ownerID = CanvasNodeID()
    let configuration = AgentTileConfiguration(
      tool: .pi, sessionID: UUID(), workingDirectory: NSHomeDirectory(), requiresExplicitResume: true
    )
    let owner = CanvasNode(
      id: ownerID, kind: .agent, title: "Pi · Learn",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300), content: configuration.contentValue
    )
    let task = MosaicTask(title: "Learn", goal: "Read", sourceTileID: ownerID, sessionTileID: ownerID)
    try await TaskStore.createPi(task, roomID: snapshot.roomID, owner: owner)
    let target = TaskStartTarget.canvas(id: requestID, placement: .zero, viewport: .default)
    var state = AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(), roomID: UUID()
    )
    state.pendingTaskOwner = ownerID
    state.newTaskSessionOwner = ownerID
    state.pendingTaskStart = target
    state.pendingTaskRoomID = snapshot.roomID
    state.pendingTaskRequestID = requestID
    let store = Store(initialState: state) { AppFeature() }
    await store.send(.taskCreated(task, configuration)).finish()
    #expect(store.tasks.isEmpty)
    #expect(store.pendingTaskOwner == nil)
    #expect(store.newTaskSessionOwner == nil)
    #expect(try await TaskStore.list().isEmpty)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.isEmpty)
  }

  @Test
  func failedExistingOwnerBindingRestoresTheConversation() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let configuration = AgentTileConfiguration(
      tool: .pi, sessionID: UUID(), workingDirectory: NSHomeDirectory()
    )
    let original = CanvasNode(
      id: CanvasNodeID(), kind: .agent, title: "Session",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300), content: configuration.contentValue
    )
    var lockedConfiguration = configuration
    lockedConfiguration.requiresExplicitResume = true
    var locked = original
    locked.content = lockedConfiguration.contentValue
    let requestID = UUID()
    let target = TaskStartTarget(sourceTileID: original.id)
    var state = AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [locked]), roomID: snapshot.roomID,
      taskStart: target
    )
    state.taskStartRequestID = requestID
    state.pendingTaskOwner = original.id
    state.pendingTaskStart = target
    state.pendingTaskRoomID = snapshot.roomID
    state.pendingTaskRequestID = requestID
    state.pendingTaskOriginalOwner = original
    let store = Store(initialState: state) { AppFeature() }
    await store.send(.taskFailed("Not saved", ownerID: original.id, configuration: configuration)).finish()
    #expect(store.canvas.nodes[id: original.id] == original)
    #expect(store.taskStart == target)
    #expect(store.taskError == "Not saved")
    #expect(store.pendingTaskOwner == nil)
    #expect(try await TaskStore.list().isEmpty)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.first { $0.id == original.id } == original)
  }

  @Test
  func failedExistingOwnerBindingInAnotherRoomRestoresTheOriginalRoom() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let configuration = AgentTileConfiguration(
      tool: .pi, sessionID: UUID(), workingDirectory: NSHomeDirectory()
    )
    let original = CanvasNode(
      id: CanvasNodeID(), kind: .agent, title: "Session",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300), content: configuration.contentValue
    )
    try await RoomStore.persistCanvas(
      roomID: snapshot.roomID, viewport: .default, backgroundStyle: .grid, nodes: [original]
    )
    var lockedConfiguration = configuration
    lockedConfiguration.requiresExplicitResume = true
    var locked = original
    locked.content = lockedConfiguration.contentValue
    try await RoomStore.persistCanvas(
      roomID: snapshot.roomID, viewport: .default, backgroundStyle: .grid, nodes: [locked]
    )
    let target = TaskStartTarget(sourceTileID: original.id)
    var state = AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(), roomID: UUID()
    )
    state.pendingTaskOwner = original.id
    state.pendingTaskStart = target
    state.pendingTaskRoomID = snapshot.roomID
    state.pendingTaskRequestID = UUID()
    state.pendingTaskOriginalOwner = original
    let store = Store(initialState: state) { AppFeature() }
    await store.send(.taskFailed("Not saved", ownerID: original.id, configuration: configuration)).finish()
    #expect(try await TaskStore.list().isEmpty)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.first { $0.id == original.id } == original)
  }

  @Test
  func reviewArrivalPreservesCameraSelectionAndMembership() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let workspaceID = UUID()
    var session = owner()
    session.workspaceID = workspaceID
    let task = MosaicTask(title: "Fix", goal: "Keep context", sourceTileID: session.id, sessionTileID: session.id)
    let viewport = CanvasViewport(center: CanvasPoint(x: 55, y: 88), zoom: 0.6)
    let workspace = CanvasWorkspace(id: workspaceID, name: "Project")
    let store = Store(initialState: AppFeature.State(
      phase: .ready,
      canvas: CanvasFeature.State(
        nodes: IdentifiedArray(uniqueElements: [session]), workspaceDomains: [workspace],
        viewport: viewport, selection: [session.id], focusedNodeID: session.id
      ), roomID: snapshot.roomID, tasks: [task]
    )) { AppFeature() }
    let id = CanvasNodeID()
    await store.send(.taskReviewReceived(id: id, taskID: task.id)).finish()
    let review = try #require(store.canvas.nodes[id: id])
    #expect(review.kind == .web)
    #expect(review.taskReview?.taskID == task.id)
    #expect(review.workspaceID == workspaceID)
    #expect(review.content.isEmpty)
    #expect(!review.frame.intersects(session.frame))
    #expect(store.canvas.viewport == viewport)
    #expect(store.canvas.selection == [session.id])
    #expect(store.canvas.focusedNodeID == session.id)
    #expect(store.undoStack.isEmpty)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.first { $0.id == id }?.taskReview == review.taskReview)
  }

  @Test
  func explanationOpensAnOrdinaryWebTileBesideTheSession() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let workspaceID = UUID()
    var session = owner()
    session.workspaceID = workspaceID
    let task = MosaicTask(title: "Fix", goal: "Keep context", sourceTileID: session.id, sessionTileID: session.id)
    let viewport = CanvasViewport(center: CanvasPoint(x: 55, y: 88), zoom: 0.6)
    let workspace = CanvasWorkspace(id: workspaceID, name: "Project")
    let store = Store(initialState: AppFeature.State(
      phase: .ready,
      canvas: CanvasFeature.State(
        nodes: IdentifiedArray(uniqueElements: [session]), workspaceDomains: [workspace],
        viewport: viewport, selection: [session.id], focusedNodeID: session.id
      ), roomID: snapshot.roomID, tasks: [task]
    )) { AppFeature() }
    let id = CanvasNodeID()
    let url = "http://127.0.0.1:9/charts/00000000-0000-0000-0000-000000000001"
    await store.send(.explanationOpened(id: id, taskID: task.id, url: url, title: "Explain · Wake")).finish()
    let page = try #require(store.canvas.nodes[id: id])
    #expect(page.kind == .web)
    #expect(page.taskReview == nil)
    #expect(page.content == url)
    #expect(page.title == "Explain · Wake")
    #expect(page.workspaceID == workspaceID)
    #expect(!page.frame.intersects(session.frame))
    #expect(store.canvas.viewport == viewport)
    #expect(store.canvas.selection == [session.id])
    #expect(store.canvas.focusedNodeID == session.id)
    #expect(store.undoStack.isEmpty)
    #expect(store.taskError == nil)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(loaded.nodes.first { $0.id == id }?.content == url)
    #expect(loaded.nodes.first { $0.id == id }?.taskReview == nil)
  }

  @Test
  func missingOwnerDoesNotOpenExplanation() async throws {
    let session = owner()
    let source = CanvasNode(kind: .terminal, title: "Entry", frame: session.frame)
    let task = MosaicTask(title: "Fix", goal: "Keep context", sourceTileID: source.id, sessionTileID: session.id)
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [source]), roomID: UUID(), tasks: [task]
    )) { AppFeature() }
    let id = CanvasNodeID()
    await store.send(.explanationOpened(
      id: id, taskID: task.id, url: "http://127.0.0.1:9/charts/abc", title: "Explain · Wake"
    )).finish()
    #expect(store.canvas.nodes[id: id] == nil)
    #expect(store.tasks == [task])
    #expect(store.taskError != nil)
  }

  @Test
  func explanationRejectsAFileURL() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let session = owner()
    let task = MosaicTask(title: "Fix", goal: "Keep context", sourceTileID: session.id, sessionTileID: session.id)
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [session]), roomID: snapshot.roomID, tasks: [task]
    )) { AppFeature() }
    let id = CanvasNodeID()
    await store.send(.explanationOpened(
      id: id, taskID: task.id, url: "file:///tmp/chart.html", title: "Explain · Wake"
    )).finish()
    #expect(store.canvas.nodes[id: id] == nil)
    #expect(store.taskError != nil)
  }

  @Test
  func insertExplanationPersistsIntoABackgroundRoom() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    var session = owner()
    var configuration = try #require(session.agentConfiguration)
    configuration.tool = .pi
    configuration.requiresExplicitResume = true
    configuration.sessionFile = nil
    session.content = configuration.contentValue
    let task = MosaicTask(title: "Fix", goal: "Keep context", sourceTileID: session.id, sessionTileID: session.id)
    try await TaskStore.createPi(task, roomID: snapshot.roomID, owner: session)
    let context = try await TaskStore.reviewContext(taskID: task.id)
    let frame = try #require(TaskReviewPlacement.frame(
      nextTo: context.owner.frame, avoiding: context.nodes.map(\.frame)
    ))
    let id = CanvasNodeID()
    let url = "http://127.0.0.1:9/charts/00000000-0000-0000-0000-000000000002"
    let page = CanvasNode(
      id: id, kind: .web, title: "Explain · Wake", frame: frame,
      content: url, workspaceID: context.owner.workspaceID
    )
    try await TaskStore.insertExplanation(page, task: task, expectedOwner: context.owner)
    let loaded = try await RoomStore.loadOrCreateActiveRoom()
    let saved = try #require(loaded.nodes.first { $0.id == id })
    #expect(saved.kind == .web)
    #expect(saved.content == url)
    #expect(saved.taskReview == nil)
  }

  @Test
  func missingOwnerDoesNotCreateOrRetargetReview() async throws {
    let session = owner()
    let source = CanvasNode(kind: .terminal, title: "Entry", frame: session.frame)
    let task = MosaicTask(title: "Fix", goal: "Keep context", sourceTileID: source.id, sessionTileID: session.id)
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [source]), roomID: UUID(), tasks: [task]
    )) { AppFeature() }
    let id = CanvasNodeID()
    await store.send(.taskReviewReceived(id: id, taskID: task.id)).finish()
    #expect(store.canvas.nodes[id: id] == nil)
    #expect(store.tasks == [task])
    #expect(store.taskError != nil)
  }

  @Test
  func reviewRejectsDurableHomepageEdits() async throws {
    let review = CanvasNode(kind: .web, title: "Review", frame: .zero,
      taskReview: TaskReviewBinding(taskID: UUID()))
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [review]), roomID: UUID()
    )) { AppFeature() }
    let address = try #require(WebAddress("http://localhost:55888/?secret=ephemeral"))
    await store.send(.webAddressSubmitted(nodeID: review.id, address: address)).finish()
    #expect(store.canvas.nodes[id: review.id]?.content.isEmpty == true)
    #expect(store.undoStack.isEmpty)
    let tools = MosaicAgentServer(store: store).makeTools()
    let tool = try #require(tools.first { $0.name == "mosaic_set_web_address" })
    await #expect(throws: (any Error).self) {
      _ = try await tool.handler(.object([
        "tile_id": .string(review.id.rawValue.uuidString),
        "url": .string(address.contentValue),
      ]))
    }
    #expect(store.canvas.nodes[id: review.id]?.content.isEmpty == true)
  }

  @Test
  func reviewCloneIsAnUnboundOrdinaryWebTile() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let review = CanvasNode(kind: .web, title: "Review", frame: CanvasRect(x: 0, y: 0, width: 880, height: 620), taskReview: TaskReviewBinding(taskID: UUID()))
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [review]), roomID: snapshot.roomID
    )) { AppFeature() }
    await store.send(.canvas(.cloneTile(review.id, edge: .right))).finish()
    let clone = try #require(store.canvas.nodes.last)
    #expect(clone.id != review.id)
    #expect(clone.taskReview == nil)
    #expect(clone.content.isEmpty)
  }

  @Test
  func routingPinsConversationAndRequiresANewLaunchForAnotherURL() throws {
    let session = owner()
    let task = MosaicTask(title: "Fix", goal: "Keep context", sourceTileID: session.id, sessionTileID: session.id)
    let router = TaskReviewRouter()
    router.enable(endpoint: "/tmp/test-mosaic.sock", browser: "/test/browser")
    let launch = try router.prepare(task: task, owner: session)
    let capability = try #require(launch.environment[TaskReviewRoute.capabilityEnvironment])
    let url = try #require(PlannotatorReviewURL("http://localhost:5678/?a=1&a=2#review"))
    let resolved = try router.resolve(id: launch.id, capability: capability, task: task, owner: session, url: url)
    #expect(resolved.isNew)
    let id = CanvasNodeID()
    router.commit(id: launch.id, tileID: id, url: url)
    #expect(try router.resolve(id: launch.id, capability: capability, task: task, owner: session, url: url).tileID == id)
    let other = try #require(PlannotatorReviewURL("http://localhost:5679/"))
    #expect(throws: TaskReviewRouter.RouteError.self) {
      try router.resolve(id: launch.id, capability: capability, task: task, owner: session, url: other)
    }
    var replaced = session
    replaced.content = AgentTileConfiguration(tool: .codex, sessionID: UUID()).contentValue
    #expect(throws: TaskReviewRouter.RouteError.self) {
      try router.resolve(id: launch.id, capability: capability, task: task, owner: replaced, url: url)
    }
    router.disable()
    #expect(router.taskID(for: launch.id, capability: capability) == nil)
  }

  @Test
  func taskSubmissionPinsTheSelectedSessionBeforeDiscoveryCanReplaceIt() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    // A Codex owner now needs a validated rollout; Pi pins by id alone.
    var session = owner()
    session.content = AgentTileConfiguration(tool: .pi, sessionID: UUID()).contentValue
    let selected = try #require(session.agentConfiguration)
    try await RoomStore.persistCanvas(roomID: snapshot.roomID, viewport: .default,
      backgroundStyle: .grid, nodes: [session])
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [session]), roomID: snapshot.roomID
    )) { AppFeature() }
    store.send(.taskStartRequested(session.id))
    let submission = store.send(.taskSubmitted(title: "Fix", goal: "Keep C1", sessionTileID: session.id))
    store.send(.canvas(.bindHostedAgent(session.id, AgentTileConfiguration(tool: .codex, sessionID: UUID()))))
    await submission.finish()
    #expect(store.canvas.nodes[id: session.id]?.agentConfiguration?.sessionID == selected.sessionID)
    #expect(store.canvas.nodes[id: session.id]?.agentConfiguration?.requiresExplicitResume == true)
    #expect(store.tasks.count == 1)
    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.first { $0.id == session.id }?.agentConfiguration?.sessionID == selected.sessionID)
  }

  @Test
  func taskSubmissionRejectsAConversationChangedSinceTheSheetOpened() async {
    let session = owner()
    let displayed = AgentTileConfiguration(tool: .codex, sessionID: UUID())
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [session]), roomID: UUID()
    )) { AppFeature() }
    store.send(.taskStartRequested(session.id))
    await store.send(.taskSubmitted(
      title: "Fix", goal: "Keep the displayed session", sessionTileID: session.id,
      displayedConfiguration: displayed
    )).finish()
    #expect(store.tasks.isEmpty)
    #expect(store.taskError != nil)
    #expect(store.canvas.nodes[id: session.id]?.agentConfiguration?.requiresExplicitResume == nil)
  }

  @Test
  func undoCannotRetargetAnExistingTaskOwner() {
    let session = owner()
    let task = MosaicTask(title: "Fix", goal: "Keep context", sourceTileID: session.id, sessionTileID: session.id)
    var strictSession = session
    var config = session.agentConfiguration!
    config.requiresExplicitResume = true
    strictSession.content = config.contentValue
    var state = AppFeature.State(canvas: CanvasFeature.State(nodes: [strictSession]), tasks: [task])
    var staleSession = session
    staleSession.kind = .terminal
    staleSession.content = ""
    state.restore(CanvasMemento(nodes: [staleSession], workspaces: []))
    #expect(state.canvas.nodes[id: session.id]?.kind == .agent)
    #expect(state.canvas.nodes[id: session.id]?.agentConfiguration?.sessionID == config.sessionID)
    #expect(state.canvas.nodes[id: session.id]?.agentConfiguration?.requiresExplicitResume == true)
  }

  @Test
  func placementSkipsExistingTilesWithoutMovingThem() throws {
    let source = CanvasRect(x: 0, y: 0, width: 400, height: 300)
    let blocked = CanvasRect(x: 428, y: 0, width: 880, height: 620)
    let frame = try #require(TaskReviewPlacement.frame(nextTo: source, avoiding: [source, blocked]))
    #expect(!frame.intersects(source.expanded(by: TaskReviewPlacement.gap)))
    #expect(!frame.intersects(blocked.expanded(by: TaskReviewPlacement.gap)))
  }
}
