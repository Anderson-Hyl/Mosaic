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

  private func readyStore(clock: TestClock<Duration>) async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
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
    let store = try await readyStore(clock: clock)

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
    let store = try await readyStore(clock: clock)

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

  private func canvasStore(
    kind: CanvasNodeKind,
    title: String,
    content: String = ""
  ) -> TestStoreOf<CanvasFeature> {
    TestStore(
      initialState: CanvasFeature.State(
        nodes: [
          CanvasNode(
            id: noteID,
            kind: kind,
            title: title,
            frame: CanvasRect(x: 0, y: 0, width: 240, height: 160),
            content: content
          )
        ]
      )
    ) {
      CanvasFeature()
    }
  }

  @Test
  func aNoteKeepsItsTitleWhenTheBodyChanges() async {
    let store = canvasStore(kind: .note, title: "Standup")

    await store.send(.nodeContentChanged(noteID, "Drop an image.\nAnd it becomes a tile.")) {
      $0.nodes[id: self.noteID]?.content = "Drop an image.\nAnd it becomes a tile."
    }
    #expect(store.state.nodes[id: noteID]?.title == "Standup")
  }

  @Test
  func aTextTileTakesItsTitleFromItsFirstLine() async {
    let store = canvasStore(kind: .text, title: "Text")

    await store.send(.nodeContentChanged(noteID, "Review queue\nmore")) {
      $0.nodes[id: self.noteID]?.content = "Review queue\nmore"
      $0.nodes[id: self.noteID]?.title = "Review queue"
      $0.nodes[id: self.noteID]?.frame.size = TextTileMetrics.fittedSize(
        for: "Review queue\nmore",
        width: 240
      )
    }
  }

  @Test
  func aStickyTakesItsTitleFromItsFirstLine() async {
    let store = canvasStore(kind: .sticky, title: "Sticky")

    await store.send(.nodeContentChanged(noteID, "Buy milk.\nAnd bread.")) {
      $0.nodes[id: self.noteID]?.content = "Buy milk.\nAnd bread."
      $0.nodes[id: self.noteID]?.title = "Buy milk."
    }
  }

  @Test
  func aLongStickyFirstLineIsCutRatherThanLetToRunOn() async {
    let store = canvasStore(kind: .sticky, title: "Sticky")
    let line = "Position is part of your content, and that is the whole argument here."

    await store.send(.nodeContentChanged(noteID, line)) {
      $0.nodes[id: self.noteID]?.content = line
      $0.nodes[id: self.noteID]?.title = "Position is part of your content, and that…"
    }
  }

  @Test
  func emptyingAStickyGivesItsNameBack() async {
    let store = canvasStore(kind: .sticky, title: "Was typed", content: "Was typed")

    await store.send(.nodeContentChanged(noteID, "   \n")) {
      $0.nodes[id: self.noteID]?.content = "   \n"
      $0.nodes[id: self.noteID]?.title = "Sticky"
    }
  }

  @Test
  func onlyNotesAreNamedByTheirContent() async {
    let store = canvasStore(kind: .terminal, title: "Terminal")

    await store.send(.nodeContentChanged(noteID, "zsh")) {
      $0.nodes[id: self.noteID]?.content = "zsh"
    }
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
