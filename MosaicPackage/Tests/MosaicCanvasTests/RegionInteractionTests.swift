import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// A workspace is a rectangle on the canvas, so it has to be movable and
/// resizable there. It sits *under* the tiles, which is what decides who wins a
/// gesture: the title strip and the bottom-right corner belong to the region,
/// everything a tile covers belongs to the tile, and the region's body still pans.
@MainActor
@Suite(.serialized)
struct RegionInteractionTests {
  private let regionFrame = CanvasRect(x: -200, y: -150, width: 400, height: 300)

  private func region(
    layout: WorkspaceLayout = .freeform,
    frame: CanvasRect? = nil,
    accent: WorkspaceAccent = .standard
  ) -> CanvasWorkspaceRegion {
    CanvasWorkspaceRegion(
      id: UUID(),
      name: "API",
      directoryPath: "/tmp/api",
      frame: frame ?? regionFrame,
      layout: layout,
      accent: accent
    )
  }

  private func makeCanvas(
    nodes: [CanvasNode],
    workspaces: [CanvasWorkspaceRegion]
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

  private func viewPoint(_ world: CanvasPoint) -> NSPoint {
    NSPoint(x: 400 + world.x, y: 300 + world.y)
  }

  private func mouse(
    _ type: NSEvent.EventType,
    at viewPoint: NSPoint,
    in canvas: InfiniteCanvasNSView,
    window: NSWindow
  ) -> NSEvent {
    NSEvent.mouseEvent(
      with: type,
      location: canvas.convert(viewPoint, to: nil),
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  private func drag(
    from start: NSPoint,
    to end: NSPoint,
    in canvas: InfiniteCanvasNSView,
    window: NSWindow
  ) {
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: end, in: canvas, window: window))
  }

  /// A point on the region's title strip, clear of any tile.
  private var titleStripPoint: CanvasPoint {
    CanvasPoint(x: regionFrame.midX, y: regionFrame.minY + WorkspaceLayout.titleInset / 2)
  }

  /// A point inside the region's bottom-right resize corner.
  private func cornerPoint(of frame: CanvasRect) -> CanvasPoint {
    CanvasPoint(x: frame.maxX - 8, y: frame.maxY - 8)
  }

  @Test func draggingTheTitleStripMovesTheRegion() {
    let target = region()
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    var regions: [CanvasWorkspaceRegion] = []
    canvas.callbacks = CanvasSceneCallbacks(regionsChanged: { regions = $0 })

    let start = viewPoint(titleStripPoint)
    drag(from: start, to: NSPoint(x: start.x + 70, y: start.y + 40), in: canvas, window: window)

    let moved = regions.first { $0.id == target.id }
    #expect(moved?.frame.origin.x == regionFrame.origin.x + 70)
    #expect(moved?.frame.origin.y == regionFrame.origin.y + 40)
    #expect(moved?.frame.size == regionFrame.size, "moving must not resize")
  }

  /// Moving a workspace carries its explicit members, even when their frames
  /// are outside the legacy presentation rectangle.
  @Test func movingARegionCarriesTheTilesInsideIt() {
    let target = region()
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: -100, y: -50, width: 100, height: 80),
      workspaceID: target.id
    )
    let free = CanvasNode(
      kind: .note,
      title: "Free",
      frame: CanvasRect(x: 300, y: 0, width: 80, height: 60)
    )
    let (window, canvas) = makeCanvas(nodes: [inside, free], workspaces: [target])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    let start = viewPoint(titleStripPoint)
    drag(from: start, to: NSPoint(x: start.x + 70, y: start.y + 40), in: canvas, window: window)

