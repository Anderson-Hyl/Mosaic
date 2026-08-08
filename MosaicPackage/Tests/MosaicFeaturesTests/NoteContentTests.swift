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
struct NoteContentTests {
  private let noteID = CanvasNodeID(rawValue: UUID(2))

  private func readyStore(clock: TestClock<Duration>) async -> TestStoreOf<AppFeature> {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.continuousClock = clock
    }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    return store
  }

  @Test
  func editingANoteSurvivesReload() async throws {
    let clock = TestClock()
    let store = await readyStore(clock: clock)

    await store.send(.canvas(.nodeContentChanged(noteID, "Hello"))) {
      $0.canvas.nodes[id: self.noteID]?.content = "Hello"
    }

    // Nothing is written until the debounce elapses.
    var reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.first { $0.id == noteID }?.content != "Hello")

    await clock.advance(by: AppFeature.contentPersistDebounce)
    await store.receive(\.persistContentDebounced)
    await store.finish()

    reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.first { $0.id == noteID }?.content == "Hello")
  }

  @Test
  func burstOfTypingCollapsesIntoOneWrite() async throws {
    let clock = TestClock()
    let store = await readyStore(clock: clock)

    let seeded = try await RoomStore.loadOrCreateActiveRoom()
      .nodes.first { $0.id == noteID }?.content

    for keystroke in ["H", "He", "Hel", "Hell", "Hello"] {
      await store.send(.canvas(.nodeContentChanged(noteID, keystroke)))
      await clock.advance(by: .milliseconds(50))
    }

    // Each keystroke cancelled the previous debounce, so nothing has been
    // written yet — the stored body is still the seeded one.
    var reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.first { $0.id == noteID }?.content == seeded)

    await clock.advance(by: AppFeature.contentPersistDebounce)
    await store.receive(\.persistContentDebounced)
    await store.finish()

    reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.first { $0.id == noteID }?.content == "Hello")
  }

  @Test
  func identicalContentIsNotRepublished() async {
    let store = TestStore(
      initialState: CanvasFeature.State(
        nodes: [
          CanvasNode(
            id: noteID,
            kind: .note,
            title: "Note",
            frame: CanvasRect(x: 0, y: 0, width: 240, height: 160),
            content: "Same"
          )
        ]
      )
    ) {
      CanvasFeature()
    }

    // No state mutation expected: re-sending the same text must be a no-op so
    // idle re-renders can't trigger writes.
    await store.send(.nodeContentChanged(noteID, "Same"))
  }

  @Test
  func focusingANoteSelectsItAndUnfocusClears() async {
    let store = TestStore(
      initialState: CanvasFeature.State(
        nodes: [
          CanvasNode(
            id: noteID,
            kind: .note,
            title: "Note",
            frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
          )
        ]
      )
    ) {
      CanvasFeature()
    }

    await store.send(.focusNode(noteID)) {
      $0.focusedNodeID = self.noteID
      $0.selection = [self.noteID]
    }

    await store.send(.focusNode(nil)) {
      $0.focusedNodeID = nil
    }
  }
}
