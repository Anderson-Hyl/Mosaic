import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

/// Renders the new-workspace sheet to PNG for review. Opt in with
/// `MOSAIC_DUMP_MENU=<dir>`.
@MainActor
@Suite(.serialized)
struct WorkspaceEditorSnapshotDump {
  @Test func dumpSheet() throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_MENU"] else { return }

    for (name, appearance) in [
      ("dark", NSAppearance(named: .darkAqua)!),
      ("light", NSAppearance(named: .aqua)!),
    ] {
      _ = NSApplication.shared
      NSApp.appearance = appearance

      let size = NSSize(width: 760, height: 560)
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
      )
      window.isReleasedWhenClosed = false
      window.appearance = appearance

      for (mode, configure) in [
        ("folder", { (_: WorkspaceEditorViewController) in }),
        ("worktree", { (editor: WorkspaceEditorViewController) in
          editor.selectWorktreeForPreview()
        }),
      ] as [(String, (WorkspaceEditorViewController) -> Void)] {
        let editor = WorkspaceEditorViewController(
          theme: MosaicTheme(tint: MosaicBrand.tint),
          defaultDirectory: FileManager.default.homeDirectoryForCurrentUser.path,
          onSubmit: { _ in },
          onCancel: {}
        )
        window.contentViewController = editor
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        editor.view.layoutSubtreeIfNeeded()
        configure(editor)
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
        try png.write(to: URL(fileURLWithPath: "\(directory)/sheet-\(mode)-\(name).png"))
        print("wrote \(directory)/sheet-\(mode)-\(name).png")
      }

      window.orderOut(nil)
    }
  }
}
