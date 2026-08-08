import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Can a terminal tile survive viewport culling?
///
/// A stateful stand-in stands for the terminal here: it carries a sessionID the
/// way a real terminal carries a PTY and its scrollback. These tests record what
/// the canvas does when a tile leaves the visible rect.
@MainActor
@Suite(.serialized)
struct ViewportCullingTests {
  /// Stands for non-disposable content: lose the instance, lose the session.
  final class StatefulContentView: NSView {
    let sessionID: Int

    init(sessionID: Int) {
      self.sessionID = sessionID
      super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }
  }

  @MainActor
  final class SpyFactory: CanvasNodeContentFactory {
    private(set) var makeCount = 0
    private(set) var madeSessionIDs: [Int] = []
    /// Weak, so a test can prove the view is actually released once the canvas lets go.
    private(set) weak var lastMadeView: StatefulContentView?
    /// Opt in only when a test needs the views alive; otherwise the spy pins them.
    var retainsViews = false
    private var retained: [StatefulContentView] = []

    func makeContentView(for node: CanvasNode, tier: NodeRenderTier) -> NSView {
      makeCount += 1
      let view = StatefulContentView(sessionID: makeCount)
      madeSessionIDs.append(makeCount)
      lastMadeView = view
      if retainsViews { retained.append(view) }
      return view
    }

    func updateContentView(_ view: NSView, node: CanvasNode, tier: NodeRenderTier) {}

    var retainedViews: [StatefulContentView] { retained }
  }

  private func makeCanvas() -> (NSWindow, InfiniteCanvasNSView, SpyFactory, CanvasNode) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false

    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    let factory = SpyFactory()
    canvas.contentFactory = factory
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()

    let node = CanvasNode(
      kind: .terminal,
      title: "Repo shell",
      frame: CanvasRect(x: -100, y: -60, width: 200, height: 120)
    )
    return (window, canvas, factory, node)
  }

  /// Canvas centred on the world origin: the tile is visible.
  private var nearViewport: CanvasViewport {
    CanvasViewport(center: .zero, zoom: 1)
  }

  /// Centre panned far away: the tile falls outside the visible rect, 64pt padding included.
  private var farViewport: CanvasViewport {
    CanvasViewport(center: CanvasPoint(x: 5_000, y: 5_000), zoom: 1)
  }

  @Test func contentLeavesTheWindowWhenTileIsCulled() {
    let (window, canvas, factory, node) = makeCanvas()
    defer { window.orderOut(nil) }
    factory.retainsViews = true

    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: nearViewport),
      forceViewport: true
    )
    #expect(factory.makeCount == 1, "a visible tile should have built its content view")
    let firstView = factory.retainedViews[0]
    #expect(firstView.window != nil)

    // Pan far away so the tile leaves the visible rect.
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: farViewport),
      forceViewport: true
    )

    // Note: it is the *host* that gets detached, so the content view keeps its
    // superview and only `window` goes nil.
    #expect(
      firstView.superview != nil,
      "content stays attached to its host — the canvas detaches the whole host subtree"
    )
    #expect(
      firstView.window == nil,
      "the subtree has left the window — for a terminal, the canvas has let go of it"
    )
  }

  @Test func contentIsReleasedOnceTheCanvasLetsGo() {
    weak var weakContent: StatefulContentView?

    autoreleasepool {
      let (window, canvas, factory, node) = makeCanvas()
      defer { window.orderOut(nil) }

      canvas.apply(
        snapshot: CanvasSceneSnapshot(nodes: [node], viewport: nearViewport),
        forceViewport: true
      )
      weakContent = factory.lastMadeView
      #expect(weakContent != nil)

      canvas.apply(
        snapshot: CanvasSceneSnapshot(nodes: [node], viewport: farViewport),
        forceViewport: true
      )
    }

    #expect(
      weakContent == nil,
      "the canvas is the only owner, so culling releases it — a terminal would lose its PTY and scrollback right here"
    )
  }

  @Test func tileReturningToViewportGetsAFreshInstance() {
    let (window, canvas, factory, node) = makeCanvas()
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: nearViewport),
      forceViewport: true
    )
    let firstSessionID = factory.madeSessionIDs[0]

    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: farViewport),
      forceViewport: true
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: nearViewport),
      forceViewport: true
    )

    #expect(factory.makeCount == 2, "returning to the viewport rebuilds the content view")
    let secondSessionID = factory.madeSessionIDs[1]
    #expect(
      secondSessionID != firstSessionID,
      "a brand new session came back (\(firstSessionID) → \(secondSessionID)); the old state is unrecoverable"
    )
  }

  /// Culling only consults the visible rect; node kind is irrelevant, so
  /// terminals get no special treatment.
  @Test func cullingIgnoresNodeKind() {
    let (window, canvas, factory, _) = makeCanvas()
    defer { window.orderOut(nil) }
    factory.retainsViews = true

    let terminal = CanvasNode(
      kind: .terminal,
      title: "shell",
      frame: CanvasRect(x: -100, y: -60, width: 200, height: 120)
    )
    let note = CanvasNode(
      kind: .note,
      title: "note",
      frame: CanvasRect(x: 200, y: -60, width: 200, height: 120)
    )

    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [terminal, note], viewport: nearViewport),
      forceViewport: true
    )
    #expect(factory.makeCount == 2)

    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [terminal, note], viewport: farViewport),
      forceViewport: true
    )
    #expect(
      factory.retainedViews.allSatisfy { $0.window == nil },
      "both kinds were culled alike — terminals are not treated specially"
    )
  }

  /// How far is far enough? Pins the current boundary so a change in behaviour
  /// shows up here.
  @Test func cullBoundaryIsVisibleRectPlus64pt() {
    let (window, canvas, factory, _) = makeCanvas()
    defer { window.orderOut(nil) }

    // 800x600 viewport at zoom 1 → visible world rect is roughly x ∈ [-400, 400].
    // Just past the right edge, so the 64pt padding should still keep it alive.
    let justOutside = CanvasNode(
      kind: .terminal,
      title: "edge",
      frame: CanvasRect(x: 410, y: -60, width: 40, height: 120)
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [justOutside], viewport: nearViewport),
      forceViewport: true
    )
    #expect(factory.makeCount == 1, "inside the padding, so it should still be alive")
    #expect(factory.lastMadeView?.window != nil)
  }
}
