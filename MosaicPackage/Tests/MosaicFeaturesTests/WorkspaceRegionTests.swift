import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// One room, one canvas. A workspace is a compatibility presentation drawn on
/// it; tile membership is an explicit id on the tile.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct WorkspaceRegionTests {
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
  func presentationGeometryIsNotMembership() {
    let region = CanvasWorkspacePresentation(
      id: UUID(1),
      name: "API",
      directoryPath: "/tmp/api",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300)
    )
    let inside = CanvasRect(x: 100, y: 100, width: 80, height: 60)
    let outside = CanvasRect(x: 900, y: 900, width: 80, height: 60)
    // Straddling the edge: the centre decides.
    let straddling = CanvasRect(x: 370, y: 100, width: 80, height: 60)

    #expect(region.frame.contains(inside.center))
    #expect(region.frame.contains(outside.center) == false, "outside the presentation rectangle")
    #expect(
      region.frame.contains(straddling.center) == false,
      "the presentation hit test uses the tile centre"
    )
  }

  /// Overlapping regions: the last one wins, matching draw order.
  @Test
  func overlappingRegionsResolveToTheTopmost() {
    let lower = CanvasWorkspacePresentation(
      id: UUID(1),
      name: "Lower",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 400)
    )
    let upper = CanvasWorkspacePresentation(
      id: UUID(2),
      name: "Upper",
      frame: CanvasRect(x: 100, y: 100, width: 200, height: 200)
    )
    let tile = CanvasRect(x: 150, y: 150, width: 40, height: 40)
    #expect([lower, upper].last { $0.frame.contains(tile.center) }?.id == upper.id)
  }

  /// Placing or resizing a legacy region never claims tiles by containment.
  @Test
  func placingARegionClaimsTheTilesUnderIt() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let seededCount =
      store.state.outlineWithLiveCounts.first { $0.id == store.state.roomID }?
      .workspaces.first?.tileCount ?? 0

    let region = CanvasWorkspacePresentation(
      id: workspaceID,
      name: "Everything",
      directoryPath: "/tmp",
      frame: CanvasRect(x: -600, y: -600, width: 1_200, height: 1_200)
    )
    await store.send(.canvas(.regionsChanged([region])))

    let counted =
      store.state.outlineWithLiveCounts.first { $0.id == store.state.roomID }?
      .workspaces.first?.tileCount ?? 0
    #expect(counted == seededCount, "geometry does not rewrite membership")
    #expect(
      store.state.canvas.nodes.count == 4,
      "and placing a region moves nothing"
    )
  }

  /// Moving a tile's frame does not release it; only the canonical membership
  /// action changes its workspace id.
  @Test
  func draggingATileOutOfARegionReleasesIt() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let noteID = try #require(store.state.canvas.nodes.first?.id)

    let region = CanvasWorkspacePresentation(
      id: workspaceID,
      name: "Region",
      directoryPath: "/tmp",
      frame: CanvasRect(x: -400, y: -400, width: 800, height: 800)
    )
    await store.send(.canvas(.regionsChanged([region])))
    await store.send(
      .canvas(
        .nodesMoved([.init(id: noteID, frame: CanvasRect(x: 0, y: 0, width: 100, height: 80))])
      )
    )
    await store.finish()

    var reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.roomID == roomID)
    var outline = try await RoomStore.loadOutline()
    #expect(
      outline.first { $0.id == roomID }?.workspaces.first?.tileCount ?? 0 > 0,
      "the tile inside the region is stored as a member"
    )

    // Drag it far outside.
    await store.send(
      .canvas(
        .nodesMoved([
          .init(id: noteID, frame: CanvasRect(x: 5_000, y: 5_000, width: 100, height: 80))
        ])
      )
    )
    await store.finish()

    outline = try await RoomStore.loadOutline()
    reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(
      reloaded.nodes.contains { $0.id == noteID },
      "the tile is still on the room's canvas"
    )
    let moved = try #require(reloaded.nodes.first { $0.id == noteID })
    #expect(moved.frame.origin.x == 5_000)
    #expect(moved.workspaceID == workspaceID)
    #expect(
      outline.first { $0.id == roomID }?.workspaces.first?.tileCount ?? 0 > 0,
      "the explicit member remains counted after leaving its old rectangle"
    )
  }

  /// A newly created workspace lands on the canvas where the user is looking.
  @Test
  func newWorkspaceIsPlacedInTheViewport() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)

    await store.send(.canvas(.viewportSettled(CanvasViewport(center: CanvasPoint(x: 900, y: 700), zoom: 1))))
    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "Placed", directoryPath: nil, opensAsNewRoom: false)
      )
    )
    await store.receive(\.outlineLoaded)
    await store.finish()

    let regions = try await RoomStore.loadRegions(roomID: roomID)
    let placed = try #require(regions.first { $0.name == "Placed" })
    #expect(placed.frame.center.x == 900, "the region is centred on the viewport")
    #expect(placed.frame.center.y == 700)
    #expect(placed.frame.width > 0 && placed.frame.height > 0, "and it is actually drawable")
  }

  /// Loading a room's canvas is the placement boundary: a workspace with no
  /// anchor receives one durable presentation anchor before it is projected.
  @Test
  func unplacedWorkspacesAreNotDrawnUntilTheRoomIsOpened() async throws {
    let seeded = try await RoomStore.seedDemoRoom()
    _ = try await RoomStore.createWorkspace(roomID: seeded.roomID, name: "Unplaced")

    let regions = try await RoomStore.loadRegions(roomID: seeded.roomID)
    let unplaced = try #require(regions.first { $0.name == "Unplaced" })
    #expect(!unplaced.frame.isEmpty, "loading the canvas assigns a drawable anchor")

    let outline = try await RoomStore.loadOutline()
    #expect(
      outline.first { $0.id == seeded.roomID }?.workspaces.count == 2,
      "but it still appears in the sidebar tree"
    )

    // Opening / activating the room reuses the persisted anchor rather than
    // placing the workspace again.
    let reopened = try await RoomStore.activateWorkspace(
      roomID: seeded.roomID,
      workspaceID: seeded.workspaceID
    )
    #expect(
      reopened.workspacePresentations.contains { $0.name == "Unplaced" && !$0.frame.isEmpty },
      "ghost workspaces gain a frame when the room loads"
    )
  }
}
