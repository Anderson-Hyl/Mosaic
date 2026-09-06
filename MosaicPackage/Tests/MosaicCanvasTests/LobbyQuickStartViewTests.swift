import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct LobbyQuickStartViewTests {
  private let mosaic = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!

  @Test
  func emptyLobbyShowsTheOverlayAndANodeRemovesIt() {
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    #expect(!workspace.isQuickStartVisibleForTesting)

    workspace.isLobby = true
    #expect(workspace.isQuickStartVisibleForTesting)

    workspace.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [
          CanvasNode(
            title: "Note",
            frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
          )
        ]
      )
    )
    #expect(!workspace.isQuickStartVisibleForTesting)
  }

  @Test
  func anOrdinaryEmptyRoomDoesNotShowQuickStart() {
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    workspace.isLobby = false
    workspace.apply(snapshot: CanvasSceneSnapshot())
    #expect(!workspace.isQuickStartVisibleForTesting)
  }

  @Test
  func actionsAndRoomsFireTheSameIDsAsTheCatalog() {
    var action: String?
    var opened: UUID?
    let view = LobbyQuickStartView(frame: .zero)
    view.onAction = { action = $0 }
    view.onOpenRoom = { opened = $0 }
    view.apply(
      rooms: [
        LobbyQuickStartRoom(id: mosaic, name: "Mosaic", tileCount: 6)
      ],
      theme: .standard
    )
    #expect(view.actionIDsForTesting() == LobbyQuickStart.actions.map(\.id))
    #expect(view.roomIDsForTesting() == [mosaic])
    #expect(view.showsRecentForTesting)
    #expect(view.showsShortcutsForTesting)
    #expect(view.headlinePointSizeForTesting == MosaicTheme.standard.fontSizeLock)
    view.activateActionForTesting(CanvasNodeKind.terminal.rawValue)
    #expect(action == CanvasNodeKind.terminal.rawValue)
    view.activateRoomForTesting(mosaic)
    #expect(opened == mosaic)
  }

  @Test
  func emptyRecentRoomsHideTheSection() {
    let view = LobbyQuickStartView(frame: .zero)
    view.apply(rooms: [], theme: .standard)
    #expect(!view.showsRecentForTesting)
    #expect(view.showsShortcutsForTesting)
  }

  @Test
  func emptyLobbyPaintsAtmosphereBehindTheOverlay() {
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    workspace.isLobby = true
    workspace.layoutSubtreeIfNeeded()
    let overlay = workspace.quickStartViewForTesting()
    let atmosphere = workspace.subviews.compactMap { $0 as? LobbyAtmosphereView }.first
    #expect(atmosphere != nil)
    #expect(atmosphere?.superview === workspace)
    #expect(atmosphere?.frame == workspace.bounds)
    #expect(atmosphere?.hitTest(NSPoint(x: 12, y: 12)) == nil)
    let overlayIndex = workspace.subviews.firstIndex(of: overlay)
    let atmosphereIndex = atmosphere.flatMap { workspace.subviews.firstIndex(of: $0) }
    let canvasIndex = workspace.subviews.firstIndex(of: workspace.canvasView)
    if let canvasIndex, let atmosphereIndex, let overlayIndex {
      #expect(canvasIndex < atmosphereIndex)
      #expect(atmosphereIndex < overlayIndex)
    } else {
      Issue.record("canvas, atmosphere, and overlay should share a superview")
    }
  }

  @Test
  func overlayStaysContentSizedSoTheCanvasStillReceivesDrops() {
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    workspace.isLobby = true
    workspace.layoutSubtreeIfNeeded()
    let overlay = workspace.quickStartViewForTesting()
    #expect(workspace.isQuickStartVisibleForTesting)
    #expect(overlay.frame.width < workspace.bounds.width)
    #expect(overlay.frame.height < workspace.bounds.height)
    let miss = NSPoint(x: 20, y: workspace.bounds.midY)
    #expect(!overlay.frame.contains(miss))
    let local = overlay.convert(miss, from: workspace)
    #expect(overlay.hitTest(local) == nil)
  }
}
