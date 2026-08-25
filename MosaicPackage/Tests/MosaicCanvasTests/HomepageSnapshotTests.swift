import AppKit
import MosaicComponents
import MosaicCore
import SnapshotTesting
import Testing

@testable import MosaicCanvas

/// Marketing-site stills. Record with `SNAPSHOT_TESTING_RECORD=all`.
@MainActor
@Suite(.serialized)
struct HomepageSnapshotTests {
  @Test func attentionPill() {
    let pill = AttentionPillView(frame: .zero)
    pill.apply(count: 2, titles: ["Agent", "Tests"], theme: .standard)
    let (window, hosted) = Self.host(pill, size: NSSize(width: 168, height: 28))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "attention-pill")
  }

  @Test func noteTile() {
    let node = CanvasNode(
      kind: .note,
      title: "Note · 周六上午",
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 168),
      content: "外面在下雨。\n先把 MusicKit 的合并看完。"
    )
    let view = NoteNodeView(node: node, tier: .preview, theme: .standard)
    view.apply(node: node, tier: .preview, theme: .standard, isSelected: false)
    let (window, hosted) = Self.host(view, size: NSSize(width: 320, height: 168))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "tile-note")
  }

  @Test func glanceWaiting() {
    let node = CanvasNode(
      kind: .terminal,
      title: "Tests · focused",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let attention = TileAttentionStore()
    attention.now = { Date(timeIntervalSince1970: 1_700_000_000) }
    attention.report(.waiting, for: node.id, note: "waiting on you")
    let view = GlanceNodeView(frame: .zero)
    view.apply(node: node, theme: .standard, attention: attention)
    let (window, hosted) = Self.host(view, size: NSSize(width: 240, height: 160))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "glance-waiting")
  }

  @Test func glanceFailed() {
    let node = CanvasNode(
      kind: .terminal,
      title: "Focused tests",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let attention = TileAttentionStore()
    attention.processExited(for: node.id, exitCode: 65)
    let view = GlanceNodeView(frame: .zero)
    view.apply(node: node, theme: .standard, attention: attention)
    let (window, hosted) = Self.host(view, size: NSSize(width: 240, height: 160))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "glance-failed")
  }

  @Test func lobbyQuickStart() {
    let mosaic = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
    let view = LobbyQuickStartView(frame: .zero)
    view.apply(
      rooms: [
        LobbyQuickStartRoom(id: mosaic, name: "Mosaic", tileCount: 6, hasFolder: true)
      ],
      theme: .standard
    )
    let (window, hosted) = Self.host(view, size: NSSize(width: 560, height: 280))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "lobby")
  }

  @Test func canvasStrands() {
    let size = NSSize(width: 720, height: 420)
    let workspace = CanvasWorkspaceNSView(frame: NSRect(origin: .zero, size: size))
    let (window, hosted) = Self.host(workspace, size: size)
    defer { window.orderOut(nil) }

    let agent = CanvasNode(
      kind: .note,
      title: "Agent · terminal",
      frame: CanvasRect(x: -220, y: 40, width: 300, height: 180),
      content: "mosaic_create_tile kind=terminal\nBuild complete"
    )
    let tests = CanvasNode(
      kind: .note,
      title: "Tests · focused",
      frame: CanvasRect(x: 110, y: -20, width: 240, height: 140),
      content: "? Apply the migration now (y/n)"
    )
    let note = CanvasNode(
      kind: .note,
      title: "Note · 周六上午",
      frame: CanvasRect(x: -160, y: -150, width: 220, height: 120),
      content: "外面在下雨。"
    )
    workspace.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [agent, tests, note],
        selection: [agent.id],
        focusedNodeID: agent.id
      ),
      forceViewport: true
    )
    window.layoutIfNeeded()
    hosted.layoutSubtreeIfNeeded()
    assertSnapshot(of: hosted, as: Self.image(size: size), named: "canvas-strands")
  }

  private static func image(size: NSSize) -> Snapshotting<NSView, NSImage> {
    .image(precision: 0.98, perceptualPrecision: 0.98, size: size)
  }

  private static func host(_ view: NSView, size: NSSize) -> (NSWindow, NSView) {
    _ = NSApplication.shared
    let appearance = NSAppearance(named: .darkAqua)!
    NSApp.appearance = appearance
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = appearance
    window.backgroundColor = MosaicPalette.color(MosaicPalette.slate950)
    view.wantsLayer = true
    view.frame = NSRect(origin: .zero, size: size)
    window.contentView = view
    window.layoutIfNeeded()
    view.layoutSubtreeIfNeeded()
    return (window, view)
  }
}
