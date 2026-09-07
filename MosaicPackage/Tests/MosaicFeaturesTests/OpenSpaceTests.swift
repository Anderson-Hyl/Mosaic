import AppKit
import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCanvas
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// "Move to open space" carries a tile block or a workspace to the nearest
/// clear ground: the declutter move for a canvas where work has piled up.
@MainActor
struct OpenSpaceTests {
  private let margin = CanvasFeature.openSpaceMargin

  private func isClear(_ frame: CanvasRect, of occupied: [CanvasRect]) -> Bool {
    let padded = frame.expanded(by: margin / 2)
    return !occupied.contains { $0.intersects(padded) }
  }

  // MARK: - Relocation math

  @Test
  func anOverlappedTileMovesToClearGround() throws {
    let anchor = CanvasNode(title: "A", frame: CanvasRect(x: 0, y: 0, width: 240, height: 160))
    let buried = CanvasNode(title: "B", frame: CanvasRect(x: 30, y: 30, width: 240, height: 160))
    let relocation = try #require(
      CanvasFeature.openSpaceRelocation(
        nodes: [anchor, buried],
        workspaces: [],
        target: .nodes([buried.id])
      )
    )
    let landed = try #require(relocation.nodeUpdates.first { $0.id == buried.id }?.frame)
    #expect(landed.size == buried.frame.size, "the move never resizes")
    #expect(isClear(landed, of: [anchor.frame]), "the landing spot keeps its clearance")
    #expect(relocation.newBounds == landed)
    #expect(relocation.oldBounds == buried.frame)
  }

  @Test
  func aTileAlreadyInTheClearStaysPut() {
    let anchor = CanvasNode(title: "A", frame: CanvasRect(x: 0, y: 0, width: 240, height: 160))
    let clear = CanvasNode(title: "B", frame: CanvasRect(x: 900, y: 0, width: 240, height: 160))
    #expect(
      CanvasFeature.openSpaceRelocation(
        nodes: [anchor, clear],
        workspaces: [],
        target: .nodes([clear.id])
      ) == nil
    )
  }

  @Test
  func aSelectionMovesAsOneBlock() throws {
    let anchor = CanvasNode(title: "A", frame: CanvasRect(x: 0, y: 0, width: 400, height: 300))
    let one = CanvasNode(title: "1", frame: CanvasRect(x: 40, y: 40, width: 100, height: 80))
    let two = CanvasNode(title: "2", frame: CanvasRect(x: 200, y: 120, width: 100, height: 80))
    let relocation = try #require(
      CanvasFeature.openSpaceRelocation(
        nodes: [anchor, one, two],
        workspaces: [],
        target: .nodes([one.id, two.id])
      )
    )
    let movedOne = try #require(relocation.nodeUpdates.first { $0.id == one.id }?.frame)
    let movedTwo = try #require(relocation.nodeUpdates.first { $0.id == two.id }?.frame)
    #expect(
      movedTwo.minX - movedOne.minX == two.frame.minX - one.frame.minX,
      "relative layout survives the move"
    )
    #expect(movedTwo.minY - movedOne.minY == two.frame.minY - one.frame.minY)
    #expect(isClear(movedOne.union(movedTwo), of: [anchor.frame]))
  }

  @Test
  func aSmallTileEscapesALargeWorkspace() throws {
    let region = CanvasWorkspacePresentation(
      id: UUID(),
      name: "Wide",
      frame: CanvasRect(x: 0, y: 0, width: 8_000, height: 6_000)
    )
    let inside = CanvasNode(
      title: "T",
      frame: CanvasRect(x: 3_940, y: 2_960, width: 120, height: 80)
    )
    #expect(
      CanvasFeature.isAlreadyInOpenSpace(
        nodes: [inside],
        workspaces: [region],
        target: .nodes([inside.id])
      ) == false
    )
    let relocation = try #require(
      CanvasFeature.openSpaceRelocation(
        nodes: [inside],
        workspaces: [region],
        target: .nodes([inside.id])
      )
    )
    let landed = try #require(relocation.nodeUpdates.first?.frame)
    #expect(landed.size == inside.frame.size)
    #expect(
      region.frame.contains(landed.center) == false,
      "a small tile in a large workspace must leave the region, not report already-clear"
    )
  }

  @Test
  func aClearFreeTileIsAlreadyInOpenSpace() {
    let clear = CanvasNode(title: "B", frame: CanvasRect(x: 900, y: 0, width: 240, height: 160))
    #expect(
      CanvasFeature.isAlreadyInOpenSpace(
        nodes: [clear],
        workspaces: [],
        target: .nodes([clear.id])
      )
    )
  }

  @Test
  func aTileInsideAWorkspaceMovesOutOfIt() throws {
    let region = CanvasWorkspacePresentation(
      id: UUID(),
      name: "Build",
      frame: CanvasRect(x: 0, y: 0, width: 600, height: 400)
    )
    let inside = CanvasNode(title: "T", frame: CanvasRect(x: 40, y: 60, width: 200, height: 120))
    let relocation = try #require(
      CanvasFeature.openSpaceRelocation(
        nodes: [inside],
        workspaces: [region],
        target: .nodes([inside.id])
      )
    )
    let landed = try #require(relocation.nodeUpdates.first?.frame)
    #expect(
      region.frame.contains(landed.center) == false,
      "open space means outside every workspace — settling into one would re-home the tile"
    )
  }

  @Test
  func aWorkspaceCarriesItsTilesAndAvoidsFreeTiles() throws {
    let regionA = CanvasWorkspacePresentation(
      id: UUID(),
      name: "A",
      frame: CanvasRect(x: 0, y: 0, width: 600, height: 400)
    )
    let regionB = CanvasWorkspacePresentation(
      id: UUID(),
      name: "B",
      frame: CanvasRect(x: 100, y: 100, width: 600, height: 400)
    )
    let contained = CanvasNode(
      title: "in B",
      frame: CanvasRect(x: 140, y: 160, width: 200, height: 120),
      workspaceID: regionB.id
    )
    let free = CanvasNode(
      title: "free",
      frame: CanvasRect(x: 800, y: 120, width: 240, height: 160)
    )
    let relocation = try #require(
      CanvasFeature.openSpaceRelocation(
        nodes: [contained, free],
        workspaces: [regionA, regionB],
        target: .region(regionB.id)
      )
    )
    let landed = try #require(relocation.regionFrame)
    #expect(relocation.regionID == regionB.id)
    #expect(landed.size == regionB.frame.size)
    #expect(isClear(landed, of: [regionA.frame, free.frame]))

    let movedTile = try #require(relocation.nodeUpdates.first { $0.id == contained.id }?.frame)
    #expect(
      movedTile.minX - landed.minX == contained.frame.minX - regionB.frame.minX,
      "contained tiles ride along, keeping their place in the region"
    )
    #expect(movedTile.minY - landed.minY == contained.frame.minY - regionB.frame.minY)
    #expect(
      relocation.nodeUpdates.contains { $0.id == free.id } == false,
      "free tiles are ground to route around, not cargo"
    )
  }

  // MARK: - Reducer

  @Test
  func theReducerAppliesTheMoveAndKeepsTheBlockSelected() async throws {
    let anchor = CanvasNode(title: "A", frame: CanvasRect(x: 0, y: 0, width: 240, height: 160))
    let buried = CanvasNode(title: "B", frame: CanvasRect(x: 30, y: 30, width: 240, height: 160))
    let store = TestStore(
      initialState: CanvasFeature.State(nodes: [anchor, buried])
    ) {
      CanvasFeature()
    }
    store.exhaustivity = .off

    await store.send(.moveToOpenSpace(.nodes([buried.id])))
    let landed = try #require(store.state.nodes[id: buried.id]?.frame)
    #expect(landed != buried.frame)
    #expect(isClear(landed, of: [anchor.frame]))
    #expect(store.state.selection == [buried.id])
    #expect(store.state.nodes[id: anchor.id]?.frame == anchor.frame, "only the target moves")
  }

  @Test
  func theReducerIgnoresAMoveWithNothingToDo() async throws {
    let clear = CanvasNode(title: "B", frame: CanvasRect(x: 900, y: 0, width: 240, height: 160))
    let store = TestStore(initialState: CanvasFeature.State(nodes: [clear])) {
      CanvasFeature()
    }
    await store.send(.moveToOpenSpace(.nodes([clear.id])))
  }

  @Test
  func theReducerMovesARegionWithItsTiles() async throws {
    let regionA = CanvasWorkspacePresentation(
      id: UUID(),
      name: "A",
      frame: CanvasRect(x: 0, y: 0, width: 600, height: 400)
    )
    let regionB = CanvasWorkspacePresentation(
      id: UUID(),
      name: "B",
      frame: CanvasRect(x: 100, y: 100, width: 600, height: 400)
    )
    let contained = CanvasNode(
      title: "in B",
      frame: CanvasRect(x: 140, y: 160, width: 200, height: 120)
    )
    let store = TestStore(
      initialState: CanvasFeature.State(nodes: [contained], workspaces: [regionA, regionB])
    ) {
      CanvasFeature()
    }
    store.exhaustivity = .off

    await store.send(.moveToOpenSpace(.region(regionB.id)))
    let movedRegion = try #require(store.state.workspaces.first { $0.id == regionB.id }?.frame)
    #expect(movedRegion != regionB.frame)
    let movedTile = try #require(store.state.nodes[id: contained.id]?.frame)
    #expect(
      movedTile.minX - movedRegion.minX == contained.frame.minX - regionB.frame.minX,
      "the tile keeps its place inside the moved region"
    )
  }

  // MARK: - Keyboard

  private func keyEvent(characters: String, modifiers: NSEvent.ModifierFlags) -> NSEvent {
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

  @Test
  func shiftCommandEParsesAsMoveToOpenSpace() {
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "e", modifiers: [.command, .shift])
      ) == .moveToOpenSpace
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "e", modifiers: [.command])
      ) == nil,
      "plain ⌘E stays free"
    )
  }

  // MARK: - Menu entries

  @Test
  func theTileGearOffersTheMove() {
    let ids = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: []
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.openSpaceTileItemID))
  }

  @Test
  func theRegionMenuOffersTheMoveOnlyOutsideFullscreen() {
    let region = CanvasWorkspacePresentation(
      id: UUID(),
      name: "Build",
      frame: CanvasRect(x: 0, y: 0, width: 600, height: 400)
    )
    let onCanvas = CanvasWorkspaceViewController.createMenuEntries(
      region: region,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(onCanvas.contains(CanvasWorkspaceViewController.openSpaceWorkspaceItemID))

    let fullscreen = CanvasWorkspaceViewController.createMenuEntries(
      region: region,
      isPresentingMaximize: true
    ).compactMap(\.item?.id)
    #expect(
      fullscreen.contains(CanvasWorkspaceViewController.openSpaceWorkspaceItemID) == false,
      "no camera on screen to choreograph while fullscreen"
    )
  }
}

/// The move is one edit: one action, one memento, one ⌘Z.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct OpenSpaceUndoTests {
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
  func oneUndoStepRestoresTheWholeMove() async throws {
    let store = try await readyStore()
    let anchorID = try #require(store.state.canvas.nodes.first?.id)
    let anchorFrame = try #require(store.state.canvas.nodes[id: anchorID]?.frame)

    // Bury a fresh note on top of the anchor, then declutter it.
    await store.send(.canvas(.createTile(kind: .note, at: anchorFrame.center)))
    let buriedID = try #require(store.state.canvas.selection.first)
    let buriedFrame = try #require(store.state.canvas.nodes[id: buriedID]?.frame)

    await store.send(.canvas(.moveToOpenSpace(.nodes([buriedID]))))
    let landed = try #require(store.state.canvas.nodes[id: buriedID]?.frame)
    #expect(landed != buriedFrame)

    await store.send(.undoRequested)
    #expect(
      store.state.canvas.nodes[id: buriedID]?.frame == buriedFrame,
      "one ⌘Z takes the tile back where it was"
    )

    await store.send(.redoRequested)
    #expect(store.state.canvas.nodes[id: buriedID]?.frame == landed)
    await store.finish()
  }
}
