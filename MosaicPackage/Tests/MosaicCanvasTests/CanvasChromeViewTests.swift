import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct CanvasChromeViewTests {
  private func makeChrome(
    zoom: Double = 1.12,
    nodeCount: Int = 5,
    selectionCount: Int = 0,
    expanded: Bool = true
  ) -> CanvasChromeView {
    _ = NSApplication.shared
    let chrome = CanvasChromeView(frame: .zero)
    chrome.translatesAutoresizingMaskIntoConstraints = false
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.addSubview(chrome)
    NSLayoutConstraint.activate([
      chrome.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 12),
      chrome.topAnchor.constraint(equalTo: host.topAnchor, constant: 12),
    ])
    chrome.update(
      backgroundStyle: .dots,
      zoom: zoom,
      nodeCount: nodeCount,
      selectionCount: selectionCount
    )
    chrome.setExpanded(expanded, animated: false)
    host.layoutSubtreeIfNeeded()
    return chrome
  }

  @Test
  func collapsedPillShowsOnlyTheZoomReading() {
    let chrome = makeChrome(expanded: false)
    #expect(chrome.zoomPercentTextForTesting == "112%")
    #expect(!chrome.isExpanded)
    #expect(chrome.fittingSize.height == MosaicTheme.standard.controlHeight)
    #expect(chrome.fittingSize.width < 120)
  }

  @Test
  func expandedPanelPlacesReadingsAndHidesTheOldStatusLine() {
    let chrome = makeChrome()
    #expect(chrome.isExpanded)
    #expect(chrome.tileCountTextForTesting == "5 tiles")
    #expect(chrome.metaTextForTesting == "0 selected")
    #expect(chrome.zoomPercentTextForTesting == "112%")
    #expect(!chrome.metaTextForTesting.contains("zoom"))
    #expect(!chrome.metaTextForTesting.contains("dots"))
    #expect(!chrome.isShortcutsOpenForTesting)
    #expect(abs(chrome.fittingSize.width - 272) < 0.5)
  }

  @Test
  func emptyCanvasMovesTheCountToMetaAndDisablesFit() {
    let chrome = makeChrome(nodeCount: 0, selectionCount: 0)
    #expect(chrome.tileCountTextForTesting.isEmpty)
    #expect(chrome.metaTextForTesting == "0 tiles")
    #expect(!chrome.isFitEnabledForTesting)
    var fitted = false
    chrome.onFitAll = { fitted = true }
    chrome.clickFitForTesting()
    #expect(!fitted)
  }

  @Test
  func pathFocusPillAppearsLeftOfWaiting() {
    _ = NSApplication.shared
    let view = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    view.layoutSubtreeIfNeeded()
    #expect(view.pathFocusPill.isHidden)
    view.applyPathFocus(
      RoomPathFocus(path: "/tmp/App.swift", displayName: "App.swift")
    )
    view.layoutSubtreeIfNeeded()
    #expect(!view.pathFocusPill.isHidden)
    #expect(view.pathFocusPill.frame.maxX <= view.attentionPill.frame.minX + 0.5)
  }

  @Test
  func jumpPaletteSitsAfterTheCanvasControls() {
    _ = NSApplication.shared
    let view = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    view.layoutSubtreeIfNeeded()
    #expect(view.jumpPaletteButton.frame.minX >= view.chromeView.frame.maxX)
    #expect(
      view.jumpPaletteButton.frame.midX < view.bounds.midX,
      "jump sits with the canvas controls, not the trailing room cluster"
    )
    #expect(
      abs(view.jumpPaletteButton.frame.midY - view.chromeView.frame.midY) < 1,
      "jump shares the chrome row's vertical center, not its top edge"
    )
    #expect(
      abs(view.jumpPaletteButton.frame.height - view.chromeView.frame.height) < 1
    )
  }

  @Test
  func topLeadingChromeSharesControlHeight() {
    _ = NSApplication.shared
    let view = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    view.roomName = "Lab"
    view.layoutSubtreeIfNeeded()
    let height = MosaicTheme.standard.controlHeight
    let row = [view.lobbyButton, view.roomPill, view.chromeView, view.jumpPaletteButton]
    for item in row {
      #expect(abs(item.frame.height - height) < 0.5)
      #expect(abs(item.frame.midY - view.lobbyButton.frame.midY) < 0.5)
    }
  }

  @Test
  func windowNavigationRemovesDuplicatesAndClosesTheLeadingGap() {
    _ = NSApplication.shared
    let view = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    view.navigationIsInWindowToolbar = true
    view.layoutSubtreeIfNeeded()
    #expect(view.lobbyButton.isHidden && view.jumpPaletteButton.isHidden)
    #expect(view.roomPill.isHidden && view.chromeView.isHidden)
    #expect(abs(view.soundtrackTransport.frame.maxX - (view.bounds.maxX - 12)) < 0.5)
    #expect(abs(view.roomPill.frame.minX - 12) < 0.5)
    #expect(abs(view.chromeView.frame.minX - view.roomPill.frame.maxX - 8) < 0.5)

    view.isSidebarPinned = true
    view.layoutSubtreeIfNeeded()
    #expect(view.roomPill.isHidden)
    #expect(abs(view.chromeView.frame.minX - 12) < 0.5)

    view.navigationIsInWindowToolbar = false
    view.isSidebarPinned = false
    view.layoutSubtreeIfNeeded()
    #expect(!view.lobbyButton.isHidden && !view.jumpPaletteButton.isHidden)
    #expect(!view.roomPill.isHidden && !view.chromeView.isHidden)
    #expect(view.soundtrackTransport.frame.maxX < view.bounds.maxX - 20)
    #expect(abs(view.roomPill.frame.minX - view.lobbyButton.frame.maxX - 8) < 0.5)
  }

  @Test
  func popoverContentUsesHostChromeAndDoesNotCollapseIntoAPill() {
    let chrome = makeChrome()
    chrome.usePopoverPresentation()
    chrome.setExpanded(false, animated: false)
    #expect(chrome.isExpanded)
    #expect(chrome.plateLayerForTesting?.backgroundColor == nil)
    #expect(chrome.plateLayerForTesting?.borderWidth == 0)
    #expect(chrome.plateLayerForTesting?.shadowOpacity == 0)
    let before = chrome.fittingSize.height
    var notified = false
    chrome.onPreferredSizeChange = { notified = true }
    chrome.toggleShortcutsForTesting()
    #expect(notified)
    #expect(chrome.fittingSize.height > before)
    #expect(chrome.zoomPercentTextForTesting == "112%")
  }

  @Test
  func zoomRowFiresTheVisibleCommands() {
    let chrome = makeChrome()
    var zoomIn = 0
    var zoomOut = 0
    var reset = 0
    var fit = 0
    chrome.onZoomIn = { zoomIn += 1 }
    chrome.onZoomOut = { zoomOut += 1 }
    chrome.onResetZoom = { reset += 1 }
    chrome.onFitAll = { fit += 1 }
    chrome.clickZoomInForTesting()
    chrome.clickZoomOutForTesting()
    chrome.clickZoomResetForTesting()
    chrome.clickFitForTesting()
    #expect(zoomIn == 1)
    #expect(zoomOut == 1)
    #expect(reset == 1)
    #expect(fit == 1)
  }

  @Test
  func shortcutsOpenAsATwoColumnCheatsheet() {
    let chrome = makeChrome()
    chrome.toggleShortcutsForTesting()
    chrome.superview?.layoutSubtreeIfNeeded()
    #expect(chrome.isShortcutsOpenForTesting)
    #expect(
      chrome.shortcutHintsForTesting.map(\.0) == [
        "scroll",
        "⌥/⌘ scroll",
        "space-drag",
        "⌘-drag",
        "⌘W",
      ]
    )
  }

  @Test
  func plateUsesFloatingChromeTokens() {
    let chrome = makeChrome()
    let theme = MosaicTheme.standard
    let layer = chrome.plateLayerForTesting
    #expect(layer?.cornerRadius == theme.cornerRadiusLarge)
    #expect(layer?.borderWidth == 1)
    #expect(layer?.shadowOpacity == theme.shadowSmall.opacity)
    #expect(layer?.shadowRadius == theme.shadowSmall.radius)
  }
}
