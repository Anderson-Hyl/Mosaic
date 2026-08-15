import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Dragging an image in from Finder is how most things arrive on a canvas, so
/// the drop has to read a real pasteboard and land where the pointer was.
@MainActor
@Suite(.serialized)
struct ImageDropTests {
  private func makeCanvas() -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    return (window, canvas)
  }

  private func writePNG(
    width: Int,
    height: Int,
    named name: String
  ) throws -> URL {
    let image = NSImage(size: NSSize(width: width, height: height))
    image.lockFocus()
    NSColor.systemTeal.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    image.unlockFocus()
    let bitmap = try #require(
      image.representations.first as? NSBitmapImageRep
        ?? image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
    )
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("\(name)-\(UUID().uuidString).png")
    try data.write(to: url)
    return url
  }

  private func pasteboard(with urls: [URL]) -> NSPasteboard {
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mosaic.test.\(UUID().uuidString)"))
    pasteboard.clearContents()
    pasteboard.writeObjects(urls as [NSURL])
    return pasteboard
  }

  @Test func aDraggedFileBecomesAnImageReadyToPlace() throws {
    let url = try writePNG(width: 800, height: 400, named: "wide")
    defer { try? FileManager.default.removeItem(at: url) }

    let board = pasteboard(with: [url])
    #expect(CanvasFileDrop.canRead(board))
    let images = CanvasFileDrop.files(from: board)

    let image = try #require(images.first)
    #expect(images.count == 1)
    #expect(image.kind == .image)
    #expect(image.path == url.path)
    #expect(image.title == url.deletingPathExtension().lastPathComponent)
    // Pixels, not points: a Retina bitmap is 2× the size it was drawn at, and
    // only the proportions matter downstream.
    let pixels = try #require(image.pixelSize)
    #expect(pixels.width / pixels.height == 2)
    #expect(pixels.width >= 800)
  }

  /// Code files are the other thing people drag onto a canvas. The tile
  /// references the file rather than copying it, so the extension stays in the
  /// title and nothing is written anywhere.
  @Test func aDraggedSourceFileBecomesACodeTile() throws {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("Sample-\(UUID().uuidString).swift")
    try "struct Sample {}\n".write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }

    let board = pasteboard(with: [url])
    #expect(CanvasFileDrop.canRead(board))
    let file = try #require(CanvasFileDrop.files(from: board).first)

    #expect(file.kind == .code)
    #expect(file.path == url.path)
    #expect(file.title == url.lastPathComponent, "a code tile keeps its extension")
    #expect(file.pixelSize == nil)
    #expect(CanvasFileDrop.text(atPath: url.path) == "struct Sample {}\n")
  }

  @Test func aFileWithNoTileKindIsIgnored() throws {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("blob-\(UUID().uuidString).sqlite")
    try Data([0x00, 0x01, 0x02]).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    #expect(CanvasFileDrop.kind(of: url) == nil)
    #expect(CanvasFileDrop.files(from: pasteboard(with: [url])).isEmpty)
  }

  /// A tile is a window onto a file, not a reason to hold all of it in memory.
  @Test func aHugeFileIsReadOnlyUpToTheCap() throws {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("big-\(UUID().uuidString).txt")
    let line = String(repeating: "x", count: 999) + "\n"
    try String(repeating: line, count: 400).write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }

    let text = try #require(CanvasFileDrop.text(atPath: url.path))
    #expect(text.utf8.count <= CanvasFileDrop.maximumTextBytes)
  }

  @Test func aTileKeepsTheImagesProportions() {
    let card = DroppedFile.image(
      path: "/tmp/card.png",
      title: "card",
      pixelSize: CanvasSize(width: 1200, height: 800)
    )
    let size = card.tileSize()
    #expect(abs(size.width / size.height - 1.5) < 0.001, "a 3:2 image must stay 3:2")
    #expect(size.width <= 420.001)
    #expect(size.height <= 320.001)
  }

  /// A banner would otherwise fit to a sliver too thin to grab. The tile is a
  /// frame — widening it letterboxes the image instead of stretching it.
  @Test func aVeryThinImageStillGetsAGrabbableTile() {
    let banner = DroppedFile.image(
      path: "/tmp/banner.png",
      title: "banner",
      pixelSize: CanvasSize(width: 1600, height: 200)
    )
    let size = banner.tileSize()
    #expect(size.height >= 140)
    #expect(size.width <= 420.001)
  }

  /// Small images are scaled up to fill the box, not left as specks.
  @Test func aSmallImageIsScaledUpToTheBox() {
    let icon = DroppedFile.image(
      path: "/tmp/icon.png",
      title: "icon",
      pixelSize: CanvasSize(width: 40, height: 30)
    )
    let size = icon.tileSize()
    #expect(size.width > 400)
    #expect(abs(size.width / size.height - 40.0 / 30.0) < 0.001)
  }

  @Test func nonImagePasteboardsAreRefused() {
    let board = NSPasteboard(name: NSPasteboard.Name("mosaic.test.\(UUID().uuidString)"))
    board.clearContents()
    board.setString("just text", forType: .string)
    #expect(!CanvasFileDrop.canRead(board))
    #expect(CanvasFileDrop.files(from: board).isEmpty)
    #expect(CanvasFileDrop.pages(from: board).isEmpty)
  }

  @Test func aDraggedPageBecomesAWebAddress() {
    let board = NSPasteboard(name: NSPasteboard.Name("mosaic.test.\(UUID().uuidString)"))
    board.clearContents()
    board.setString("https://example.com/docs", forType: .URL)
    #expect(CanvasFileDrop.canRead(board))
    #expect(CanvasFileDrop.files(from: board).isEmpty)
    let pages = CanvasFileDrop.pages(from: board)
    #expect(pages.count == 1)
    #expect(pages.first?.contentValue == "https://example.com/docs")
    #expect(pages.first?.displayName == "example.com")
  }

  @Test func aBareHostIsNotAPageDrop() {
    let board = NSPasteboard(name: NSPasteboard.Name("mosaic.test.\(UUID().uuidString)"))
    board.clearContents()
    board.setString("example.com", forType: .string)
    #expect(CanvasFileDrop.pages(from: board).isEmpty)
    #expect(!CanvasFileDrop.canRead(board))
  }

  @Test func javascriptAndFileURLsAreNotPages() {
    let board = NSPasteboard(name: NSPasteboard.Name("mosaic.test.\(UUID().uuidString)"))
    board.clearContents()
    board.setString("javascript:alert(1)", forType: .string)
    #expect(CanvasFileDrop.pages(from: board).isEmpty)

    board.clearContents()
    board.writeObjects([URL(fileURLWithPath: "/tmp/page.html") as NSURL])
    #expect(CanvasFileDrop.pages(from: board).isEmpty)
  }

  @Test func aURLWrittenTwiceIsOnePage() {
    let board = NSPasteboard(name: NSPasteboard.Name("mosaic.test.\(UUID().uuidString)"))
    board.clearContents()
    let url = URL(string: "https://example.com/docs")!
    board.writeObjects([url as NSURL])
    board.setString(url.absoluteString, forType: .string)
    #expect(CanvasFileDrop.pages(from: board).count == 1)
  }

  @Test func aFileDropWinsOverAURLOnTheSamePasteboard() throws {
    let url = try writePNG(width: 80, height: 80, named: "also")
    defer { try? FileManager.default.removeItem(at: url) }
    let board = pasteboard(with: [url])
    board.setString("https://example.com", forType: .string)
    #expect(!CanvasFileDrop.files(from: board).isEmpty)
    #expect(!CanvasFileDrop.pages(from: board).isEmpty)
    guard case .files = CanvasFileDrop.classify(board) else {
      Issue.record("a real file still wins when a URL is also on the pasteboard")
      return
    }
  }

  /// Safari / Chrome put a favicon or drag preview next to `public.url`.
  /// That bitmap is not the drop — the page is.
  @Test func aPageDropBeatsAPasteboardPreviewImage() throws {
    let preview = try writePNG(width: 32, height: 32, named: "favicon")
    defer { try? FileManager.default.removeItem(at: preview) }
    let board = NSPasteboard(name: NSPasteboard.Name("mosaic.test.\(UUID().uuidString)"))
    board.clearContents()
    board.setString("https://example.com/docs", forType: .URL)
    board.setData(try Data(contentsOf: preview), forType: .png)
    #expect(!CanvasFileDrop.pages(from: board).isEmpty)
    #expect(CanvasFileDrop.fileURLs(from: board).isEmpty)
    guard case let .pages(pages) = CanvasFileDrop.classify(board) else {
      Issue.record("a URL with a preview image must still land as a web tile")
      return
    }
    #expect(pages.first?.contentValue == "https://example.com/docs")
    #expect(CanvasFileDrop.files(from: board).isEmpty)
  }

  @Test func aWeblocFileBecomesAPage() throws {
    let webloc = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-drop-\(UUID().uuidString).webloc")
    let plist: [String: String] = ["URL": "https://example.com/from-webloc"]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: webloc)
    defer { try? FileManager.default.removeItem(at: webloc) }

    let board = NSPasteboard(name: NSPasteboard.Name("mosaic.test.\(UUID().uuidString)"))
    board.clearContents()
    board.writeObjects([webloc as NSURL])
    let pages = CanvasFileDrop.pages(from: board)
    #expect(pages.count == 1)
    #expect(pages.first?.contentValue == "https://example.com/from-webloc")
    guard case .pages = CanvasFileDrop.classify(board) else {
      Issue.record("a webloc is a page, not a file tile")
      return
    }
  }

  /// The drop lands where the pointer was, in world coordinates — not at the
  /// centre of the canvas and not in view coordinates.
  @Test func theDropLandsUnderThePointer() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )

    var landed: CanvasPoint?
    var received: [DroppedFile] = []
    canvas.callbacks = CanvasSceneCallbacks(
      filesDropped: { images, point in
        received = images
        landed = point
      }
    )

    let dropped = DroppedFile.image(
      path: "/tmp/card.png",
      title: "card",
      pixelSize: CanvasSize(width: 600, height: 400)
    )
    let viewPoint = NSPoint(x: 500, y: 200)
    canvas.dropFiles([dropped], atViewPoint: viewPoint)

    let expected = CanvasTransform(
      viewport: CanvasViewport(center: .zero, zoom: 1),
      viewSize: CanvasSize(width: 800, height: 600)
    ).worldPoint(for: viewPoint)

    #expect(received.count == 1)
    #expect(landed == expected)
  }

  @Test func aDroppedPageLandsUnderThePointer() throws {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )

    var landed: CanvasPoint?
    var received: [WebAddress] = []
    canvas.callbacks = CanvasSceneCallbacks(
      pagesDropped: { pages, point in
        received = pages
        landed = point
      }
    )

    let page = try #require(WebAddress("https://example.com/docs"))
    let viewPoint = NSPoint(x: 500, y: 200)
    canvas.dropPages([page], atViewPoint: viewPoint)

    let expected = CanvasTransform(
      viewport: CanvasViewport(center: .zero, zoom: 1),
      viewSize: CanvasSize(width: 800, height: 600)
    ).worldPoint(for: viewPoint)

    #expect(received == [page])
    #expect(landed == expected)
  }
}
