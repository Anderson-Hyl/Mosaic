import AppKit
import MosaicCore
import SwiftTerm
import Testing

@testable import MosaicCanvas

/// While its terminal is in its own window, the tile draws a placeholder and
/// never takes the terminal back; coming back, it does.
@MainActor
@Suite(.serialized)
struct TerminalPopOutViewTests {
  private var echoingChild: TerminalSessionStore.Configuration {
    .init(executable: "/bin/cat", arguments: [], workingDirectory: NSTemporaryDirectory())
  }

  private func node() -> CanvasNode {
    CanvasNode(kind: .terminal, title: "Shell", frame: CanvasRect(x: 0, y: 0, width: 400, height: 300))
  }

  private func laidOut(_ view: TerminalNodeView) {
    view.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
    view.layoutSubtreeIfNeeded()
    view.layout()
  }

  @Test func aPoppedOutTileLetsGoOfItsTerminalAndDoesNotTakeItBack() throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let node = node()
    let view = TerminalNodeView(node: node, tier: .live, theme: .standard, sessions: sessions)
    laidOut(view)
    let terminal = try #require(sessions.session(for: node.id))
    #expect(terminal.superview === view)

    view.setPoppedOut(true)
    #expect(view.isPoppedOut)
    #expect(terminal.superview == nil)

    // The window borrows it. Re-applying and laying out the tile must not
    // pull it back.
    let window = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    window.addSubview(terminal)
    view.apply(node: node, tier: .live, theme: .standard, isSelected: true)
    laidOut(view)
    #expect(terminal.superview === window)
    #expect(view.terminalText == nil, "the tile shows the placeholder, not the terminal")
    #expect(sessions.isRunning(node.id))

    view.setPoppedOut(false)
    laidOut(view)
    #expect(terminal.superview === view)
    // The window took the process delegate; the tile must have it back, or a
    // later exit would never show Restart.
    #expect((terminal.processDelegate as AnyObject?) === view)
  }

  @Test func thePopOutButtonFollowsTaskOwnershipThatArrivesLater() {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let view = TerminalNodeView(node: node(), tier: .live, theme: .standard, sessions: sessions)
    #expect(!view.popOutButton.isHidden)
    view.setTaskPresentation(isTaskSession: true, isImmersed: false)
    #expect(view.popOutButton.isHidden)
    view.setTaskPresentation(isTaskSession: false, isImmersed: false)
    #expect(!view.popOutButton.isHidden)
    view.setPoppedOut(true)
    #expect(view.popOutButton.toolTip == "Return to Canvas")
  }

  /// Through the canvas, the way the app drives it: the snapshot's set moves
  /// the terminal out of the tile and back.
  @Test func theCanvasSnapshotPopsTheTerminalOutAndBack() async throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled],
      backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    canvas.contentFactory = DefaultCanvasNodeContentFactory(terminalSessions: sessions)
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    var node = node()
    node.frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    var snapshot = CanvasSceneSnapshot(
      nodes: [node], viewport: CanvasViewport(center: .zero, zoom: 1),
      selection: [node.id], focusedNodeID: node.id
    )
    canvas.apply(snapshot: snapshot, forceViewport: true)
    canvas.layoutSubtreeIfNeeded()
    let terminal = try #require(sessions.session(for: node.id))
    #expect(terminal.window === window)

    let elsewhere = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled],
      backing: .buffered, defer: false
    )
    elsewhere.isReleasedWhenClosed = false
    defer { elsewhere.close() }
    snapshot.poppedOutTileIDs = [node.id]
    canvas.apply(snapshot: snapshot)
    canvas.layoutSubtreeIfNeeded()
    #expect(terminal.window == nil)
    elsewhere.contentView?.addSubview(terminal)
    canvas.apply(snapshot: snapshot, forceViewport: true)
    canvas.layoutSubtreeIfNeeded()
    #expect(terminal.window === elsewhere, "the placeholder never takes it back")

    snapshot.poppedOutTileIDs = []
    canvas.apply(snapshot: snapshot)
    canvas.layoutSubtreeIfNeeded()
    #expect(terminal.window === window)
  }

  @Test func theFactoryPassesThePoppedOutStateAndTheButtonsReport() throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let factory = DefaultCanvasNodeContentFactory(terminalSessions: sessions)
    let node = node()
    factory.poppedOutTileIDs = [node.id]
    var toggled: [CanvasNodeID] = []
    var shown: [CanvasNodeID] = []
    factory.onNodePopOutToggleRequested = { toggled.append($0) }
    factory.onNodePopOutWindowRequested = { shown.append($0) }
    let view = try #require(factory.makeContentView(for: node, tier: .live) as? TerminalNodeView)
    #expect(view.isPoppedOut)
    laidOut(view)
    #expect(!sessions.hasSession(for: node.id), "a placeholder never starts a shell")

    view.onRequestTogglePopOut?()
    view.onRequestShowPopOut?()
    #expect(toggled == [node.id])
    #expect(shown == [node.id])

    factory.poppedOutTileIDs = []
    factory.updateContentView(view, node: node, tier: .live)
    #expect(!view.isPoppedOut)
  }
}
