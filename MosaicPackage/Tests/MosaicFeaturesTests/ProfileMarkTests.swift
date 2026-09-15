import AppKit
import MosaicCore
import Testing

@testable import MosaicComponents
@testable import MosaicFeatures

/// A profile's face is the content where the profile *is* the subject: the tile
/// title chrome, the picker's lineup and its header mark. A menu row is a list
/// of commands, so it takes the glyph language of the rows beside it. Opt into
/// PNG dumps with `MOSAIC_DUMP_PROFILE_MARK=<dir>`.
@MainActor @Suite(.serialized)
struct ProfileMarkTests {
  private let builder = AgentProfile(
    name: "Builder", avatarSeed: "mosaic-builder-v1", faceStyle: .visor, color: .teal)
  private let reviewer = AgentProfile(
    name: "Reviewer", avatarSeed: "mosaic-reviewer-v1", faceStyle: .cat, color: .orange)

  private func profileRow() throws -> MosaicContextMenuItem {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .note, currentDigit: nil, usedDigits: [])
    let item = entries.compactMap { entry -> MosaicContextMenuItem? in
      guard case let .item(item) = entry,
        item.id == CanvasWorkspaceViewController.profileTileItemID else { return nil }
      return item
    }.first
    return try #require(item)
  }

  /// `face.dashed` is the nearest glyph to what a profile actually is here — a
  /// blocky robot face — without reaching for a human avatar.
  @Test func profileRowsSpeakTheMenuGlyphLanguage() throws {
    let row = try profileRow()
    #expect(row.systemImage == "face.dashed")
    #expect(row.artwork == nil)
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

  /// The recipe is authored in points on a bitmap of device pixels, so the CTM
  /// has to carry the backing scale: without it the face lands in the top-left
  /// quarter of its plate and every mark reads as a tiny smudge in the corner.
  @Test func theMarkFillsItsWholeImage() throws {
    let image = AgentAvatarView.mark(for: builder, theme: .standard, size: 32, well: true)
    let rep = try #require(image.representations.first as? NSBitmapImageRep)
    #expect(rep.pixelsWide == 64)
    #expect(rep.pixelsHigh == 64)
    // Eight points in from the far corner: inside the plate's rounded corner
    // and, before the fix, outside everything the recipe painted.
    let sample = try #require(rep.colorAt(x: 44, y: 44))
    #expect(sample.alphaComponent > 0.5)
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
    // The mark stands beside a 16 pt title, on the same 32 pt plate the canvas
    // uses for a profile, and it is a square rather than a corner of one.
    #expect(picker.headerBadgeFrameForTesting.size == NSSize(width: 32, height: 32))
    // The sheet must still fit a laptop-sized window: the lineup is the tallest
    // thing Mosaic presents. 900 pt of host stands in for a full-size window.
    let panel = picker.panelFrameForTesting.height
    #expect(panel <= 900)
  }

  /// Renders the tile-settings menu so its rows can be reviewed without
  /// screen-recording permission.
  @Test func dumpTileSettingsMenu() throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_PROFILE_MARK"] else {
      return
    }
    try FileManager.default.createDirectory(
      atPath: directory, withIntermediateDirectories: true)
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
        kind: .note, currentDigit: nil, usedDigits: []),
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
      .write(to: URL(fileURLWithPath: "\(directory)/tile-settings.png"))
    print("wrote \(directory)/tile-settings.png")

    MosaicContextMenu.dismiss()
    window.orderOut(nil)
  }
}
