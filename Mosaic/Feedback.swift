import AppKit

/// Opens an editable email draft in the user's default mail application.
enum Feedback {
  static let emailAddress = "lamberthyl@gmail.com"

  static func emailDraftURL(version: String, build: String, systemVersion: String) -> URL {
    var url = URLComponents()
    url.scheme = "mailto"
    url.path = emailAddress
    url.queryItems = [
      URLQueryItem(name: "subject", value: "Mosaic Feedback"),
      URLQueryItem(
        name: "body",
        value: """
          What happened, or what would you like to improve?


          Steps to reproduce (for a bug):


          Expected behavior:


          Environment:
          Mosaic: \(version) (\(build))
          macOS: \(systemVersion)
          """.replacingOccurrences(of: "\n", with: "\r\n")),
    ]
    return url.url!
  }

  @MainActor
  static func openEmailDraft() {
    let info = Bundle.main.infoDictionary ?? [:]
    let os = ProcessInfo.processInfo.operatingSystemVersion
    let url = emailDraftURL(
      version: info["CFBundleShortVersionString"] as? String ?? "Unknown",
      build: info["CFBundleVersion"] as? String ?? "Unknown",
      systemVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    )
    guard !NSWorkspace.shared.open(url) else { return }
    let alert = NSAlert()
    alert.messageText = "Couldn't open your mail app"
    alert.informativeText = "Send your feedback to \(emailAddress)."
    alert.addButton(withTitle: "Copy Email Address")
    alert.addButton(withTitle: "Cancel")
    if alert.runModal() == .alertFirstButtonReturn {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(emailAddress, forType: .string)
    }
  }
}
