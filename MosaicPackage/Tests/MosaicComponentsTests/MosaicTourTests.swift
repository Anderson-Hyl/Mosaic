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
    #expect(view.isSkipVisibleForTesting)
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
    #expect(view.isSkipVisibleForTesting == false)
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
    let long = short + [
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
