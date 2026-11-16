import Foundation
import MosaicCore
import WebKit

@MainActor
final class TaskReviewPreferences: NSObject, WKScriptMessageHandler {
  static let defaultsKey = "mosaic.taskReview.preferences.v1"
  static let messageName = "mosaicTaskReviewPreferences"

  // Plannotator Pi 0.28.55 stores these settings in cookies, not localStorage.
  private static let choices: [String: Set<String>] = [
    "plannotator-plan-look-v2": ["notice", "resolved"],
    "plannotator-plan-look-choice-resolved": ["true"],
    "plannotator-look-feel-announcement-seen": ["2"],
    "plannotator-announce-tui-herdr-seen": ["1"],
    "plannotator-announce-ask-session-seen": ["1"],
    "plannotator-announce-agent-tool-seen": ["1"],
    "plannotator-announce-inbox-seen": ["1"],
    "plannotator-grid-enabled": ["true", "false"],
    "plannotator-theme": ["light", "dark", "system"],
    "plannotator-toc-enabled": ["true", "false"],
    "plannotator-sticky-actions-enabled": ["true", "false"],
    "plannotator-plan-width": ["compact", "default", "wide"],
    "plannotator-document-text-size": ["13", "15", "17", "19", "21"],
  ]
  private static let paletteKeys: Set<String> = [
    "plannotator-color-theme", "plannotator-light-theme", "plannotator-dark-theme",
  ]
  private static let numberRanges: [String: ClosedRange<Double>] = [
    "plannotator-diagram-shadow": 0...100,
    "plannotator-panel-width": 200...600,
    "plannotator-toc-width": 160...400,
  ]
  private static let fontKey = "plannotator-document-font-family"
  static let allowedKeys = Set(choices.keys).union(paletteKeys)
    .union(numberRanges.keys).union([fontKey])

  private final class Registration {
    weak var webView: WKWebView?
    let reviewURL: PlannotatorReviewURL

    init(webView: WKWebView, reviewURL: PlannotatorReviewURL) {
      self.webView = webView
      self.reviewURL = reviewURL
    }
  }

  private let defaults: UserDefaults
  private var registrations: [ObjectIdentifier: Registration] = [:]

  init(defaults: UserDefaults) {
    self.defaults = defaults
  }

  var values: [String: String] {
    (defaults.dictionary(forKey: Self.defaultsKey) ?? [:]).reduce(into: [:]) { result, entry in
      guard let value = entry.value as? String, Self.accepts(value, for: entry.key) else { return }
      result[entry.key] = value
    }
  }

  static func accepts(_ value: String, for key: String) -> Bool {
    if let choices = choices[key] { return choices.contains(value) }
    if paletteKeys.contains(key) {
      return !value.isEmpty && value.utf8.count <= 64
        && value.unicodeScalars.allSatisfy {
          (97...122).contains($0.value) || (48...57).contains($0.value) || $0 == "-"
        }
    }
    if let range = numberRanges[key], let number = Double(value), range.contains(number) {
      return value.utf8.count <= 16
    }
    if key == fontKey {
      return value.utf8.count <= 200
        && value.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }
    return false
  }

  @discardableResult
  func record(
    _ body: Any,
    sourceURL: URL?,
    isMainFrame: Bool,
    reviewURL: PlannotatorReviewURL
  ) -> Bool {
    guard isMainFrame, let sourceURL, reviewURL.allowsNavigation(to: sourceURL),
      let change = body as? [String: Any], let key = change["key"] as? String,
      Self.allowedKeys.contains(key)
    else { return false }
    var updated = values
    if change["value"] is NSNull {
      updated.removeValue(forKey: key)
    } else if let value = change["value"] as? String, Self.accepts(value, for: key) {
      updated[key] = value
    } else {
      return false
    }
    guard updated != values else { return false }
    defaults.set(updated, forKey: Self.defaultsKey)
    return true
  }

  func install(in webView: WKWebView, for reviewURL: PlannotatorReviewURL) {
    registrations[ObjectIdentifier(webView)] = Registration(webView: webView, reviewURL: reviewURL)
    let controller = webView.configuration.userContentController
    controller.add(self, name: Self.messageName)
    controller.addUserScript(userScript(for: reviewURL))
  }

  func remove(from webView: WKWebView) {
    guard registrations.removeValue(forKey: ObjectIdentifier(webView)) != nil else { return }
    webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageName)
    webView.configuration.userContentController.removeAllUserScripts()
  }

  func userScript(for reviewURL: PlannotatorReviewURL) -> WKUserScript {
    var origin = URLComponents(url: reviewURL.url, resolvingAgainstBaseURL: false)!
    origin.path = ""
    origin.query = nil
    origin.fragment = nil
    let originJSON = json(origin.string!)
    let valuesJSON = json(values)
    let keysJSON = json(Self.allowedKeys.sorted())
    let source = """
      (() => {
        if (window.top !== window || location.origin !== \(originJSON)) return;
        const saved = \(valuesJSON);
        const keys = new Set(\(keysJSON));
        const cookie = Object.getOwnPropertyDescriptor(Document.prototype, 'cookie');
        if (!cookie?.get || !cookie?.set) return;
        for (const [key, value] of Object.entries(saved)) {
          cookie.set.call(document,
            `${key}=${encodeURIComponent(value)}; path=/; max-age=31536000; SameSite=Lax`);
        }
        Object.defineProperty(document, 'cookie', {
          configurable: true,
          get() { return cookie.get.call(document); },
          set(value) {
            cookie.set.call(document, value);
            const key = String(value).split('=', 1)[0].trim();
            if (!keys.has(key)) return;
            const entry = cookie.get.call(document).split('; ')
              .find(part => part.startsWith(`${key}=`));
            try {
              window.webkit.messageHandlers.\(Self.messageName).postMessage({
                key, value: entry ? decodeURIComponent(entry.slice(key.length + 1)) : null
              });
            } catch {}
          }
        });
      })();
      """
    return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
  }

  private func json(_ value: some Encodable) -> String {
    String(decoding: try! JSONEncoder().encode(value), as: UTF8.self)
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    guard message.name == Self.messageName, let webView = message.webView,
      let registration = registrations[ObjectIdentifier(webView)],
      record(
        message.body, sourceURL: message.frameInfo.request.url,
        isMainFrame: message.frameInfo.isMainFrame, reviewURL: registration.reviewURL
      )
    else { return }
    registrations = registrations.filter { $0.value.webView != nil }
    for registration in registrations.values {
      guard let webView = registration.webView else { continue }
      let controller = webView.configuration.userContentController
      controller.removeAllUserScripts()
      controller.addUserScript(userScript(for: registration.reviewURL))
    }
  }
}
