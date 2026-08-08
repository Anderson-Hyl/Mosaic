import AppKit
import MosaicComponents
import MosaicCore
import SwiftTerm
import Testing

@testable import MosaicCanvas

/// Renders a live terminal tile to PNG so its appearance can be reviewed
/// without screen-recording permission. Opt in with `MOSAIC_DUMP_MENU=<dir>`.
@MainActor
@Suite(.serialized)
struct TerminalSnapshotDump {
  @Test func dumpTerminalTile() async throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_MENU"] else { return }

    for (name, appearance) in [
      ("dark", NSAppearance(named: .darkAqua)!),
      ("light", NSAppearance(named: .aqua)!),
    ] {
      _ = NSApplication.shared
      NSApp.appearance = appearance

      let size = NSSize(width: 720, height: 480)
      let window = NSWindow(
        contentRect: NSRect(origin: NSPoint(x: 100, y: 100), size: size),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
      )
      window.isReleasedWhenClosed = false
      window.appearance = appearance

      let sessions = TerminalSessionStore(
        configuration: .init(
          executable: "/bin/sh",
          arguments: ["-i"],
          workingDirectory: NSTemporaryDirectory()
        )
      )
      let workspace = CanvasWorkspaceNSView(
        frame: NSRect(origin: .zero, size: size),
        terminalSessions: sessions
      )
      window.contentView = workspace
      window.makeKeyAndOrderFront(nil)

      let node = CanvasNode(
        kind: .terminal,
        title: "Repo shell",
        frame: CanvasRect(x: -170, y: -60, width: 340, height: 200)
      )
      workspace.apply(
        snapshot: CanvasSceneSnapshot(
          nodes: [node],
          selection: [node.id],
          focusedNodeID: node.id
        ),
        forceViewport: true
      )
      window.layoutIfNeeded()
      workspace.layoutSubtreeIfNeeded()

      // Give the shell something visible to render.
      if let terminal = sessions.session(for: node.id) {
        terminal.send(txt: "echo mosaic terminal tile\n")
        for _ in 1...20 {
          try? await Task.sleep(for: .milliseconds(100))
          let engine = terminal.getTerminal()
          let text = (0..<engine.rows)
            .compactMap { engine.getLine(row: $0)?.translateToString(trimRight: true) }
            .joined()
          if text.contains("mosaic terminal tile") { break }
        }
      }
      workspace.layoutSubtreeIfNeeded()

      let image = NSImage(size: size)
      image.lockFocus()
      if let rep = workspace.bitmapImageRepForCachingDisplay(in: workspace.bounds) {
        workspace.cacheDisplay(in: workspace.bounds, to: rep)
        rep.draw(in: NSRect(origin: .zero, size: size))
      }
      image.unlockFocus()

      let tiff = try #require(image.tiffRepresentation)
      let bitmap = try #require(NSBitmapImageRep(data: tiff))
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: "\(directory)/terminal-\(name).png"))
      print("wrote \(directory)/terminal-\(name).png")

      sessions.closeAll()
      window.orderOut(nil)
    }
  }
}
