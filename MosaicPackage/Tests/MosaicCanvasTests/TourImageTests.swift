import AppKit
import MosaicComponents
import MosaicCore
import SnapshotTesting
import Testing

@testable import MosaicCanvas

/// Art for the tour slides, rendered from the real canvas rather than drawn by
/// hand, so a chrome change shows up here before it ships in the tour.
///
/// Recorded PNGs land in `__Snapshots__/TourImageTests/`; `Scripts/tour-images`
/// copies them into `Mosaic/Assets.xcassets`.
@MainActor
@Suite(.serialized)
struct TourImageTests {
  /// Rendering a canvas pixel-for-pixel is machine-specific, so the slides are
  /// cut on request rather than asserted on every run. `Scripts/tour-images`
  /// sets this and copies the result into the asset catalog.
  static var isCutting: Bool {
    ProcessInfo.processInfo.environment["MOSAIC_TOUR_IMAGES"] != nil
  }

  /// Taken from the tour's own media well, so the art is never letterboxed.
  static let slideSize = MosaicTourView.mediaSize
  /// The canvas is flipped and centred on the origin, so a tile's world y is
  /// its distance below the top edge minus half the slide.
  static func slideRect(x: Double, y: Double, width: Double, height: Double) -> CanvasRect {
    CanvasRect(x: x - 330, y: y - 206, width: width, height: height)
  }

  @Test func ground() async throws {
    guard Self.isCutting else { return }
    let stage = try await TourStage()
    let apiShell = CanvasNode(
      kind: .terminal,
      title: "api · server",
      frame: Self.slideRect(x: 12, y: 56, width: 204, height: 336)
    )
    let webShell = CanvasNode(
      kind: .terminal,
      title: "web · tests",
      frame: Self.slideRect(x: 228, y: 56, width: 204, height: 336)
    )
    let handoff = CanvasNode(
      kind: .note,
      title: "Handoff",
      frame: Self.slideRect(x: 444, y: 56, width: 204, height: 336),
      content: """
        Retry window is 24h, not 72h.

        Signature check moved into the \
        middleware — the route handler \
        no longer verifies it.

        Ask Ana before the cut.
        """
    )
    stage.start(shells: [apiShell, webShell])
    stage.show(
      CanvasSceneSnapshot(
        nodes: [apiShell, webShell, handoff],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [apiShell.id],
        focusedNodeID: apiShell.id
      )
    )
    await stage.paint(
      """
      ~/api $ swift run
      listening on :8080

      POST /hooks 200 41ms
      POST /hooks 200 38ms
      POST /hooks 409 12ms
       duplicate, retry 2
      POST /hooks 200 44ms
      ~/api $
      """,
      into: apiShell.id
    )
    await stage.paint(
      """
      ~/web $ swift test
      WebhookTests started

      ok signatureCheck
      ok idempotentRetry
      ok retryWindow24h
      ok replayRejected

      4 tests, 0 failures
      ~/web $
      """,
      into: webShell.id
    )

    assertSnapshot(of: stage.slide(), as: .image, named: "WhatsNewGround")
  }

  @Test func waiting() async throws {
    guard Self.isCutting else { return }
    let stage = try await TourStage()
    let grok = CanvasNode(
      kind: .terminal,
      title: "grok",
      frame: Self.slideRect(x: 12, y: 56, width: 204, height: 336)
    )
    let codex = CanvasNode(
      kind: .terminal,
      title: "codex",
      frame: Self.slideRect(x: 228, y: 56, width: 204, height: 336)
    )
    let review = CanvasNode(
      kind: .note,
      title: "Review queue",
      frame: Self.slideRect(x: 444, y: 56, width: 204, height: 336),
      content: """
        Two agents stopped for an \
        answer while you were in \
        another room.

        The pill counts them and \
        jumps to the oldest.
        """
    )
    stage.start(shells: [grok, codex])
    stage.show(
      CanvasSceneSnapshot(
        nodes: [grok, codex, review],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [],
        focusedNodeID: nil
      )
    )
    await stage.paint(
      """
      grok> apply the
      migration 0012?

      [y] apply
      [n] skip
      [d] show the diff

      > _
      """,
      into: grok.id
    )
    await stage.paint(
      """
      codex> retry_log has
      no unique index.

      Add one on
      (provider, event)?

      1. yes, migrate
      2. no, fix in code

      > _
      """,
      into: codex.id
    )
    stage.waitFor(grok.id, note: "migration 0012")
    stage.waitFor(codex.id, note: "unique index")
    await stage.attention(count: 2, titles: [grok.title, codex.title])

    assertSnapshot(of: stage.slide(), as: .image, named: "WhatsNewWaiting")
  }

