import AppKit
import ComposableArchitecture
import CustomDump
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
@Suite(.serialized)
struct WorkspaceHubSelectionViewTests {
  @Test
  func selectionClaimsHubKeyboardFocusWithoutMovingTheCamera() throws {
    _ = NSApplication.shared
    let workspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000801")!
    let workspace = CanvasWorkspace(id: workspaceID, name: "Project", anchor: .zero)
    let store = Store(initialState: CanvasFeature.State(workspaceDomains: [workspace])) {
      CanvasFeature()
    }
    let controller = CanvasWorkspaceViewController(
      store: store,
      terminalSessions: TerminalSessionStore()
    )
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 1_000, height: 700),
      styleMask: [.titled], backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentViewController = controller
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }

    func findCanvas(in view: NSView) -> InfiniteCanvasNSView? {
      if let canvas = view as? InfiniteCanvasNSView { return canvas }
      return view.subviews.lazy.compactMap { findCanvas(in: $0) }.first
    }
    let canvas = try #require(findCanvas(in: controller.view))
    canvas.workspaceHarnessController.circlePreviewEnabled = false
    canvas.apply(snapshot: store.sceneSnapshot, forceViewport: true)
    window.layoutIfNeeded()
    let hub = try #require(canvas.workspaceHarnessController.visibleHubViews.first)
    let initialViewport = canvas.cameraViewport
    let originalWorkspaces = store.workspaceDomains
    var selected: [UUID] = []
    var navigated: [UUID] = []
    controller.onWorkspaceHubSelected = { [weak controller] id in
      selected.append(id)
      controller?.applyWorkspaceHubPresentation(
        WorkspaceHubRuntimePresentation(activeWorkspaceID: id, expandedWorkspaceID: id),
        claimNavigationFocus: true
      )
    }
    controller.onWorkspaceHubNavigationRequested = { navigated.append($0) }

    let point = hub.convert(CGPoint(x: 20, y: hub.bounds.midY), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1
      ))
      if type == .leftMouseDown { hub.mouseDown(with: event) }
      else { hub.mouseUp(with: event) }
    }
    expectNoDifference(selected, [workspaceID])
    #expect(navigated.isEmpty)
    expectNoDifference(canvas.cameraViewport, initialViewport)
    expectNoDifference(store.workspaceDomains, originalWorkspaces)
    #expect(window.firstResponder === hub)

    let enter = try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil,
      characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
    ))
    hub.keyDown(with: enter)
    expectNoDifference(navigated, [workspaceID])

    // An unrelated observation refresh must not steal focus back from the canvas.
    #expect(window.makeFirstResponder(canvas))
    controller.applyWorkspaceHubPresentation(
      WorkspaceHubRuntimePresentation(activeWorkspaceID: workspaceID, expandedWorkspaceID: workspaceID)
    )
    #expect(window.firstResponder === canvas)
    expectNoDifference(canvas.cameraViewport, initialViewport)
  }
}
