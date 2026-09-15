import AppKit
import MosaicCore
import Testing

@testable import MosaicComponents
@testable import MosaicFeatures

/// A profile is identified by its robot everywhere it appears, including the
/// surfaces that *offer* it. A menu row or a button must never fall back to a
/// generic SF Symbol. Opt into PNG dumps with `MOSAIC_DUMP_PROFILE_MARK=<dir>`.
@MainActor @Suite(.serialized)
struct ProfileMarkTests {
  private let builder = AgentProfile(
    name: "Builder", avatarSeed: "mosaic-builder-v1", faceStyle: .visor, color: .teal)
  private let reviewer = AgentProfile(
    name: "Reviewer", avatarSeed: "mosaic-reviewer-v1", faceStyle: .cat, color: .orange)

  private func profileEntry(_ profile: AgentProfile?) throws -> MosaicContextMenuItem {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .note, currentDigit: nil, usedDigits: [], profile: profile)
    let item = entries.compactMap { entry -> MosaicContextMenuItem? in
      guard case let .item(item) = entry,
        item.id == CanvasWorkspaceViewController.profileTileItemID else { return nil }
      return item
    }.first
    return try #require(item)
  }

  @Test func profileRowsCarryTheFaceRatherThanAGlyph() throws {
    let withFace = try profileEntry(builder)
    #expect(withFace.artwork != nil)
    #expect(withFace.systemImage == nil)

    // A tile without a profile still gets a mark: the neutral placeholder, so
    // the row never becomes a symbol.
    let withoutFace = try profileEntry(nil)
    #expect(withoutFace.artwork != nil)
    #expect(withoutFace.systemImage == nil)
  }

  @Test func thePlaceholderIsNeutralAndDistinctFromARealFace() throws {
    let placeholder = AgentAvatarView.mark(for: nil, theme: .standard, size: 18)
    let face = AgentAvatarView.mark(for: builder, theme: .standard, size: 18)
    #expect(placeholder.size == NSSize(width: 18, height: 18))
    let placeholderPNG = try #require(placeholder.tiffRepresentation)
    let facePNG = try #require(face.tiffRepresentation)
    #expect(placeholderPNG != facePNG)
    // Two different profiles must not collapse to the same mark.
    #expect(face.tiffRepresentation != AgentAvatarView.mark(for: reviewer, theme: .standard, size: 18)
      .tiffRepresentation)
  }

  @Test func theSheetHeaderShowsTheDraftsFace() throws {
    _ = NSApplication.shared
    var snapshot = AgentProfile.examples[0]
    snapshot.faceStyle = .satellite
    snapshot.color = .pink
    let picker = AgentIdentityPickerViewController(
      theme: .standard, profiles: [snapshot], tile: nil,
      onSubmit: { _ in }, onCancel: {})
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 900),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = picker
    picker.view.frame = NSRect(x: 0, y: 0, width: 900, height: 900)
    window.layoutIfNeeded()
    picker.view.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }
    #expect(picker.headerShowsArtworkForTesting)
    // The sheet must still fit a laptop-sized window: the gallery is the tallest
    // thing Mosaic presents. 900 pt of host stands in for a full-size window.
    let panel = picker.panelFrameForTesting.height
    print("PROFILE PICKER PANEL HEIGHT: \(panel)")
    #expect(panel <= 900)
  }

  /// Renders the tile-settings menu so the profile row can be reviewed without
  /// screen-recording permission.
  @Test func dumpTileSettingsMenu() throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_PROFILE_MARK"] else {
      return
    }
    try FileManager.default.createDirectory(
      atPath: directory, withIntermediateDirectories: true)
    for (name, profile) in [("with-face", builder), ("placeholder", nil)] as [(String, AgentProfile?)] {
      _ = NSApplication.shared
      let appearance = NSAppearance(named: .darkAqua)!
      NSApp.appearance = appearance
      let size = NSSize(width: 760, height: 560)
      let window = NSWindow(
        contentRect: NSRect(origin: NSPoint(x: 140, y: 140), size: size),
        styleMask: [.titled, .resizable], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = appearance
      let host = NSView(frame: NSRect(origin: .zero, size: size))
      host.wantsLayer = true
      window.contentView = host
      window.makeKeyAndOrderFront(nil)
      host.layoutSubtreeIfNeeded()

      let event = try #require(NSEvent.mouseEvent(
        with: .rightMouseDown, location: NSPoint(x: 300, y: 300), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
      MosaicContextMenu.present(
        entries: CanvasWorkspaceViewController.tileSettingsEntries(
          kind: .note, currentDigit: nil, usedDigits: [], profile: profile),
        theme: .standard, relativeTo: host, event: event, onSelect: { _ in })

      // The previous presentation's panel lingers in NSApp.windows, so match the
      // one that is actually on screen.
      let panel = try #require(NSApp.windows.last {
        String(describing: type(of: $0)).contains("MosaicContextMenuPanel") && $0.isVisible
      })
      let content = try #require(panel.contentView)
      content.layoutSubtreeIfNeeded()
      let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
      content.cacheDisplay(in: content.bounds, to: rep)
      try #require(rep.representation(using: .png, properties: [:]))
        .write(to: URL(fileURLWithPath: "\(directory)/tile-settings-\(name).png"))
      print("wrote \(directory)/tile-settings-\(name).png")

      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }
  }
}