  @Test func beside() async throws {
    guard Self.isCutting else { return }
    let stage = try await TourStage()
    let strand = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Webhook retries",
      summary: "One question, its diff, its answer",
      directoryPath: "/tmp/payments",
      frame: Self.slideRect(x: 12, y: 44, width: 636, height: 356),
      accent: .blue
    )
    let session = CanvasNode(
      kind: .terminal,
      title: "codex · payments",
      frame: Self.slideRect(x: 28, y: 88, width: 196, height: 296)
    )
    let source = try TourStage.write(
      file: "RetryPolicy.swift",
      """
      struct RetryPolicy {
        let window: TimeInterval = 24 * 3600

        func shouldRetry(_ d: Delivery) -> Bool {
          guard !d.isDuplicate else {
            return false
          }
          return d.age < window
        }
      }
      """
    )
    let diff = CanvasNode(
      kind: .code,
      title: "RetryPolicy.swift",
      frame: Self.slideRect(x: 236, y: 88, width: 216, height: 296),
      content: source
    )
    let answer = CanvasNode(
      kind: .sticky,
      title: "Answer",
      frame: Self.slideRect(x: 464, y: 88, width: 168, height: 296),
      content: """
        24h, and duplicates never \
        retry.

        Signed off by Ana on the \
        release call.
        """,
      stickyColor: .yellow
    )
    stage.start(shells: [session])
    stage.show(
      CanvasSceneSnapshot(
        workspaces: [strand],
        nodes: [session, diff, answer],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [diff.id],
        focusedNodeID: diff.id
      )
    )
    await stage.paint(
      """
      codex> why do dupes
      still retry?

      RetryPolicy checks
      age only, and the
      window says 72h.

      Patch is beside it.

      > _
      """,
      into: session.id
    )

    assertSnapshot(of: stage.slide(), as: .image, named: "WhatsNewBeside")
  }

  @Test func glance() async throws {
    guard Self.isCutting else { return }
    let stage = try await TourStage()
    let payments = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Payments",
      summary: "Retry window",
      directoryPath: "/tmp/payments",
      frame: Self.slideRect(x: 20, y: 60, width: 300, height: 150),
      accent: .blue
    )
    let web = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Web",
      summary: "Checkout flow",
      directoryPath: "/tmp/web",
      frame: Self.slideRect(x: 340, y: 60, width: 300, height: 150),
      accent: .orange
    )
    let infra = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Infra",
      summary: "Queue drain",
      directoryPath: "/tmp/infra",
      frame: Self.slideRect(x: 20, y: 232, width: 300, height: 150),
      accent: .green
    )
    let docs = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Handoff",
      summary: "What Ana needs",
      directoryPath: "/tmp/docs",
      frame: Self.slideRect(x: 340, y: 232, width: 300, height: 150),
      accent: .pink
    )
    let nodes = [
      CanvasNode(
        kind: .note,
        title: "Retry window",
        frame: Self.slideRect(x: 36, y: 96, width: 130, height: 100),
        content: "24h, not 72h."
      ),
      CanvasNode(
        kind: .note,
        title: "Idempotency",
        frame: Self.slideRect(x: 178, y: 96, width: 126, height: 100),
        content: "Key on event id."
      ),
      CanvasNode(
        kind: .note,
        title: "Checkout",
        frame: Self.slideRect(x: 356, y: 96, width: 130, height: 100),
        content: "Retry copy is stale."
      ),
      CanvasNode(
        kind: .note,
        title: "Queue",
        frame: Self.slideRect(x: 498, y: 96, width: 126, height: 100),
        content: "Drains in 4m."
      ),
      CanvasNode(
        kind: .note,
        title: "Migration",
        frame: Self.slideRect(x: 36, y: 268, width: 130, height: 100),
        content: "0012 waiting on you."
      ),
      CanvasNode(
        kind: .note,
        title: "Runbook",
        frame: Self.slideRect(x: 178, y: 268, width: 126, height: 100),
        content: "Replay is manual."
      ),
      CanvasNode(
        kind: .sticky,
        title: "Ana",
        frame: Self.slideRect(x: 356, y: 268, width: 130, height: 100),
        content: "Needs the window number.",
        stickyColor: .yellow
      ),
      CanvasNode(
        kind: .note,
        title: "Release",
        frame: Self.slideRect(x: 498, y: 268, width: 126, height: 100),
        content: "Cut is Thursday."
      ),
    ]
    stage.show(
      CanvasSceneSnapshot(
        workspaces: [payments, web, infra, docs],
        nodes: nodes,
        viewport: CanvasViewport(center: .zero, zoom: 1),
        isOverviewing: true
      )
    )
    await stage.attention(count: 1, titles: ["grok · migration"])

    assertSnapshot(of: stage.slide(), as: .image, named: "WhatsNewGlance")
  }
}

