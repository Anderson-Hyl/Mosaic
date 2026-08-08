import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

/// Renders the new-room sheet, both source types, for review. Opt in with
/// `MOSAIC_DUMP_MENU=<dir>`.
@MainActor
@Suite(.serialized)
struct RoomEditorSnapshotDump {
  @Test func dumpRoomSheet() throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_MENU"] else { return }

    _ = NSApplication.shared
    NSApp.appearance = NSAppearance(named: .darkAqua)

    for (name, worktree) in [("folder", false), ("worktree", true)] {
      let size = NSSize(width: 800, height: 620)
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
      )
      window.isReleasedWhenClosed = false
      window.appearance = NSAppearance(named: .darkAqua)

      let editor = RoomEditorViewController(
        theme: MosaicTheme(tint: MosaicBrand.tint),
        defaultDirectory: FileManager.default.homeDirectoryForCurrentUser.path,
        onSubmit: { _ in },
        onCancel: {}
      )
      window.contentViewController = editor
      window.makeKeyAndOrderFront(nil)
      window.layoutIfNeeded()
      if worktree {
        editor.selectWorktreeForPreview()
      }
      editor.view.layoutSubtreeIfNeeded()

      let image = NSImage(size: size)
      image.lockFocus()
      if let rep = editor.view.bitmapImageRepForCachingDisplay(in: editor.view.bounds) {
        editor.view.cacheDisplay(in: editor.view.bounds, to: rep)
        rep.draw(in: NSRect(origin: .zero, size: size))
      }
      image.unlockFocus()

      let tiff = try #require(image.tiffRepresentation)
      let bitmap = try #require(NSBitmapImageRep(data: tiff))
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: "\(directory)/room-\(name).png"))
      print("wrote \(directory)/room-\(name).png")

      window.orderOut(nil)
    }
  }
}
