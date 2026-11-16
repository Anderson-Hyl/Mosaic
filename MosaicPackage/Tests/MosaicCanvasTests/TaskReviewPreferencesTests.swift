import AppKit
import Foundation
import JavaScriptCore
import Network
import MosaicCore
import Testing
import WebKit

@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct TaskReviewPreferencesTests {
  private func isolatedDefaults() -> UserDefaults {
    UserDefaults(suiteName: "TaskReviewPreferencesTests.\(UUID().uuidString)")!
  }

  private func reviewURL(port: Int = 49321) throws -> PlannotatorReviewURL {
    try #require(PlannotatorReviewURL("http://127.0.0.1:\(port)/review?token=private"))
  }

  @Test
  func remembersOnlyOnboardingAndDisplayPreferences() throws {
    let defaults = isolatedDefaults()
    let preferences = TaskReviewPreferences(defaults: defaults)
    let review = try reviewURL()
    #expect(preferences.values.isEmpty)
    let selected = [
      "plannotator-plan-look-v2": "resolved",
      "plannotator-plan-look-choice-resolved": "true",
      "plannotator-announce-tui-herdr-seen": "1",
      "plannotator-grid-enabled": "false",
      "plannotator-theme": "system",
      "plannotator-light-theme": "plannotator-modern",
      "plannotator-dark-theme": "github",
      "plannotator-plan-width": "wide",
      "plannotator-document-text-size": "17",
      "plannotator-document-font-family": "SF Mono",
      "plannotator-panel-width": "320.5",
    ]
    for (key, value) in selected {
      #expect(preferences.record(
        ["key": key, "value": value], sourceURL: review.url,
        isMainFrame: true, reviewURL: review
      ))
    }
    for key in [
      "plannotator-draft", "annotations", "chat", "plannotator-identity",
      "plannotator-permission-mode", "plannotator-ai-provider", "plannotator-save-path",
      "plannotator-auto-close", "plannotator-filebrowser-dirs",
    ] {
      #expect(!preferences.record(
        ["key": key, "value": "private review content"], sourceURL: review.url,
        isMainFrame: true, reviewURL: review
      ))
    }
    #expect(TaskReviewPreferences(defaults: defaults).values == selected)
  }

  @Test
  func requiresExactBoundOriginAndMainFrame() throws {
    let preferences = TaskReviewPreferences(defaults: isolatedDefaults())
    let review = try reviewURL()
    let change = ["key": "plannotator-theme", "value": "light"]
    for destination in [
      "http://127.0.0.1:49322/review", "http://localhost:49321/review",
      "https://127.0.0.1:49321/review", "http://user@127.0.0.1:49321/review",
      "https://example.com", "about:blank",
    ] {
      #expect(!preferences.record(
        change, sourceURL: URL(string: destination), isMainFrame: true, reviewURL: review
      ))
    }
    #expect(!preferences.record(
      change, sourceURL: review.url, isMainFrame: false, reviewURL: review
    ))
    #expect(!preferences.record(
      change, sourceURL: nil, isMainFrame: true, reviewURL: review
    ))
    #expect(preferences.record(
      change, sourceURL: URL(string: "http://127.0.0.1:49321/other"),
      isMainFrame: true, reviewURL: review
    ))
  }

  @Test
  func rejectsInvalidValuesAndHonorsExplicitRemoval() throws {
    let defaults = isolatedDefaults()
    defaults.set([
      "plannotator-theme": "dark",
      "plannotator-grid-enabled": "invalid",
      "plannotator-draft": "private",
    ], forKey: TaskReviewPreferences.defaultsKey)
    let preferences = TaskReviewPreferences(defaults: defaults)
    let review = try reviewURL()
    #expect(preferences.values == ["plannotator-theme": "dark"])
    for (key, value) in [
      ("plannotator-theme", "automatic"), ("plannotator-plan-look-v2", "true"),
      ("plannotator-announce-ask-session-seen", "2"),
      ("plannotator-document-text-size", "10"), ("plannotator-panel-width", "1000"),
      ("plannotator-document-font-family", "bad\nfont"),
      ("plannotator-color-theme", "../secret"),
    ] {
      #expect(!preferences.record(
        ["key": key, "value": value], sourceURL: review.url,
        isMainFrame: true, reviewURL: review
      ))
    }
    #expect(preferences.record(
      ["key": "plannotator-theme", "value": NSNull()], sourceURL: review.url,
      isMainFrame: true, reviewURL: review
    ))
    #expect(preferences.values.isEmpty)
    #expect(TaskReviewPreferences(defaults: defaults).values.isEmpty)
  }

  @Test
  func bootstrapRestoresBeforePageScriptsAndReportsOnlyAllowlistedCookies() throws {
    let preferences = TaskReviewPreferences(defaults: isolatedDefaults())
    let first = try reviewURL()
    _ = preferences.record(
      ["key": "plannotator-plan-look-v2", "value": "resolved"],
      sourceURL: first.url, isMainFrame: true, reviewURL: first
    )
    let next = try reviewURL(port: 49322)
    let script = preferences.userScript(for: next)
    #expect(script.injectionTime == .atDocumentStart)
    #expect(script.isForMainFrameOnly)
    let context = try #require(JSContext())
    context.evaluateScript(Self.cookieFixture)
    context.evaluateScript(script.source)
    #expect(context.exception == nil)
    #expect(context.evaluateScript("document.cookie")?.toString()
      == "plannotator-plan-look-v2=resolved")
    context.evaluateScript("""
      document.cookie = 'plannotator-theme=light; path=/';
      document.cookie = 'draft=secret; path=/';
      document.cookie = 'plannotator-theme=; path=/; max-age=0';
      """)
    #expect(context.exception == nil)
    #expect(context.evaluateScript("JSON.stringify(messages)")?.toString()
      == "[{\"key\":\"plannotator-theme\",\"value\":\"light\"},{\"key\":\"plannotator-theme\",\"value\":null}]")
    #expect(context.evaluateScript("localStorage.getItem('draft')")?.toString() == "local only")

    let foreign = try #require(JSContext())
    foreign.evaluateScript(Self.cookieFixture)
    foreign.evaluateScript("location.origin = 'http://127.0.0.1:49323'")
    foreign.evaluateScript(script.source)
    #expect(foreign.evaluateScript("document.cookie")?.toString() == "")
    #expect(foreign.evaluateScript("messages.length")?.toInt32() == 0)
  }

  @Test
  func onlyReviewWebViewsGetThePreferenceBridge() throws {
    let sessions = WebSessionStore(
      dataStore: { .nonPersistent() }, reviewPreferences: isolatedDefaults()
    )
    defer { sessions.closeAll() }
    let firstID = CanvasNodeID()
    let first = try sessions.openReview(firstID, url: reviewURL())
    let second = try sessions.openReview(CanvasNodeID(), url: reviewURL(port: 49322))
    #expect(first.configuration.websiteDataStore !== second.configuration.websiteDataStore)
    #expect(!first.configuration.websiteDataStore.isPersistent)
    #expect(first.configuration.userContentController.userScripts.count == 1)
    let ordinary = sessions.open(
      CanvasNodeID(), address: try #require(WebAddress("http://127.0.0.1:49323"))
    )
    #expect(ordinary.configuration.userContentController.userScripts.isEmpty)
    sessions.close(firstID)
    #expect(first.configuration.userContentController.userScripts.isEmpty)
  }

  @Test(.timeLimit(.minutes(1)))
  func nativeReviewRestoresCookiesAtFirstInlineScriptAcrossLocalhostPorts() async throws {
    _ = NSApplication.shared
    let defaults = isolatedDefaults()
    let foreign = try ReviewPreferencesHTTPFixture(html: """
      <script>
        window.webkit.messageHandlers.mosaicTaskReviewPreferences.postMessage({
          key: 'plannotator-theme', value: 'dark'
        });
        parent.postMessage('preference-bridge-attempted', '*');
      </script>
      """)
    let foreignPort = try await foreign.start()
    defer { foreign.stop() }
    let firstServer = try ReviewPreferencesHTTPFixture(html: """
      <script>
        document.cookie = 'plannotator-plan-look-v2=resolved; path=/';
        document.cookie = 'plannotator-theme=light; path=/';
        document.cookie = 'review-draft=private; path=/';
        localStorage.setItem('review-draft', 'private');
        sessionStorage.setItem('review-chat', 'private');
      </script>
      """)
    let firstPort = try await firstServer.start()
    defer { firstServer.stop() }
    let firstSessions = WebSessionStore(
      dataStore: { .nonPersistent() }, reviewPreferences: defaults
    )
    defer { firstSessions.closeAll() }
    let firstID = CanvasNodeID()
    let firstURL = try #require(PlannotatorReviewURL("http://127.0.0.1:\(firstPort)/"))
    let first = try firstSessions.openReview(firstID, url: firstURL)
    let navigation = ReviewPreferencesNavigation()
    try await navigation.waitForLoad(first)
    #expect(TaskReviewPreferences(defaults: defaults).values == [
      "plannotator-plan-look-v2": "resolved", "plannotator-theme": "light",
    ])
    firstSessions.close(firstID)

    let nextServer = try ReviewPreferencesHTTPFixture(html: """
      <script>
        window.early = {
          cookies: document.cookie,
          draft: localStorage.getItem('review-draft'),
          chat: sessionStorage.getItem('review-chat')
        };
        window.addEventListener('message', event => {
          if (event.data === 'preference-bridge-attempted') window.foreignBridgeAttempted = true;
        });
      </script>
      <iframe src="http://127.0.0.1:\(foreignPort)/"></iframe>
      """)
    let nextPort = try await nextServer.start()
    defer { nextServer.stop() }
    #expect(firstPort != nextPort)
    let nextSessions = WebSessionStore(
      dataStore: { .nonPersistent() }, reviewPreferences: defaults
    )
    defer { nextSessions.closeAll() }
    let nextURL = try #require(PlannotatorReviewURL("http://127.0.0.1:\(nextPort)/"))
    let next = try nextSessions.openReview(CanvasNodeID(), url: nextURL)
    try await navigation.waitForLoad(next)
    let result = try await next.evaluateJavaScript("JSON.stringify(window.early)")
    let encoded = try #require(result as? String)
    let early = try #require(
      JSONSerialization.jsonObject(with: Data(encoded.utf8)) as? [String: Any]
    )
    let cookies = try #require(early["cookies"] as? String)
    #expect(cookies.contains("plannotator-plan-look-v2=resolved"))
    #expect(cookies.contains("plannotator-theme=light"))
    #expect(!cookies.contains("private"))
    #expect(early["draft"] is NSNull)
    #expect(early["chat"] is NSNull)
    #expect(try await next.evaluateJavaScript("window.foreignBridgeAttempted === true") as? Bool == true)
    #expect(TaskReviewPreferences(defaults: defaults).values["plannotator-theme"] == "light")
    _ = try await next.evaluateJavaScript("document.cookie = 'plannotator-theme=system; path=/'")
    #expect(TaskReviewPreferences(defaults: defaults).values["plannotator-theme"] == "system")
  }

  private static let cookieFixture = """
    var messages = [];
    var cookies = {};
    function Document() {}
    Object.defineProperty(Document.prototype, 'cookie', {
      configurable: true,
      get() { return Object.entries(cookies).map(([k, v]) => `${k}=${v}`).join('; '); },
      set(raw) {
        const pair = raw.split(';', 1)[0];
        const separator = pair.indexOf('=');
        const key = pair.slice(0, separator);
        if (raw.includes('max-age=0')) delete cookies[key];
        else cookies[key] = pair.slice(separator + 1);
      }
    });
    var document = new Document();
    var location = { origin: 'http://127.0.0.1:49322' };
    var window = { webkit: { messageHandlers: {
      mosaicTaskReviewPreferences: { postMessage(value) { messages.push(value); } }
    } } };
    window.top = window;
    var localStorage = { getItem() { return 'local only'; } };
    """
}

