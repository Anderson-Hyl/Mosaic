import Foundation

/// Local lock bit. A tiny file in this build's Application Support folder, so
/// ⌘Q cannot drop an in-memory UserDefaults write. Debug and Release keep
/// separate folders, so they do not share a lock.
@MainActor
public enum MosaicLockFlag {
  public static var fileURL: URL = defaultFileURL()

  public static func defaultFileURL() -> URL {
    if let directory = try? MosaicSupport.directory() {
      return directory.appendingPathComponent("locked")
    }
    return URL(fileURLWithPath: MosaicSupport.path(of: "locked"))
  }

  public static var isLocked: Bool {
    get { FileManager.default.fileExists(atPath: fileURL.path) }
    set {
      let url = fileURL
      if newValue {
        try? FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        try? Data().write(to: url, options: .atomic)
      } else {
        try? FileManager.default.removeItem(at: url)
      }
    }
  }
}
