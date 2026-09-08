import Foundation

public struct InstallLocation: Equatable, Sendable {
  public var bundlePath: String
  public var volumeIsReadOnly: Bool

  public init(bundlePath: String, volumeIsReadOnly: Bool) {
    self.bundlePath = bundlePath
    self.volumeIsReadOnly = volumeIsReadOnly
  }

  public var isTranslocated: Bool {
    bundlePath.contains("/AppTranslocation/")
  }

  public var needsMoveToApplications: Bool {
    isTranslocated || volumeIsReadOnly
  }

  public static func inspect(bundleURL: URL = Bundle.main.bundleURL) -> InstallLocation {
    let readOnly =
      (try? bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) ?? false
    return InstallLocation(bundlePath: bundleURL.path, volumeIsReadOnly: readOnly)
  }
}