    #expect(moved.count == 1, "only the tile inside the region should travel")
    #expect(moved.first?.id == inside.id)
    #expect(moved.first?.frame == inside.frame.offset(by: CanvasPoint(x: 70, y: 40)))
  }

  @Test func draggingTheCornerResizesTheRegion() {
    let target = region()
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    var regions: [CanvasWorkspaceRegion] = []
    canvas.callbacks = CanvasSceneCallbacks(regionsChanged: { regions = $0 })

    let start = viewPoint(cornerPoint(of: regionFrame))
    drag(from: start, to: NSPoint(x: start.x + 90, y: start.y + 60), in: canvas, window: window)

    let resized = regions.first { $0.id == target.id }
    #expect(resized?.frame.origin == regionFrame.origin, "the origin stays put")
    #expect(resized?.frame.width == regionFrame.width + 90)
    #expect(resized?.frame.height == regionFrame.height + 60)
  }

  @Test func resizeStopsAtAMinimumSize() {
    let target = region()
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    var regions: [CanvasWorkspaceRegion] = []
    canvas.callbacks = CanvasSceneCallbacks(regionsChanged: { regions = $0 })

    let start = viewPoint(cornerPoint(of: regionFrame))
    drag(from: start, to: NSPoint(x: start.x - 900, y: start.y - 900), in: canvas, window: window)

    let resized = regions.first { $0.id == target.id }
    #expect((resized?.frame.width ?? 0) >= 240, "a region must not collapse to nothing")
    #expect((resized?.frame.height ?? 0) >= 180)
  }

  /// Resizing moves every slot, so a laid-out region has to re-flow what it holds.
  @Test func resizingALaidOutRegionReflowsItsTiles() throws {
    let frame = CanvasRect(x: -200, y: -200, width: 400, height: 400)
    let target = region(layout: .quadrants, frame: frame)
    let slots = WorkspaceLayout.quadrants.slots(in: frame)
    let first = CanvasNode(
      kind: .note, title: "One", frame: try #require(slots.first), workspaceID: target.id
    )
    let second = CanvasNode(kind: .note, title: "Two", frame: slots[1], workspaceID: target.id)
    let (window, canvas) = makeCanvas(nodes: [first, second], workspaces: [target])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    let start = viewPoint(cornerPoint(of: frame))
    drag(from: start, to: NSPoint(x: start.x + 100, y: start.y + 100), in: canvas, window: window)

    let grown = CanvasRect(origin: frame.origin, size: CanvasSize(width: 500, height: 500))
    let newSlots = WorkspaceLayout.quadrants.slots(in: grown)
    #expect(moved.count == 2, "both tiles should be re-flowed")
    for update in moved {
      #expect(newSlots.contains(update.frame), "\(update.frame) is not a slot of the grown region")
    }
  }

  /// Freeform regions have no slots to re-flow into, so resizing scales the
  /// tiles with the rectangle — the workspace keeps wrapping what it held,
  /// instead of shrinking out from under its tiles and stranding them outside.
  @Test func resizingAFreeformRegionScalesItsTiles() {
    let target = region()
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: -100, y: -50, width: 200, height: 150),
      workspaceID: target.id
    )
    let free = CanvasNode(
      kind: .note,
      title: "Free",
      frame: CanvasRect(x: 300, y: 0, width: 120, height: 80)
    )
    let (window, canvas) = makeCanvas(nodes: [inside, free], workspaces: [target])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    // regionFrame is 400×300 at (-200, -150); +200/+150 scales it by 1.5.
    let start = viewPoint(cornerPoint(of: regionFrame))
    drag(from: start, to: NSPoint(x: start.x + 200, y: start.y + 150), in: canvas, window: window)

    #expect(moved.count == 1, "only the tile inside the region scales")
    #expect(moved.first?.id == inside.id)
    #expect(
      moved.first?.frame
        == CanvasRect(x: -50, y: 0, width: 300, height: 225),
      "the tile scales relative to the region's fixed origin"
    )
  }

  /// Shrinking is the case that used to strand tiles: the tile must scale down
  /// and stay geometrically inside the smaller rectangle.
  @Test func shrinkingAFreeformRegionKeepsItsTilesInside() throws {
    let target = region()
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: 20, y: 40, width: 160, height: 100),
      workspaceID: target.id
    )
    let (window, canvas) = makeCanvas(nodes: [inside], workspaces: [target])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    var regions: [CanvasWorkspaceRegion] = []
    canvas.callbacks = CanvasSceneCallbacks(
      nodesMoved: { moved = $0 },
      regionsChanged: { regions = $0 }
    )

    let start = viewPoint(cornerPoint(of: regionFrame))
    drag(from: start, to: NSPoint(x: start.x - 100, y: start.y - 60), in: canvas, window: window)

    let resized = try #require(regions.first { $0.id == target.id })
    let update = try #require(moved.first { $0.id == inside.id })
    #expect(update.frame.width < inside.frame.width)
    #expect(
      resized.frame.contains(update.frame.center),
      "the scaled tile's centre must stay inside — membership is geometric"
    )
  }

  /// Regions are drawn under the tiles, and gestures follow the same order: a
  /// tile covering part of the title strip keeps the click for itself.
  @Test func aTileOverTheTitleStripWinsTheGesture() {
    let target = region()
    // Straddles the title strip, and its centre is still inside the region.
    let overlapping = CanvasNode(
      kind: .note,
      title: "Overlapping",
      frame: CanvasRect(x: -180, y: -160, width: 120, height: 80),
      workspaceID: target.id
    )
    let (window, canvas) = makeCanvas(nodes: [overlapping], workspaces: [target])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    var regions: [CanvasWorkspaceRegion] = []
    canvas.callbacks = CanvasSceneCallbacks(
      nodesMoved: { moved = $0 },
      regionsChanged: { regions = $0 }
    )

    // Inside both the tile and the region's title strip.
    let start = viewPoint(CanvasPoint(x: -120, y: regionFrame.minY + 10))
    drag(from: start, to: NSPoint(x: start.x + 50, y: start.y), in: canvas, window: window)

    #expect(moved.count == 1, "the tile should have moved")
    #expect(moved.first?.id == overlapping.id)
    #expect(
      regions.first { $0.id == target.id }?.frame ?? regionFrame == regionFrame,
      "the region must not have moved too"
    )
  }

  /// Clicking a region's title strip makes it the active workspace, whether or
  /// not a drag follows — selection is a mousedown effect, same as for tiles.
  @Test func clickingTheTitleStripSelectsTheRegion() {
    let target = region()
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    var selected: UUID?
    canvas.callbacks = CanvasSceneCallbacks(regionSelected: { selected = $0 })

    let start = viewPoint(titleStripPoint)
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: start, in: canvas, window: window))

    #expect(selected == target.id)
  }

  /// Dragging it should select it too, not just a plain click.
  @Test func draggingTheTitleStripAlsoSelectsTheRegion() {
    let target = region()
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    var selected: UUID?
    canvas.callbacks = CanvasSceneCallbacks(regionSelected: { selected = $0 })

    let start = viewPoint(titleStripPoint)
    drag(from: start, to: NSPoint(x: start.x + 70, y: start.y + 40), in: canvas, window: window)

    #expect(selected == target.id)
  }

  /// Since the chip redesign the user's colour is identity, not state: the
  /// name chip is the only full-strength fill, and being active speaks the
  /// step-3 grammar — 2px system-accent border plus the outer halo.
  @Test func theActiveWorkspaceDrawsSelectionChromeInsteadOfABand() throws {
    let target = region(accent: .orange)
    let other = region(frame: CanvasRect(x: 300, y: -150, width: 200, height: 150))
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target, other])
    defer { window.orderOut(nil) }

    canvas.activeWorkspaceID = target.id
    canvas.layoutSubtreeIfNeeded()

    let shapeLayers =
      (canvas.layer?.sublayers ?? [])
      .flatMap { $0.sublayers ?? [] }
      .compactMap { $0 as? CAShapeLayer }

    // Exactly one plate wears the selected border, and its stroke is the
    // system accent — not the workspace's own orange.
    let selectedPlates = shapeLayers.filter {
      $0.fillColor != nil && $0.lineWidth == 2 && $0.lineDashPattern == nil
    }
    #expect(selectedPlates.count == 1, "one selected plate")
    let stroke = try #require(selectedPlates.first?.strokeColor)
    let strokeRed = try #require(
      NSColor(cgColor: stroke)?.usingColorSpace(.sRGB)
    ).redComponent
    let orangeRed = WorkspaceAccent.orange.rgba.red
    #expect(abs(strokeRed - orangeRed) > 0.2, "selection speaks the system accent")

    // The focus halo rings the selected plate.
    #expect(
      shapeLayers.contains {
        $0.name == MosaicSelectionChrome.haloLayerName
          && $0.lineWidth == MosaicSelectionChrome.haloSpread
      },
      "selected workspace draws the halo"
    )

    // The full-strength fills are the name chips, never a full-width band.
    let solidFills = shapeLayers.filter { ($0.fillColor?.alpha ?? 0) > 0.5 }
    #expect(solidFills.count == 2, "one chip per region")
    for chip in solidFills {
      let width = chip.path?.boundingBox.width ?? .infinity
      #expect(width < 100, "the chip is a label, not a band")
    }

    // The idle plate keeps its hairline.
    #expect(
      shapeLayers.contains {
        $0.fillColor != nil && $0.strokeColor != nil && $0.lineWidth == 1
      },
      "inactive workspace stays at 1px"
    )
  }

  @Test func theNameChipScalesWithTheHeaderWhenZoomed() {
    let target = region(accent: .orange)
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    func chipMetrics() -> (leading: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) {
      let shapes =
        (canvas.layer?.sublayers ?? [])
        .flatMap { $0.sublayers ?? [] }
        .compactMap { $0 as? CAShapeLayer }
      let chips = shapes.filter { ($0.fillColor?.alpha ?? 0) > 0.5 }
      let plates = shapes.filter {
        ($0.fillColor?.alpha ?? 0) > 0 && ($0.fillColor?.alpha ?? 0) < 0.2
      }
      guard
        let chip = chips.first?.path?.boundingBoxOfPath,
        let plate = plates.max(by: {
          ($0.path?.boundingBoxOfPath.width ?? 0) < ($1.path?.boundingBoxOfPath.width ?? 0)
        })?.path?.boundingBoxOfPath
      else { return (-1, -1, -1, -1) }
      return (
        chip.minX - plate.minX,
        chip.minY - plate.minY,
        chip.width,
        chip.height
      )
    }

    let atOne = chipMetrics()
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [target],
        nodes: [],
        viewport: CanvasViewport(center: .zero, zoom: 2)
      ),
      forceViewport: true
    )
    canvas.layoutSubtreeIfNeeded()
    let atTwo = chipMetrics()

    #expect(atOne.leading >= MosaicTheme.standard.cornerRadiusLarge - 0.5)
    #expect(atOne.top >= MosaicTheme.standard.spacingS)
    #expect(atOne.width > 0)
    #expect(atOne.height > 0)
    #expect(abs(atTwo.leading / atOne.leading - 2) < 0.15)
    #expect(abs(atTwo.top / atOne.top - 2) < 0.15)
    #expect(abs(atTwo.width / atOne.width - 2) < 0.25)
    #expect(abs(atTwo.height / atOne.height - 2) < 0.15)
  }

  /// A workspace is activated by using it: a click anywhere inside its
  /// rectangle selects it, not just the title strip.
  @Test func clickingTheRegionBodySelectsTheRegion() {
    let target = region()
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    var selected: UUID?
    canvas.callbacks = CanvasSceneCallbacks(regionSelected: { selected = $0 })

    // Well below the title strip and clear of the resize corner.
    let start = viewPoint(CanvasPoint(x: regionFrame.midX, y: regionFrame.midY))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: start, in: canvas, window: window))

    #expect(selected == target.id)
  }

  /// A click on open canvas, outside every region, releases the active
  /// workspace — reported as a nil selection.
  @Test func clickingOpenCanvasReportsNoRegion() {
    let target = region()
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    var reported = false
    var selected: UUID? = target.id
    canvas.callbacks = CanvasSceneCallbacks(regionSelected: {
      reported = true
      selected = $0
    })

    // Far outside the region.
    let start = viewPoint(CanvasPoint(x: regionFrame.maxX + 150, y: regionFrame.maxY + 120))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: start, in: canvas, window: window))

    #expect(reported, "an empty-canvas click must still report, so focus can clear")
    #expect(selected == nil)
  }

  private func commandMouse(
    _ type: NSEvent.EventType,
    at viewPoint: NSPoint,
    in canvas: InfiniteCanvasNSView,
    window: NSWindow
  ) -> NSEvent {
    NSEvent.mouseEvent(
      with: type,
      location: canvas.convert(viewPoint, to: nil),
      modifierFlags: [.command],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  /// ⌘-drag sketches a new workspace: the released rectangle is offered to
  /// the app layer, in world space.
  @Test func commandDragRequestsAWorkspaceDraft() throws {
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [])
    defer { window.orderOut(nil) }

    var draft: CanvasRect?
    canvas.callbacks = CanvasSceneCallbacks(workspaceDraftRequested: { draft = $0 })

    let start = viewPoint(CanvasPoint(x: -150, y: -100))
    let end = viewPoint(CanvasPoint(x: 150, y: 120))
    canvas.mouseDown(with: commandMouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseDragged(with: commandMouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: commandMouse(.leftMouseUp, at: end, in: canvas, window: window))

    let rect = try #require(draft, "a deliberate ⌘-drag should ask for the creation sheet")
    #expect(rect == CanvasRect(x: -150, y: -100, width: 300, height: 220))
    #expect(
      canvas.currentSnapshot.viewport.center == .zero,
      "sketching must not pan the canvas"
    )
  }

  /// A twitch is not a sketch: tiny ⌘-drags dissolve without a sheet.
  @Test func aTinyCommandDragRequestsNothing() {
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [])
    defer { window.orderOut(nil) }

    var draft: CanvasRect?
    canvas.callbacks = CanvasSceneCallbacks(workspaceDraftRequested: { draft = $0 })

    let start = viewPoint(CanvasPoint(x: 0, y: 0))
    let end = viewPoint(CanvasPoint(x: 4, y: 3))
    canvas.mouseDown(with: commandMouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseDragged(with: commandMouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: commandMouse(.leftMouseUp, at: end, in: canvas, window: window))

    #expect(draft == nil)
  }

  /// A small-but-deliberate sketch is honored, grown to the smallest size a
  /// region can be — the sheet should never open on an unusable sliver.
  @Test func aSmallSketchGrowsToTheMinimumRegionSize() throws {
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [])
    defer { window.orderOut(nil) }

    var draft: CanvasRect?
    canvas.callbacks = CanvasSceneCallbacks(workspaceDraftRequested: { draft = $0 })

    let start = viewPoint(CanvasPoint(x: 0, y: 0))
    let end = viewPoint(CanvasPoint(x: 60, y: 40))
    canvas.mouseDown(with: commandMouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseDragged(with: commandMouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: commandMouse(.leftMouseUp, at: end, in: canvas, window: window))

    let rect = try #require(draft)
    #expect(rect.width >= 240)
    #expect(rect.height >= 180)
    #expect(rect.center == CanvasPoint(x: 30, y: 20), "grown around the sketch's centre")
  }

  /// The body of a region is still canvas: dragging it pans, as it did before
  /// regions were movable at all.
  @Test func draggingTheRegionBodyStillPans() {
    let target = region()
    let (window, canvas) = makeCanvas(nodes: [], workspaces: [target])
    defer { window.orderOut(nil) }

    var regions: [CanvasWorkspaceRegion] = []
    canvas.callbacks = CanvasSceneCallbacks(regionsChanged: { regions = $0 })

    // Well below the title strip and clear of the corner.
    let start = viewPoint(CanvasPoint(x: regionFrame.midX, y: regionFrame.midY))
    drag(from: start, to: NSPoint(x: start.x + 60, y: start.y + 30), in: canvas, window: window)

    #expect(regions.isEmpty, "dragging the body must not move the region")
    #expect(
      canvas.currentSnapshot.viewport.center != CanvasPoint.zero,
      "it should have panned the canvas instead"
    )
  }
}
