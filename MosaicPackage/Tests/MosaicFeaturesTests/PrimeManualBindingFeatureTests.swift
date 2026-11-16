import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicComponents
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
struct PrimeManualBindingFeatureTests {
  private struct Fixture {
    var id: UUID
    var file: String
    var directory: String
  }

  private func makeFixture() throws -> Fixture {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("prime-manual-feature-" + UUID().uuidString)
    let project = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    let id = UUID()
    let file = root.appendingPathComponent(id.uuidString.lowercased() + ".jsonl")
    let header = #"{"type":"session","version":3,"id":"\#(id.uuidString.lowercased())","cwd":"\#(project.path)"}"# + "\n"
    try Data(header.utf8).write(to: file)
    return Fixture(id: id, file: file.path, directory: project.path)
  }

  private func listed(_ fixture: Fixture, message: String? = "Fix the build") -> PrimeSessionDiscovery.ListedSession {
    .init(
      sessionID: fixture.id, sessionFile: fixture.file, workingDirectory: fixture.directory,
      workerPid: 4242, attachedClients: 0, firstMessage: message)
  }

  private func tile(_ configuration: AgentTileConfiguration) -> CanvasNode {
    CanvasNode(
      id: CanvasNodeID(), kind: .agent, title: "Prime",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300), content: configuration.contentValue)
  }

  private func store(nodes: [CanvasNode], tasks: [MosaicTask] = [], roomID: UUID = UUID()) -> StoreOf<AppFeature> {
    var state = AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: IdentifiedArray(uniqueElements: nodes)),
      roomID: roomID)
    state.tasks = tasks
    return Store(initialState: state) { AppFeature() }
  }

  @Test
  func bindingIsAnUndoableEditAndClearingReturnsToUnbound() async throws {
    let picked = try makeFixture()
    let unbound = tile(AgentTileConfiguration(tool: .prime))
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let store = store(nodes: [unbound], roomID: snapshot.roomID)

    await store.send(.primeSessionBindRequested(unbound.id, listed(picked))).finish()
    let bound = try #require(store.state.canvas.nodes[id: unbound.id]?.agentConfiguration)
    #expect(bound.tool == .prime)
    #expect(bound.sessionID == picked.id)
    #expect(bound.sessionFile == picked.file)
    #expect(bound.workingDirectory == picked.directory)

    await store.send(.undoRequested).finish()
    #expect(store.state.canvas.nodes[id: unbound.id]?.agentConfiguration?.sessionID == nil)
    await store.send(.redoRequested).finish()
    #expect(store.state.canvas.nodes[id: unbound.id]?.agentConfiguration?.sessionID == picked.id)

    await store.send(.primeSessionCleared(unbound.id)).finish()
    let cleared = try #require(store.state.canvas.nodes[id: unbound.id]?.agentConfiguration)
    #expect(cleared.tool == .prime)
    #expect(cleared.sessionID == nil)
    #expect(cleared.sessionFile == nil)
    await store.send(.undoRequested).finish()
    #expect(store.state.canvas.nodes[id: unbound.id]?.agentConfiguration?.sessionID == picked.id)
  }

  @Test
  func theReducerRefusesWhatTheCanvasAlreadyHolds() async throws {
    let picked = try makeFixture()
    let unbound = tile(AgentTileConfiguration(tool: .prime))
    let holder = tile(AgentTileConfiguration(
      tool: .prime, sessionID: picked.id, workingDirectory: picked.directory, sessionFile: picked.file))
    let owned = store(nodes: [unbound, holder])
    let before = owned.state.canvas.nodes
    await owned.send(.primeSessionBindRequested(unbound.id, listed(picked))).finish()
    #expect(owned.state.canvas.nodes == before)
    #expect(owned.state.undoStack.isEmpty)

    let task = MosaicTask(title: "T", goal: "G", sourceTileID: holder.id, sessionTileID: holder.id)
    let tasked = store(nodes: [unbound, holder], tasks: [task])
    await tasked.send(.primeSessionBindRequested(unbound.id, listed(picked))).finish()
    #expect(tasked.state.canvas.nodes[id: unbound.id]?.agentConfiguration?.sessionID == nil)
    // A Task owner's conversation cannot be cleared by hand.
    await tasked.send(.primeSessionCleared(holder.id)).finish()
    #expect(tasked.state.canvas.nodes[id: holder.id]?.agentConfiguration?.sessionID == picked.id)
  }

  @Test
  func menuOffersBindOnlyForUnboundPrimeTilesAndUnbindOnlyForBoundOnes() throws {
    let picked = try makeFixture()
    let unbound = tile(AgentTileConfiguration(tool: .prime))
    let bound = tile(AgentTileConfiguration(
      tool: .prime, sessionID: picked.id, workingDirectory: picked.directory, sessionFile: picked.file))
    let pi = tile(AgentTileConfiguration(tool: .pi))
    func ids(_ node: CanvasNode, owners: Set<CanvasNodeID> = []) -> [String] {
      CanvasWorkspaceViewController.tileSettingsEntries(
        kind: node.kind, currentDigit: nil, usedDigits: [],
        canBindPrimeSession: PrimeManualBinding.isBindable(node, taskOwners: owners),
        canClearPrimeSession: PrimeManualBinding.isClearable(node, taskOwners: owners)
      ).compactMap { entry in
        if case let .item(item) = entry { return item.id }
        return nil
      }
    }
    #expect(ids(unbound).contains(CanvasWorkspaceViewController.primeBindItemID))
    #expect(!ids(unbound).contains(CanvasWorkspaceViewController.primeClearItemID))
    #expect(!ids(bound).contains(CanvasWorkspaceViewController.primeBindItemID))
    #expect(ids(bound).contains(CanvasWorkspaceViewController.primeClearItemID))
    #expect(!ids(bound, owners: [bound.id]).contains(CanvasWorkspaceViewController.primeClearItemID))
    #expect(!ids(pi).contains(CanvasWorkspaceViewController.primeBindItemID))
  }

  @Test
  func pickerRowsShowMessageFolderAndUUIDAndDisableHeldSessions() throws {
    let free = try makeFixture()
    let held = try makeFixture()
    let unbound = tile(AgentTileConfiguration(tool: .prime))
    let holder = tile(AgentTileConfiguration(
      tool: .prime, sessionID: held.id, workingDirectory: held.directory, sessionFile: held.file))
    let entries = CanvasWorkspaceViewController.primeSessionPickerEntries(
      sessions: [listed(free), listed(held, message: nil)], tileID: unbound.id,
      nodes: [unbound, holder], taskOwners: [])
    let items = entries.compactMap { entry -> MosaicContextMenuItem? in
      if case let .item(item) = entry { return item }
      return nil
    }
    #expect(items.count == 2)
    let freeRow = try #require(items.first { $0.id.hasSuffix(free.id.uuidString.lowercased()) })
    #expect(freeRow.isEnabled)
    #expect(freeRow.title.contains("Fix the build"))
    #expect(freeRow.title.contains("project"))
    #expect(freeRow.title.contains(String(free.id.uuidString.lowercased().prefix(8))))
    #expect(freeRow.accessibilityHelp?.contains(free.directory) == true)
    let heldRow = try #require(items.first { $0.id.hasSuffix(held.id.uuidString.lowercased()) })
    #expect(!heldRow.isEnabled)
  }
}
