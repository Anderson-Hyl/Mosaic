import AppKit
import MosaicCore
import Testing

@testable import MosaicComponents

@MainActor
@Suite
struct MosaicTourTests {
  private func pages(_ count: Int) -> [MosaicTourPage] {
    (0..<count).map {
      MosaicTourPage(media: nil, title: "Page \($0)", body: "Body \($0)")
    }
  }

  private func makeView(_ count: Int = 3) -> MosaicTourView {
    _ = NSApplication.shared
    return MosaicTourView(pages: pages(count), theme: .standard)
  }

  @Test func aTourOpensOnItsFirstPage() {
    let view = makeView()
    #expect(view.currentIndex == 0)
    #expect(view.titleTextForTesting == "Page 0")
    #expect(view.bodyTextForTesting == "Body 0")
    #expect(view.isBackVisibleForTesting == false)
    #expect(view.isCloseVisibleForTesting)
    #expect(view.dotCountForTesting == 3)
    #expect(view.advanceTitleForTesting == "Continue")
  }

  @Test func theLastPageFinishesInsteadOfAdvancing() {
    let view = makeView()
    var finished = 0
    view.onFinish = { finished += 1 }

    view.stepForward()
    #expect(view.currentIndex == 1)
    #expect(view.isBackVisibleForTesting)
    #expect(view.advanceTitleForTesting == "Continue")

    view.stepForward()
    #expect(view.isOnLastPage)
    #expect(view.advanceTitleForTesting == "Done")
    #expect(view.isCloseVisibleForTesting)
    #expect(finished == 0)

    view.stepForward()
    #expect(finished == 1)
    #expect(view.currentIndex == 2)
  }

  @Test func backStopsAtTheFirstPage() {
    let view = makeView()
    view.stepForward()
    view.stepBack()
    #expect(view.currentIndex == 0)
    view.stepBack()
    #expect(view.currentIndex == 0)
  }

  @Test func aSinglePageTourFinishesRightAway() {
    let view = makeView(1)
    var finished = 0
    view.onFinish = { finished += 1 }
    #expect(view.isOnLastPage)
    #expect(view.advanceTitleForTesting == "Done")
    view.stepForward()
    #expect(finished == 1)
  }

  @Test func theCardIsLockedToTheWordiestPage() {
    let short = [MosaicTourPage(media: nil, title: "A", body: "B")]
    let long =
      short + [
        MosaicTourPage(
          media: nil,
          title: "A much longer headline that has to wrap onto a second line",
          body: String(repeating: "Words that keep going. ", count: 12)
        )
      ]
    let shortSize = MosaicTourView.contentSize(pages: short, theme: .standard)
    let longSize = MosaicTourView.contentSize(pages: long, theme: .standard)
    #expect(shortSize.width == MosaicTourView.mediaSize.width)
    #expect(shortSize.height > MosaicTourView.mediaSize.height)
    #expect(longSize.height > shortSize.height)
  }

  @Test func anAppearanceChangeKeepsTheCurrentSlide() {
    let view = makeView()
    view.stepForward()
    view.appearance = NSAppearance(named: .darkAqua)
    view.viewDidChangeEffectiveAppearance()
    #expect(view.currentIndex == 1)
  }

  @Test func arrowKeysPageAndEscapeCloses() {
    let view = makeView()
    var closed = 0
    view.onClose = { closed += 1 }

    view.keyDown(with: Self.key(124))
    #expect(view.currentIndex == 1)
    view.keyDown(with: Self.key(123))
    #expect(view.currentIndex == 0)
    view.keyDown(with: Self.key(53))
    #expect(closed == 1)
  }

  @Test func rapidPagingKeepsArtworkAndCopyOnTheSamePage() {
    let view = makeView(4)
    view.stepForward()
    view.stepForward()
    view.stepBack()
    #expect(view.currentIndex == 1)
    #expect(view.titleTextForTesting == "Page 1")
    #expect(view.bodyTextForTesting == "Body 1")
  }

  @Test func rightArrowStaysOnTheLastPageUntilReturnFinishes() {
    let view = makeView(1)
    var finished = 0
    view.onFinish = { finished += 1 }
    view.keyDown(with: Self.key(124))
    #expect(finished == 0)
    view.keyDown(with: Self.key(36))
    #expect(finished == 1)
  }

  @Test func pageIndicatorsJumpDirectlyAndExposeTheirDestination() throws {
    let view = makeView(4)
    func buttons(in parent: NSView) -> [NSButton] {
      parent.subviews.flatMap { child -> [NSButton] in
        (child as? NSButton).map { [$0] } ?? buttons(in: child)
      }
    }
    let last = try #require(buttons(in: view).first { $0.tag == 3 })
    #expect(last.accessibilityLabel() == "Page 4 of 4: Page 3")
    last.performClick(nil)
    #expect(view.currentIndex == 3)
    #expect(view.titleTextForTesting == "Page 3")
    #expect(view.advanceTitleForTesting == "Done")
    view.showPage(at: -1)
    view.showPage(at: 4)
    #expect(view.currentIndex == 3)
  }

  @Test func artworkIsUncroppedAndLongCopyDoesNotMoveTheAction() {
    let content =
      pages(1) + [
        MosaicTourPage(
          media: nil,
          title: "A longer title that carries a complete idea across more than one line",
          body: String(repeating: "Keep the context beside the work. ", count: 12)
        )
      ]
    let view = MosaicTourView(pages: content, theme: .standard)
    let window = NSWindow(
      contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    defer { window.close() }
    view.layoutSubtreeIfNeeded()
    let action = view.actionFrameForTesting
    let media = view.mediaFrameForTesting
    #expect(
      abs(
        media.width / media.height - MosaicTourView.mediaSize.width
          / MosaicTourView.mediaSize.height) < 0.001)
    view.showPage(at: 1, animated: false)
    view.layoutSubtreeIfNeeded()
    #expect(view.actionFrameForTesting == action)
    #expect(view.bodyFrameForTesting.maxY + MosaicTourView.panelInset <= action.minY + 1)
  }

  @Test func borderlessTourCanReceiveKeyboardFocus() {
    _ = NSApplication.shared
    let controller = MosaicTourWindowController()
    let window = controller.present(pages: pages(2))
    defer { controller.close() }
    #expect(window.canBecomeKey)
    #expect(window.firstResponder is MosaicTourView)
  }

  private static func key(_ code: UInt16) -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: [],
      timestamp: 0,
      windowNumber: 0,
      context: nil,
      characters: "",
      charactersIgnoringModifiers: "",
      isARepeat: false,
      keyCode: code
    )!
  }
}
