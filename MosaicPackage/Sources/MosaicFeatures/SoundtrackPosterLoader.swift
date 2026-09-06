import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import MosaicCore

@MainActor
public final class SoundtrackPosterLoader {
  private var task: Task<Void, Never>?
  private var lastURL: URL?
  private var lastImage: NSImage?
  private let thumb = ArtworkImageCache()

  public init() {}

  public func apply(_ soundtrack: RoomSoundtrack?, into deliver: @escaping (NSImage?) -> Void) {
    let url = soundtrack?.artworkURL
    if url == lastURL {
      deliver(lastImage)
      return
    }
    lastURL = url
    task?.cancel()
    guard let url else {
      lastImage = nil
      deliver(nil)
      return
    }
    task = Task {
      let image = await Self.fetchBlurred(url)
      guard !Task.isCancelled else { return }
      lastImage = image
      deliver(image)
    }
  }

  private static func fetchBlurred(_ url: URL) async -> NSImage? {
    let data: Data
    do {
      (data, _) = try await URLSession.shared.data(from: url)
    } catch {
      return nil
    }
    guard !Task.isCancelled, let image = NSImage(data: data) else { return nil }
    return blur(image) ?? image
  }

  private static let ciContext = CIContext(options: [
    .workingColorSpace: NSColorSpace.sRGB.cgColorSpace as Any
  ])

  public func applyThumb(_ soundtrack: RoomSoundtrack?, into deliver: @escaping (NSImage?) -> Void) {
    thumb.apply(soundtrack?.artworkURL, into: deliver)
  }

  public func applyThumb(url: URL?, into deliver: @escaping (NSImage?) -> Void) {
    thumb.apply(url, into: deliver)
  }

  private static func blur(_ image: NSImage) -> NSImage? {
    guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let input = CIImage(bitmapImageRep: bitmap)
    else { return nil }
    let filter = CIFilter.gaussianBlur()
    filter.inputImage = input.clampedToExtent()
    filter.radius = 28
    guard
      let output = filter.outputImage?.cropped(to: input.extent),
      let cgImage = ciContext.createCGImage(output, from: input.extent)
    else { return nil }
    return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
  }
}

@MainActor
private final class ArtworkImageCache {
  private var task: Task<Void, Never>?
  private var lastURL: URL?
  private var lastImage: NSImage?

  func apply(_ url: URL?, into deliver: @escaping (NSImage?) -> Void) {
    if url == lastURL {
      deliver(lastImage)
      return
    }
    lastURL = url
    task?.cancel()
    guard let url else {
      lastImage = nil
      deliver(nil)
      return
    }
    // Keep the last bitmap until the next one is in hand. Delivering nil here
    // is what flashed the chrome card Apple Music red between queue entries.
    task = Task {
      let data: Data
      do {
        (data, _) = try await URLSession.shared.data(from: url)
      } catch {
        return
      }
      guard !Task.isCancelled, let image = NSImage(data: data) else { return }
      lastImage = image
      deliver(image)
    }
  }
}
