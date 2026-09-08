#if DEBUG
import AppKit
import CustomDump
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct WorkspaceCircleAppearanceTests {
  @Test(arguments: [0, 1, 3, 5, 6, 8], [56.0, 80, 208])
  func radialControlsAdaptToCountWithoutOverlapping(count: Int, diameter: Double) {
    let circle = CGRect(x: 80, y: 40, width: diameter, height: diameter)
    let frames = WorkspaceCirclePreviewView.radialControlFrames(count: count, in: circle)
    #expect(frames.count == count)
    guard let first = frames.first else { return }
    #expect(abs(first.midY - circle.midY) < 0.001)
    #expect(first.midX > circle.midX)
    let radius = hypot(first.midX - circle.midX, first.midY - circle.midY)
    for (index, frame) in frames.enumerated() {
      #expect(frame.width == 28 && frame.height == 28)
      #expect(abs(hypot(frame.midX - circle.midX, frame.midY - circle.midY) - radius) < 0.001)
      guard count > 1 else { continue }
      let next = frames[(index + 1) % count]
      let chord = hypot(next.midX - frame.midX, next.midY - frame.midY)
      #expect(abs(chord - 2 * radius * sin(.pi / Double(count))) < 0.001)
      #expect(chord >= 32 - 0.001)
    }
  }

  @Test func allVisibleControlsShareTheRingAndDrawingBounds() throws {
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(), circle: CGRect(x: 80, y: 40, width: 80, height: 80),
      name: "Workspace", count: 3)
    let controls = WorkspaceCirclePreviewView.hoverControls(for: item)
    #expect(controls.count == 5)
    #expect(controls.first?.control == .connection)
    #expect(WorkspaceCirclePreviewView.connectionHandle(for: item) == controls.first?.frame)
    let bounds = WorkspaceCirclePreviewView.drawingBounds(for: item, theme: .standard)
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 200))
    view.apply(items: [item], theme: .standard)
    view.updateHover(at: CGPoint(x: item.circle.midX, y: item.circle.midY))
    for control in controls {
      #expect(bounds.contains(control.frame))
      let point = CGPoint(x: control.frame.midX, y: control.frame.midY)
      view.updateHover(at: point)
      #expect(view.hoveredWorkspaceID == item.workspaceID)
      switch control.control {
      case .connection: #expect(view.connectionHandleHit(at: point) == item.workspaceID)
      case .action(let action): #expect(view.hoverActionHit(at: point)?.1 == action)
      }
    }
  }

  @Test func connectionHandleRequiresHoverAndInvalidatesWithGeometry() throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8)
    view.apply(items: [item], theme: .standard)
    let handle = try #require(WorkspaceCirclePreviewView.connectionHandle(for: item))
    let point = CGPoint(x: handle.midX, y: handle.midY)
    #expect(!view.beginConnectionPreview(at: point))
    view.updateHover(at: point)
    #expect(view.beginConnectionPreview(at: point))
    expectNoDifference(view.connectionPreview?.workspaceID, item.workspaceID)
    item.circle.origin.x += 10
    view.apply(items: [item], theme: .standard)
    expectNoDifference(view.connectionPreview, nil)
    view.updateConnectionPreview(at: .zero)
    expectNoDifference(view.connectionPreview, nil)
    item.circle.size = CGSize(width: 40, height: 40)
    #expect(WorkspaceCirclePreviewView.connectionHandle(for: item) == nil)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func hubDropTargetUsesIdentityDashedRingWithoutRecoloringName(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = NSAppearance(named: appearance)
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8)
    view.apply(items: [item], theme: .standard)
    let quiet = try render(view)
    view.setHubDropTarget(item.workspaceID)
    let pending = try render(view)
    let ring = [(77, 80), (120, 37), (163, 80), (120, 123), (90, 50), (150, 50)]
    #expect(ring.contains { quiet.colorAt(x: $0.0, y: $0.1) != pending.colorAt(x: $0.0, y: $0.1) })
    expectNoDifference(pending.colorAt(x: 120, y: 80), quiet.colorAt(x: 120, y: 80))
    view.setHubDropTarget(nil)
    let cleared = try render(view)
    #expect(ring.allSatisfy { cleared.colorAt(x: $0.0, y: $0.1) == quiet.colorAt(x: $0.0, y: $0.1) })
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func identityColorChangesSelectedOutlineWithoutRecoloringContent(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = NSAppearance(named: appearance)
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8,
      waitingCount: 1, isSelected: true)
    view.apply(items: [item], theme: .standard)
    let blue = try render(view)
    item.accent = .pink
    view.apply(items: [item], theme: .standard)
    let pink = try render(view)
    #expect(blue.colorAt(x: 80, y: 80) != pink.colorAt(x: 80, y: 80))
    #expect(blue.colorAt(x: 77, y: 80) != pink.colorAt(x: 77, y: 80))
    #expect(blue.colorAt(x: 120, y: 48) != pink.colorAt(x: 120, y: 48))
    expectNoDifference(blue.colorAt(x: 153, y: 47), pink.colorAt(x: 153, y: 47))
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func waitingArcIsSeparateFromSelectionAndIdentity(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = NSAppearance(named: appearance)
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8,
      isSelected: true)
    view.apply(items: [item], theme: .standard)
    let quiet = try render(view)
    item.waitingCount = 1
    view.apply(items: [item], theme: .standard)
    let waiting = try render(view)
    #expect(try #require(quiet.colorAt(x: 153, y: 47)).alphaComponent < 0.01)
    #expect(try #require(waiting.colorAt(x: 153, y: 47)).alphaComponent > 0.5)
    expectNoDifference(waiting.colorAt(x: 78, y: 80), quiet.colorAt(x: 78, y: 80))
    expectNoDifference(waiting.colorAt(x: 120, y: 48), quiet.colorAt(x: 120, y: 48))
    expectNoDifference(view.items.first?.circle, item.circle)
    #expect(view.hitTest(CGPoint(x: 153, y: 47)) == nil)
  }

  @Test(arguments: [CGFloat(28), 36, 56, 80])
  func waitingDecorationRespectsLODAndDrawingBounds(diameter: CGFloat) throws {
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: diameter, height: diameter), name: "Workspace", count: 8)
    #expect(WorkspaceCirclePreviewView.waitingArc(for: item, theme: .standard) == nil)
    item.waitingCount = 2
    let arc = WorkspaceCirclePreviewView.waitingArc(for: item, theme: .standard)
    if diameter < 36 { #expect(arc == nil); return }
    let bounds = try #require(arc?.bounds)
    #expect(WorkspaceCirclePreviewView.drawingBounds(for: item, theme: .standard).contains(bounds))
    item.isFolded = true
    expectNoDifference(WorkspaceCirclePreviewView.waitingArc(for: item, theme: .standard)?.bounds, bounds)
  }

  @Test func contextUnavailableInTinyViewportStillHasAccessibleHelp() throws {
    let host = NSView(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
    let view = WorkspaceCirclePreviewView(frame: host.bounds)
    host.addSubview(view)
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 8, y: 8, width: 64, height: 64), name: "Workspace", count: 8,
      context: "Context remains readable")
    view.apply(items: [item], theme: .standard)
    let element = try #require(view.accessibilityChildren()?.first as? NSAccessibilityElement)
    expectNoDifference(element.accessibilityCustomActions()?.map(\.name), ["Fit Workspace"])
    #expect(element.accessibilityHelp()?.contains(item.context) == true)
    view.updateHover(at: CGPoint(x: item.circle.midX, y: item.circle.midY))
    #expect(!view.isContextVisible(for: item))
    view.frame.size = CGSize(width: 300, height: 240)
    let show = try #require(element.accessibilityCustomActions()?.first { $0.name == "Show Context" })
    #expect(show.handler?() == true)
    view.removeFromSuperview()
    expectNoDifference(view.revealedContextWorkspaceID, nil)
    #expect(show.handler?() == false)
  }

  @Test(arguments: [CGFloat(0), 220], [false, true])
  func contextStaysInsideViewportAndClearsHubAtBottom(x: CGFloat, folded: Bool) throws {
    let viewport = CGRect(x: 0, y: 0, width: 300, height: 240)
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: x, y: 150, width: 80, height: 80), name: "Workspace", count: 8,
      waitingCount: 2, context: "A long context", isFolded: folded, hiddenCount: 6)
    let frame = try #require(WorkspaceCirclePreviewView.contextFrame(for: item, theme: .standard, within: viewport))
    #expect(viewport.insetBy(dx: 8, dy: 8).contains(frame))
    #expect(frame.maxY < item.circle.minY)
    if let backplate = WorkspaceCirclePreviewView.foldedBackplate(for: item, theme: .standard) {
      #expect(!frame.intersects(backplate))
    }
    #expect(WorkspaceCirclePreviewView.drawingBounds(for: item, theme: .standard, viewport: viewport).contains(frame))
  }

  @Test func contextUsesAvailableWidthAndKeepsDefaultPositionWhenItFits() throws {
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 110, y: 40, width: 80, height: 80), name: "Workspace", count: 8,
      context: "Context")
    let viewport = CGRect(x: 0, y: 0, width: 300, height: 240)
    expectNoDifference(WorkspaceCirclePreviewView.contextFrame(for: item, theme: .standard, within: viewport),
      WorkspaceCirclePreviewView.contextFrame(for: item, theme: .standard))
    let narrow = CGRect(x: 80, y: 0, width: 140, height: 240)
    let frame = try #require(WorkspaceCirclePreviewView.contextFrame(for: item, theme: .standard, within: narrow))
    expectNoDifference(frame.width, 124)
    #expect(narrow.contains(frame))
    expectNoDifference(WorkspaceCirclePreviewView.contextFrame(for: item, theme: .standard,
      within: CGRect(x: 0, y: 0, width: 10, height: 10)), nil)
  }

  @Test func accessibleContextIsExplicitTransientAndDoesNotActivateWorkspace() throws {
    let host = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 240))
    let view = WorkspaceCirclePreviewView(frame: host.bounds)
    host.addSubview(view)
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8,
      context: "Context")
    view.apply(items: [item], theme: .standard)
    var activations = 0
    view.onAccessibilityActivate = { _, _ in activations += 1 }
    let element = try #require(view.accessibilityChildren()?.first as? NSAccessibilityElement)
    let show = try #require(element.accessibilityCustomActions()?.first { $0.name == "Show Context" })
    expectDifference(view.revealedContextWorkspaceID) {
      #expect(show.handler?() == true)
    } changes: {
      $0 = item.workspaceID
    }
    #expect(view.isContextVisible(for: item))
    #expect(show.handler?() == true)
    #expect(view.isContextVisible(for: item))
    let hide = try #require(element.accessibilityCustomActions()?.first { $0.name == "Hide Context" })
    #expect(hide.handler?() == true)
    #expect(!view.isContextVisible(for: item))
    #expect(show.handler?() == true)
    item.waitingCount = 1
    view.apply(items: [item], theme: .standard)
    #expect(view.isContextVisible(for: item))
    item.circle.origin.x += 20
    view.apply(items: [item], theme: .standard)
    #expect(!view.isContextVisible(for: item))
    #expect(show.handler?() == true)
    view.updateHover(at: nil)
    #expect(!view.isContextVisible(for: item))
    view.accessibilityAvailable = false
    #expect(show.handler?() == false)
    view.accessibilityAvailable = true
    item.circle.size = CGSize(width: 40, height: 40)
    view.apply(items: [item], theme: .standard)
    #expect(show.handler?() == false)
    expectNoDifference(element.accessibilityCustomActions()?.map(\.name), ["Fit Workspace"])
    view.apply(items: [], theme: .standard)
    #expect(show.handler?() == false)
    expectNoDifference(activations, 0)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func foldedBackplateChangesShapeWithoutChangingCoreOrSelection(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = NSAppearance(named: appearance)
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8,
      waitingCount: 1, isSelected: true)
    view.apply(items: [item], theme: .standard)
    let expanded = try render(view)
    item.isFolded = true
    item.hiddenCount = 7
    view.apply(items: [item], theme: .standard)
    let folded = try render(view)
    let backplate = try #require(WorkspaceCirclePreviewView.foldedBackplate(for: item, theme: .standard))
    let layers = WorkspaceCirclePreviewView.foldedBackplates(for: item, theme: .standard)
    expectNoDifference(layers.count, 2)
    #expect(layers[0].minY < layers[1].minY)
    #expect(layers.allSatisfy { backplate.contains($0) })
    #expect(backplate.minY < item.circle.minY)
    #expect(WorkspaceCirclePreviewView.drawingBounds(for: item, theme: .standard).contains(backplate))
    #expect(try #require(expanded.colorAt(x: 120, y: 33)).alphaComponent < 0.01)
    #expect(try #require(folded.colorAt(x: 120, y: 33)).alphaComponent > 0.1)
    expectNoDifference(folded.colorAt(x: 120, y: 48), expanded.colorAt(x: 120, y: 48))
    expectNoDifference(folded.colorAt(x: 78, y: 80), expanded.colorAt(x: 78, y: 80))
    expectNoDifference(view.items.first?.circle, item.circle)
    #expect(view.hitTest(CGPoint(x: 120, y: 36)) == nil)
    view.updateHover(at: CGPoint(x: 120, y: 36))
    expectNoDifference(view.hoveredWorkspaceID, nil)
    expectNoDifference(item.detailText, "Folded · 1 shown · 7 hidden")
  }

  @Test(arguments: [28.0, 36, 56, 80])
  func foldDecorationKeepsSmallCircleDegradation(diameter: Double) {
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: diameter, height: diameter), name: "Workspace", count: 0)
    #expect(WorkspaceCirclePreviewView.foldedBackplate(for: item, theme: .standard) == nil)
    item.isFolded = true
    expectNoDifference(WorkspaceCirclePreviewView.foldedBackplate(for: item, theme: .standard) != nil, diameter >= 36)
    expectNoDifference(item.visibilityText, "Folded · 0 hidden")
  }

  @Test func foldDetailsAreAvailableWithoutHoverAndDoNotImplyAggregationIsFolded() throws {
    let host = NSView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    let view = WorkspaceCirclePreviewView(frame: host.bounds)
    host.addSubview(view)
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 56, height: 56), name: "Workspace", count: 8,
      context: "Project", isFolded: true, hiddenCount: 8)
    view.apply(items: [item], theme: .standard)
    let accessible = try #require(view.accessibilityChildren()?.first as? NSAccessibilityElement)
    #expect(accessible.accessibilityLabel()?.contains("Folded · 8 hidden") == true)
    #expect(accessible.accessibilityHelp()?.contains("Folded · 8 hidden · Project") == true)
    expectNoDifference(view.hoveredWorkspaceID, nil)
    item.hiddenCount = 6
    view.apply(items: [item], theme: .standard)
    #expect(accessible.accessibilityLabel()?.contains("2 shown · 6 hidden") == true)
    item.isFolded = false
    view.apply(items: [item], theme: .standard)
    expectNoDifference(item.detailText, "Project")
    #expect(accessible.accessibilityLabel()?.contains("Folded") == false)
  }

  @Test func hoverActionsFollowMembershipAndStayOffTinyCircles() {
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 0)
    expectNoDifference(WorkspaceCirclePreviewView.hoverActions(for: item).map(\.action), [.fit, .edit])
    item.count = 3
    expectNoDifference(
      WorkspaceCirclePreviewView.hoverActions(for: item).map(\.action),
      [.fit, .edit, .fold, .arrange])
    item.isFolded = true
    expectNoDifference(WorkspaceCirclePreviewView.hoverActionTooltip(for: .fold, item: item), "Unfold Workspace")
    expectNoDifference(WorkspaceCirclePreviewView.hoverActionTooltip(for: .fit, item: item), "Fit Workspace")
    let bounds = WorkspaceCirclePreviewView.drawingBounds(for: item, theme: .standard)
    for action in WorkspaceCirclePreviewView.hoverActions(for: item) {
      #expect(bounds.contains(action.frame))
    }
    item.circle.size = CGSize(width: 56, height: 56)
    let caption = WorkspaceCirclePreviewView.captionFrame(for: item, theme: .standard)
    for control in WorkspaceCirclePreviewView.hoverControls(for: item) {
      #expect(caption.minY >= control.frame.maxY + MosaicTheme.standard.spacingXS)
    }
    item.circle.size = CGSize(width: 40, height: 40)
    expectNoDifference(WorkspaceCirclePreviewView.hoverActions(for: item).isEmpty, true)
  }

  @Test func hoverActionHitRequiresHoverAndHidesDuringConnectionPreview() throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 2)
    view.apply(items: [item], theme: .standard)
    let fit = try #require(WorkspaceCirclePreviewView.hoverActions(for: item).first { $0.action == .fit })
    let point = CGPoint(x: fit.frame.midX, y: fit.frame.midY)
    expectNoDifference(view.hoverActionHit(at: point)?.1, nil)
    view.updateHover(at: point)
    expectNoDifference(view.hoverActionHit(at: point)?.1, .fit)
    expectNoDifference(view.toolTip, "Fit Workspace")
    let handle = try #require(WorkspaceCirclePreviewView.connectionHandle(for: item))
    #expect(view.beginConnectionPreview(at: CGPoint(x: handle.midX, y: handle.midY)))
    expectNoDifference(view.hoverActionHit(at: point)?.1, nil)
  }

  @Test func hoverIsTransientDoesNotSelectAndExposesContextToAccessibility() throws {
    let host = NSView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    let view = WorkspaceCirclePreviewView(frame: host.bounds)
    host.addSubview(view)
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8,
      context: "Fix timeout · ⌘⇧2")
    view.apply(items: [item], theme: .standard)
    expectNoDifference(view.hoveredWorkspaceID, nil)
    view.updateHover(at: CGPoint(x: 120, y: 80))
    expectNoDifference(view.hoveredWorkspaceID, item.workspaceID)
    expectNoDifference(view.items, [item])
    let accessible = try #require(view.accessibilityChildren()?.first as? NSAccessibilityElement)
    #expect(accessible.accessibilityHelp()?.contains(item.context) == true)
    view.updateHover(at: CGPoint(x: 81, y: 41))
    expectNoDifference(view.hoveredWorkspaceID, nil)
    view.updateHover(at: CGPoint(x: 120, y: 80))
    item.circle.origin.x += 1
    view.apply(items: [item], theme: .standard)
    expectNoDifference(view.hoveredWorkspaceID, nil)
    view.updateHover(at: CGPoint(x: 120, y: 80))
    view.accessibilityAvailable = false
    expectNoDifference(view.hoveredWorkspaceID, nil)
    view.updateHover(at: CGPoint(x: 120, y: 80))
    expectNoDifference(view.hoveredWorkspaceID, nil)
    view.accessibilityAvailable = true
    view.updateHover(at: CGPoint(x: 120, y: 80))
    view.apply(items: [], theme: .standard)
    expectNoDifference(view.hoveredWorkspaceID, nil)
  }

  @Test func hoverDoesNotAppearThroughAnOverlappingControl() throws {
    _ = NSApplication.shared
    let host = NSView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    let window = NSWindow(contentRect: host.bounds, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    let view = WorkspaceCirclePreviewView(frame: host.bounds)
    host.addSubview(view)
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8,
      context: "Context")
    view.apply(items: [item], theme: .standard)
    let point = CGPoint(x: 120, y: 80)
    let event = try #require(NSEvent.mouseEvent(with: .mouseMoved,
      location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
    view.mouseMoved(with: event)
    expectNoDifference(view.hoveredWorkspaceID, item.workspaceID)
    let control = NSButton(frame: view.convert(item.circle, to: host))
    host.addSubview(control)
    view.mouseMoved(with: event)
    expectNoDifference(view.hoveredWorkspaceID, nil)
  }

  @Test func cullingIncludesCaptionButDoesNotExpandHitGeometry() {
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: -90, width: 80, height: 80), name: "Workspace", count: 8,
      waitingCount: 1)
    let viewport = CGRect(x: 0, y: 0, width: 240, height: 180)
    #expect(!item.circle.intersects(viewport))
    let bounds = WorkspaceCirclePreviewView.drawingBounds(for: item, theme: .standard)
    #expect(bounds.intersects(viewport))
    let caption = WorkspaceCirclePreviewView.contentLayout(in: item.circle, theme: .standard).caption
    #expect(bounds.contains(caption))
    expectNoDifference(item.circle, CGRect(x: 80, y: -90, width: 80, height: 80))
  }

  @Test(arguments: [28.0, 36, 48, 56, 80, 160])
  func nameStaysInsideCenteredCircle(diameter: Double) {
    let circle = CGRect(x: 40, y: 40, width: diameter, height: diameter)
    let layout = WorkspaceCirclePreviewView.contentLayout(in: circle, theme: .standard)
    if diameter < 36 {
      expectNoDifference(layout.tier, WorkspaceCirclePreviewView.NameTier.none)
      expectNoDifference(layout.name, .zero)
      expectNoDifference(layout.caption, .zero)
      return
    }
    expectNoDifference(layout.tier, diameter >= 64
      ? WorkspaceCirclePreviewView.NameTier.headline
      : .compact)
    expectNoDifference(layout.name.midX, circle.midX)
    expectNoDifference(layout.name.midY, circle.midY)
    #expect(circle.contains(layout.name.insetBy(dx: 0.5, dy: 0.5)))
    #expect(layout.caption.minY >= circle.maxY)
  }

  @Test func nameFrameWidthFollowsChordTable() {
    let theme = MosaicTheme.standard
    expectNoDifference(WorkspaceCirclePreviewView.lineHeight(for: theme.fontHeadline), 16)
    expectNoDifference(WorkspaceCirclePreviewView.lineHeight(for: theme.fontCaptionSemibold), 13)
    func width(_ diameter: CGFloat) -> CGFloat {
      WorkspaceCirclePreviewView.contentLayout(
        in: CGRect(x: 0, y: 0, width: diameter, height: diameter), theme: theme).name.width
    }
    expectNoDifference(width(80), 72)
    expectNoDifference(width(64), 54)
    expectNoDifference(width(56), 48)
    expectNoDifference(width(160), 156)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func renderedSurfaceIsOpaqueAndSelectionAddsOnlyOuterHalo(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = NSAppearance(named: appearance)
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8)
    view.apply(items: [item], theme: .standard)
    let idle = try render(view)
    let top = try #require(idle.colorAt(x: 120, y: 48))
    let bottom = try #require(idle.colorAt(x: 120, y: 112))
    #expect(top.alphaComponent > 0.99)
    #expect(bottom.alphaComponent > 0.99)
    #expect(top != bottom)
    #expect(try #require(idle.colorAt(x: 78, y: 80)).alphaComponent < 0.01)
    item.isSelected = true
    view.apply(items: [item], theme: .standard)
    let selected = try render(view)
    #expect(try #require(selected.colorAt(x: 78, y: 80)).alphaComponent > 0.1)
    #expect(try #require(selected.colorAt(x: 77, y: 80)).alphaComponent > 0.8)
    expectNoDifference(selected.colorAt(x: 120, y: 48), top)
    expectNoDifference(view.items.first?.circle, item.circle)
    #expect(view.hitTest(CGPoint(x: 120, y: 80)) == nil)
  }

  @Test func wireEndSnapsToCandidateOutlineEdge() {
    let candidate = WorkspaceCirclePreviewView.ConnectionCandidate(
      nodeID: .init(rawValue: UUID()), frame: CGRect(x: 100, y: -20, width: 40, height: 40))
    expectNoDifference(WorkspaceCirclePreviewView.wireEnd(from: .zero, to: candidate), CGPoint(x: 97, y: 0))
    expectNoDifference(WorkspaceCirclePreviewView.wireEnd(from: CGPoint(x: 120, y: 200), to: candidate),
      CGPoint(x: 120, y: 23))
    expectNoDifference(WorkspaceCirclePreviewView.wireEnd(from: CGPoint(x: 120, y: 0), to: candidate),
      CGPoint(x: 120, y: 0))
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func pendingConnectOutlinesCandidateInIdentityColorOutsideItsFrame(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = try #require(NSAppearance(named: appearance))
    let circle = CGRect(x: 20, y: 70, width: 80, height: 80)
    view.apply(items: [.init(workspaceID: UUID(), circle: circle, name: "Wire", count: 1, accent: .orange)],
      theme: .standard)
    view.updateHover(at: CGPoint(x: circle.midX, y: circle.midY))
    let handle = try #require(WorkspaceCirclePreviewView.connectionHandle(for: view.items[0]))
    #expect(view.beginConnectionPreview(at: CGPoint(x: handle.midX, y: handle.midY)))
    let frame = CGRect(x: 160, y: 80, width: 50, height: 40)
    view.updateConnectionPreview(at: CGPoint(x: 185, y: 100),
      candidate: .init(nodeID: .init(rawValue: UUID()), frame: frame))
    let bitmap = try render(view)
    let accent = try #require(MosaicPalette.color(WorkspaceAccent.orange.rgba).usingColorSpace(.deviceRGB))
    let ring = try #require(bitmap.colorAt(x: Int(frame.minX) - 3, y: Int(frame.midY))?.usingColorSpace(.deviceRGB))
    #expect(ring.alphaComponent > 0.9)
    #expect(abs(ring.redComponent - accent.redComponent) < 0.08)
    #expect(abs(ring.greenComponent - accent.greenComponent) < 0.08)
    #expect(abs(ring.blueComponent - accent.blueComponent) < 0.08)
    let inside = try #require(bitmap.colorAt(x: Int(frame.midX), y: Int(frame.midY)))
    expectNoDifference(inside.alphaComponent, 0)
    view.updateConnectionPreview(at: CGPoint(x: 185, y: 100))
    let cleared = try #require(render(view).colorAt(x: Int(frame.minX) - 3, y: Int(frame.midY)))
    expectNoDifference(cleared.alphaComponent, 0)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func pendingConnectFollowsRoutedSegments(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = try #require(NSAppearance(named: appearance))
    let circle = CGRect(x: 20, y: 70, width: 80, height: 80)
    view.apply(
      items: [.init(workspaceID: UUID(), circle: circle, name: "Wire", count: 1, accent: .orange)],
      theme: .standard)
    view.updateHover(at: CGPoint(x: circle.midX, y: circle.midY))
    let handle = try #require(WorkspaceCirclePreviewView.connectionHandle(for: view.items[0]))
    #expect(view.beginConnectionPreview(at: CGPoint(x: handle.midX, y: handle.midY)))
    let frame = CGRect(x: 160, y: 80, width: 50, height: 40)
    let segments = [
      CubicBezier(
        start: CanvasPoint(x: 10, y: 20),
        control1: CanvasPoint(x: 50, y: 20),
        control2: CanvasPoint(x: 90, y: 20),
        end: CanvasPoint(x: 140, y: 20))
    ]
    view.updateConnectionPreview(
      at: CGPoint(x: 185, y: 100),
      candidate: .init(nodeID: .init(rawValue: UUID()), frame: frame, segments: segments))
    let bitmap = try render(view)
    let onPath = try #require(bitmap.colorAt(x: 13, y: 20)?.usingColorSpace(.deviceRGB))
    #expect(onPath.alphaComponent > 0.2)
    let offPath = try #require(bitmap.colorAt(x: 13, y: 40))
    #expect(offPath.alphaComponent < 0.01)
  }

  private func render(_ view: NSView) throws -> NSBitmapImageRep {
    let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240,
      pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return bitmap
  }

  @Test func nameLinesWrapsWordsAndCJKWithoutSplittingLatin() {
    let theme = MosaicTheme.standard
    let headline = theme.fontHeadline
    func lines(_ text: String, width: CGFloat = 72, font: NSFont? = nil)
      -> WorkspaceCirclePreviewView.NameLines {
      WorkspaceCirclePreviewView.nameLines(text, width: width, font: font ?? headline)
    }
    let stacked = lines("New Workspace")
    expectNoDifference(stacked.lines, ["New", "Workspace"])
    #expect(!stacked.isTruncated)
    expectNoDifference(lines("Fix timeout").lines, ["Fix timeout"])
    #expect(!lines("Fix timeout").isTruncated)
    let onboard = lines("Onboarding")
    expectNoDifference(onboard.lines, ["Onboarding"])
    #expect(onboard.isTruncated)
    let investigate = lines("Investigate authentication timeout")
    expectNoDifference(investigate.lines.first, "Investigate")
    expectNoDifference(investigate.lines.count, 2)
    #expect(investigate.isTruncated)
    let cjk = lines("认证超时排查与修复")
    expectNoDifference(cjk.lines.count, 2)
    expectNoDifference(cjk.lines.joined(), "认证超时排查与修复")
    #expect(!cjk.isTruncated)
    let compact = lines("Auth timeout", width: 48, font: theme.fontCaptionSemibold)
    expectNoDifference(compact.lines, ["Auth", "timeout"])
    #expect(!compact.isTruncated)
    let clipped = lines("New Workspace", width: 48, font: theme.fontCaptionSemibold)
    expectNoDifference(clipped.lines.first, "New")
    #expect(clipped.isTruncated)
    let numbered = lines("Workspace 1", width: 48, font: theme.fontCaptionSemibold)
    expectNoDifference(numbered.lines, ["Workspace", "1"])
    #expect(numbered.isTruncated)
    expectNoDifference(WorkspaceCirclePreviewView.displayName(""), "Untitled Workspace")
    expectNoDifference(WorkspaceCirclePreviewView.displayName("  "), "Untitled Workspace")
  }

  @Test func captionAppearsOnlyWhenFoldedOrWaiting() {
    func item(
      count: Int = 8, waiting: Int = 0, folded: Bool = false, diameter: CGFloat = 80
    ) -> WorkspaceCirclePreviewView.Item {
      WorkspaceCirclePreviewView.Item(
        workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
        circle: CGRect(x: 80, y: 40, width: diameter, height: diameter),
        name: "Workspace", count: count, waitingCount: waiting, isFolded: folded)
    }
    expectNoDifference(WorkspaceCirclePreviewView.captionText(for: item()),
      WorkspaceCirclePreviewView.CaptionText(tiles: nil, waiting: nil))
    expectNoDifference(WorkspaceCirclePreviewView.captionText(for: item(folded: true)),
      .init(tiles: "8 tiles", waiting: nil))
    expectNoDifference(WorkspaceCirclePreviewView.captionText(for: item(count: 1, folded: true)),
      .init(tiles: "1 tile", waiting: nil))
    expectNoDifference(WorkspaceCirclePreviewView.captionText(for: item(waiting: 2)),
      .init(tiles: nil, waiting: "2 waiting"))
    expectNoDifference(
      WorkspaceCirclePreviewView.captionText(for: item(count: 4, waiting: 1, folded: true)),
      .init(tiles: "4 tiles", waiting: "1 waiting"))
    expectNoDifference(WorkspaceCirclePreviewView.captionText(for: item(count: 0, folded: true)),
      .init(tiles: nil, waiting: nil))
    expectNoDifference(
      WorkspaceCirclePreviewView.captionText(for: item(waiting: 1, diameter: 28)),
      .init(tiles: nil, waiting: nil))
  }

  @Test func truncatedHoverSummaryLeadsWithFullName() {
    let theme = MosaicTheme.standard
    let circle = CGRect(x: 80, y: 40, width: 80, height: 80)
    let long = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: circle, name: "Investigate authentication timeout", count: 2,
      context: "Project")
    let summary = WorkspaceCirclePreviewView.hoverSummary(for: long, theme: theme)
    #expect(summary.hasPrefix("Investigate authentication timeout"))
    #expect(summary.contains("Project"))
    let short = WorkspaceCirclePreviewView.Item(
      workspaceID: long.workspaceID, circle: circle, name: "Workspace", count: 2,
      context: "Project")
    expectNoDifference(WorkspaceCirclePreviewView.hoverSummary(for: short, theme: theme), "Project")
    let empty = WorkspaceCirclePreviewView.Item(
      workspaceID: long.workspaceID, circle: circle, name: "", count: 0)
    expectNoDifference(WorkspaceCirclePreviewView.hoverSummary(for: empty, theme: theme), "")
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func namePixelsUseTextInk(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = try #require(NSAppearance(named: appearance))
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8)
    view.apply(items: [item], theme: .standard)
    let bitmap = try render(view)
    let layout = WorkspaceCirclePreviewView.contentLayout(in: item.circle, theme: .standard)
    var result: Result<Void, Error> = .success(())
    view.appearance?.performAsCurrentDrawingAppearance {
      result = Result {
        let ink = try #require(MosaicPalette.resolved(view.theme.colors.text).usingColorSpace(.deviceRGB))
        var solidPixels = 0
        for y in Int(layout.name.minY)..<Int(layout.name.maxY) {
          for x in Int(layout.name.minX)..<Int(layout.name.maxX) {
            guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
              pixel.alphaComponent > 0.95 else { continue }
            let close = abs(pixel.redComponent - ink.redComponent) < 0.05
              && abs(pixel.greenComponent - ink.greenComponent) < 0.05
              && abs(pixel.blueComponent - ink.blueComponent) < 0.05
            if close { solidPixels += 1 }
          }
        }
        #expect(solidPixels > 20)
      }
    }
    try result.get()
  }
}
#endif
