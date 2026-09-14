import AppKit
import ComposableArchitecture
import CustomDump
import DependenciesTestSupport
import MosaicCore
import MosaicPersistence
import Testing
@testable import MosaicFeatures

@MainActor
@Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct TileProfileTests {
  @Test(arguments: CanvasNodeKind.allCases)
  func profileAssignmentPersistsWithoutChangingContentAndSupportsUndo(kind: CanvasNodeKind) async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let session = UUID()
    let content = kind == .agent
      ? AgentTileConfiguration(tool: .claude, sessionID: session).contentValue
      : "Existing contents must survive"
    let original = CanvasNode(kind: kind, title: "Existing title",
      frame: CanvasRect(x: 1, y: 2, width: 400, height: 220), content: content)
    var state = AppFeature.State()
    state.roomID = room.roomID
    state.canvas.nodes = [original]
    let store = Store(initialState: state) { AppFeature() }
    let profile = AgentProfile(name: "Research", faceStyle: .satellite, color: .teal)
    store.send(.tileProfileRequested(original.id))
    #expect(store.isModalSheetPresented)
    await store.send(.tileProfileSubmitted(profile)).finish()
    let assigned = try #require(store.canvas.nodes[id: original.id])
    expectNoDifference(assigned.content, original.content)
    expectNoDifference(assigned.title, original.title)
    expectNoDifference(assigned.profile, profile)
    #expect(!store.isModalSheetPresented)
    if kind == .agent { expectNoDifference(assigned.agentSessionID, session) }
    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(reloaded.nodes.first, assigned)
    await store.send(.undoRequested).finish()
    expectNoDifference(store.canvas.nodes[id: original.id], original)
    await store.send(.redoRequested).finish()
    expectNoDifference(store.canvas.nodes[id: original.id], assigned)
    store.send(.tileProfileRequested(original.id))
    await store.send(.tileProfileSubmitted(nil)).finish()
    #expect(store.canvas.nodes[id: original.id]?.effectiveProfile == nil)
    expectNoDifference(store.canvas.nodes[id: original.id]?.content, original.content)
  }

  @Test func everyTileSettingsMenuOffersProfiles() {
    for kind in CanvasNodeKind.allCases {
      let entries = CanvasWorkspaceViewController.tileSettingsEntries(kind: kind,
        currentDigit: nil, usedDigits: [])
      #expect(entries.contains {
        if case let .item(item) = $0 { return item.id == CanvasWorkspaceViewController.profileTileItemID }
        return false
      })
    }
  }

  @Test func legacyProfileCanBeReplacedAndRemovedWithoutChangingSession() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let session = UUID()
    let node = CanvasNode(kind: .agent, title: "Builder", frame: .zero,
      content: AgentTileConfiguration(tool: .claude, sessionID: session,
        profile: AgentProfile.examples[0]).contentValue)
    var state = AppFeature.State()
    state.roomID = room.roomID
    state.canvas.nodes = [node]
    let store = Store(initialState: state) { AppFeature() }
    store.send(.tileProfileRequested(node.id))
    await store.send(.tileProfileSubmitted(AgentProfile.examples[1])).finish()
    let edited = try #require(store.canvas.nodes[id: node.id])
    expectNoDifference(edited.agentSessionID, session)
    expectNoDifference(edited.agentConfiguration?.profile, AgentProfile.examples[1])
    #expect(AgentTileConfiguration.parse(content: edited.content)?.profile == nil)
    store.send(.tileProfileRequested(node.id))
    await store.send(.tileProfileSubmitted(nil)).finish()
    #expect(store.canvas.nodes[id: node.id]?.effectiveProfile == nil)
    expectNoDifference(store.canvas.nodes[id: node.id]?.agentSessionID, session)
    // A late discovery result cannot resurrect the snapshot removed above.
    await store.send(.canvas(.bindHostedAgent(node.id,
      AgentTileConfiguration(tool: .claude, sessionID: session, profile: AgentProfile.examples[0])))).finish()
    #expect(store.canvas.nodes[id: node.id]?.effectiveProfile == nil)
  }
}