/// One slide's worth of window, with a canvas in it and terminals whose screens
/// are painted directly so the art never depends on what a shell felt like
/// printing.
@MainActor
private struct TourStage {
  let workspace: CanvasWorkspaceNSView
  private let window: NSWindow
  private let sessions: TerminalSessionStore

  init(appearance name: NSAppearance.Name = .darkAqua) async throws {
    _ = NSApplication.shared
    let appearance = try #require(NSAppearance(named: name))
    NSApp.appearance = appearance

    let size = TourImageTests.slideSize
    window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = appearance

    sessions = TerminalSessionStore(
      configuration: .init(
        executable: "/bin/sh",
        arguments: ["-i"],
        workingDirectory: NSTemporaryDirectory()
      )
    )
    workspace = CanvasWorkspaceNSView(
      frame: NSRect(origin: .zero, size: size),
      terminalSessions: sessions
    )
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)
    // The minimap is a real part of the canvas, but on a 660pt slide it lands
    // on top of whatever the slide is pointing at.
    workspace.minimapView.isHidden = true
  }

  /// Tiles only spawn a shell once they render live, and a slide needs every
  /// terminal filled, so the sessions are opened up front.
  func start(shells: [CanvasNode]) {
    for node in shells {
      sessions.session(
        for: node.id,
        initialSize: CGSize(width: node.frame.width - 16, height: node.frame.height - 44),
        startingIfNeeded: nil
      )
    }
  }

  func waitFor(_ node: CanvasNodeID, note: String) {
    sessions.attention.report(.waiting, for: node, note: note)
    settle()
  }

  func attention(count: Int, titles: [String]) async {
    workspace.applyAttention(count: count, titles: titles)
    // The pill fades in, so a capture on the same turn catches it empty.
    try? await Task.sleep(for: .milliseconds(400))
    settle()
  }

  static func write(file name: String, _ body: String) throws -> String {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("mosaic-tour", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent(name)
    try body.write(to: url, atomically: true, encoding: .utf8)
    return url.path
  }

  func show(_ snapshot: CanvasSceneSnapshot) {
    workspace.apply(snapshot: snapshot, forceViewport: true)
    // `apply` owns the minimap's visibility, so it has to be hidden after.
    workspace.minimapView.isHidden = true
    settle()
  }

  func settle() {
    window.layoutIfNeeded()
    workspace.layoutSubtreeIfNeeded()
    workspace.displayIfNeeded()
  }

  /// A terminal draws straight into its own layer, and an ancestor's
  /// `cacheDisplay` never asks it to, so every live shell is composited back on
  /// top of the canvas by hand.
  func slide() -> NSImage {
    let size = TourImageTests.slideSize
    let image = NSImage(size: size)
    image.lockFocus()
    Self.draw(workspace, into: NSRect(origin: .zero, size: size))
    for terminal in sessions.activeSessionIDs.compactMap({ sessions.session(for: $0) }) {
      guard terminal.superview != nil, terminal.window === window else { continue }
      var frame = terminal.convert(terminal.bounds, to: workspace)
      if workspace.isFlipped {
        frame.origin.y = size.height - frame.maxY
      }
      Self.draw(terminal, into: frame)
    }
    image.unlockFocus()
    return image
  }

  private static func draw(_ view: NSView, into rect: NSRect) {
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: rep)
    rep.draw(in: rect)
  }

  /// Lets the shell finish its own prompt, then wipes the screen and writes the
  /// lines the slide is supposed to show.
  func paint(_ screen: String, into node: CanvasNodeID) async {
    guard let terminal = sessions.session(for: node) else { return }
    try? await Task.sleep(for: .milliseconds(400))
    terminal.feed(text: "\u{1b}[2J\u{1b}[H" + screen.replacingOccurrences(of: "\n", with: "\r\n"))
    // SwiftTerm queues its redraw, so the pixels are not there on return.
    try? await Task.sleep(for: .milliseconds(250))
    terminal.needsDisplay = true
    terminal.display()
    settle()
  }
}
