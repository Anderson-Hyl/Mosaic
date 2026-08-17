import AppKit
import MosaicCore
import Testing

@testable import MosaicComponents

@MainActor
@Suite(.serialized)
struct MosaicSheetTests {
  @Test func maximizeExpandsAndRestoresThePanel() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 480, allowsMaximize: true)
    let host = sheet.view
    host.setFrameSize(NSSize(width: 900, height: 620))
    host.layoutSubtreeIfNeeded()

    #expect(sheet.isMaximizeControlVisibleForTesting)
    #expect(abs(sheet.panelFrameForTesting.width - 480) < 1)

    sheet.setMaximized(true)
    host.layoutSubtreeIfNeeded()
    #expect(sheet.isMaximized)
    #expect(sheet.panelFrameForTesting.width > 800)

    sheet.setMaximized(false)
    host.layoutSubtreeIfNeeded()
    #expect(sheet.isMaximized == false)
    #expect(abs(sheet.panelFrameForTesting.width - 480) < 1)
  }

  @Test func clickingTheBackdropDismisses() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 360)
    var dismissed = 0
    _ = sheet.view
    sheet.setDismissAction(.init(title: "Done") { dismissed += 1 })
    sheet.view.setFrameSize(NSSize(width: 900, height: 620))
    sheet.view.layoutSubtreeIfNeeded()

    let host = sheet.view as! MosaicSheetHostView
    #expect(host.hitTest(NSPoint(x: 8, y: 8)) === host)
    host.mouseDown(with: NSEvent.mouseEvent(
      with: .leftMouseDown,
      location: NSPoint(x: 8, y: 8),
      modifierFlags: [],
      timestamp: 0,
      windowNumber: 0,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!)
    #expect(dismissed == 1)

    let panel = sheet.panelFrameForTesting
    let inside = NSPoint(x: panel.midX, y: panel.midY)
    #expect(host.hitTest(inside) !== host)
  }

  @Test func sheetsWithoutMaximizeStayCompact() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 360)
    _ = sheet.view
    sheet.view.layoutSubtreeIfNeeded()
    #expect(sheet.isMaximizeControlVisibleForTesting == false)
    sheet.setMaximized(true)
    #expect(sheet.isMaximized == false)
  }
}

@MainActor
@Suite(.serialized)
struct AppleMusicMarkTests {
  @Test func emptyMarkShowsTheBrandAndArtworkFillsIt() {
    _ = NSApplication.shared
    let mark = AppleMusicMarkView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    mark.apply(artwork: nil, isBound: false)
    #expect(mark.showsArtwork == false)

    let artwork = NSImage(size: NSSize(width: 16, height: 16))
    artwork.lockFocus()
    NSColor.red.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
    artwork.unlockFocus()
    mark.apply(artwork: artwork, isBound: true)
    #expect(mark.showsArtwork)
  }

  @Test func markIsACircle() {
    let mark = AppleMusicMarkView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    mark.layoutSubtreeIfNeeded()
    #expect(abs(mark.cornerRadiusForTesting - 10) < 0.01)
  }
}
