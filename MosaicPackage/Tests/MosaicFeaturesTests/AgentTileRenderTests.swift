import AppKit
import ComposableArchitecture
import MosaicCanvas
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

/// The app path, not the unit path: create an agent tile through the reducer at
/// a point on a populated canvas, then render that state the way the real
/// controller does.
@MainActor
@Suite(.serialized)
struct AgentTileRenderTests {
  private func makeCanvas(
    sessions: TerminalSessionStore
  ) -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
    let factory = DefaultCanvasNodeContentFactory(terminalSessions: sessions)
    factory.workingDirectoryForNode = { _ in NSTemporaryDirectory() }
    canvas.contentFactory = factory
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    return (window, canvas)
  }

  private var shell: TerminalSessionStore.Configuration {
    .init(executable: "/bin/cat", arguments: [], workingDirectory: NSTemporaryDirectory())
  }

  private func hostViews(in canvas: InfiniteCanvasNSView) -> [NSView] {
    canvas.subviews
      .flatMap { [$0] + $0.subviews }
      .filter { String(describing: type(of: $0)).contains("CanvasNodeHostView") }
  }

  @Test func anAgentTileCreatedOnAPopulatedCanvasIsDrawn() async {
    let store: StoreOf<CanvasFeature> = Store(
      initialState: CanvasFeature.State(
        nodes: [
          CanvasNode(
            kind: .note,
            title: "Readme",
            frame: CanvasRect(x: -300, y: -200, width: 240, height: 160),
            content: "hello"
          )
        ],
        workspaces: [
          CanvasWorkspacePresentation(
            id: UUID(1),
            name: "Project",
            directoryPath: NSTemporaryDirectory(),
            frame: CanvasRect(x: -400, y: -300, width: 600, height: 400),
            layout: .halves
          )
        ],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    ) {
      CanvasFeature()
    } withDependencies: {
      $0.uuid = .incrementing
    }

    let sessions = TerminalSessionStore(configuration: shell)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }

    canvas.apply(snapshot: store.sceneSnapshot, forceViewport: true)
    let before = hostViews(in: canvas).count

    // Well outside the region, like a right-click on open canvas.
    store.send(.createTile(kind: .agent, at: CanvasPoint(x: 250, y: 220), agent: .claude))
    canvas.apply(snapshot: store.sceneSnapshot, forceViewport: true)
    canvas.layoutSubtreeIfNeeded()

    let agent = store.nodes.first { $0.kind == .agent }
    #expect(agent != nil, "the reducer should have created the tile")
    #expect(
      hostViews(in: canvas).count == before + 1,
      """
      the agent tile is in state but the canvas drew no view for it — \
      that is exactly what the app shows.
      """
    )

    func containsTerminal(_ view: NSView) -> Bool {
      String(describing: type(of: view)).contains("TerminalNodeView")
        || view.subviews.contains(where: containsTerminal)
    }
    #expect(
      hostViews(in: canvas).contains(where: containsTerminal),
      "an agent tile must render as a terminal"
    )

    if let id = agent?.id {
      _ = await Task.yield()
      #expect(sessions.hasSession(for: id), "a focused agent tile should start its shell")
    }
  }
}
