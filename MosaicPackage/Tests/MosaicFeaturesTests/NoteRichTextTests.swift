import AppKit
import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// Formatting is kept beside a note's plain body rather than instead of it, so
/// what these pin is that the plain text stays authoritative no matter what the
/// formatting does.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct NoteRichTextTests {
  private let noteID = CanvasNodeID(rawValue: UUID(2))

  private func bold(_ text: String) -> Data {
    let attributed = NSMutableAttributedString(string: text)
    attributed.addAttribute(
      .font,
      value: NSFont.boldSystemFont(ofSize: 12),
      range: NSRange(location: 0, length: (text as NSString).length)
    )
    return attributed.rtf(
      from: NSRange(location: 0, length: attributed.length),
      documentAttributes: [:]
    )!
  }

  private func store(content: String = "") -> TestStoreOf<CanvasFeature> {
    TestStore(
      initialState: CanvasFeature.State(
        nodes: [
          CanvasNode(
            id: noteID,
            kind: .note,
            title: "Note",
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
  func formattingIsKeptBesideTheBodyNotInsteadOfIt() async {
    let store = store()
    let rtf = bold("Both are here.")

    await store.send(.nodeContentChanged(noteID, "Both are here.", rtf)) {
      $0.nodes[id: self.noteID]?.content = "Both are here."
      $0.nodes[id: self.noteID]?.richContent = rtf
      $0.nodes[id: self.noteID]?.title = "Both are here."
    }
  }

  /// Styling the same words is still a change worth saving, even though the
  /// text — and therefore the title — has not moved.
  @Test
  func restylingWithoutRetypingStillCounts() async {
    let store = store(content: "Both are here.")
    let rtf = bold("Both are here.")

    await store.send(.nodeContentChanged(noteID, "Both are here.", rtf)) {
      $0.nodes[id: self.noteID]?.richContent = rtf
      $0.nodes[id: self.noteID]?.title = "Both are here."
    }
  }

  @Test
  func identicalTextAndFormattingIsStillANoOp() async {
    let rtf = bold("Same")
    let store = TestStore(
      initialState: CanvasFeature.State(
        nodes: [
          CanvasNode(
            id: noteID,
            kind: .note,
            title: "Same",
            frame: CanvasRect(x: 0, y: 0, width: 240, height: 160),
            content: "Same",
            richContent: rtf
          )
        ]
      )
    ) {
      CanvasFeature()
    }

    await store.send(.nodeContentChanged(noteID, "Same", rtf))
  }

  /// The title comes from the words, never from the markup around them — the
  /// whole reason the plain body is kept.
  @Test
  func aTitleComesFromTheTextNotTheMarkup() async {
    let store = store()
    let rtf = bold("Drop an image and it becomes a tile.")

    await store.send(.nodeContentChanged(noteID, "Drop an image and it becomes a tile.", rtf)) {
      $0.nodes[id: self.noteID]?.content = "Drop an image and it becomes a tile."
      $0.nodes[id: self.noteID]?.richContent = rtf
      $0.nodes[id: self.noteID]?.title = "Drop an image and it becomes a tile."
    }
    // RTF's own header would have made the title something like "{\\rtf1".
    #expect(store.state.nodes[id: noteID]?.title.hasPrefix("{") == false)
  }

  @Test
  func formattingSurvivesAReload() async throws {
    let clock = TestClock()
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.continuousClock = clock
    }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)

    let rtf = bold("Formatted")
    await store.send(.canvas(.nodeContentChanged(noteID, "Formatted", rtf)))
    await clock.advance(by: AppFeature.contentPersistDebounce)
    await store.receive(\.persistContentDebounced)
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    let note = reloaded.nodes.first { $0.id == noteID }
    #expect(note?.content == "Formatted")
    let stored = try #require(note?.richContent)
    let restored = try #require(NSAttributedString(rtf: stored, documentAttributes: nil))
    #expect(restored.string == "Formatted")
    let font = restored.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    #expect(font?.fontDescriptor.symbolicTraits.contains(.bold) == true)
  }

  /// A note written by a build that had no formatting is simply one with none,
  /// not a broken one.
  @Test
  func aNoteWithoutFormattingReloadsAsPlainText() async throws {
    let clock = TestClock()
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.continuousClock = clock
    }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)

    await store.send(.canvas(.nodeContentChanged(noteID, "Just words", nil)))
    await clock.advance(by: AppFeature.contentPersistDebounce)
    await store.receive(\.persistContentDebounced)
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    let note = reloaded.nodes.first { $0.id == noteID }
    #expect(note?.content == "Just words")
    #expect(note?.richContent == nil)
  }
}
