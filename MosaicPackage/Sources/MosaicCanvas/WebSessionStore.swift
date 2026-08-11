import AppKit
import MosaicCore
import WebKit

/// Owns the web views independently of the tiles that display them.
///
/// A page carries state only Mosaic holds — scroll position, half-typed form
/// text, a login. Panning a tile off screen or dropping a render tier must not
/// lose any of it, so the web view outlives the tile shell that borrows it, the
/// same rule `TerminalSessionStore` follows and the opposite of a window stream.
///
/// A session is created by *opening a page* and by nothing else. Rendering a
/// tile, observing it, or asking after its status never brings one into being:
/// a canvas of ten web tiles must not become ten page loads on the second
/// layout pass.
@MainActor
public final class WebSessionStore: NSObject {
  public enum Status: Equatable, Sendable {
    case blank
    case loading
    case loaded
    /// Parked past `WebPolicy.maxLoadedPages`: detached and media stopped, but
    /// the page and its state are still here.
    case suspended
    /// The web content process died — off screen, usually. The page reloads
    /// itself the next time a tile asks for it.
    case interrupted
    case failed(String)
  }

  public struct PageState: Equatable, Sendable {
    public var title: String
    public var currentURL: String
    public var canGoBack: Bool
    public var canGoForward: Bool

    public init(
      title: String = "",
      currentURL: String = "",
      canGoBack: Bool = false,
      canGoForward: Bool = false
    ) {
      self.title = title
      self.currentURL = currentURL
      self.canGoBack = canGoBack
      self.canGoForward = canGoForward
    }
  }

  @MainActor
  public struct Observer {
    public var stateChanged: (Status, PageState) -> Void

    public init(stateChanged: @escaping (Status, PageState) -> Void) {
      self.stateChanged = stateChanged
    }
  }

  /// Handed the keyboard back by a focused page. Installed by the canvas.
  public var onEscape: ((CanvasNodeID) -> Void)?

  @MainActor
  private final class Session {
    var webView: WKWebView?
    var address: WebAddress?
    var status: Status = .blank
    var state = PageState()
    var snapshot: NSImage?
    var observer: Observer?
    var observerOwner: ObjectIdentifier?
    var activationSequence: Int = 0
    var wantsRender = false
    /// The page died while parked; reload before showing it again.
    var needsReload = false
  }

  private var sessions: [CanvasNodeID: Session] = [:]
  private var idsByWebView: [ObjectIdentifier: CanvasNodeID] = [:]
  private var focusedID: CanvasNodeID?
  private var activationCounter = 0
  private var escapeMonitor: Any?

  /// Evaluated on the first page opened, never at construction: an unused store
  /// must stay as inert as the other two, and `WKWebsiteDataStore.default()` is
  /// not — it puts a persistent store on disk for whoever asks.
  private let makeDataStore: @MainActor () -> WKWebsiteDataStore
  private var dataStore: WKWebsiteDataStore?

  public init(dataStore: @escaping @MainActor () -> WKWebsiteDataStore = { .default() }) {
    self.makeDataStore = dataStore
    super.init()
    installEscapeMonitor()
  }

  deinit {
    MainActor.assumeIsolated {
      if let escapeMonitor {
        NSEvent.removeMonitor(escapeMonitor)
      }
    }
  }

  // MARK: - Reading

  /// True once a page has actually been opened for this tile.
  ///
  /// Deliberately not "a record exists": every visible tile has a record, and a
  /// tier gate built on record existence would load a page merely for being
  /// looked at.
  public func hasLoadedPage(for id: CanvasNodeID) -> Bool {
    sessions[id]?.webView != nil
  }

  /// The homepage last opened for this tile, if any. Distinct from the page's
  /// current URL: following a link leaves this alone.
  public func homepage(for id: CanvasNodeID) -> WebAddress? {
    sessions[id]?.address
  }

  public func status(for id: CanvasNodeID) -> Status {
    sessions[id]?.status ?? .blank
  }

