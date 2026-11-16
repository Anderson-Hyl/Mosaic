import AppKit
import MosaicComponents
import MosaicCore
import Testing
import WebKit

@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct TaskReviewWebTests {
  private func reviewURL(_ path: String = "review?token=one") throws -> PlannotatorReviewURL {
    try #require(PlannotatorReviewURL("http://127.0.0.1:49321/\(path)"))
  }

  private func reviewNode(content: String = "") -> CanvasNode {
    CanvasNode(
      kind: .web,
      title: "Task Review",
      frame: CanvasRect(x: 0, y: 0, width: 480, height: 320),
      content: content,
      taskReview: TaskReviewBinding(taskID: UUID())
    )
  }

  private func descendants<T: NSView>(of view: NSView, as type: T.Type) -> [T] {
    let current = (view as? T).map { [$0] } ?? []
    return current + view.subviews.flatMap { descendants(of: $0, as: type) }
  }

  private func isVisible(_ view: NSView) -> Bool {
    var candidate: NSView? = view
    while let current = candidate {
      if current.isHidden { return false }
      candidate = current.superview
    }
    return true
  }

  @Test
  func everyReviewGetsItsOwnEphemeralStoreAndNoHomepage() throws {
    var ordinaryStoreRequests = 0
    let ordinaryDataStore = WKWebsiteDataStore.nonPersistent()
    let sessions = WebSessionStore(dataStore: {
      ordinaryStoreRequests += 1
      return ordinaryDataStore
    })
    defer { sessions.closeAll() }
    let firstID = CanvasNodeID()
    let secondID = CanvasNodeID()
    let url = try reviewURL()
    let first = try sessions.openReview(firstID, url: url)
    let second = try sessions.openReview(secondID, url: url)
    #expect(ordinaryStoreRequests == 0)
    #expect(!first.configuration.websiteDataStore.isPersistent)
    #expect(!second.configuration.websiteDataStore.isPersistent)
    #expect(first.configuration.websiteDataStore !== second.configuration.websiteDataStore)
    #expect(first.configuration.defaultWebpagePreferences.allowsContentJavaScript)
    let scripts = first.configuration.userContentController.userScripts
    #expect(scripts.count == 1)
    #expect(scripts.first?.injectionTime == .atDocumentStart)
    #expect(scripts.first?.isForMainFrameOnly == true)
    #expect(sessions.homepage(for: firstID) == nil)
    #expect(sessions.reviewURL(for: firstID) == url)

    let ordinary = sessions.open(
      CanvasNodeID(),
      address: try #require(WebAddress("https://example.com"))
    )
    #expect(ordinaryStoreRequests == 1)
    #expect(ordinary.configuration.websiteDataStore === ordinaryDataStore)
    #expect(first.configuration.websiteDataStore !== ordinaryDataStore)
  }

  @Test
  func repeatedDeliveryDoesNotReloadOrReplaceAReview() throws {
    let sessions = WebSessionStore(dataStore: { .nonPersistent() })
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    let url = try reviewURL()
    let page = try sessions.openReview(id, url: url)
    page.stopLoading()
    sessions.webView(page, didFinish: nil)

    let repeated = try sessions.openReview(id, url: url)
    #expect(repeated === page)
    #expect(sessions.status(for: id) == .loaded)
    let otherURL = try reviewURL("review?token=two")
    #expect(throws: WebSessionStore.ReviewOpenError.conflictingSession) {
      try sessions.openReview(id, url: otherURL)
    }
    #expect(sessions.reviewURL(for: id) == url)
    #expect(sessions.status(for: id) == .loaded)

    let ordinaryAddress = try #require(WebAddress("https://example.com"))
    #expect(sessions.open(id, address: ordinaryAddress) === page)
    #expect(sessions.homepage(for: id) == nil)
    let ordinaryID = CanvasNodeID()
    let ordinaryPage = sessions.open(ordinaryID, address: ordinaryAddress)
    #expect(throws: WebSessionStore.ReviewOpenError.conflictingSession) {
      try sessions.openReview(ordinaryID, url: url)
    }
    #expect(sessions.page(for: ordinaryID) === ordinaryPage)
    #expect(sessions.homepage(for: ordinaryID) == ordinaryAddress)
  }

  @Test
  func contentProcessFailureStaysUnavailableUntilExplicitReload() throws {
    let sessions = WebSessionStore(dataStore: { .nonPersistent() })
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    let url = try reviewURL()
    let page = try sessions.openReview(id, url: url)
    page.stopLoading()
    sessions.webView(page, didFinish: nil)
    sessions.webViewWebContentProcessDidTerminate(page)
    sessions.activate(id, tier: .thumbnail, isFocused: false)
    #expect(sessions.page(for: id) === page)
    sessions.activate(id, tier: .live, isFocused: true)
    #expect(sessions.status(for: id) == .interrupted)
    #expect(!sessions.mayRender(id))
    #expect(try sessions.openReview(id, url: url) === page)
    #expect(sessions.status(for: id) == .interrupted)
    sessions.webView(page, didStartProvisionalNavigation: nil)
    sessions.webView(page, didFinish: nil)
    #expect(sessions.status(for: id) == .interrupted)

    sessions.reload(id)
    #expect(sessions.status(for: id) == .loading)
    #expect(sessions.mayRender(id))
  }

  @Test
  func ordinaryPagesStillReloadAfterAContentProcessFailure() throws {
    let sessions = WebSessionStore(dataStore: { .nonPersistent() })
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    let address = try #require(WebAddress("https://example.com"))
    let page = sessions.open(id, address: address)
    page.stopLoading()
    sessions.webView(page, didFinish: nil)
    sessions.webViewWebContentProcessDidTerminate(page)
    #expect(sessions.status(for: id) == .interrupted)
    #expect(sessions.page(for: id) === page)
    #expect(sessions.status(for: id) == .loading)
    #expect(sessions.homepage(for: id) == address)
    #expect(sessions.reviewURL(for: id) == nil)
  }

  @Test
  func navigationFailureStaysUnavailableAcrossTierChanges() throws {
    let sessions = WebSessionStore(dataStore: { .nonPersistent() })
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    let page = try sessions.openReview(id, url: reviewURL())
    page.stopLoading()
    let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost)
    sessions.webView(page, didFailProvisionalNavigation: nil, withError: error)
    let failure = sessions.status(for: id)
    #expect(failure == .failed(error.localizedDescription))
    sessions.activate(id, tier: .thumbnail, isFocused: false)
    sessions.activate(id, tier: .live, isFocused: true)
    #expect(sessions.page(for: id) === page)
    #expect(sessions.status(for: id) == failure)
    #expect(!sessions.mayRender(id))
  }

  @Test
  func navigationOnlyAllowsSameOriginOrUserActivatedExternalHTTPLinks() throws {
    let url = try reviewURL()
    #expect(
      WebSessionStore.reviewNavigationDisposition(
        for: url, to: URL(string: "http://127.0.0.1:49321/diff?token=one"),
        isTopLevel: true, isUserActivatedLink: false
      ) == .allow
    )
    for destination in [
      "https://example.com/docs", "http://127.0.0.1:49322/", "http://localhost:49321/",
    ] {
      #expect(
        WebSessionStore.reviewNavigationDisposition(
          for: url, to: URL(string: destination),
          isTopLevel: true, isUserActivatedLink: true
        ) == .openExternally
      )
      #expect(
        WebSessionStore.reviewNavigationDisposition(
          for: url, to: URL(string: destination),
          isTopLevel: true, isUserActivatedLink: false
        ) == .cancel
      )
    }
    for destination in ["file:///etc/passwd", "javascript:alert(1)", "mailto:me@example.com"] {
      #expect(
        WebSessionStore.reviewNavigationDisposition(
          for: url, to: URL(string: destination),
          isTopLevel: true, isUserActivatedLink: true
        ) == .cancel
      )
    }
    #expect(
      WebSessionStore.reviewNavigationDisposition(
        for: url, to: URL(string: "https://example.com/embedded"),
        isTopLevel: false, isUserActivatedLink: false
      ) == .allow
    )
    #expect(
      WebSessionStore.reviewNavigationDisposition(
        for: url, to: url.url, isTopLevel: true,
        isUserActivatedLink: false, isUnavailable: true
      ) == .cancel
    )
  }

  @Test
  func restoredReviewNeverLoadsContentOrOffersAddressEntry() throws {
    let node = reviewNode(content: "http://127.0.0.1:49321/old-review?token=secret")
    let sessions = WebSessionStore(dataStore: { .nonPersistent() })
    defer { sessions.closeAll() }
    let view = WebNodeView(node: node, tier: .live, theme: .standard, sessions: sessions)
    view.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
    view.layoutSubtreeIfNeeded()
    view.beginEditing()
    #expect(!sessions.hasLoadedPage(for: node.id))
    #expect(sessions.homepage(for: node.id) == nil)
    #expect(sessions.reviewURL(for: node.id) == nil)
    let address = try #require(descendants(of: view, as: WebAddressField.self).first)
    #expect(!isVisible(address))
    #expect(!address.isEditable)
    let empty = try #require(descendants(of: view, as: TileEmptyState.self).first)
    #expect(isVisible(empty))
    #expect(descendants(of: empty, as: TileActionButton.self).allSatisfy { !isVisible($0) })
    let placeholder = WebNodeView.placeholder(
      status: .blank, homepage: nil, hasPage: false, isReview: true
    )
    #expect(placeholder?.message.contains("Review unavailable") == true)
    #expect(placeholder?.message.contains("Start a new review from the task session") == true)
    #expect(placeholder?.actionTitle == nil)
  }

  @Test
  func runtimeDeliveryDoesNotStealFocusOrRewriteTheHomepage() throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
      styleMask: [.titled], backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    defer { window.orderOut(nil) }
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
    window.contentView = host
    let focusedControl = ReviewFocusKeeperView(frame: .zero)
    host.addSubview(focusedControl)
    #expect(window.makeFirstResponder(focusedControl))
    let node = reviewNode(content: "https://example.com/not-the-review")
    let sessions = WebSessionStore(dataStore: { .nonPersistent() })
    defer { sessions.closeAll() }
    let view = WebNodeView(node: node, tier: .live, theme: .standard, sessions: sessions)
    view.frame = NSRect(x: 0, y: 40, width: 480, height: 320)
    host.addSubview(view)
    let url = try reviewURL()
    let page = try sessions.openReview(node.id, url: url)
    page.stopLoading()
    sessions.webView(page, didFinish: nil)
    var addressSubmissions = 0
    view.onAddressSubmitted = { _ in addressSubmissions += 1 }
    view.apply(node: node, tier: .live, theme: .standard, isSelected: true)
    #expect(window.firstResponder === focusedControl)
    #expect(page.isDescendant(of: view))
    #expect(sessions.reviewURL(for: node.id) == url)
    #expect(sessions.homepage(for: node.id) == nil)
    #expect(sessions.status(for: node.id) == .loaded)
    #expect(addressSubmissions == 0)
    let reload = descendants(of: view, as: TileTitleBarButton.self).first {
      $0.accessibilityLabel() == "Reload Page"
    }
    #expect(try #require(reload).isHidden == false)
    sessions.close(node.id)
    #expect(!sessions.hasLoadedPage(for: node.id))
    #expect(sessions.reviewURL(for: node.id) == nil)
    #expect(page.navigationDelegate == nil)
  }

  @Test
  func endedReviewIsStickilyUnavailableAndKeepsItsTile() throws {
    let sessions = WebSessionStore(dataStore: { WKWebsiteDataStore.nonPersistent() })
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    let url = try reviewURL()
    _ = try sessions.openReview(id, url: url)
    #expect(!sessions.markReviewUnavailable(CanvasNodeID()))
    #expect(sessions.markReviewUnavailable(id))
    #expect(sessions.markReviewUnavailable(id))
    #expect(!sessions.mayRender(id))
    #expect(sessions.reviewURL(for: id) == url)
    let placeholder = WebNodeView.placeholder(
      status: .failed(WebSessionStore.reviewEndedMessage), homepage: nil, hasPage: true, isReview: true)
    #expect(placeholder?.message.contains("ended without a decision") == true)
    #expect(placeholder?.message.contains("Nothing was approved") == true)
    // An ordinary page is never marked.
    let ordinary = CanvasNodeID()
    sessions.open(ordinary, address: try #require(WebAddress("https://example.com")))
    #expect(!sessions.markReviewUnavailable(ordinary))
  }
}

@MainActor
private final class ReviewFocusKeeperView: NSView {
  override var acceptsFirstResponder: Bool { true }
}
