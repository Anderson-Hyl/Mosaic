import Foundation
import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite
struct WebAddressTests {
  @Test
  func aBareHostBecomesHttps() throws {
    let address = try #require(WebAddress("example.com"))
    #expect(address.url.absoluteString == "https://example.com")
    #expect(address.isSecure)
    #expect(address.displayName == "example.com")
  }

  @Test
  func httpAndHttpsSurviveRoundTrip() throws {
    for raw in ["https://developer.apple.com/documentation", "http://localhost:3000/path"] {
      let address = try #require(WebAddress(raw))
      let restored = try #require(WebAddress(content: address.contentValue))
      #expect(restored.contentValue == address.contentValue)
      #expect(WebAddress(address.contentValue)?.contentValue == address.contentValue)
    }
  }

  @Test(arguments: [
    "",
    "   ",
    "has spaces.com",
    "javascript:alert(1)",
    "data:text/html,hi",
    "file:///etc/passwd",
    "ftp://example.com",
  ])
  func rejectedInputsNeverBecomeAnAddress(text: String) {
    #expect(WebAddress(text) == nil)
  }

  @Test
  func hostWithPortIsNotAForeignScheme() throws {
    let address = try #require(WebAddress("localhost:8080"))
    #expect(address.url.host() == "localhost")
    #expect(address.url.port == 8080)
  }
}

@Suite
struct WebPolicyTests {
  @Test
  func onlyLiveTilesTakeInputOrEditTheAddress() {
    #expect(WebPolicy.takesInput(for: .live))
    #expect(WebPolicy.editsAddress(for: .live))
    #expect(!WebPolicy.takesInput(for: .preview))
    #expect(!WebPolicy.editsAddress(for: .preview))
    #expect(!WebPolicy.takesInput(for: .thumbnail))
    #expect(!WebPolicy.editsAddress(for: .thumbnail))
  }

  @Test
  func thumbnailsDoNotRenderThePage() {
    #expect(WebPolicy.rendersPage(for: .live))
    #expect(WebPolicy.rendersPage(for: .preview))
    #expect(!WebPolicy.rendersPage(for: .thumbnail))
  }

  @Test
  func admittedKeepsTheFocusedTileAndMostRecentOthers() {
    let ids = (0..<8).map { _ in CanvasNodeID() }
    let admitted = WebPolicy.admitted(wanted: ids, focused: ids[0], limit: 3)
    #expect(admitted.count == 3)
    #expect(admitted.contains(ids[0]))
    #expect(admitted.contains(ids[7]))
    #expect(admitted.contains(ids[6]))
  }

  @Test
  func underTheCapEverythingIsAdmitted() {
    let ids = (0..<3).map { _ in CanvasNodeID() }
    #expect(WebPolicy.admitted(wanted: ids, focused: nil, limit: 6) == Set(ids))
  }
}

@Suite
@MainActor
struct WebNodePlaceholderTests {
  @Test
  func emptyTileOffersAnAddress() {
    let placeholder = WebNodeView.placeholder(status: .blank, homepage: nil, hasPage: false)
    #expect(placeholder?.symbol == "globe")
    #expect(placeholder?.message.contains("page") == true)
    #expect(placeholder?.actionTitle == "Enter address")
  }

  @Test
  func loadedPageNeedsNoPlaceholder() {
    let address = WebAddress("example.com")
    #expect(
      WebNodeView.placeholder(status: .loaded, homepage: address, hasPage: true) == nil
    )
  }

  @Test
  func failureShowsTheMessage() {
    let placeholder = WebNodeView.placeholder(
      status: .failed("not found"),
      homepage: WebAddress("example.com"),
      hasPage: true
    )
    #expect(placeholder?.message == "not found")
  }
}
