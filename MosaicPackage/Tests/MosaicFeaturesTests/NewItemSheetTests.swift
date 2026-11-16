import AppKit
import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicComponents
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
struct NewItemSheetTests {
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
  func newItemEntriesMatchTheCreateMenuOnOpenCanvas() {
    let menu = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    )
    let sheet = CanvasWorkspaceViewController.newItemEntries(isPresentingMaximize: false)
    #expect(sheet == menu)
  }

  @Test
  func newItemEntriesHideNewWorkspaceWhileFullscreen() {
    let ids = CanvasWorkspaceViewController.newItemEntries(isPresentingMaximize: true)
      .compactMap(\.item?.id)
    #expect(!ids.contains(CanvasWorkspaceViewController.newWorkspaceItemID))
    #expect(ids.contains(CanvasNodeKind.note.rawValue))
    #expect(ids.contains(CanvasWorkspaceViewController.funMenuID))
  }

  @Test
  func commandNParsesAsNewItem() {
    _ = NSApplication.shared
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "n", modifiers: .command)
      ) == .newItem
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "N", modifiers: .command)
      ) == .newItem
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "n", modifiers: [.command, .shift])
      ) == nil
    )
  }

  @Test
  func tappingNewOpensTheSheetAtTheGivenPoint() async throws {
    let store = try await readyStore()
    let at = CanvasPoint(x: 40, y: -12)
    await store.send(.newItemTapped(at: at)) {
      $0.newItemSheet = NewItemSheetTarget(placement: at)
    }
  }

  @Test
  func cancellingCreatesNothing() async throws {
    let store = try await readyStore()
    let before = store.state.canvas.nodes.count
    await store.send(.newItemTapped(at: CanvasPoint(x: 0, y: 0)))
    await store.send(.newItemSheetCancelled) {
      $0.newItemSheet = nil
    }
    #expect(store.state.canvas.nodes.count == before)
  }

  @Test
  func anotherSheetBlocksNew() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(.newItemTapped(at: CanvasPoint(x: 8, y: 8)))
    #expect(store.state.newItemSheet == nil)
    #expect(store.state.workspaceEditor != nil)
  }

  @Test
  func sheetSectionsExpandSubmenusWithoutDuplicatingAgents() {
    let sections = CanvasWorkspaceViewController.newItemSheetSections(
      isPresentingMaximize: false
    )
    #expect(sections.map(\.title) == ["Write", "Run", "Project", "Fun", "More"])

    let byTitle = Dictionary(uniqueKeysWithValues: sections.map { ($0.title, $0.items.map(\.id)) })
    #expect(
      byTitle["Write"] == [
        CanvasNodeKind.note.rawValue,
        CanvasNodeKind.sticky.rawValue,
        CanvasNodeKind.text.rawValue,
      ]
    )
    #expect(
      byTitle["Run"] == [
        CanvasNodeKind.terminal.rawValue,
        "task.start",
        "mosaic.agent.claude",
        "mosaic.agent.codex",
        "mosaic.agent.grok",
        "mosaic.agent.pi",
        "mosaic.agent.prime",
      ]
    )
    #expect(
      byTitle["Project"] == [
        CanvasNodeKind.files.rawValue,
        CanvasNodeKind.git.rawValue,
        CanvasWorkspaceViewController.worktreeItemID,
        CanvasNodeKind.web.rawValue,
        CanvasNodeKind.windowStream.rawValue,
      ]
    )
    #expect(
      byTitle["Fun"] == [
        CanvasNodeKind.rain.rawValue,
        CanvasNodeKind.drops.rawValue,
        CanvasNodeKind.noise.rawValue,
      ]
    )
    #expect(
      byTitle["More"] == [
        CanvasNodeKind.placeholder.rawValue,
        CanvasWorkspaceViewController.newWorkspaceItemID,
      ]
    )

    let ids = sections.flatMap(\.items).map(\.id)
    #expect(!ids.contains(CanvasWorkspaceViewController.agentMenuID))
    #expect(!ids.contains(CanvasWorkspaceViewController.funMenuID))
    #expect(ids.filter { $0 == "mosaic.agent.claude" }.count == 1)
  }

  @Test
  func sheetLeavesMatchTheCreateMenuWithoutSubmenuParents() {
    func leaves(in entries: [MosaicContextMenuEntry]) -> [String] {
      entries.flatMap { entry -> [String] in
        guard let item = entry.item else { return [] }
        if item.submenu.isEmpty { return [item.id] }
        return leaves(in: item.submenu)
      }
    }
    let menu = Set(
      leaves(
        in: CanvasWorkspaceViewController.newItemEntries(isPresentingMaximize: false)
      )
    )
    let sheet = Set(
      CanvasWorkspaceViewController.newItemSheetSections(isPresentingMaximize: false)
        .flatMap(\.items)
        .map(\.id)
    )
    #expect(sheet == menu)
  }

  @Test
  func sheetHidesNewWorkspaceWhileFullscreen() {
    let more = CanvasWorkspaceViewController.newItemSheetSections(isPresentingMaximize: true)
      .first { $0.title == "More" }?
      .items
      .map(\.id) ?? []
    #expect(more == [CanvasNodeKind.placeholder.rawValue])
  }

  @Test
  func sheetGridShowsExpandedFunAndFiltersInPlace() {
    _ = NSApplication.shared
    let sheet = NewItemSheetViewController(
      theme: .standard,
      sections: CanvasWorkspaceViewController.newItemSheetSections(isPresentingMaximize: false),
      onSelect: { _ in },
      onCancel: {}
    )
    _ = sheet.view

    let ids = sheet.visibleItemIDsForTesting()
    #expect(ids.contains(CanvasNodeKind.note.rawValue))
    #expect(ids.contains(CanvasNodeKind.rain.rawValue))
    #expect(ids.contains("mosaic.agent.grok"))
    #expect(!ids.contains(CanvasWorkspaceViewController.funMenuID))
    #expect(sheet.visibleSectionTitlesForTesting() == ["Write", "Run", "Project", "Fun", "More"])

    sheet.applySearchForTesting("rain")
    let filtered = sheet.visibleItemIDsForTesting()
    #expect(filtered.contains(CanvasNodeKind.rain.rawValue))
    #expect(filtered.contains(CanvasNodeKind.drops.rawValue))
    #expect(!filtered.contains(CanvasNodeKind.note.rawValue))
    #expect(sheet.visibleSectionTitlesForTesting() == ["Fun"])

    sheet.applySearchForTesting("grok")
    #expect(sheet.visibleItemIDsForTesting() == ["mosaic.agent.grok"])
    #expect(sheet.visibleSectionTitlesForTesting() == ["Run"])

    sheet.applySearchForTesting("fun")
    #expect(sheet.visibleSectionTitlesForTesting() == ["Fun"])
    #expect(sheet.visibleItemIDsForTesting().contains(CanvasNodeKind.rain.rawValue))
    #expect(sheet.visibleItemIDsForTesting().contains(CanvasNodeKind.noise.rawValue))

    sheet.applySearchForTesting("zzzz-no-such-item")
    #expect(sheet.visibleItemIDsForTesting().isEmpty)
    #expect(sheet.visibleSectionTitlesForTesting().isEmpty)
    #expect(sheet.showsEmptyFilterForTesting())
  }

  @Test
  func gridKeepsEqualCellWidths() throws {
    _ = NSApplication.shared
    let sheet = NewItemSheetViewController(
      theme: .standard,
      sections: CanvasWorkspaceViewController.newItemSheetSections(isPresentingMaximize: false),
      onSelect: { _ in },
      onCancel: {}
    )
    _ = sheet.view
    sheet.layoutForTesting()

    let frames = sheet.cellFramesForTesting()
    let files = try #require(frames[CanvasNodeKind.files.rawValue])
    let window = try #require(frames[CanvasNodeKind.windowStream.rawValue])
    let noise = try #require(frames[CanvasNodeKind.noise.rawValue])
    #expect(abs(files.width - window.width) < 1)
    #expect(abs(files.width - noise.width) < 1)
    #expect(window.width < files.width * 1.25)
  }

  @Test
  func arrowsFollowTheVisualGrid() {
    _ = NSApplication.shared
    let sheet = NewItemSheetViewController(
      theme: .standard,
      sections: CanvasWorkspaceViewController.newItemSheetSections(isPresentingMaximize: false),
      onSelect: { _ in },
      onCancel: {}
    )
    _ = sheet.view
    #expect(sheet.highlightedIDForTesting() == nil)

    sheet.moveHighlightForTesting(dRow: 1, dCol: 0)
    #expect(sheet.highlightedIDForTesting() == CanvasNodeKind.note.rawValue)

    sheet.moveHighlightForTesting(dRow: 1, dCol: 0)
    #expect(sheet.highlightedIDForTesting() == CanvasNodeKind.terminal.rawValue)

    sheet.moveHighlightForTesting(dRow: 1, dCol: 0)
    #expect(sheet.highlightedIDForTesting() == "mosaic.agent.pi")

    sheet.moveHighlightForTesting(dRow: 1, dCol: 0)
    #expect(sheet.highlightedIDForTesting() == CanvasNodeKind.files.rawValue)

    sheet.moveHighlightForTesting(dRow: 0, dCol: 1)
    #expect(sheet.highlightedIDForTesting() == CanvasNodeKind.git.rawValue)
  }

  @Test
  func pickingACellFiresTheItemId() {
    _ = NSApplication.shared
    var picked: String?
    let sheet = NewItemSheetViewController(
      theme: .standard,
      sections: CanvasWorkspaceViewController.newItemSheetSections(isPresentingMaximize: false),
      onSelect: { picked = $0 },
      onCancel: {}
    )
    _ = sheet.view
    #expect(sheet.isConfirmEnabledForTesting == false)

    sheet.highlightForTesting(CanvasNodeKind.terminal.rawValue)
    #expect(picked == nil)
    #expect(sheet.highlightedIDForTesting() == CanvasNodeKind.terminal.rawValue)
    #expect(sheet.isConfirmEnabledForTesting)

    sheet.confirmForTesting()
    #expect(picked == CanvasNodeKind.terminal.rawValue)
  }

  private func keyEvent(
    characters: String,
    modifiers: NSEvent.ModifierFlags
  ) -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: modifiers,
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: 0,
      context: nil,
      characters: characters,
      charactersIgnoringModifiers: characters,
      isARepeat: false,
      keyCode: 0
    )!
  }
}
