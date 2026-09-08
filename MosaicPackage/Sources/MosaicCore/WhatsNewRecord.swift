import Foundation

/// Last What's New content revision shown. Runtime file, not SQLite; not the marketing version.
@MainActor
public enum WhatsNewRecord {
  public static var fileURL: URL = defaultFileURL()

  public static func defaultFileURL() -> URL {
    if let directory = try? MosaicSupport.directory() {
      return directory.appendingPathComponent("whats-new-version")
    }
    return URL(fileURLWithPath: MosaicSupport.path(of: "whats-new-version"))
  }

  public static var lastPresentedRevision: String? {
    get {
      guard let data = try? Data(contentsOf: fileURL),
        let text = String(data: data, encoding: .utf8)
      else { return nil }
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? nil : trimmed
    }
    set {
      let url = fileURL
      if let revision = newValue, !revision.isEmpty {
        try? FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        try? revision.data(using: .utf8)?.write(to: url, options: .atomic)
      } else {
        try? FileManager.default.removeItem(at: url)
      }
    }
  }

  public static func shouldPresent(currentRevision: String) -> Bool {
    guard !currentRevision.isEmpty else { return false }
    return lastPresentedRevision != currentRevision
  }

  public static func markPresented(currentRevision: String) {
    guard !currentRevision.isEmpty else { return }
    lastPresentedRevision = currentRevision
  }
}
