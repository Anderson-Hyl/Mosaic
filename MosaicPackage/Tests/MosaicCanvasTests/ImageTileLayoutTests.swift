import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// The tour names its cards by file name, and the tile's title bar is where
/// that name shows up — so an image tile without a visible title is a bug.
@MainActor
@Suite(.serialized)
struct ImageTileLayoutTests {
  private func writePNG(width: Int, height: Int) throws -> URL {
    let image = NSImage(size: NSSize(width: width, height: height))
    image.lockFocus()
    NSColor.systemTeal.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    image.unlockFocus()
    let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("card-\(UUID().uuidString).png")
    try data.write(to: url)
    return url
  }

  private func laidOutView(for node: CanvasNode, tier: NodeRenderTier) -> ImageNodeView {
    let view = ImageNodeView(node: node, tier: tier, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: node.frame.width, height: node.frame.height)
    view.layoutSubtreeIfNeeded()
    return view
  }

  /// A big picture in a small tile is where the title used to lose: the image
  /// view's intrinsic size is its pixel size, and at equal priorities the
  /// engine collapsed the title to zero height to make room for it.
  @Test(arguments: [
    CanvasSize(width: 420, height: 280),
    CanvasSize(width: 220, height: 150),
  ])
  func anImageTileShowsItsTitle(tileSize: CanvasSize) throws {
    let url = try writePNG(width: 1800, height: 1200)
    defer { try? FileManager.default.removeItem(at: url) }
    let node = CanvasNode(
      kind: .image,
      title: "01 Agent",
      frame: CanvasRect(x: 0, y: 0, width: tileSize.width, height: tileSize.height),
      content: url.path
    )

    let view = laidOutView(for: node, tier: .preview)
    let title = try #require(
      view.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "01 Agent" }
    )

    #expect(!title.isHidden, "the title is hidden on an image tile")
    #expect(title.frame.height > 0, "the title has no height, so the name never shows")
    #expect(view.image != nil, "precondition: the image loaded")

    let imageViews = view.subviews.compactMap { $0 as? NSImageView }
    let picture = try #require(imageViews.first)
    #expect(
      picture.frame.minY >= title.frame.maxY,
      """
      the image starts at \(picture.frame.minY) but the title ends at \
      \(title.frame.maxY) — the picture is drawn over the name.
      """
    )
  }
}