  public func state(for id: CanvasNodeID) -> PageState {
    sessions[id]?.state ?? PageState()
  }

  public func snapshot(for id: CanvasNodeID) -> NSImage? {
    sessions[id]?.snapshot
  }

  public var loadedPageIDs: Set<CanvasNodeID> {
    Set(sessions.compactMap { $0.value.webView == nil ? nil : $0.key })
  }

  // MARK: - Observing

  /// Registers the tile view that draws this session and replays the current
  /// state, so a rebuilt tile never shows a stale address for a frame.
  ///
  /// - Parameter owner: the view. A nil observer only unregisters when `owner`
  ///   is still the registered one.
  public func observe(_ id: CanvasNodeID, from owner: AnyObject, with observer: Observer?) {
    guard let observer else {
      guard let session = sessions[id],
        session.observerOwner == ObjectIdentifier(owner)
      else { return }
      session.observer = nil
      session.observerOwner = nil
      return
    }
    let session = session(for: id)
    session.observer = observer
    session.observerOwner = ObjectIdentifier(owner)
    observer.stateChanged(session.status, session.state)
  }

  // MARK: - Rendering intent

  /// A visible tile saying what it wants. Called on every render, and it opens
  /// nothing — see the type's note.
  public func activate(_ id: CanvasNodeID, tier: NodeRenderTier, isFocused: Bool) {
    let session = session(for: id)
    let wantsRender = WebPolicy.rendersPage(for: tier)

    if isFocused {
      focusedID = id
    } else if focusedID == id {
      focusedID = nil
    }

    if !session.wantsRender, wantsRender {
      // Coming back into view counts as use, so a tile the user just panned to
      // outranks one parked off screen.
      activationCounter += 1
      session.activationSequence = activationCounter
    }
    session.wantsRender = wantsRender
    reconcile()
  }

  /// The tile stopped drawing this session — culled, recycled onto another
  /// node, or its room was switched away from.
  ///
  /// Ignored when `owner` is no longer the view drawing the session: a
  /// replacement may already have taken over, and parking its page because its
  /// predecessor is being released would blank it for nothing.
  public func deactivate(_ id: CanvasNodeID, from owner: AnyObject) {
    guard let session = sessions[id] else { return }
    guard session.observerOwner == nil || session.observerOwner == ObjectIdentifier(owner) else {
      return
    }
    session.wantsRender = false
    if focusedID == id { focusedID = nil }
    captureSnapshot(session)
    reconcile()
  }

  /// Which pages keep rendering. Everything past the cap is parked rather than
  /// unloaded — a page beyond the limit is expensive, and losing what the user
  /// typed into it is worse.
  private func reconcile() {
    let wanted = sessions
      .filter { $0.value.webView != nil && $0.value.wantsRender }
      .sorted { $0.value.activationSequence < $1.value.activationSequence }
      .map(\.key)
    let admitted = WebPolicy.admitted(wanted: wanted, focused: focusedID)

    for (id, session) in sessions {
      guard let webView = session.webView else { continue }
      let isParked = !admitted.contains(id)
      webView.setAllMediaPlaybackSuspended(isParked)
      switch session.status {
      case .suspended where !isParked:
        session.status = session.state.currentURL.isEmpty ? .blank : .loaded
        publish(session)
      case .loaded where isParked, .interrupted where isParked:
        session.status = .suspended
        publish(session)
      default:
        break
      }
    }
  }

  /// True while this tile is allowed to draw its page. A parked tile shows its
  /// last snapshot instead.
  public func mayRender(_ id: CanvasNodeID) -> Bool {
    guard let session = sessions[id], session.webView != nil else { return false }
    return session.status != .suspended
  }

  // MARK: - Opening

