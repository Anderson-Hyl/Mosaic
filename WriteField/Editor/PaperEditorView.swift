import OSLog
import SwiftUI
import WebKit
import WriteFieldData

struct PaperEditorView: View {
  var topicID: UUID
  var initialBody: String
  var restoreNeedle: String
  var session: PaperSession
  var paperScrollEnabled: Bool
  var theme: WriteFieldTheme

  var body: some View {
    PaperEditorRepresentable(
      topicID: topicID,
      initialBody: initialBody,
      restoreNeedle: restoreNeedle,
      session: session,
      paperScrollEnabled: paperScrollEnabled,
      theme: theme
    )
  }
}

#if os(macOS)
  private struct PaperEditorRepresentable: NSViewRepresentable {
    var topicID: UUID
    var initialBody: String
    var restoreNeedle: String
    var session: PaperSession
    var paperScrollEnabled: Bool
    var theme: WriteFieldTheme

    func makeCoordinator() -> PaperEditorCoordinator {
      PaperEditorCoordinator(session: session)
    }

    func makeNSView(context: Context) -> WKWebView {
      context.coordinator.makeWebView(theme: theme)
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
      context.coordinator.update(
        topicID: topicID,
        initialBody: initialBody,
        restoreNeedle: restoreNeedle,
        session: session,
        paperScrollEnabled: paperScrollEnabled,
        theme: theme
      )
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: PaperEditorCoordinator) {
      coordinator.tearDown()
    }
  }
#else
  private struct PaperEditorRepresentable: UIViewRepresentable {
    var topicID: UUID
    var initialBody: String
    var restoreNeedle: String
    var session: PaperSession
    var paperScrollEnabled: Bool
    var theme: WriteFieldTheme

    func makeCoordinator() -> PaperEditorCoordinator {
      PaperEditorCoordinator(session: session)
    }

    func makeUIView(context: Context) -> WKWebView {
      context.coordinator.makeWebView(theme: theme)
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
      context.coordinator.update(
        topicID: topicID,
        initialBody: initialBody,
        restoreNeedle: restoreNeedle,
        session: session,
        paperScrollEnabled: paperScrollEnabled,
        theme: theme
      )
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: PaperEditorCoordinator) {
      coordinator.tearDown()
    }
  }
#endif

@MainActor
final class PaperEditorCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
  var session: PaperSession
  private var topicID: UUID?
  private var initialBody = ""
  private var restoreNeedle = ""
  private var loadedTopicID: UUID?
  private var isReady = false
  private var processRelaunchCount = 0
  private var paperScrollEnabled = true
  private var theme = WriteFieldTheme.lightDefault
  private var appliedTheme: WriteFieldTheme?
  private var hostRevision = 0
  private weak var webView: WKWebView?

  init(session: PaperSession) {
    self.session = session
  }

  func makeWebView(theme: WriteFieldTheme) -> WKWebView {
    self.theme = theme
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.defaultWebpagePreferences.allowsContentJavaScript = true
    configuration.setURLSchemeHandler(
      EditorSchemeHandler(), forURLScheme: EditorSchemeHandler.scheme)
    configuration.userContentController.add(self, name: EditorSchemeHandler.messageName)

    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.navigationDelegate = self
    webView.allowsBackForwardNavigationGestures = false
    webView.setContentHuggingPriority(.defaultLow, for: .vertical)
    webView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    #if DEBUG
      webView.isInspectable = true
    #endif
    #if os(iOS)
      webView.isOpaque = true
      webView.scrollView.keyboardDismissMode = .interactive
      webView.scrollView.minimumZoomScale = 1
      webView.scrollView.maximumZoomScale = 1
      webView.scrollView.pinchGestureRecognizer?.isEnabled = false
    #else
      webView.allowsMagnification = false
    #endif
    self.webView = webView
    applyNativePaperChrome(theme)
    applyPaperScrollEnabled(paperScrollEnabled)
    webView.load(URLRequest(url: EditorSchemeHandler.indexURL))
    return webView
  }

  func update(
    topicID: UUID,
    initialBody: String,
    restoreNeedle: String,
    session: PaperSession,
    paperScrollEnabled: Bool,
    theme: WriteFieldTheme
  ) {
    self.session = session
    self.topicID = topicID
    self.initialBody = initialBody
    self.restoreNeedle = restoreNeedle
    self.theme = theme
    applyNativePaperChrome(theme)
    applyPaperScrollEnabled(paperScrollEnabled)
    if isReady {
      applyThemeIfNeeded()
      if loadedTopicID != topicID {
        applyDocument()
      }
    }
  }

  func tearDown() {
    session.flush()
    webView?.configuration.userContentController.removeScriptMessageHandler(
      forName: EditorSchemeHandler.messageName
    )
    webView?.navigationDelegate = nil
    webView = nil
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    guard message.name == EditorSchemeHandler.messageName else { return }
    guard
      JSONSerialization.isValidJSONObject(message.body),
      let data = try? JSONSerialization.data(withJSONObject: message.body),
      let parsed = try? JSONDecoder().decode(PaperBridgeMessage.self, from: data)
    else {
      editorBridgeLogger.error("bridge.decode_failed")
      return
    }

    editorBridgeLogger.debug(
      "bridge.receive type=\(parsed.type, privacy: .public) revision=\(parsed.revision ?? -1) bodyLength=\(parsed.body?.utf16.count ?? 0)"
    )

    switch parsed.type {
    case "ready":
      isReady = true
      applyThemeIfNeeded(force: true)
      applyDocument()
    case "composition":
      session.handleComposition(parsed.composing ?? false)
    case "doc":
      guard let revision = parsed.revision else { return }
      session.handleDoc(
        body: parsed.body ?? "",
        revision: revision,
        composing: parsed.composing ?? false
      )
    case "layout":
      guard let revision = parsed.revision else { return }
      session.handleLayout(
        selection: parsed.selection?.paperSelection ?? PaperSelection(),
        caretParagraph: parsed.caretParagraph?.caretParagraph ?? CaretParagraph(),
        revision: revision
      )
    default:
      break
    }
  }

  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction
  ) async -> WKNavigationActionPolicy {
    navigationAction.request.url?.scheme == EditorSchemeHandler.scheme ? .allow : .cancel
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    processRelaunchCount = 0
    applyPaperScrollEnabled(paperScrollEnabled)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    guard processRelaunchCount < 2 else { return }
    processRelaunchCount += 1
    editorBridgeLogger.error("editor.process_terminated relaunch=\(self.processRelaunchCount)")
    isReady = false
    loadedTopicID = nil
    webView.load(URLRequest(url: EditorSchemeHandler.indexURL))
  }

  private func applyPaperScrollEnabled(_ enabled: Bool) {
    paperScrollEnabled = enabled
    #if os(iOS)
      webView?.scrollView.isScrollEnabled = enabled
    #endif
  }

  private func applyNativePaperChrome(_ theme: WriteFieldTheme) {
    guard let webView else { return }
    #if os(macOS)
      webView.underPageBackgroundColor = theme.surfaces.paper.nsColor
    #else
      let paper = theme.surfaces.paper.uiColor
      webView.underPageBackgroundColor = paper
      webView.backgroundColor = paper
      webView.scrollView.backgroundColor = paper
    #endif
  }

  private func applyThemeIfNeeded(force: Bool = false) {
    guard isReady, let webView else { return }
    if !force, appliedTheme == theme { return }
    appliedTheme = theme
    let tokens = theme.paperEditorTokens.bridgeObject
    editorBridgeLogger.debug("bridge.send command=setTheme")
    Task {
      _ = try? await webView.callAsyncJavaScript(
        "window.writeField.setTheme(tokens); return true;",
        arguments: ["tokens": tokens],
        in: nil,
        contentWorld: .page
      )
    }
  }

  private func applyDocument() {
    guard let webView, let topicID else { return }
    loadedTopicID = topicID
    hostRevision += 1
    session.attach(topicID: topicID, persistedBody: initialBody, revision: hostRevision)
    let body = initialBody
    let needle = restoreNeedle
    let revision = hostRevision
    editorBridgeLogger.debug(
      "bridge.send command=setDocument revision=\(revision) bodyLength=\(body.utf16.count)"
    )
    Task {
      _ = try? await webView.callAsyncJavaScript(
        "window.writeField.setDocument(body, needle, revision); return true;",
        arguments: ["body": body, "needle": needle, "revision": revision],
        in: nil,
        contentWorld: .page
      )
    }
  }
}

