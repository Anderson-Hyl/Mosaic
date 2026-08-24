import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct PathFocusTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  @Test
  func pointingAtAFileIsNotAnEdit() async throws {
    let store = try await readyStore()
    let source = try #require(store.state.canvas.nodes.first?.id)
    let path = (store.state.roomDirectory ?? "/tmp") + "/Readme.md"
    await store.send(.pathFocusSet(path: path, source: source))
    #expect(store.state.pathFocus?.path.hasSuffix("Readme.md") == true)
    #expect(store.state.pathFocus?.sourceTileID == source)
    #expect(store.state.undoStack.isEmpty)
    await store.finish()
  }

  @Test
  func switchingRoomsClearsThePath() async throws {
    let store = try await readyStore()
    let source = try #require(store.state.canvas.nodes.first?.id)
    await store.send(.pathFocusSet(path: "/tmp/a.swift", source: source))
    #expect(store.state.pathFocus != nil)

    await store.send(.createRoomTapped)
    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Elsewhere", source: .folder(path: "/tmp")))
    )
    await store.receive(\.outlineLoaded)
    let other = try #require(store.state.outline.last?.id)
    await store.send(.workspaceSelected(roomID: other, workspaceID: nil, source: .sidebar))
    await store.receive(\.workspaceActivated)
    #expect(store.state.pathFocus == nil)
    await store.finish()
  }
}