  /// Opens `address`, creating the page on first use.
  ///
  /// The only path that brings a web view into existence, so every load is
  /// traceable to a deliberate act: a focused tile with an address, a typed
  /// address, or an agent call.
  @discardableResult
  public func open(
    _ id: CanvasNodeID,
    address: WebAddress,
    initialSize: CGSize = CGSize(width: 480, height: 320)
  ) -> WKWebView {
    let session = session(for: id)
    let webView = session.webView ?? makeWebView(for: id, initialSize: initialSize)
    session.webView = webView
    session.address = address
    session.needsReload = false
    session.status = .loading
    publish(session)
    webView.load(URLRequest(url: address.url))
    return webView
  }

  /// The page a tile already has, reloading it first when its web content
  /// process died while parked.
  public func page(for id: CanvasNodeID) -> WKWebView? {
    guard let session = sessions[id], let webView = session.webView else { return nil }
    if session.needsReload, let address = session.address {
      session.needsReload = false
      session.status = .loading
      publish(session)
      webView.load(URLRequest(url: address.url))
    }
    return webView
  }

  public func reload(_ id: CanvasNodeID) {
    guard let session = sessions[id], let webView = session.webView else { return }
    session.status = .loading
    publish(session)
    if webView.url == nil, let address = session.address {
      webView.load(URLRequest(url: address.url))
    } else {
      webView.reload()
    }
  }

  public func goBack(_ id: CanvasNodeID) {
    sessions[id]?.webView?.goBack()
  }

  public func goForward(_ id: CanvasNodeID) {
    sessions[id]?.webView?.goForward()
  }

  /// Hands the page to the system browser. The way out of a tile.
  @discardableResult
  public func openExternally(_ id: CanvasNodeID) -> Bool {
    guard let session = sessions[id] else { return false }
    guard let url = session.webView?.url ?? session.address?.url else { return false }
    return NSWorkspace.shared.open(url)
  }

  // MARK: - Ending

  /// Ends a session for good. Called when its tile is deleted.
  public func close(_ id: CanvasNodeID) {
    guard let session = sessions.removeValue(forKey: id) else { return }
    if focusedID == id { focusedID = nil }
    guard let webView = session.webView else { return }
    idsByWebView.removeValue(forKey: ObjectIdentifier(webView))
    webView.navigationDelegate = nil
    webView.uiDelegate = nil
    webView.stopLoading()
    webView.removeFromSuperview()
  }

  public func closeSessions(for ids: some Sequence<CanvasNodeID>) {
    for id in ids {
      close(id)
    }
  }

  public func closeAll() {
    closeSessions(for: Array(sessions.keys))
  }

  // MARK: - Internals

  private func session(for id: CanvasNodeID) -> Session {
    if let existing = sessions[id] { return existing }
    let session = Session()
    sessions[id] = session
    return session
  }

  private func makeWebView(for id: CanvasNodeID, initialSize: CGSize) -> WKWebView {
    let store = dataStore ?? makeDataStore()
    dataStore = store

    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = store
    configuration.defaultWebpagePreferences.allowsContentJavaScript = true

    let webView = WKWebView(
      frame: NSRect(origin: .zero, size: initialSize),
      configuration: configuration
    )
    webView.navigationDelegate = self
    webView.uiDelegate = self
    // Two-finger swipe is canvas pan; magnification is canvas zoom.
    webView.allowsBackForwardNavigationGestures = false
    webView.allowsMagnification = false
    webView.underPageBackgroundColor = .clear
    idsByWebView[ObjectIdentifier(webView)] = id
    return webView
  }

  private func publish(_ session: Session) {
    session.observer?.stateChanged(session.status, session.state)
  }

  private func refreshState(_ webView: WKWebView) {
    guard let id = idsByWebView[ObjectIdentifier(webView)], let session = sessions[id] else {
      return
    }
    session.state = PageState(
      title: webView.title ?? "",
      currentURL: webView.url?.absoluteString ?? "",
      canGoBack: webView.canGoBack,
      canGoForward: webView.canGoForward
    )
    publish(session)
  }

  private func session(of webView: WKWebView) -> (CanvasNodeID, Session)? {
    guard let id = idsByWebView[ObjectIdentifier(webView)], let session = sessions[id] else {
      return nil
    }
    return (id, session)
  }

