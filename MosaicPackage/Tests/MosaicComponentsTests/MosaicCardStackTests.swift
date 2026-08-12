import AppKit
import Testing

@testable import MosaicComponents

/// The stacked settings cards: an anchored key panel hosting arbitrary
/// content, dismissed like a context menu.
@MainActor
struct MosaicCardStackTests {
  private func makeHost() -> (NSWindow, NSView) {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let anchor = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    window.contentView = anchor
    window.orderFront(nil)
    return (window, anchor)
  }

  private func clickEvent(in window: NSWindow) -> NSEvent {
    NSEvent.mouseEvent(
      with: .leftMouseUp,
      location: NSPoint(x: 100, y: 100),
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  @Test
  func presentingShowsAndDismissingHides() {
    let (window, anchor) = makeHost()
    defer { window.orderOut(nil) }

    var dismissed = false
    MosaicCardStack.present(
      cards: [
        MosaicCard(title: "First", content: NSTextField(labelWithString: "one")),
        MosaicCard(title: "Second", content: NSTextField(labelWithString: "two")),
      ],
      relativeTo: anchor,
      event: clickEvent(in: window),
      onDismiss: { dismissed = true }
    )
    #expect(MosaicCardStack.isPresentedForTesting)

    MosaicCardStack.dismiss()
    #expect(MosaicCardStack.isPresentedForTesting == false)
    #expect(dismissed)
  }

  @Test
  func presentingAgainReplacesTheFirstStack() {
    let (window, anchor) = makeHost()
    defer { window.orderOut(nil) }

    var firstDismissed = false
    MosaicCardStack.present(
      cards: [MosaicCard(title: "A", content: NSView())],
      relativeTo: anchor,
      event: clickEvent(in: window),
      onDismiss: { firstDismissed = true }
    )
    MosaicCardStack.present(
      cards: [MosaicCard(title: "B", content: NSView())],
      relativeTo: anchor,
      event: clickEvent(in: window)
    )
    #expect(firstDismissed, "the first stack is torn down before the second shows")
    #expect(MosaicCardStack.isPresentedForTesting)
    MosaicCardStack.dismiss()
  }
}