private struct PaperBridgeMessage: Decodable {
  var type: String
  var body: String?
  var composing: Bool?
  var revision: Int?
  var selection: SelectionPayload?
  var caretParagraph: ParagraphPayload?
}

private let editorBridgeLogger = Logger(
  subsystem: "com.stareraadaspace.writefield",
  category: "PaperEditorBridge"
)

private struct SelectionPayload: Decodable {
  var from: Int
  var to: Int
  var exact: String
  var prefix: String
  var suffix: String
  var empty: Bool

  var paperSelection: PaperSelection {
    PaperSelection(
      from: from,
      to: to,
      exact: exact,
      prefix: prefix,
      suffix: suffix,
      isEmpty: empty
    )
  }
}

private struct ParagraphPayload: Decodable {
  var minY: Double
  var maxY: Double
  var index: Int

  var caretParagraph: CaretParagraph {
    CaretParagraph(minY: minY, maxY: maxY, index: index, isValid: true)
  }
}

@MainActor
final class EditorSchemeHandler: NSObject, WKURLSchemeHandler {
  static let scheme = "writefield"
  static let messageName = "paper"
  static let indexURL = URL(string: "writefield://editor/index.html")!

  func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
    guard let url = urlSchemeTask.request.url else {
      urlSchemeTask.didFailWithError(URLError(.badURL))
      return
    }
    guard let resource = EditorResource.file(named: url.lastPathComponent) else {
      urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
      return
    }
    let response = URLResponse(
      url: url,
      mimeType: resource.mimeType,
      expectedContentLength: resource.data.count,
      textEncodingName: "utf-8"
    )
    urlSchemeTask.didReceive(response)
    urlSchemeTask.didReceive(resource.data)
    urlSchemeTask.didFinish()
  }

  func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}

enum EditorResource {
  struct File {
    var data: Data
    var mimeType: String
  }

  static func file(named fileName: String) -> File? {
    let ext = (fileName as NSString).pathExtension
    let name = (fileName as NSString).deletingPathExtension
    let mimeType: String
    switch ext {
    case "html": mimeType = "text/html"
    case "js": mimeType = "text/javascript"
    case "css": mimeType = "text/css"
    default: return nil
    }
    let subdirectories = ["dist", "Editor/dist", "Editor"]
    let urls: [URL?] =
      subdirectories.map {
        Bundle.main.url(forResource: name, withExtension: ext, subdirectory: $0)
      } + [Bundle.main.url(forResource: name, withExtension: ext)]
    for url in urls {
      if let url, let data = try? Data(contentsOf: url) {
        return File(data: data, mimeType: mimeType)
      }
    }
    return nil
  }
}
