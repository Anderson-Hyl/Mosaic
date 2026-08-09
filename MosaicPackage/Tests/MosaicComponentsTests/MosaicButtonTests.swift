import AppKit
import Testing

@testable import MosaicComponents

@MainActor
@Suite(.serialized)
struct MosaicButtonTests {
  private func makeButton(
    style: MosaicButtonStyle = .secondary
  ) -> (NSWindow, MosaicButton) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let button = MosaicButton(title: "New note", systemImage: "plus", style: style)
    button.frame = NSRect(x: 20, y: 20, width: 120, height: 28)
    window.contentView?.addSubview(button)
    window.layoutIfNeeded()
    return (window, button)
  }

  private func mouse(
    _ type: NSEvent.EventType,
    at point: NSPoint,
    in window: NSWindow
  ) -> NSEvent {
    NSEvent.mouseEvent(
      with: type,
      location: point,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  private func key(_ code: UInt16, in window: NSWindow) -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      characters: " ",
      charactersIgnoringModifiers: " ",
      isARepeat: false,
      keyCode: code
    )!
  }

  @Test func clickActivates() {
    let (window, button) = makeButton()
    defer { window.orderOut(nil) }

    var fired = 0
    button.onActivate = { fired += 1 }

    let inside = NSPoint(x: 80, y: 34)
    button.mouseDown(with: mouse(.leftMouseDown, at: inside, in: window))
    button.mouseUp(with: mouse(.leftMouseUp, at: inside, in: window))

    #expect(fired == 1)
  }

  @Test func releasingOutsideDoesNotActivate() {
    let (window, button) = makeButton()
    defer { window.orderOut(nil) }

    var fired = 0
    button.onActivate = { fired += 1 }

    button.mouseDown(with: mouse(.leftMouseDown, at: NSPoint(x: 80, y: 34), in: window))
    // Drag off the button before releasing — the standard cancel gesture.
    button.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: 180, y: 90), in: window))

    #expect(fired == 0)
  }

  @Test func disabledButtonIgnoresClicksAndKeys() {
    let (window, button) = makeButton()
    defer { window.orderOut(nil) }

    var fired = 0
    button.onActivate = { fired += 1 }
    button.isEnabled = false

    let inside = NSPoint(x: 80, y: 34)
    button.mouseDown(with: mouse(.leftMouseDown, at: inside, in: window))
    button.mouseUp(with: mouse(.leftMouseUp, at: inside, in: window))
    button.keyDown(with: key(36, in: window))

    #expect(fired == 0)
    #expect(!button.acceptsFirstResponder, "a disabled button should drop out of the key loop")
  }

  @Test func spaceAndReturnActivate() {
    let (window, button) = makeButton()
    defer { window.orderOut(nil) }

    var fired = 0
    button.onActivate = { fired += 1 }

    button.keyDown(with: key(49, in: window))  // space
    button.keyDown(with: key(36, in: window))  // return

    #expect(fired == 2)
  }

  @Test func intrinsicWidthGrowsWithTitle() {
    let (window, button) = makeButton()
    defer { window.orderOut(nil) }

    let short = button.intrinsicContentSize.width
    button.title = "A considerably longer button title"
    button.layoutSubtreeIfNeeded()

    #expect(button.intrinsicContentSize.width > short)
    #expect(button.intrinsicContentSize.height == MosaicTheme.standard.controlHeight)
  }

  @Test func accessibilityExposesButtonRoleAndTitle() {
    let (window, button) = makeButton()
    defer { window.orderOut(nil) }

    #expect(button.accessibilityRole() == .button)
    #expect(button.accessibilityLabel() == "New note")

    button.title = "Delete"
    #expect(button.accessibilityLabel() == "Delete")
  }

  /// An icon-only button gets pinned to compact squares (the sidebar's 28pt
  /// `+`); demanding the full text padding there once crushed the glyph
  /// invisible while the hover fill stayed, leaving an empty rectangle.
  @Test func iconOnlyButtonFitsACompactSquare() {
    let iconOnly = MosaicButton(title: "", systemImage: "plus", style: .plain)
    let labeled = MosaicButton(title: "Add", systemImage: "plus", style: .plain)

    #expect(
      iconOnly.intrinsicContentSize.width <= 28,
      "got \(iconOnly.intrinsicContentSize.width)pt — the 28pt square would clip it"
    )
    #expect(iconOnly.intrinsicContentSize.width < labeled.intrinsicContentSize.width)
  }
}
