import AppKit

/// Direct distribution still needs a reachable support destination. The public
/// website repo accepts reports without exposing the private app repository.
enum Feedback {
  static let issuesURL = URL(string: "https://github.com/Anderson-Hyl/mosaic-web/issues")!

  static func issueDraftURL(version: String, build: String, systemVersion: String) -> URL {
    var url = URLComponents(
      url: issuesURL.appendingPathComponent("new"), resolvingAgainstBaseURL: false)!
    url.queryItems = [
      URLQueryItem(name: "title", value: "[Mosaic] "),
      URLQueryItem(
        name: "body",
        value: """
          <!-- This report will be public. Review the text and any screenshots before submitting. -->

          ### What happened, or what would you like to improve?


          ### Steps to reproduce (for a bug)

          1.

          ### Expected behavior


          ### Screenshots (optional)


          ### Environment

          - Mosaic: \(version) (\(build))
          - macOS: \(systemVersion)
          """),
    ]
    return url.url ?? issuesURL
  }

  @MainActor
  static func openIssueDraft() {
    let info = Bundle.main.infoDictionary ?? [:]
    let os = ProcessInfo.processInfo.operatingSystemVersion
    let url = issueDraftURL(
      version: info["CFBundleShortVersionString"] as? String ?? "Unknown",
      build: info["CFBundleVersion"] as? String ?? "Unknown",
      systemVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    )
    guard !NSWorkspace.shared.open(url) else { return }
    let alert = NSAlert()
    alert.messageText = "Couldn't open GitHub"
    alert.informativeText = "You can send feedback at \(issuesURL.absoluteString)."
    alert.addButton(withTitle: "Copy Link")
    alert.addButton(withTitle: "Cancel")
    if alert.runModal() == .alertFirstButtonReturn {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
  }
}
