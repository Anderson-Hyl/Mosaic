import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Renders the new maximize and region chrome to PNGs so it can be reviewed
/// without screen-recording permission. Opt in with
/// `MOSAIC_DUMP_MAXIMIZE=<directory>`.
///
/// - `regions-<appearance>.png` — two workspaces with different title-strip
///   colors, plus the color submenu open on the second one.
/// - `maximized-tile-<appearance>.png` — a fullscreen tile under the header
///   naming its workspace, with the enlarged title-bar buttons.
@MainActor
@Suite(.serialized)
struct MaximizeSnapshotDump {
  private func snapshot(of view: NSView) -> NSBitmapImageRep? {
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
    view.cacheDisplay(in: view.bounds, to: rep)
    return rep
  }

  private func write(_ view: NSView, to path: String, size: NSSize) throws {
    let image = NSImage(size: size)
    image.lockFocus()
    if let base = snapshot(of: view) {
      base.draw(in: NSRect(origin: .zero, size: size))
    }
    image.unlockFocus()
    let tiff = try #require(image.tiffRepresentation)
    let bitmap = try #require(NSBitmapImageRep(data: tiff))
    let png = try #require(bitmap.representation(using: .png, properties: [:]))
    try png.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
  }

  @Test func dumpRegionColorsAndMaximizedTile() throws {
    guard
      let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_MAXIMIZE"]
    else { return }

    for (name, appearance) in [
      ("dark", NSAppearance(named: .darkAqua)!),
      ("light", NSAppearance(named: .aqua)!),
    ] {
      _ = NSApplication.shared
      NSApp.appearance = appearance

      let size = NSSize(width: 900, height: 620)
      let window = NSWindow(
        contentRect: NSRect(origin: NSPoint(x: 120, y: 120), size: size),
        styleMask: [.titled, .resizable],
        backing: .buffered,
        defer: false
      )
      window.isReleasedWhenClosed = false
      window.appearance = appearance

      let workspace = CanvasWorkspaceNSView(frame: NSRect(origin: .zero, size: size))
      window.contentView = workspace
      window.makeKeyAndOrderFront(nil)

      let api = CanvasWorkspaceRegion(
        id: UUID(),
        name: "API",
        summary: "Server endpoints",
        directoryPath: "/tmp/api",
        frame: CanvasRect(x: -400, y: -190, width: 340, height: 380),
        accent: .blue
      )
      let web = CanvasWorkspaceRegion(
        id: UUID(),
        name: "Web",
        summary: "Front-end app",
        directoryPath: "/tmp/web",
        frame: CanvasRect(x: 20, y: -190, width: 340, height: 380),
        accent: .orange
      )
      let note = CanvasNode(
        kind: .note,
        title: "Readme",
        frame: CanvasRect(x: 60, y: -140, width: 240, height: 150),
        content: "Inside the Web workspace."
      )

      // 1. Two colored regions, color submenu open.
      workspace.apply(
        snapshot: CanvasSceneSnapshot(
          workspaces: [api, web],
          nodes: [note],
          backgroundStyle: .grid
        ),
        forceViewport: true
      )
      window.layoutIfNeeded()
      workspace.layoutSubtreeIfNeeded()

      let event = NSEvent.mouseEvent(
        with: .rightMouseDown,
        location: NSPoint(x: 560, y: 250),
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 0,
        clickCount: 1,
        pressure: 1
      )!
      MosaicContextMenu.present(
        entries: WorkspaceAccent.allCases.map { accent in
          .item(
            MosaicContextMenuItem(
              id: accent.rawValue,
              title: accent.title,
              swatch: accent.rgba,
              isChecked: accent == web.accent
            )
          )
        },
        theme: .standard,
        relativeTo: workspace.canvasView,
        event: event,
        onSelect: { _ in }
      )
      let panel = try #require(
        NSApp.windows.first {
          String(describing: type(of: $0)).contains("MosaicContextMenuPanel")
        }
      )
      let menuContent = try #require(panel.contentView)
      menuContent.layoutSubtreeIfNeeded()

      let composite = NSImage(size: size)
      composite.lockFocus()
      if let base = snapshot(of: workspace) {
        base.draw(in: NSRect(origin: .zero, size: size))
      }
      if let menu = snapshot(of: menuContent) {
        let origin = NSPoint(
          x: panel.frame.minX - window.frame.minX,
          y: panel.frame.minY - window.frame.minY
        )
        menu.draw(in: NSRect(origin: origin, size: menuContent.bounds.size))
      }
      composite.unlockFocus()
      let tiff = try #require(composite.tiffRepresentation)
      let bitmap = try #require(NSBitmapImageRep(data: tiff))
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: "\(directory)/regions-\(name).png"))
      print("wrote \(directory)/regions-\(name).png")
      MosaicContextMenu.dismiss()

      // 2. The same note maximized: header with workspace name + summary.
      workspace.apply(
        snapshot: CanvasSceneSnapshot(
          workspaces: [api, web],
          nodes: [note],
          selection: [note.id],
          focusedNodeID: note.id,
          maximizedNodeID: note.id,
          backgroundStyle: .grid
        ),
        forceViewport: true
      )
      window.layoutIfNeeded()
      workspace.layoutSubtreeIfNeeded()
      try write(workspace, to: "\(directory)/maximized-tile-\(name).png", size: size)

      window.orderOut(nil)
    }
  }
}
