import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Renders the workspace to PNGs so the palette can be reviewed without
/// screen-recording permission. Opt in with `MOSAIC_DUMP_MENU=<directory>`.
@MainActor
@Suite(.serialized)
struct MenuSnapshotDump {
  private func createEntries() -> [MosaicContextMenuEntry] {
    [
      .item(MosaicContextMenuItem(id: "note", title: "Note", systemImage: "note.text")),
      .item(MosaicContextMenuItem(id: "terminal", title: "Terminal", systemImage: "terminal")),
      .separator,
      .item(MosaicContextMenuItem(id: "agent", title: "Agent", systemImage: "cpu")),
      .item(
        MosaicContextMenuItem(id: "web", title: "Web", systemImage: "globe", accessory: .chevron)
      ),
      .separator,
      .item(
        MosaicContextMenuItem(
          id: "placeholder",
          title: "Placeholder",
          systemImage: "rectangle.dashed"
        )
      ),
    ]
  }

  private func snapshot(of view: NSView) -> NSBitmapImageRep? {
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
    view.cacheDisplay(in: view.bounds, to: rep)
    return rep
  }

  @Test func dumpWorkspace() throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_MENU"] else { return }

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

      let selected = CanvasNode(
        kind: .note,
        title: "Vision notes",
        frame: CanvasRect(x: -260, y: -40, width: 240, height: 150),
        content: """
          Spatial workspace, local first.

          Click a note to edit it.
          """,
        // Renders the title-bar chord badge in the dumps.
        shortcutDigit: 1
      )
      // Something selected so the destructive Delete button renders enabled.
      workspace.apply(
        snapshot: CanvasSceneSnapshot(
          workspaces: [
            CanvasWorkspaceRegion(
              id: UUID(),
              name: "mosaic · ~/Developer/Swift/Mosaic",
              directoryPath: "/tmp",
              frame: CanvasRect(x: 20, y: -190, width: 340, height: 400)
            )
          ],
          nodes: [
            CanvasNode(
              kind: .note,
              title: "Readme",
              frame: CanvasRect(x: 60, y: -140, width: 240, height: 150),
              content: "A preview-tier note draws its body without paying for the text system."
            ),
            CanvasNode(
              kind: .terminal,
              title: "Build",
              frame: CanvasRect(x: 60, y: 40, width: 240, height: 150)
            ),
            selected,
          ],
          selection: [selected.id],
          focusedNodeID: selected.id,
          backgroundStyle: .grid
        ),
        forceViewport: true
      )
      window.layoutIfNeeded()
      workspace.layoutSubtreeIfNeeded()

      // Open the create menu so plate, canvas and chrome are judged together.
      let clickInWindow = NSPoint(x: 560, y: 250)
      let event = NSEvent.mouseEvent(
        with: .rightMouseDown,
        location: clickInWindow,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 0,
        clickCount: 1,
        pressure: 1
      )!
      MosaicContextMenu.present(
        entries: createEntries(),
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

      let image = NSImage(size: size)
      image.lockFocus()
      if let base = snapshot(of: workspace) {
        base.draw(in: NSRect(origin: .zero, size: size))
      }
      if let menu = snapshot(of: menuContent) {
        // Panel origin is in screen space; window origin maps it back.
        let origin = NSPoint(
          x: panel.frame.minX - window.frame.minX,
          y: panel.frame.minY - window.frame.minY
        )
        menu.draw(in: NSRect(origin: origin, size: menuContent.bounds.size))
      }
      image.unlockFocus()

      let tiff = try #require(image.tiffRepresentation)
      let bitmap = try #require(NSBitmapImageRep(data: tiff))
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: "\(directory)/workspace-\(name).png"))
      print("wrote \(directory)/workspace-\(name).png")

      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }
  }
}