  private func captureSnapshot(_ session: Session) {
    guard let webView = session.webView, webView.window != nil,
      webView.bounds.width > 0, webView.bounds.height > 0
    else { return }
    webView.takeSnapshot(with: nil) { image, _ in
      guard let image else { return }
      MainActor.assumeIsolated {
        session.snapshot = image
      }
    }
  }

  // MARK: - Escape

  private func installEscapeMonitor() {
    guard escapeMonitor == nil else { return }
    escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self else { return event }
      return self.releaseKeyboardIfEscaping(event)
    }
  }

  /// A `WKWebView` swallows Esc, so the canvas's own "innermost out" key
  /// handling can never see it and a focused page becomes a trap — including
  /// inside a fullscreen presentation, where Esc is the way back. A local
  /// monitor is the same seam the terminal uses for Shift+Enter.
  private func releaseKeyboardIfEscaping(_ event: NSEvent) -> NSEvent? {
    guard event.keyCode == 53 else { return event }
    guard let responder = NSApp.keyWindow?.firstResponder as? NSView,
      let id = owningSession(of: responder)
    else { return event }
    onEscape?(id)
    return nil
  }

  private func owningSession(of responder: NSView) -> CanvasNodeID? {
    var view: NSView? = responder
    while let current = view {
      if let webView = current as? WKWebView, let id = idsByWebView[ObjectIdentifier(webView)] {
        return id
      }
      view = current.superview
    }
    return nil
  }
}

/// `WKNavigationDelegate` callbacks arrive on the main thread; `@preconcurrency`
/// accepts that rather than forcing the whole store nonisolated.
extension WebSessionStore: @preconcurrency WKNavigationDelegate {
  public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    guard let (_, session) = session(of: webView) else { return }
    session.status = .loading
    refreshState(webView)
  }

  public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    refreshState(webView)
  }

  public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard let (_, session) = session(of: webView) else { return }
    session.status = .loaded
    refreshState(webView)
  }

  public func webView(
    _ webView: WKWebView,
    didFail navigation: WKNavigation!,
    withError error: any Error
  ) {
    fail(webView, with: error)
  }

  public func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: any Error
  ) {
    fail(webView, with: error)
  }

  /// The page died — parked off screen is when WebKit reclaims one. Marked so
  /// the next tile that asks for it reloads instead of attaching a white
  /// rectangle that reports itself as loaded.
  public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    guard let (_, session) = session(of: webView) else { return }
    session.needsReload = true
    session.status = .interrupted
    publish(session)
  }

  public func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = navigationAction.request.url else {
      decisionHandler(.allow)
      return
    }
    guard let scheme = url.scheme?.lowercased() else {
      decisionHandler(.cancel)
      return
    }
    if scheme == "http" || scheme == "https" || scheme == "about" {
      decisionHandler(.allow)
      return
    }
    // A link out to another app is the system's business, not a tile's.
    decisionHandler(.cancel)
    NSWorkspace.shared.open(url)
  }

  private func fail(_ webView: WKWebView, with error: any Error) {
    guard let (_, session) = session(of: webView) else { return }
    let code = (error as NSError).code
    // Superseded or deliberately stopped loads are not failures to report.
    guard code != NSURLErrorCancelled else { return }
    session.status = .failed(error.localizedDescription)
    refreshState(webView)
  }
}

extension WebSessionStore: @preconcurrency WKUIDelegate {
  /// `target="_blank"` has nowhere to go on a canvas. Load it in the same tile
  /// rather than dropping the click on the floor.
  public func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
      webView.load(URLRequest(url: url))
    }
    return nil
  }

  /// Mosaic asks for no camera or microphone, and a page in a tile does not get
  /// to be the reason it starts.
  public func webView(
    _ webView: WKWebView,
    requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo,
    type: WKMediaCaptureType,
    decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
  ) {
    decisionHandler(.deny)
  }
}
