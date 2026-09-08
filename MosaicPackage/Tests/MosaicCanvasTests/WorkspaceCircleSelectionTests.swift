#if DEBUG
import AppKit
import CustomDump
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct WorkspaceCircleSelectionTests {
  private let id = UUID(uuidString: "00000000-0000-4000-8000-000000000971")!

  @Test(arguments: WorkspaceCirclePreviewView.HoverAction.allCases, ["click", "drag", "escape"])
  func hoverActionCommitsOnlyAClick(
    action: WorkspaceCirclePreviewView.HoverAction, gesture: String
  ) throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    defer { window.close() }
    let controller = canvas.workspaceHarnessController
    canvas.apply(snapshot: .init(workspaceDomains: [.init(id: id, name: "Hover", anchor: .zero)],
      nodes: [.init(id: .init(rawValue: id), kind: .note, title: "Member",
        frame: .init(x: 200, y: 100, width: 100, height: 100), workspaceID: id)], viewport: .default), forceViewport: true)
    let preview = controller.circlePreview
    let item = try #require(preview.items.first)
    let rect = try #require(WorkspaceCirclePreviewView.hoverActions(for: item).first { $0.action == action }?.frame)
    let point = CGPoint(x: rect.midX, y: rect.midY)
    expectNoDifference(preview.hoverActionHit(at: point)?.0, nil)
    preview.updateHover(at: point)
    var fit: [UUID] = []
    var fold: [UUID] = []
    var edit: [UUID] = []
    var arrange: [UUID] = []
    canvas.callbacks.workspaceHubNavigationRequested = { fit.append($0) }
    canvas.callbacks.workspaceFoldToggleRequested = { fold.append($0) }
    canvas.callbacks.workspaceIdentityEditRequested = { edit.append($0) }
    canvas.callbacks.workspaceArrangementMenuRequested = { workspaceID, _ in arrange.append(workspaceID) }
    func mouse(_ type: NSEvent.EventType, _ position: CGPoint) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type, location: canvas.convert(position, to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1))
    }
    canvas.mouseDown(with: try mouse(.leftMouseDown, point))
    if gesture == "drag" {
      canvas.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: point.x + 10, y: point.y)))
    } else if gesture == "escape" {
      canvas.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)))
    }
    canvas.mouseUp(with: try mouse(.leftMouseUp, point))
    let expected = gesture == "click" ? [id] : []
    expectNoDifference(fit, action == .fit ? expected : [])
    expectNoDifference(fold, action == .fold ? expected : [])
    expectNoDifference(edit, action == .edit ? expected : [])
    expectNoDifference(arrange, action == .arrange ? expected : [])
    expectNoDifference(preview.connectionPreview, nil)
  }

  @Test(arguments: [false, true])
  func connectionPreviewNeverCommitsAndEscapeDoesNotResume(cancel: Bool) throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    defer { window.close() }
    let controller = canvas.workspaceHarnessController
    canvas.apply(snapshot: .init(workspaceDomains: [.init(id: id, name: "Wire", anchor: .zero)],
      nodes: [], viewport: .default), forceViewport: true)
    let original = canvas.currentSnapshot
    let preview = controller.circlePreview
    preview.updateHover(at: CGPoint(x: 400, y: 300))
    let item = try #require(preview.items.first)
    let handle = try #require(WorkspaceCirclePreviewView.connectionHandle(for: item))
    var commits = 0
    controller.onWorkspaceMembershipAssigned = { _, _, _ in commits += 1 }
    controller.onWorkspaceAnchorCommitted = { _, _, _ in commits += 1 }
    func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
    }
    canvas.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: handle.midX, y: handle.midY)))
    expectNoDifference(preview.connectionPreview?.workspaceID, id)
    let end = CGPoint(x: 600, y: 400)
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, end))
    expectNoDifference(preview.connectionPreview?.pointer, end)
    if cancel {
      canvas.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)))
      canvas.mouseDragged(with: try mouse(.leftMouseDragged, end))
      expectNoDifference(preview.connectionPreview, nil)
    } else {
      let target = CanvasPoint(x: 200, y: 100)
      expectNoDifference(canvas.finishCircleConnectionPreview(at: end), .blank(workspaceID: id, point: target))
      var requested: [CanvasPoint] = []
      canvas.callbacks.circleWireCreateTileRequested = { kind, agent, point, workspaceID in
        expectNoDifference(kind, .note)
        expectNoDifference(agent, nil)
        expectNoDifference(workspaceID, self.id)
        requested.append(point)
      }
      canvas.selectCircleWireCreateItem("note", workspaceID: id, point: target)
      expectNoDifference(requested, [target])
      canvas.selectCircleWireCreateItem("web", workspaceID: id, point: target)
      expectNoDifference(requested, [target])
    }
    canvas.mouseUp(with: try mouse(.leftMouseUp, end))
    expectNoDifference(preview.connectionPreview, nil)
    expectNoDifference(commits, 0)
    expectNoDifference(canvas.currentSnapshot, original)
  }

  @Test func synthesizedHoverLightsTheHubLikeAPointer() throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    defer { window.close() }
    let free = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000978")!),
      kind: .note, title: "Free", frame: .init(x: 150, y: 50, width: 120, height: 80))
    canvas.apply(snapshot: .init(workspaceDomains: [.init(id: id, name: "Wire", anchor: .zero)],
      nodes: [free], viewport: .default), forceViewport: true)
    let center = canvas.viewPoint(forWorld: .zero)
    expectNoDifference(canvas.synthesizePointerHover(at: center), id)
    let preview = canvas.workspaceHarnessController.circlePreview
    let item = try #require(preview.items.first)
    #expect(WorkspaceCirclePreviewView.connectionHandle(for: item) != nil)
    // Over a tile the pointer is the tile's; off the circle nothing is lit.
    expectNoDifference(canvas.synthesizePointerHover(at: canvas.viewPoint(forWorld: CanvasPoint(x: 210, y: 90))), nil)
    expectNoDifference(canvas.synthesizePointerHover(at: CGPoint(x: 20, y: 20)), nil)
    // A window that grows after install must grow the hover surface with it.
    window.setContentSize(CGSize(width: 1600, height: 1000))
    canvas.layoutSubtreeIfNeeded()
    expectNoDifference(preview.bounds.size, canvas.bounds.size)
    let far = canvas.viewPoint(forWorld: .zero)
    #expect(far.x > 700 && far.y > 400)
    expectNoDifference(canvas.synthesizePointerHover(at: far), id)
  }

  @Test(arguments: ["connect", "member", "escape"])
  func connectionPreviewOverFreeTileIsPendingConnectUntilRelease(gesture: String) throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    defer { window.close() }
    let controller = canvas.workspaceHarnessController
    let other = UUID(uuidString: "00000000-0000-4000-8000-000000000975")!
    let free = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000976")!),
      kind: .terminal, title: "Free", frame: .init(x: 150, y: 50, width: 120, height: 80))
    let member = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000977")!),
      kind: .note, title: "Member", frame: .init(x: -300, y: 50, width: 120, height: 80), workspaceID: other)
    canvas.apply(snapshot: .init(workspaceDomains: [
      .init(id: id, name: "Wire", anchor: .zero),
      .init(id: other, name: "Other", anchor: CanvasPoint(x: -300, y: -200)),
    ], nodes: [free, member], viewport: .default), forceViewport: true)
    let original = canvas.currentSnapshot
    let preview = controller.circlePreview
    preview.updateHover(at: CGPoint(x: 400, y: 300))
    let item = try #require(preview.items.first { $0.workspaceID == id })
    let handle = try #require(WorkspaceCirclePreviewView.connectionHandle(for: item))
    var commits = 0
    controller.onWorkspaceMembershipAssigned = { _, _, _ in commits += 1 }
    var created = 0
    canvas.callbacks.circleWireCreateTileRequested = { _, _, _, _ in created += 1 }
    var connected: [(CanvasNodeID, UUID)] = []
    canvas.callbacks.circleWireConnectTileRequested = { connected.append(($0, $1)) }
    func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
    }
    let overFree = CGPoint(x: 600, y: 400)
    let overMember = CGPoint(x: 160, y: 400)
    canvas.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: handle.midX, y: handle.midY)))
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, overFree))
    let pending = try #require(preview.connectionPreview)
    expectNoDifference(pending.workspaceID, id)
    expectNoDifference(pending.pointer, overFree)
    expectNoDifference(pending.candidate?.nodeID, free.id)
    expectNoDifference(pending.candidate?.frame, CGRect(x: 550, y: 350, width: 120, height: 80))
    #expect(!(pending.candidate?.segments.isEmpty ?? true))
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 600, y: 150)))
    expectNoDifference(preview.connectionPreview?.candidate, nil)
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, overMember))
    expectNoDifference(preview.connectionPreview?.candidate, nil)
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, overFree))
    expectNoDifference(preview.connectionPreview?.candidate?.nodeID, free.id)
    expectNoDifference(preview.connectionPreview?.candidate?.frame, CGRect(x: 550, y: 350, width: 120, height: 80))
    #expect(!(preview.connectionPreview?.candidate?.segments.isEmpty ?? true))
    switch gesture {
    case "connect":
      canvas.mouseUp(with: try mouse(.leftMouseUp, overFree))
      expectNoDifference(connected.map(\.0), [free.id])
      expectNoDifference(connected.map(\.1), [id])
    case "member":
      canvas.mouseDragged(with: try mouse(.leftMouseDragged, overMember))
      canvas.mouseUp(with: try mouse(.leftMouseUp, overMember))
      expectNoDifference(connected.isEmpty, true)
    default:
      canvas.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)))
      canvas.mouseDragged(with: try mouse(.leftMouseDragged, overFree))
      expectNoDifference(preview.connectionPreview, nil)
      canvas.mouseUp(with: try mouse(.leftMouseUp, overFree))
      expectNoDifference(connected.isEmpty, true)
    }
    expectNoDifference(preview.connectionPreview, nil)
    expectNoDifference(created, 0)
    expectNoDifference(commits, 0)
    expectNoDifference(canvas.currentSnapshot, original)
  }

  @Test(arguments: ["connect", "member", "escape", "click"])
  func draggingAFreeTileOntoTheHubConnectsUntilRelease(gesture: String) throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    defer { window.close() }
    let other = UUID(uuidString: "00000000-0000-4000-8000-000000000975")!
    let free = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000976")!),
      kind: .terminal, title: "Free", frame: .init(x: 150, y: 50, width: 120, height: 80))
    let member = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000977")!),
      kind: .note, title: "Member", frame: .init(x: -300, y: 50, width: 120, height: 80), workspaceID: other)
    canvas.apply(snapshot: .init(workspaceDomains: [
      .init(id: id, name: "Wire", anchor: .zero),
      .init(id: other, name: "Other", anchor: CanvasPoint(x: -300, y: -200)),
    ], nodes: [free, member], viewport: .default), forceViewport: true)
    let preview = canvas.workspaceHarnessController.circlePreview
    var connected: [([CanvasNodeID], UUID, [CanvasNodeFrameUpdate])] = []
    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks.circleHubDropConnectRequested = { connected.append(($0, $1, $2)) }
    canvas.callbacks.nodesMoved = { moved = $0 }
    canvas.callbacks.circleWireConnectTileRequested = { _, _ in Issue.record("wire connect") }
    func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
    }
    let overHub = canvas.viewPoint(forWorld: .zero)
    let overFree = canvas.viewPoint(forWorld: free.frame.center)
    let overMember = canvas.viewPoint(forWorld: member.frame.center)
    let start = gesture == "member" ? overMember : overFree
    canvas.mouseDown(with: try mouse(.leftMouseDown, start))
    if gesture != "click" {
      canvas.mouseDragged(with: try mouse(.leftMouseDragged, overHub))
      expectNoDifference(preview.hubDropTargetID, gesture == "member" ? nil : id)
    }
    if gesture == "escape" {
      canvas.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)))
      expectNoDifference(preview.hubDropTargetID, nil)
    }
    canvas.mouseUp(with: try mouse(.leftMouseUp, gesture == "click" ? start : overHub))
    expectNoDifference(preview.hubDropTargetID, nil)
    switch gesture {
    case "connect":
      expectNoDifference(connected.map(\.0), [[free.id]])
      expectNoDifference(connected.map(\.1), [id])
      #expect(!(connected.first?.2.isEmpty ?? true))
      expectNoDifference(moved.isEmpty, true)
      expectNoDifference(canvas.currentSnapshot.nodes.first { $0.id == free.id }?.workspaceID, nil)
    case "member":
      expectNoDifference(connected.isEmpty, true)
      #expect(moved.contains { $0.id == member.id })
    case "escape":
      expectNoDifference(connected.isEmpty, true)
      #expect(moved.contains { $0.id == free.id })
    default:
      expectNoDifference(connected.isEmpty, true)
      expectNoDifference(moved.isEmpty, true)
      expectNoDifference(canvas.currentSnapshot.nodes.first { $0.id == free.id }?.frame, free.frame)
    }
  }

  @Test(arguments: ["hub", "tile", "drag"])
  func overviewClickPicksTheHubWithoutInPlaceSelection(gesture: String) throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    defer { window.close() }
    let free = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000978")!),
      kind: .note, title: "Free", frame: .init(x: 150, y: 50, width: 120, height: 80))
    let member = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000979")!),
      kind: .note, title: "Member", frame: .init(x: 200, y: 0, width: 100, height: 80), workspaceID: id)
    canvas.apply(snapshot: .init(workspaceDomains: [.init(id: id, name: "Hub", anchor: .zero)],
      nodes: [free, member], viewport: .default, isOverviewing: true), forceViewport: true)
    var hubs: [UUID] = []
    var tiles: [CanvasNodeID] = []
    var selected: [UUID] = []
    canvas.callbacks.overviewWorkspacePickRequested = { hubs.append($0) }
    canvas.callbacks.overviewPickRequested = { tiles.append($0) }
    canvas.workspaceHarnessController.onWorkspaceSelected = { selected.append($0) }
    func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
    }
    let overHub = canvas.viewPoint(forWorld: .zero)
    let overFree = canvas.viewPoint(forWorld: free.frame.center)
    let start = gesture == "tile" ? overFree : overHub
    canvas.mouseDown(with: try mouse(.leftMouseDown, start))
    if gesture == "drag" {
      canvas.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: start.x + 12, y: start.y)))
    }
    canvas.mouseUp(with: try mouse(.leftMouseUp, gesture == "drag" ? CGPoint(x: start.x + 12, y: start.y) : start))
    expectNoDifference(hubs, gesture == "hub" ? [id] : [])
    expectNoDifference(tiles, gesture == "tile" ? [free.id] : [])
    expectNoDifference(selected, [])
  }

  @Test func accessibleCircleHasStableIdentityAndSeparateSelectAndFit() throws {
    let controller = WorkspaceHarnessController()
    let host = NSView(frame: .init(x: 0, y: 0, width: 800, height: 600))
    controller.install(in: host)
    defer { controller.uninstall() }
    controller.apply(workspaces: [.init(id: id, name: "Accessible", anchor: .zero)], nodes: [])
    controller.project(viewport: .default, viewSize: .init(width: 800, height: 600))
    let element = try #require(controller.circlePreview.accessibilityChildren()?.first as? NSAccessibilityElement)
    expectNoDifference(element.accessibilityLabel(), "Accessible, 0 tiles, 0 waiting")
    expectNoDifference(element.accessibilityRole(), .button)
    expectNoDifference(element.accessibilityFrameInParentSpace(), CGRect(x: 360, y: 260, width: 80, height: 80))
    var selected: [UUID] = []
    var navigated: [UUID] = []
    controller.onWorkspaceSelected = { selected.append($0) }
    controller.onWorkspaceNavigationRequested = { navigated.append($0) }
    #expect(element.accessibilityPerformPress())
    expectNoDifference(selected, [id])
    expectNoDifference(navigated, [])
    let fit = try #require(element.accessibilityCustomActions()?.first)
    #expect(fit.handler?() == true)
    expectNoDifference(navigated, [id])
    controller.presentation = .init(expandedWorkspaceID: id)
    controller.project(viewport: .init(center: .init(x: 20, y: 0)), viewSize: .init(width: 800, height: 600))
    let updated = try #require(controller.circlePreview.accessibilityChildren()?.first as? NSAccessibilityElement)
    #expect(updated === element)
    expectNoDifference(element.accessibilityValue() as? String, "Selected")
    expectNoDifference(element.accessibilityFrameInParentSpace().minX, 340)
    controller.project(viewport: .default, viewSize: .init(width: 800, height: 600), isOverviewing: true)
    expectNoDifference(controller.circleHubHit(at: CGPoint(x: 400, y: 300)), nil)
    expectNoDifference(controller.overviewCircleHubHit(at: CGPoint(x: 400, y: 300)), id)
    #expect(controller.circlePreview.accessibilityChildren()?.isEmpty == true)
    #expect(!element.accessibilityPerformPress())
    #expect(fit.handler?() == false)
    controller.apply(workspaces: [], nodes: [])
    #expect(!element.accessibilityPerformPress())
    expectNoDifference(selected, [id])
  }

  @Test func circleKeyboardTraversalUsesCanonicalOrderAndDoesNotStealFocusOnRefresh() throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    defer { window.close() }
    let controller = canvas.workspaceHarnessController
    let nodes = (0..<2).map { index in
      CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000098\(index)")!),
        kind: .note, title: "Member", frame: .init(x: 180, y: Double(index) * 140, width: 160, height: 100),
        workspaceID: id)
    }
    canvas.apply(snapshot: .init(workspaceDomains: [.init(id: id, name: "Keys", anchor: .zero)],
      nodes: nodes, viewport: .default), forceViewport: true)
    canvas.workspaceHubPresentation = .init(expandedWorkspaceID: id)
    let order = try #require(controller.worldScene.expandedLayouts[id]?.memberIDs)
    var navigated: [CanvasNodeID] = []
    controller.onMemberNavigationRequested = { _, member in navigated.append(member) }
    #expect(controller.claimNavigationFocus())
    #expect(window.firstResponder === canvas)
    for flags: NSEvent.ModifierFlags in [[], [], [], .shift] {
      let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
        timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\t",
        charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
      canvas.keyDown(with: event)
    }
    expectNoDifference(navigated, [order[0], order[1], order[0], order[1]])
    let editor = NSTextView(frame: .init(x: 0, y: 0, width: 100, height: 50))
    canvas.addSubview(editor)
    #expect(window.makeFirstResponder(editor))
    controller.project(viewport: .default, viewSize: .init(width: 800, height: 600))
    #expect(window.firstResponder === editor)
    controller.project(viewport: .init(zoom: 0.2), viewSize: .init(width: 800, height: 600))
    #expect(!controller.traverseCircleHub(backwards: false))
    controller.circleAggregatedWorkspaceIDs = [id]
    controller.project(viewport: .init(zoom: 0.2), viewSize: .init(width: 800, height: 600))
    #expect(controller.traverseCircleHub(backwards: true))
    controller.project(viewport: .default, viewSize: .init(width: 800, height: 600), isOverviewing: true)
    #expect(!controller.traverseCircleHub(backwards: false))
    controller.presentation = .empty
    #expect(!controller.claimNavigationFocus())
  }

  @Test func optionDragKeepsHubInSyncWithCanvasMemberPreview() throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let workspace = CanvasWorkspace(id: id, name: "Drag", anchor: .zero)
    let node = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000973")!),
      kind: .note, title: "Member", frame: .init(x: 180, y: 0, width: 160, height: 100), workspaceID: id)
    canvas.apply(snapshot: .init(workspaceDomains: [workspace], nodes: [node], viewport: .default),
      forceViewport: true)
    let controller = canvas.workspaceHarnessController
    #expect(controller.beginCircleHubDrag(id, movesMembers: true))
    for delta in [20.0, 40, 60] {
      controller.updateCircleHubDrag(id, delta: CGPoint(x: delta, y: 0))
      expectNoDifference(controller.workspaceValues.first?.anchor, CanvasPoint(x: delta, y: 0))
      expectNoDifference(controller.circlePreview.items.first?.circle.midX, 400 + delta)
      expectNoDifference(canvas.currentSnapshot.nodes.first?.frame.origin.x, 180 + delta)
      // The domain anchor remains uncommitted throughout the gesture.
      expectNoDifference(canvas.currentSnapshot.workspaces.first?.workspace.anchor, .zero)
    }
    #expect(controller.cancelActiveHubDrag())
    expectNoDifference(controller.workspaceValues, [workspace])
    expectNoDifference(canvas.currentSnapshot.nodes, [node])
    expectNoDifference(controller.circlePreview.items.first?.circle.midX, 400)
  }

  @Test(arguments: [false, true])
  func dragPreservesMembershipAndSupportsCancel(movesMembers: Bool) throws {
    let controller = WorkspaceHarnessController()
    let host = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    controller.install(in: host)
    defer { controller.uninstall() }
    let workspace = CanvasWorkspace(id: id, name: "Drag", anchor: .zero)
    let node = CanvasNode(id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000972")!),
      kind: .note, title: "Member", frame: .init(x: 180, y: 0, width: 160, height: 100), workspaceID: id)
    controller.apply(workspaces: [workspace], nodes: [node])
    controller.project(viewport: .init(zoom: 0.5), viewSize: .init(width: 800, height: 600))
    let connection = ConnectionID(workspaceID: id, nodeID: node.id)
    let originalRoute = controller.circleRouteCache.entries[connection]?.result
    var commits = 0
    var committedAnchor: CanvasPoint?
    var committedMembers: [CanvasNodeFrameUpdate] = []
    controller.onWorkspaceAnchorCommitted = { _, anchor, updates in
      commits += 1
      committedAnchor = anchor
      committedMembers = updates
    }
    #expect(controller.beginCircleHubDrag(id, movesMembers: movesMembers))
    controller.updateCircleHubDrag(id, delta: CGPoint(x: 30, y: 20))
    expectNoDifference(controller.workspaceValues.first?.anchor, CanvasPoint(x: 60, y: 40))
    if case let .routed(before) = originalRoute, case let .routed(during) = controller.circleRouteCache.entries[connection]?.result {
      #expect(during.hubPoint != before.hubPoint || during.tilePoint != before.tilePoint || during.tileEdge != before.tileEdge)
    } else {
      #expect(controller.circleRouteCache.entries[connection]?.result != originalRoute)
    }
    var moved = node
    if movesMembers { moved.frame = node.frame.offset(by: .init(x: 60, y: 40)) }
    expectNoDifference(controller.nodes, [moved])
    expectNoDifference(commits, 0)
    #expect(controller.cancelActiveHubDrag())
    expectNoDifference(controller.workspaceValues, [workspace])
    expectNoDifference(controller.nodes, [node])
    if case let .routed(before) = originalRoute, case let .routed(after) = controller.circleRouteCache.entries[connection]?.result {
      expectNoDifference(after.hubPoint, before.hubPoint)
      expectNoDifference(after.tilePoint, before.tilePoint)
      expectNoDifference(after.tileEdge, before.tileEdge)
    } else {
      expectNoDifference(controller.circleRouteCache.entries[connection]?.result, originalRoute)
    }
    expectNoDifference(commits, 0)
    // Folded members participate in Option movement, although not presented.
    var folded = workspace
    folded.isFolded = true
    controller.apply(workspaces: [folded], nodes: [node])
    #expect(controller.beginCircleHubDrag(id, movesMembers: movesMembers))
    controller.updateCircleHubDrag(id, delta: CGPoint(x: 30, y: 20))
    controller.finishCircleHubDrag(id)
    controller.finishCircleHubDrag(id)
    expectNoDifference(commits, 1)
    expectNoDifference(committedAnchor, CanvasPoint(x: 60, y: 40))
    expectNoDifference(committedMembers, movesMembers ? [.init(id: node.id, frame: moved.frame)] : [])
  }

  @Test func circleHitUsesDrawnGeometryAndSelectionDoesNotNavigate() {
    let controller = WorkspaceHarnessController()
    let host = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    controller.install(in: host)
    defer { controller.uninstall() }
    controller.apply(workspaces: [.init(id: id, name: "Circle", anchor: .zero)], nodes: [])
    controller.project(viewport: .default, viewSize: .init(width: 800, height: 600))
    expectNoDifference(controller.circleHubHit(at: CGPoint(x: 400, y: 300)), id)
    expectNoDifference(controller.circleHubHit(at: CGPoint(x: 439, y: 339)), nil)
    expectNoDifference(controller.circleHubHit(at: CGPoint(x: 400, y: 350)), nil)
    var selected: [UUID] = []
    var navigated: [UUID] = []
    controller.onWorkspaceSelected = { selected.append($0) }
    controller.onWorkspaceNavigationRequested = { navigated.append($0) }
    controller.activateCircleHub(id, navigate: false)
    expectNoDifference(selected, [id])
    expectNoDifference(navigated, [])
    controller.presentation = .init(expandedWorkspaceID: id)
    #expect(controller.circlePreview.items.first?.isSelected == true)
    controller.activateCircleHub(id, navigate: true)
    expectNoDifference(navigated, [id])
    controller.circleAggregatedWorkspaceIDs = [id]
    controller.project(viewport: .init(zoom: 0.2), viewSize: .init(width: 800, height: 600))
    expectNoDifference(controller.circleHubHit(at: CGPoint(x: 426, y: 300)), id)
    expectNoDifference(controller.circleHubHit(at: CGPoint(x: 429, y: 300)), nil)
    controller.isEnabled = false
    expectNoDifference(controller.circleHubHit(at: CGPoint(x: 400, y: 300)), nil)
    controller.activateCircleHub(id, navigate: true)
    expectNoDifference(navigated, [id])
  }

  @Test func canvasClickCancelDragAndReturnRespectExistingContracts() throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    defer { window.close() }
    let snapshot = CanvasSceneSnapshot(workspaceDomains: [.init(id: id, name: "Circle", anchor: .zero)],
      nodes: [], viewport: .default)
    canvas.apply(snapshot: snapshot, forceViewport: true)
    var selected: [UUID] = []
    var navigated: [UUID] = []
    canvas.callbacks.workspaceHubSelected = { selected.append($0) }
    canvas.callbacks.workspaceHubNavigationRequested = { navigated.append($0) }
    func mouse(_ type: NSEvent.EventType, x: CGFloat = 400, count: Int = 1) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type, location: canvas.convert(CGPoint(x: x, y: 300), to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: count, pressure: type == .leftMouseUp ? 0 : 1))
    }
    func key(_ code: UInt16, repeatKey: Bool = false) throws -> NSEvent {
      try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
        isARepeat: repeatKey, keyCode: code))
    }
    for count in [1, 2, 3] {
      canvas.mouseDown(with: try mouse(.leftMouseDown, count: count))
      canvas.mouseUp(with: try mouse(.leftMouseUp, count: count))
    }
    expectNoDifference(selected, [id])
    expectNoDifference(navigated, [id])
    canvas.mouseDown(with: try mouse(.leftMouseDown))
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, x: 410))
    canvas.mouseUp(with: try mouse(.leftMouseUp))
    canvas.mouseDown(with: try mouse(.leftMouseDown))
    canvas.keyDown(with: try key(53))
    canvas.mouseUp(with: try mouse(.leftMouseUp))
    expectNoDifference(selected, [id])
    expectNoDifference(canvas.currentSnapshot.viewport, snapshot.viewport)
    canvas.workspaceHubPresentation = .init(expandedWorkspaceID: id)
    canvas.keyDown(with: try key(36))
    canvas.keyDown(with: try key(76))
    canvas.keyDown(with: try key(36, repeatKey: true))
    expectNoDifference(navigated, [id, id, id])
    // A presented tile over the circle must retain pointer priority.
    var overlapping = snapshot
    overlapping.nodes = [.init(kind: .note, title: "Foreground",
      frame: .init(x: -60, y: -40, width: 120, height: 80))]
    canvas.apply(snapshot: overlapping, forceViewport: true)
    canvas.mouseDown(with: try mouse(.leftMouseDown))
    canvas.mouseUp(with: try mouse(.leftMouseUp))
    expectNoDifference(selected, [id])
  }
}
#endif
