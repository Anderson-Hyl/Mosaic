import AppKit
import MosaicCore
import UniformTypeIdentifiers

/// Turns a dragging pasteboard into tiles the canvas can place.
///
/// Files stay where they are and the tile references them. Only raw data —
/// an image dragged out of another app, which has nowhere to live — is written
/// down, and then into the app's own folder.
@MainActor
public enum CanvasFileDrop {
  public static let gif = NSPasteboard.PasteboardType("com.compuserve.gif")

  public static let acceptedTypes: [NSPasteboard.PasteboardType] = [
    .fileURL, gif, .png, .tiff, .URL, .string,
  ]

  /// How much of a text file a tile will show. A tile is a window onto a file,
  /// not a reason to hold a 50 MB log in memory.
  public static let maximumTextBytes = 200_000

  public static var storageDirectory: URL = {
    let directory =
      (try? MosaicSupport.directory()) ?? URL(fileURLWithPath: NSTemporaryDirectory())
    return directory.appendingPathComponent("Images", isDirectory: true)
  }()

  public static func canRead(_ pasteboard: NSPasteboard) -> Bool {
    !droppableURLs(in: pasteboard).isEmpty
      || pasteboard.data(forType: gif) != nil
      || NSImage(pasteboard: pasteboard) != nil
      || !pages(from: pasteboard).isEmpty
  }

  public static func files(from pasteboard: NSPasteboard) -> [DroppedFile] {
    let files = droppableURLs(in: pasteboard).compactMap(dropped(fromFile:))
    guard files.isEmpty else { return files }
    // A GIF is written through byte for byte: re-encoding it as a still would
    // throw away the animation, which is the reason it was dropped in.
    if let data = pasteboard.data(forType: gif),
      let image = NSImage(data: data),
      let path = write(data, extension: "gif")
    {
      return [.image(path: path, title: "Image", pixelSize: pixelSize(of: image))]
    }
    guard let image = NSImage(pasteboard: pasteboard),
      let data = pngData(of: image),
      let path = write(data, extension: "png")
    else { return [] }
    return [.image(path: path, title: "Image", pixelSize: pixelSize(of: image))]
  }

  /// http(s) pages dragged from a browser or as text. File URLs stay files;
  /// a bare host without a scheme is not a drop — the create sheet assumes
  /// https, a drag must already look like a page.
  public static func pages(from pasteboard: NSPasteboard) -> [WebAddress] {
    var seen: Set<String> = []
    var pages: [WebAddress] = []

    func consider(_ raw: String) {
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard trimmed.contains("://"), let address = WebAddress(trimmed) else { return }
      guard seen.insert(address.contentValue).inserted else { return }
      pages.append(address)
    }

    let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: [:])
    for case let url as URL in objects ?? [] where !url.isFileURL {
      consider(url.absoluteString)
    }
    if let string = pasteboard.string(forType: .URL) {
      consider(string)
    }
    if pages.isEmpty, let string = pasteboard.string(forType: .string) {
      consider(string)
    }
    return pages
  }

  /// Text of a dropped code file, capped so a huge file cannot stall the canvas.
  public static func text(atPath path: String) -> String? {
    guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: maximumTextBytes), !data.isEmpty
    else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private static func droppableURLs(in pasteboard: NSPasteboard) -> [URL] {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
    let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: options)
    return ((objects as? [URL]) ?? []).filter { kind(of: $0) != nil }
  }

  /// What a file becomes. Directories first — they have no useful UTType from
  /// their (usually absent) extension — then images: an SVG is both text and
  /// an image, and it is worth more as a picture.
  static func kind(of url: URL) -> CanvasNodeKind? {
    var isDirectory: ObjCBool = false
    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
      isDirectory.boolValue
    {
      return .files
    }
    guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
    if type.conforms(to: .image) { return .image }
    if type.conforms(to: .text) || type.conforms(to: .sourceCode) || type.conforms(to: .script) {
      return .code
    }
    return nil
  }

  private static func dropped(fromFile url: URL) -> DroppedFile? {
    switch kind(of: url) {
    case .image:
      guard let image = NSImage(contentsOf: url) else { return nil }
      return .image(
        path: url.path,
        title: url.deletingPathExtension().lastPathComponent,
        pixelSize: pixelSize(of: image)
      )
    case .code:
      // The extension stays in a code tile's title: `.swift` is information.
      return .code(path: url.path, title: url.lastPathComponent)
    case .files:
      return DroppedFile(path: url.path, title: url.lastPathComponent, kind: .files)
    default:
      return nil
    }
  }

  private static func pixelSize(of image: NSImage) -> CanvasSize {
    let representation = image.representations.first
    let width = representation.map { Double($0.pixelsWide) } ?? Double(image.size.width)
    let height = representation.map { Double($0.pixelsHigh) } ?? Double(image.size.height)
    guard width > 0, height > 0 else {
      return CanvasSize(width: Double(image.size.width), height: Double(image.size.height))
    }
    return CanvasSize(width: width, height: height)
  }

  private static func pngData(of image: NSImage) -> Data? {
    guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff)
    else { return nil }
    return bitmap.representation(using: .png, properties: [:])
  }

  private static func write(_ data: Data, extension pathExtension: String) -> String? {
    let directory = storageDirectory
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let url = directory.appendingPathComponent("\(UUID().uuidString).\(pathExtension)")
      try data.write(to: url)
      return url.path
    } catch {
      return nil
    }
  }
}