private final class ReviewPreferencesHTTPFixture: @unchecked Sendable {
  private let listener: NWListener
  private let response: Data

  init(html: String) throws {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
    listener = try NWListener(using: parameters)
    let data = Data(html.utf8)
    response = Data((
      "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n"
        + "Content-Length: \(data.count)\r\nConnection: close\r\n\r\n"
    ).utf8) + data
  }

  func start() async throws -> Int {
    let listener = listener
    let response = response
    listener.newConnectionHandler = { connection in
      connection.start(queue: .global())
      connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { _, _, _, _ in
        connection.send(content: response, completion: .contentProcessed { _ in
          connection.cancel()
        })
      }
    }
    return try await withCheckedThrowingContinuation { continuation in
      listener.stateUpdateHandler = { state in
        switch state {
        case .ready:
          listener.stateUpdateHandler = nil
          continuation.resume(returning: Int(listener.port!.rawValue))
        case .failed(let error):
          listener.stateUpdateHandler = nil
          continuation.resume(throwing: error)
        default:
          break
        }
      }
      listener.start(queue: .global())
    }
  }

  func stop() { listener.cancel() }
}

@MainActor
private final class ReviewPreferencesNavigation: NSObject, WKNavigationDelegate {
  private var completion: CheckedContinuation<Void, any Error>?

  func waitForLoad(_ webView: WKWebView) async throws {
    let originalDelegate = webView.navigationDelegate
    defer { webView.navigationDelegate = originalDelegate }
    try await withCheckedThrowingContinuation { continuation in
      completion = continuation
      webView.navigationDelegate = self
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    completion?.resume()
    completion = nil
  }

  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: any Error
  ) {
    completion?.resume(throwing: error)
    completion = nil
  }

  func webView(
    _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error
  ) {
    completion?.resume(throwing: error)
    completion = nil
  }
}
