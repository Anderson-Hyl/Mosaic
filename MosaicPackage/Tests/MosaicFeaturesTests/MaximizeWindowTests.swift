import AppKit
import ComposableArchitecture
import Foundation
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

/// Maximizing re-homes the workspace view into a dedicated screen-sized window
/// — deliberately not the system fullscreen Space and not the zoom button —
/// and hands it back to the split pane on exit. The view tree moves intact,
/// which is what keeps running terminals alive across it.
@MainActor
@Suite(.serialized)
struct MaximizeWindowTests {
  @Test func maximizingMovesTheWorkspaceIntoAScreenSizedWindowAndBack() async throws {
    _ = NSApplication.shared
    let region = CanvasWorkspaceRegion(
      id: UUID(),
      name: "API",
      frame: CanvasRect(x: -200, y: -150, width: 400, height: 300)
    )
    let store = Store(initialState: CanvasFeature.State(workspaces: [region])) {
      CanvasFeature()
    }
    let controller = CanvasWorkspaceViewController(
      store: store,
      terminalSessions: TerminalSessionStore()
    )
    let host = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    host.title = "Mosaic"
    host.isReleasedWhenClosed = false
    host.contentViewController = controller
    host.makeKeyAndOrderFront(nil)
    defer { host.orderOut(nil) }

    func workspaceInPane() -> CanvasWorkspaceNSView? {
      func walk(_ view: NSView) -> CanvasWorkspaceNSView? {
        if let workspace = view as? CanvasWorkspaceNSView { return workspace }
        for subview in view.subviews {
          if let found = walk(subview) { return found }
        }
        return nil
      }
      return walk(controller.view)
    }

    // Tracked by the view itself, not by searching `NSApp.windows`: other
    // suites run concurrently in this process and park windows that also host
    // a `CanvasWorkspaceNSView`, and a global search happily finds theirs.
    let workspace = try #require(workspaceInPane(), "the workspace starts in the split pane")

    store.send(.toggleRegionMaximized(region.id))
    try await waitUntil("the workspace moves to its own window") {
      workspace.window != nil && workspace.window !== host
    }

    let fullscreen = try #require(
      workspace.window,
      "the workspace should have moved into its own window"
    )
    defer { fullscreen.orderOut(nil) }
    // Titled + transparent chrome so Mission Control can snapshot content;
    // pure borderless windows render as empty black plates.
    #expect(fullscreen.styleMask.contains(.titled))
    #expect(fullscreen.styleMask.contains(.fullSizeContentView))
    #expect(fullscreen.isOpaque)
    #expect(!host.isVisible, "empty host shell is hidden from Mission Control")
    let screen = try #require(host.screen ?? NSScreen.main)
    // The whole screen minus the top safe area: on a notched Mac that band
    // belongs to the camera housing and the menu bar, and content placed
    // under it — the workspace header, a fullscreen tile's title strip — is
    // invisible and unclickable.
    let expected = NSRect(
      x: screen.frame.minX,
      y: screen.frame.minY,
      width: screen.frame.width,
      height: screen.frame.height - screen.safeAreaInsets.top
    )
    #expect(fullscreen.frame == expected, "the window covers the screen's usable area")

    store.send(.exitMaximized)
    try await waitUntil("the workspace returns to the pane") { workspace.window === host }
    #expect(!(fullscreen.contentView is CanvasWorkspaceNSView))
    #expect(host.isVisible, "host returns when maximize ends")
  }

  private func waitUntil(
    _ what: String,
    timeout: Duration = .seconds(2),
    _ condition: @MainActor () -> Bool
  ) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(condition(), "timed out waiting until \(what)")
  }
}
