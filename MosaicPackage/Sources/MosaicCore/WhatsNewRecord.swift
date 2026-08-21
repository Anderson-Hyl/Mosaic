import Foundation

/// Last What's New marketing version this build has shown. Runtime file, not SQLite.
@MainActor
public enum WhatsNewRecord {
  public static var fileURL: URL = defaultFileURL()

  public static func defaultFileURL() -> URL {
    if let directory = try? MosaicSupport.directory() {
      return directory.appendingPathComponent("whats-new-version")
    }
    return URL(fileURLWithPath: MosaicSupport.path(of: "whats-new-version"))
  }

  public static var lastPresentedVersion: String? {
    get {
      guard let data = try? Data(contentsOf: fileURL),
        let text = String(data: data, encoding: .utf8)
      else { return nil }
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? nil : trimmed
    }
    set {
      let url = fileURL
      if let version = newValue, !version.isEmpty {
        try? FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        try? version.data(using: .utf8)?.write(to: url, options: .atomic)
      } else {
        try? FileManager.default.removeItem(at: url)
      }
    }
  }

  public static func shouldPresent(currentVersion: String) -> Bool {
    guard !currentVersion.isEmpty else { return false }
    return lastPresentedVersion != currentVersion
  }

  public static func markPresented(currentVersion: String) {
    guard !currentVersion.isEmpty else { return }
    lastPresentedVersion = currentVersion
  }
}
