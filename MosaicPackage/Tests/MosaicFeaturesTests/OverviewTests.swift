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
struct OverviewTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  private var first: CanvasNodeID { CanvasNodeID(rawValue: UUID(2)) }

  @Test
  func enterFitsTheRoomWithoutTheThumbnailFloor() async throws {
    let store = try await readyStore()
    let viewSize = CanvasSize(width: 200, height: 150)
    await store.send(.canvas(.viewSizeChanged(viewSize)))
    let origin = CanvasViewport(center: CanvasPoint(x: 80, y: 40), zoom: 1)
    await store.send(.canvas(.viewportSettled(origin)))

    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: store.state.canvas.workspaceDomains,
      nodes: Array(store.state.canvas.nodes)
    )
    let frame = try #require({
      let overview = WorkspaceHubProjection.overviewLayout(
        workspaces: store.state.canvas.workspaceDomains,
        nodes: Array(store.state.canvas.nodes),
        expandedLayouts: scene.expandedLayouts
      )
      return overview.bounds.isEmpty ? nil : overview.bounds
    }())
    let expected = CanvasFeature.overviewViewport(
      fitting: frame,
      in: viewSize,
      fallback: origin.zoom
    )
    #expect(expected.zoom < 0.36, "overview is allowed below the thumbnail floor")

    await store.send(.overview(.enter(viewport: origin)))
    #expect(store.state.canvas.isOverviewing)
    #expect(store.state.overview?.originViewport == origin)
    #expect(store.state.overview?.originFocused == nil)
    #expect(store.state.canvas.focusedNodeID == nil)
    #expect(store.state.canvas.viewport == expected)
    #expect(store.state.undoStack.isEmpty, "overview is not an edit")
    await store.finish()
  }

  @Test
  func escapeRestoresTheExactOriginViewport() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.viewSizeChanged(CanvasSize(width: 400, height: 300))))
    let origin = CanvasViewport(center: CanvasPoint(x: 12, y: -8), zoom: 1.25)
    await store.send(.canvas(.focusNode(first)))
    await store.send(.canvas(.viewportSettled(origin)))

    await store.send(.overview(.enter(viewport: origin)))
    #expect(store.state.canvas.viewport != origin)

    await store.send(.overview(.exitRestore))
    #expect(store.state.overview == nil)
    #expect(store.state.canvas.isOverviewing == false)
    #expect(store.state.canvas.viewport == origin)
    #expect(store.state.canvas.focusedNodeID == first)
    await store.finish()
  }

  @Test
  func pickFliesIntoTheTileAndLeavesOverview() async throws {
    let store = try await readyStore()
    let viewSize = CanvasSize(width: 900, height: 700)
    await store.send(.canvas(.viewSizeChanged(viewSize)))
    let origin = store.state.canvas.viewport
    await store.send(.overview(.enter(viewport: origin)))

    let node = try #require(store.state.canvas.nodes[id: first])
    await store.send(.overview(.pick(first)))
    #expect(store.state.overview == nil)
    #expect(store.state.canvas.isOverviewing == false)
    #expect(store.state.canvas.focusedNodeID == first)
    #expect(store.state.canvas.selection == [first])
    let expectedZoom = CanvasFeature.fitZoom(
      for: node.frame,
      in: viewSize,
      fallback: origin.zoom
    )
    #expect(store.state.canvas.viewport.center == node.frame.center)
    #expect(store.state.canvas.viewport.zoom == expectedZoom)
    await store.finish()
  }

  @Test
  func toggleExitsWhenAlreadyInOverview() async throws {
    let store = try await readyStore()
    let origin = store.state.canvas.viewport
    await store.send(.overview(.toggle(viewport: origin)))
    #expect(store.state.canvas.isOverviewing)
    await store.send(.overview(.toggle(viewport: store.state.canvas.viewport)))
    #expect(store.state.overview == nil)
    #expect(store.state.canvas.viewport == origin)
    await store.finish()
  }

  @Test
  func enterDoesNotPersistTheOverviewCamera() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.viewSizeChanged(CanvasSize(width: 400, height: 300))))
    let origin = store.state.canvas.viewport
    await store.send(.overview(.enter(viewport: origin)))
    #expect(store.state.canvas.viewport != origin)

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.viewport == origin, "overview camera must not become the saved one")
    await store.finish()
  }

  @Test
  func enterFromMaximizeFitsTheRoomAndKeepsThePresentation() async throws {
    let store = try await readyStore()
    let viewSize = CanvasSize(width: 400, height: 300)
    await store.send(.canvas(.viewSizeChanged(viewSize)))
    await store.send(.canvas(.toggleMaximized(first)))
    try #require(store.state.canvas.isPresentingMaximize)
    let origin = store.state.canvas.viewport

    await store.send(.overview(.enter(viewport: origin)))
    #expect(store.state.canvas.isOverviewing)
    #expect(store.state.overview?.originViewport == origin)
    #expect(store.state.canvas.maximizedNodeID == first)
    #expect(store.state.canvas.focusedNodeID == nil)
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: store.state.canvas.workspaceDomains,
      nodes: Array(store.state.canvas.nodes)
    )
    let frame = try #require({
      let overview = WorkspaceHubProjection.overviewLayout(
        workspaces: store.state.canvas.workspaceDomains,
        nodes: Array(store.state.canvas.nodes),
        expandedLayouts: scene.expandedLayouts
      )
      return overview.bounds.isEmpty ? nil : overview.bounds
    }())
    #expect(
      store.state.canvas.viewport
        == CanvasFeature.overviewViewport(
          fitting: frame,
          in: viewSize,
          fallback: origin.zoom
        )
    )
    await store.finish()
  }

  @Test
  func escapeFromMaximizeRestoresThePresentation() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.viewSizeChanged(CanvasSize(width: 400, height: 300))))
    await store.send(.canvas(.focusNode(first)))
    await store.send(.canvas(.toggleMaximized(first)))
    let origin = store.state.canvas.viewport

    await store.send(.overview(.enter(viewport: origin)))
    await store.send(.overview(.exitRestore))
    #expect(store.state.overview == nil)
    #expect(store.state.canvas.isOverviewing == false)
    #expect(store.state.canvas.viewport == origin)
    #expect(store.state.canvas.maximizedNodeID == first)
    #expect(store.state.canvas.focusedNodeID == first)
    await store.finish()
  }

  @Test
  func pickFromMaximizeSwitchesTheFullscreenTile() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.viewSizeChanged(CanvasSize(width: 400, height: 300))))
    await store.send(.canvas(.toggleMaximized(first)))
    let origin = store.state.canvas.viewport
    let second = try #require(store.state.canvas.nodes.dropFirst().first?.id)
    #expect(second != first)

    await store.send(.overview(.enter(viewport: origin)))
    await store.send(.overview(.pick(second)))
    #expect(store.state.overview == nil)
    #expect(store.state.canvas.isOverviewing == false)
    #expect(store.state.canvas.maximizedNodeID == second)
    #expect(store.state.canvas.focusedNodeID == second)
    #expect(store.state.canvas.viewport == origin)

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.viewport == origin, "picking from maximize must not persist the overview camera")
    await store.finish()
  }

  @Test
  func harnessOverviewPreservesPresentationAndWorkspacePickUsesCanonicalFocus() async throws {
    let store = try await readyStore()
    let viewSize = CanvasSize(width: 520, height: 360)
    await store.send(.canvas(.viewSizeChanged(viewSize)))
    let roomID = try #require(store.state.roomID)
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let memberID = try #require(store.state.canvas.nodes.first?.id)
    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
    )
    await store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
    await store.send(
      .workspaceMemberRevealEnsured(workspaceID: workspaceID, nodeID: memberID)
    )
    let expanded = store.state.expandedWorkspaceID
    let revealed = store.state.revealedWorkspaceMemberIDs
    let origin = store.state.canvas.viewport
    let geometry = WorkspaceHarnessGeometry.resolve(
      workspaces: store.state.canvas.workspaceDomains,
      nodes: Array(store.state.canvas.nodes)
    )
    let overviewBounds = WorkspaceHubProjection.overviewLayout(
      workspaces: store.state.canvas.workspaceDomains,
      nodes: Array(store.state.canvas.nodes),
      expandedLayouts: geometry.expandedLayouts
    ).bounds
    let focusBounds = try #require(geometry.workspaceBounds[workspaceID])

    await store.send(.overview(.enter(viewport: origin)))
    #expect(store.state.expandedWorkspaceID == expanded)
    #expect(store.state.revealedWorkspaceMemberIDs == revealed)
    #expect(
      store.state.canvas.viewport
        == CanvasFeature.overviewViewport(
          fitting: overviewBounds,
          in: viewSize,
          fallback: origin.zoom
        )
    )
    let overviewViewport = store.state.canvas.viewport

    await store.send(.overview(.pickWorkspace(workspaceID)))
    #expect(store.state.overview == nil)
    #expect(!store.state.canvas.isOverviewing)
    #expect(store.state.canvas.viewport == overviewViewport, "workspace pick does not restore first")
    #expect(store.state.activeWorkspaceID == workspaceID)
    #expect(store.state.expandedWorkspaceID == workspaceID)
    #expect(store.state.revealedWorkspaceMemberIDs == revealed)
    #expect(store.state.workspaceCameraRequest?.target == .fitWorkspace(focusBounds))
    await store.finish()
  }
}

@MainActor
@Test
func roomFrameUnionsTilesAndWorkspaces() {
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "API",
    frame: CanvasRect(x: 0, y: 0, width: 200, height: 100)
  )
  let node = CanvasNode(
    title: "Note",
    frame: CanvasRect(x: 150, y: 80, width: 100, height: 80)
  )
  let union = CanvasFeature.roomFrame(nodes: [node], workspaces: [region])
  #expect(union == CanvasRect(x: 0, y: 0, width: 250, height: 160))
}

@MainActor
@Test
func overviewFitIgnoresTheOpenSpaceThumbnailFloor() {
  let frame = CanvasRect(x: 0, y: 0, width: 4000, height: 3000)
  let zoom = CanvasFeature.fitZoom(
    for: frame,
    in: CanvasSize(width: 800, height: 600),
    fallback: 1
  )
  #expect(zoom < 0.36)
  #expect(zoom >= CanvasViewport.minimumZoom)
  let viewport = CanvasFeature.overviewViewport(
    fitting: frame,
    in: CanvasSize(width: 800, height: 600),
    fallback: 1
  )
  #expect(viewport.zoom == zoom)
}
