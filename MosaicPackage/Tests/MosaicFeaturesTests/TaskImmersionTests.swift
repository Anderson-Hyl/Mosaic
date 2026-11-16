import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite(.dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
@MainActor
struct TaskImmersionTests {
  private func session() -> CanvasNode {
    CanvasNode(
      kind: .agent, title: "Pi", frame: CanvasRect(x: 40, y: 80, width: 480, height: 360),
      content: AgentTileConfiguration(tool: .pi, sessionID: UUID(),
        workingDirectory: "/tmp/project", requiresExplicitResume: true).contentValue
    )
  }

  private func review(taskID: UUID) -> CanvasNode {
    CanvasNode(kind: .web, title: "Review", frame: CanvasRect(x: 548, y: 80, width: 880, height: 620),
      taskReview: TaskReviewBinding(taskID: taskID))
  }

  private func completion(task: MosaicTask, review: CanvasNode) -> TaskReviewCompletion {
    let handoff = TaskReviewHandoff(taskID: task.id, reviewID: UUID(), sessionID: UUID(),
      sessionFile: "/tmp/session.jsonl", workingDirectory: "/tmp/project", receiptEntryID: "receipt")
    return TaskReviewCompletion(ownerTileID: task.sessionTileID, reviewTileID: review.id,
      receipt: TaskReviewReceipt(handoff: handoff, decision: .changesRequested,
        path: "/tmp/project/TASK_PLAN.md", sha256: "test", reviewedText: "Plan", feedback: "Keep context"))
  }

  @Test func entersOnlyAnExistingTaskAndRestoresTheVisibleOriginWithoutEditingGeometry() {
    let owner = session()
    let other = CanvasNode(kind: .note, title: "Elsewhere", frame: CanvasRect(x: -400, y: 0, width: 320, height: 240))
    let task = MosaicTask(title: "Route synchronization", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let visible = CanvasViewport(center: CanvasPoint(x: 88, y: 99), zoom: 0.73)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, other], selection: [other.id], focusedNodeID: other.id),
      roomID: UUID(), tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: other.id, viewport: visible))
    #expect(store.canvas.taskImmersion == nil)
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: visible))
    #expect(store.canvas.taskImmersion?.taskID == task.id)
    #expect(store.canvas.focusedNodeID == owner.id)
    #expect(store.canvas.nodes.elements == [owner, other])
    #expect(store.canvas.maximizedNodeID == nil)
    #expect(store.canvas.maximizedRegionID == nil)
    #expect(store.undoStack.isEmpty)
    store.send(.canvas(.taskImmersionExited))
    #expect(store.canvas.taskImmersion == nil)
    #expect(store.canvas.viewport == visible)
    #expect(store.canvas.selection == [other.id])
    #expect(store.canvas.focusedNodeID == other.id)
    #expect(store.canvas.nodes.elements == [owner, other])
  }

  @Test func reviewArrivalAndSwitchingKeepTaskIdentityAndDoNotNavigateOnArrival() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = session()
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let store = Store(initialState: AppFeature.State(phase: .ready, canvas: CanvasFeature.State(nodes: [owner]),
      roomID: room.roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    let identity = store.canvas.taskImmersion
    let reviewID = CanvasNodeID()
    await store.send(.taskReviewReceived(id: reviewID, taskID: task.id)).finish()
    #expect(store.canvas.taskImmersion == identity)
    #expect(store.canvas.focusedNodeID == owner.id)
    store.send(.canvas(.taskImmersionSurfaceRequested(reviewID)))
    #expect(store.canvas.taskImmersion?.reviewTileID == reviewID)
    #expect(store.canvas.focusedNodeID == reviewID)
    store.send(.canvas(.taskImmersionSurfaceRequested(nil)))
    #expect(store.canvas.taskImmersion?.taskID == task.id)
    #expect(store.canvas.taskImmersion?.reviewTileID == nil)
    #expect(store.canvas.nodes[id: reviewID] != nil)
    #expect(store.canvas.focusedNodeID == owner.id)
  }

  @Test func deliveryClosesOnlyTheExactReviewAndCannotResurrectItThroughUndo() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = session()
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let first = review(taskID: task.id)
    var newer = review(taskID: task.id)
    newer.frame.origin.y += 700
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, first, newer]), roomID: room.roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    store.send(.canvas(.taskImmersionSurfaceRequested(newer.id)))
    await store.send(.taskReviewDelivered(completion(task: task, review: first))).finish()
    #expect(store.canvas.nodes[id: first.id] == nil)
    #expect(store.canvas.nodes[id: newer.id] != nil)
    #expect(store.canvas.taskImmersion?.reviewTileID == newer.id)
    #expect(store.canvas.focusedNodeID == newer.id)
    var state = store.withState { $0 }
    state.restore(CanvasMemento(nodes: [owner, first, newer], workspaces: []))
    #expect(state.canvas.nodes[id: first.id] == nil)
    #expect(state.canvas.nodes[id: newer.id] != nil)
    #expect(store.undoStack.isEmpty)
    await store.send(.taskReviewDelivered(completion(task: task, review: newer))).finish()
    #expect(store.canvas.taskImmersion?.taskID == task.id)
    #expect(store.canvas.taskImmersion?.reviewTileID == nil)
    #expect(store.canvas.focusedNodeID == owner.id)
    #expect(store.canvas.taskImmersion?.receipt?.contains("Sent to this session") == true)
  }

  @Test func deliveryAfterExitDoesNotReenterOrChangeTheUsersFocus() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = session()
    let other = CanvasNode(kind: .note, title: "Notes", frame: .zero)
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let pending = review(taskID: task.id)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, other, pending], selection: [other.id], focusedNodeID: other.id),
      roomID: room.roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    store.send(.canvas(.taskImmersionSurfaceRequested(pending.id)))
    store.send(.canvas(.taskImmersionExited))
    await store.send(.taskReviewDelivered(completion(task: task, review: pending))).finish()
    #expect(store.canvas.taskImmersion == nil)
    #expect(store.canvas.focusedNodeID == other.id)
    #expect(store.canvas.selection == [other.id])
    #expect(store.canvas.nodes[id: pending.id] == nil)
  }

  @Test func committedExternalFocusLeavesTaskWithoutReturningToTheOriginCamera() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = session()
    let other = CanvasNode(kind: .note, title: "Notes", frame: CanvasRect(x: 2000, y: 400, width: 320, height: 240))
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, other], viewSize: CanvasSize(width: 1000, height: 700)),
      roomID: room.roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    await store.send(.canvas(.focusTile(other.id, fit: true))).finish()
    #expect(store.canvas.taskImmersion == nil)
    #expect(store.canvas.maximizedNodeID == nil)
    #expect(store.canvas.focusedNodeID == other.id)
    #expect(store.canvas.viewport.center == other.frame.center)
  }

  @Test func overviewAndMRUPreviewCancelKeepTheReviewSurface() async throws {
    let owner = session()
    let other = CanvasNode(kind: .note, title: "Notes", frame: CanvasRect(x: -600, y: 0, width: 300, height: 240))
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let pending = review(taskID: task.id)
    let roomID = UUID()
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, other, pending]), roomID: roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    store.send(.canvas(.taskImmersionSurfaceRequested(pending.id)))
    store.send(.mru(.record(other.id)))
    store.send(.mru(.record(pending.id)))
    store.send(.mru(.walkStart(viewport: .default)))
    store.send(.mru(.walkCancel))
    #expect(store.canvas.taskImmersion?.reviewTileID == pending.id)
    store.send(.overview(.enter(viewport: .default)))
    #expect(store.canvas.isOverviewing)
    #expect(!store.canvas.isPresentingTask)
    store.send(.overview(.exitRestore))
    #expect(store.canvas.taskImmersion?.reviewTileID == pending.id)
    #expect(store.canvas.focusedNodeID == pending.id)
  }

  @Test func jumpMaximizeOnTheTaskOwnerReturnsToSessionWithoutLeavingTask() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = session()
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let pending = review(taskID: task.id)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, pending]), roomID: room.roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    store.send(.canvas(.taskImmersionSurfaceRequested(pending.id)))
    await store.send(.jumpPalette(.pick(.tile(owner.id, fullscreen: true)))).finish()
    #expect(store.canvas.taskImmersion?.taskID == task.id)
    #expect(store.canvas.taskImmersion?.reviewTileID == nil)
    #expect(store.canvas.focusedNodeID == owner.id)
    #expect(store.canvas.maximizedNodeID == nil)
  }

  @Test func deliveryDuringMRUPreviewCancelDoesNotRestoreAClosedReview() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = session()
    let other = CanvasNode(kind: .note, title: "Notes", frame: .zero)
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let pending = review(taskID: task.id)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, other, pending]), roomID: room.roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    store.send(.canvas(.taskImmersionSurfaceRequested(pending.id)))
    store.send(.mru(.record(other.id)))
    store.send(.mru(.record(owner.id)))
    store.send(.mru(.record(pending.id)))
    store.send(.mru(.walkStart(viewport: .default)))
    await store.send(.taskReviewDelivered(completion(task: task, review: pending))).finish()
    store.send(.mru(.walkCancel))
    #expect(store.canvas.nodes[id: pending.id] == nil)
    #expect(store.canvas.taskImmersion?.reviewTileID == nil)
    #expect(store.canvas.focusedNodeID == owner.id)
    #expect(store.canvas.selection == [owner.id])
  }

  @Test func explicitAgentPresentationUsesTheRequestedExternalTileRatherThanRestoringTheTaskOrigin() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = session()
    let other = CanvasNode(kind: .note, title: "Notes", frame: CanvasRect(x: 2000, y: 400, width: 300, height: 240))
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, other]), roomID: room.roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    await store.send(.agent(.present(.tile(owner.id)))).finish()
    #expect(store.canvas.taskImmersion?.taskID == task.id)
    await store.send(.agent(.present(.tile(other.id)))).finish()
    #expect(store.canvas.taskImmersion == nil)
    #expect(store.canvas.maximizedNodeID == other.id)
    #expect(store.canvas.focusedNodeID == other.id)
  }

  @Test func acknowledgementDuringJumpDefersSessionKeyboardUntilNavigationCloses() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = session()
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let pending = review(taskID: task.id)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [owner, pending]), roomID: room.roomID, tasks: [task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: owner.id, viewport: .default))
    store.send(.canvas(.taskImmersionSurfaceRequested(pending.id)))
    store.send(.jumpPalette(.opened))
    #expect(store.canvas.sceneSnapshot.suspendsTaskInputFocus)
    await store.send(.taskReviewDelivered(completion(task: task, review: pending))).finish()
    #expect(store.canvas.taskImmersion?.reviewTileID == nil)
    #expect(store.isJumpPalettePresented)
    #expect(store.canvas.sceneSnapshot.suspendsTaskInputFocus)
    store.send(.jumpPalette(.dismissed))
    #expect(!store.canvas.sceneSnapshot.suspendsTaskInputFocus)
    #expect(store.canvas.focusedNodeID == owner.id)
  }
}
