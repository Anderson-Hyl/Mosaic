import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Click-to-activate, drag-to-move, and drag-the-corner-to-resize all start from
/// the same mouse-down, so they are pinned together here.
@MainActor
@Suite(.serialized)
struct TileInteractionTests {
  private func makeCanvas() -> (NSWindow, InfiniteCanvasNSView, CanvasNode) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()

    // Centred on the origin, so the tile sits in the middle of an 800x600 view.
    let node = CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: -160, y: -110, width: 320, height: 220),
      content: "body"
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )
    return (window, canvas, node)
  }

  /// Converts a world point into the view coordinates the canvas expects.
  private func viewPoint(_ world: CanvasPoint) -> NSPoint {
    // Default viewport: world origin maps to the centre of the 800x600 view.
    NSPoint(x: 400 + world.x, y: 300 + world.y)
  }

  /// Same window, but with a caller-supplied scene: several tiles, and regions.
  private func makeCanvas(
    nodes: [CanvasNode],
    workspaces: [CanvasWorkspaceRegion] = []
  ) -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: workspaces,
        nodes: nodes,
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    return (window, canvas)
  }

  private func mouse(
    _ type: NSEvent.EventType,
    at viewPoint: NSPoint,
    flags: NSEvent.ModifierFlags = [],
    in canvas: InfiniteCanvasNSView,
    window: NSWindow
  ) -> NSEvent {
    // The canvas is flipped; NSEvent locations are in window (bottom-left) space.
    let windowPoint = canvas.convert(viewPoint, to: nil)
    return NSEvent.mouseEvent(
      with: type,
      location: windowPoint,
      modifierFlags: flags,
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  @Test func singleClickActivatesTheTile() {
    let (window, canvas, node) = makeCanvas()
    defer { window.orderOut(nil) }

    var focused: CanvasNodeID??
    canvas.callbacks = CanvasSceneCallbacks(focusChanged: { focused = $0 })

    let point = viewPoint(CanvasPoint(x: 0, y: 0))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: point, in: canvas, window: window))
    #expect(focused == nil, "activation waits for mouse-up, so a drag can win instead")

    canvas.mouseUp(with: mouse(.leftMouseUp, at: point, in: canvas, window: window))
    #expect(focused == node.id, "a single click should activate the tile")
  }

  @Test func aTextTileSelectsOnTheFirstClickAndEditsOnTheSecond() {
    let node = CanvasNode(
      kind: .text,
      title: "Text",
      frame: CanvasRect(x: -90, y: -19, width: 180, height: 38),
      content: "sds"
    )
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    var focused: CanvasNodeID??
    var selection: Set<CanvasNodeID> = []
    canvas.callbacks = CanvasSceneCallbacks(
      selectionChanged: { selection = $0 },
      focusChanged: { focused = $0 }
    )

    let point = viewPoint(node.frame.center)
    canvas.mouseDown(with: mouse(.leftMouseDown, at: point, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: point, in: canvas, window: window))
    #expect(selection == [node.id])
    #expect(focused == nil, "the first click only selects, so Delete can remove the tile")

    canvas.mouseDown(with: mouse(.leftMouseDown, at: point, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: point, in: canvas, window: window))
    #expect(focused == node.id, "a second click on the selected label starts editing")
  }

  @Test func draggingATileMovesItInsteadOfActivating() {
    let (window, canvas, node) = makeCanvas()
    defer { window.orderOut(nil) }

    var focused: CanvasNodeID??
    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(
      nodesMoved: { moved = $0 },
      focusChanged: { focused = $0 }
    )

    let start = viewPoint(CanvasPoint(x: 0, y: 0))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    let end = NSPoint(x: start.x + 60, y: start.y + 40)
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: end, in: canvas, window: window))

    #expect(focused == nil, "dragging must not activate the tile")
    #expect(moved.count == 1, "the tile should have been moved")
    #expect(moved.first?.id == node.id)
    #expect(
      moved.first?.frame.origin.x ?? 0 > node.frame.origin.x,
      "moving right should increase x"
    )
  }

  @Test func draggingTheBottomRightCornerResizes() {
    let (window, canvas, node) = makeCanvas()
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    var focused: CanvasNodeID??
    canvas.callbacks = CanvasSceneCallbacks(
      nodesMoved: { moved = $0 },
      focusChanged: { focused = $0 }
    )

    // Inside the 16pt handle at the tile's bottom-right corner.
    let corner = viewPoint(CanvasPoint(x: node.frame.maxX - 8, y: node.frame.maxY - 8))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: corner, in: canvas, window: window))
    let dragged = NSPoint(x: corner.x + 80, y: corner.y + 50)
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: dragged, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: dragged, in: canvas, window: window))

    let frame = try? #require(moved.first?.frame)
    #expect(moved.count == 1, "resizing reports through the same frame-update path as moving")
    #expect(frame?.origin == node.frame.origin, "the origin stays put; only the size grows")
    #expect((frame?.width ?? 0) > node.frame.width)
    #expect((frame?.height ?? 0) > node.frame.height)
    #expect(focused == nil, "grabbing the handle must not activate the tile")
  }

  @Test func resizeStopsAtAMinimumSize() {
    let (window, canvas, node) = makeCanvas()
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    let corner = viewPoint(CanvasPoint(x: node.frame.maxX - 8, y: node.frame.maxY - 8))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: corner, in: canvas, window: window))
    // Drag far past the top-left corner.
    let dragged = NSPoint(x: corner.x - 900, y: corner.y - 900)
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: dragged, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: dragged, in: canvas, window: window))

    let frame = moved.first?.frame
    #expect((frame?.width ?? 0) >= 120, "a tile must not collapse to nothing")
    #expect((frame?.height ?? 0) >= 80)
  }

  /// Shift-click extends the selection, and must not then activate the tile:
  /// activation collapses the selection to one node, which would silently undo
  /// the extension the click just made.
  @Test func shiftClickExtendsTheSelectionInsteadOfActivating() {
    let a = CanvasNode(
      kind: .note,
      title: "A",
      frame: CanvasRect(x: -300, y: -60, width: 160, height: 120)
    )
    let b = CanvasNode(
      kind: .note,
      title: "B",
      frame: CanvasRect(x: 100, y: -60, width: 160, height: 120)
    )
    let (window, canvas) = makeCanvas(nodes: [a, b])
    defer { window.orderOut(nil) }

    var selection: Set<CanvasNodeID> = []
    var focused: CanvasNodeID??
    canvas.callbacks = CanvasSceneCallbacks(
      selectionChanged: { selection = $0 },
      focusChanged: { focused = $0 }
    )

    let pointA = viewPoint(a.frame.center)
    canvas.mouseDown(with: mouse(.leftMouseDown, at: pointA, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: pointA, in: canvas, window: window))
    #expect(selection == [a.id], "precondition: a plain click selects one tile")

    let pointB = viewPoint(b.frame.center)
    focused = nil
    canvas.mouseDown(
      with: mouse(.leftMouseDown, at: pointB, flags: .shift, in: canvas, window: window)
    )
    canvas.mouseUp(
      with: mouse(.leftMouseUp, at: pointB, flags: .shift, in: canvas, window: window)
    )

    #expect(selection == [a.id, b.id], "shift-click should extend the selection")
    // Ending A's editing session is expected here, so focus legitimately goes
    // to nil. What must not happen is B becoming the active tile, since that
    // collapses the selection back to one node.
    #expect(focused != b.id, "extending a selection must not activate the tile")
  }

  /// Dropping a group into a laid-out region gives each tile its own slot and
  /// emits one canonical membership callback carrying those frame updates.
  /// Every tile measures against the same set of free slots, so without
  /// bookkeeping they all pick the same one and stack invisibly.
  @Test func droppingSeveralTilesIntoAGridGivesEachItsOwnSlot() {
    let regionFrame = CanvasRect(x: 0, y: -200, width: 400, height: 400)
    let region = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Grid",
      frame: regionFrame,
      layout: .quadrants
    )
    // Close together, so both land nearest the same quadrant.
    let a = CanvasNode(
      kind: .note,
      title: "A",
      frame: CanvasRect(x: -350, y: -60, width: 80, height: 60)
    )
    let b = CanvasNode(
      kind: .note,
      title: "B",
      frame: CanvasRect(x: -350, y: -30, width: 80, height: 60)
    )
    let (window, canvas) = makeCanvas(nodes: [a, b], workspaces: [region])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    var membership: (ids: [CanvasNodeID], workspaceID: UUID?, frames: [CanvasNodeFrameUpdate])?
    canvas.callbacks = CanvasSceneCallbacks()
    canvas.callbacks.workspaceMembershipChanged = { ids, workspaceID, frames in
      membership = (ids, workspaceID, frames)
      moved = frames
    }

    // Both selected, then dragged in as a group.
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [a, b],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [a.id, b.id]
      ),
      forceViewport: true
    )
    let start = viewPoint(a.frame.center)
    let end = viewPoint(CanvasPoint(x: regionFrame.midX - 60, y: regionFrame.midY - 60))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: end, in: canvas, window: window))

    let slots = WorkspaceLayout.quadrants.slots(in: regionFrame)
    let frames = moved.map(\.frame)
    #expect(membership?.ids.count == 2)
    #expect(membership?.workspaceID == region.id)
    #expect(frames.count == 2, "both tiles should report a new frame")
    #expect(Set(frames).count == 2, "two tiles landed on the same slot: \(frames)")
    for frame in frames {
      #expect(slots.contains(frame), "\(frame) is not one of the region's slots")
    }
  }

  /// A `.fill` workspace promotes when its second slot tile arrives. The
  /// promotion, reflow, and membership handoff are one mouse-up semantic
  /// commit: no independent region callback may create a second undo/save.
  @Test func droppingIntoFillPromotesWithOneCombinedCommit() {
    let regionFrame = CanvasRect(x: 0, y: -200, width: 400, height: 400)
    let region = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Fill",
      frame: regionFrame,
      layout: .fill
    )
    let existing = CanvasNode(
      kind: .note,
      title: "Existing",
      frame: regionFrame,
      workspaceID: region.id
    )
    let incoming = CanvasNode(
      kind: .note,
      title: "Incoming",
      frame: CanvasRect(x: -350, y: -60, width: 80, height: 60)
    )
    let (window, canvas) = makeCanvas(
      nodes: [existing, incoming], workspaces: [region]
    )
    defer { window.orderOut(nil) }

    var combinedCommits = 0
    var compatibilityCommits = 0
    var regionCallbacks = 0
    var committedLayout: WorkspaceLayout?
    var committedFrames: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(
      regionsChanged: { _ in regionCallbacks += 1 }
    )
    canvas.callbacks.workspaceDropCommitted = { _, _, frames, workspaces in
      combinedCommits += 1
      committedFrames = frames
      committedLayout = workspaces.first?.layout
    }
    canvas.callbacks.workspaceMembershipChanged = { _, _, _ in
      compatibilityCommits += 1
    }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [existing, incoming],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [incoming.id]
      ),
      forceViewport: true
    )
    let start = viewPoint(incoming.frame.center)
    let end = viewPoint(CanvasPoint(x: regionFrame.midX, y: regionFrame.midY))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: end, in: canvas, window: window))

    #expect(combinedCommits == 1)
    #expect(compatibilityCommits == 1)
    #expect(regionCallbacks == 0, "fill promotion must not publish a second region edit")
    #expect(committedLayout == .halves)
    #expect(committedFrames.contains { $0.id == existing.id })
    #expect(committedFrames.contains { $0.id == incoming.id })
  }

  @Test
  func harnessTileDragEmitsNodesMovedWithoutMembership() {
    let regionFrame = CanvasRect(x: -200, y: -120, width: 400, height: 240)
    let region = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Project",
      frame: regionFrame,
      layout: .halves
    )
    let member = CanvasNode(
      kind: .note,
      title: "Member",
      frame: CanvasRect(x: -350, y: -60, width: 80, height: 60),
      workspaceID: region.id
    )
    let (window, canvas) = makeCanvas(nodes: [member], workspaces: [region])
    defer { window.orderOut(nil) }
    canvas.workspaceRendererMode = .harness

    var dropCommits = 0
    var membershipCommits = 0
    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks()
    canvas.callbacks.workspaceDropCommitted = { _, _, _, _ in dropCommits += 1 }
    canvas.callbacks.workspaceMembershipChanged = { _, _, _ in membershipCommits += 1 }
    canvas.callbacks.nodesMoved = { moved = $0 }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [member],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [member.id]
      ),
      forceViewport: true
    )
    let start = viewPoint(member.frame.center)
    let end = viewPoint(CanvasPoint(x: regionFrame.midX, y: regionFrame.midY))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: end, in: canvas, window: window))

    #expect(dropCommits == 0)
    #expect(membershipCommits == 0)
    #expect(moved.contains { $0.id == member.id })
    #expect(canvas.snapshotForTesting.nodes.first { $0.id == member.id }?.workspaceID == region.id)
  }
}
