import AppKit
import MosaicCore
import Testing

@testable import MosaicComponents

@MainActor
@Suite(.serialized)
struct MosaicSheetTests {
  @Test func headerAccentTintsOnlyTheSymbol() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(
      title: "Sheet",
      systemImage: "music.note",
      width: 360
    )
    _ = sheet.view
    sheet.headerUsesAccent = true
    sheet.headerAccent = MosaicBrand.appleMusicTint
    let tint = sheet.headerIconTintForTesting
    #expect(tint != nil)
    #expect(colorsMatch(tint!, MosaicPalette.color(MosaicBrand.appleMusicTint)))
    #expect(sheet.theme.tint == MosaicBrand.tint)
  }

  @Test func formSheetsLeaveAGapAboveTheFooter() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 360)
    let probe = NSView(frame: .zero)
    probe.translatesAutoresizingMaskIntoConstraints = false
    sheet.contentView.addSubview(probe)
    NSLayoutConstraint.activate([
      probe.leadingAnchor.constraint(equalTo: sheet.contentView.leadingAnchor),
      probe.trailingAnchor.constraint(equalTo: sheet.contentView.trailingAnchor),
      probe.topAnchor.constraint(equalTo: sheet.contentView.topAnchor),
      probe.bottomAnchor.constraint(equalTo: sheet.contentView.bottomAnchor),
      probe.heightAnchor.constraint(equalToConstant: 80),
    ])
    let host = sheet.view
    host.setFrameSize(NSSize(width: 900, height: 620))
    host.layoutSubtreeIfNeeded()

    #expect(sheet.contentBottomInset == 16)
    let gap = sheet.contentView.frame.minY - sheet.footerFrameForTesting.maxY
    #expect(abs(gap - 16) < 1)
  }

  @Test func headerCopyReplacesTheIdleTitle() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(
      title: "Soundtrack",
      subtitle: "Plays while you work.",
      systemImage: "music.note",
      width: 520
    )
    _ = sheet.view
    #expect(sheet.headerTitle == "Soundtrack")
    #expect(sheet.headerSubtitle == "Plays while you work.")

    sheet.setHeaderCopy(title: "Montezuma", subtitle: "Fleet Foxes")
    #expect(sheet.headerTitle == "Montezuma")
    #expect(sheet.headerSubtitle == "Fleet Foxes")

    sheet.setHeaderCopy(title: "Soundtrack", subtitle: "Plays while you work.")
    #expect(sheet.headerTitle == "Soundtrack")
    #expect(sheet.headerSubtitle == "Plays while you work.")
  }

  @Test func headerArtworkReplacesTheSymbolAndDropsTheTint() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(
      title: "Soundtrack",
      systemImage: "music.note",
      width: 520
    )
    _ = sheet.view
    sheet.headerUsesAccent = true
    sheet.headerAccent = MosaicBrand.appleMusicTint
    #expect(sheet.headerShowsArtworkForTesting == false)
    #expect(sheet.headerIconTintForTesting != nil)

    let artwork = NSImage(size: NSSize(width: 16, height: 16))
    artwork.lockFocus()
    NSColor.blue.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
    artwork.unlockFocus()
    sheet.setHeaderArtwork(artwork)
    #expect(sheet.headerShowsArtworkForTesting)
    #expect(sheet.headerIconTintForTesting == nil)

    sheet.setHeaderArtwork(nil)
    #expect(sheet.headerShowsArtworkForTesting == false)
    #expect(sheet.headerIconTintForTesting != nil)
  }

  @Test func mediaHeaderBadgeStaysAlignedWithTitleAndSubtitle() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(
      title: "Soundtrack",
      subtitle: "Plays while you work.",
      systemImage: "music.note",
      width: 520,
      allowsMaximize: true
    )
    sheet.headerUsesAccent = true
    sheet.headerAccent = MosaicBrand.appleMusicTint
    sheet.usesMediaHeaderBadge = true
    let host = sheet.view
    host.setFrameSize(NSSize(width: 900, height: 620))
    host.layoutSubtreeIfNeeded()

    #expect(abs(sheet.headerBadgeFrameForTesting.width - 32) < 0.5)
    #expect(abs(sheet.headerBadgeFrameForTesting.height - 32) < 0.5)
    #expect(sheet.headerBadgeShowsBrandFillForTesting)
    #expect(
      abs(sheet.headerBadgeFrameForTesting.midY - sheet.headerTextFrameForTesting.midY) < 1.5
    )
    #expect(colorsMatch(sheet.headerIconTintForTesting!, .white))
    // AppKit rounds odd-height text and even-height controls to pixel edges.
    #expect(abs(sheet.headerControlsFrameForTesting.midY - sheet.headerTextFrameForTesting.midY) <= 0.5)
    sheet.contentInset = 28
    host.layoutSubtreeIfNeeded()
    #expect(abs(sheet.headerBadgeFrameForTesting.minX - 28) < 0.5)

    let artwork = NSImage(size: NSSize(width: 32, height: 32))
    artwork.lockFocus()
    NSColor.blue.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 32, height: 32)).fill()
    artwork.unlockFocus()
    sheet.setHeaderArtwork(artwork)
    host.layoutSubtreeIfNeeded()
    #expect(sheet.headerShowsArtworkForTesting)
    #expect(abs(sheet.headerControlsFrameForTesting.midY - sheet.headerBadgeFrameForTesting.midY) <= 0.5)
    #expect(sheet.headerBadgeShowsBrandFillForTesting == false)
    #expect(abs(sheet.headerBadgeFrameForTesting.width - 32) < 0.5)
    #expect(
      abs(sheet.headerBadgeFrameForTesting.midY - sheet.headerTextFrameForTesting.midY) < 1.5
    )

    sheet.setHeaderArtwork(nil)
    host.layoutSubtreeIfNeeded()
    #expect(sheet.headerShowsArtworkForTesting == false)
    #expect(sheet.headerBadgeShowsBrandFillForTesting)
  }

  @Test func headerControlsShareTheContentTrailingEdge() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(
      title: "Soundtrack",
      subtitle: "Plays while you work.",
      systemImage: "music.note",
      width: 520,
      allowsMaximize: true
    )
    let probe = NSView(frame: .zero)
    probe.translatesAutoresizingMaskIntoConstraints = false
    sheet.contentView.addSubview(probe)
    NSLayoutConstraint.activate([
      probe.leadingAnchor.constraint(equalTo: sheet.contentView.leadingAnchor),
      probe.trailingAnchor.constraint(equalTo: sheet.contentView.trailingAnchor),
      probe.topAnchor.constraint(equalTo: sheet.contentView.topAnchor),
      probe.heightAnchor.constraint(equalToConstant: 40),
    ])
    let host = sheet.view
    host.setFrameSize(NSSize(width: 900, height: 620))
    host.layoutSubtreeIfNeeded()

    #expect(
      abs(sheet.closeButtonFrameForTesting.maxX - sheet.contentViewFrameForTesting.maxX) < 1
    )
    #expect(
      abs(sheet.maximizeButtonFrameForTesting.midY - sheet.closeButtonFrameForTesting.midY)
        < 1
    )
  }

  @Test func headerAccessoryHugsInsteadOfTakingAFullRow() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(
      title: "Soundtrack",
      width: 520,
      allowsMaximize: true
    )
    let chip = NSView(frame: .zero)
    chip.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      chip.widthAnchor.constraint(equalToConstant: 160),
      chip.heightAnchor.constraint(equalToConstant: 28),
    ])
    _ = sheet.view
    sheet.setHeaderAccessory(chip)
    sheet.view.setFrameSize(NSSize(width: 900, height: 620))
    sheet.view.layoutSubtreeIfNeeded()

    #expect(sheet.headerAccessoryForTesting === chip)
    #expect(chip.frame.width < sheet.contentViewFrameForTesting.width / 2)
    let chipInPanel = chip.convert(chip.bounds, to: sheet.contentView.superview)
    #expect(chipInPanel.maxX <= sheet.maximizeButtonFrameForTesting.minX + 0.5)

    sheet.setHeaderAccessoryHidden(true)
    sheet.view.layoutSubtreeIfNeeded()
    #expect(chip.isHidden)
  }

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

  @Test func hitsInsideThePanelReachEmbeddedControls() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 360)
    var dismissed = 0
    _ = sheet.view
    sheet.setDismissAction(.init(title: "Done") { dismissed += 1 })

    let probe = NSView(frame: .zero)
    probe.translatesAutoresizingMaskIntoConstraints = false
    sheet.contentView.addSubview(probe)
    NSLayoutConstraint.activate([
      probe.leadingAnchor.constraint(equalTo: sheet.contentView.leadingAnchor),
      probe.trailingAnchor.constraint(equalTo: sheet.contentView.trailingAnchor),
      probe.topAnchor.constraint(equalTo: sheet.contentView.topAnchor),
      probe.bottomAnchor.constraint(equalTo: sheet.contentView.bottomAnchor),
      probe.heightAnchor.constraint(equalToConstant: 80),
    ])

    let host = sheet.view as! MosaicSheetHostView
    host.setFrameSize(NSSize(width: 900, height: 620))
    host.layoutSubtreeIfNeeded()

    let target = host.convert(
      NSPoint(x: probe.bounds.midX, y: probe.bounds.midY),
      from: probe
    )
    let hit = host.hitTest(target)
    #expect(hit === probe)
    #expect(dismissed == 0)
  }

  @Test func hitTestUsesSuperviewCoordinates() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 360)
    _ = sheet.view
    let host = sheet.view as! MosaicSheetHostView
    host.setFrameSize(NSSize(width: 900, height: 620))
    host.layoutSubtreeIfNeeded()

    let parent = NSView(frame: NSRect(x: 0, y: 0, width: 1_100, height: 800))
    host.setFrameOrigin(NSPoint(x: 80, y: 50))
    parent.addSubview(host)
    parent.layoutSubtreeIfNeeded()

    let panel = sheet.panelFrameForTesting
    let insideParent = NSPoint(x: host.frame.minX + panel.midX, y: host.frame.minY + panel.midY)
    let insideHit = host.hitTest(insideParent)
    #expect(insideHit !== host)
    #expect(insideHit != nil)

    let outsideParent = NSPoint(x: host.frame.minX + 8, y: host.frame.minY + 8)
    #expect(host.hitTest(outsideParent) === host)
  }

  @Test func forwardedPanelClicksDoNotDismissAnOffsetSheet() throws {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 360)
    let host = try #require(sheet.view as? MosaicSheetHostView)
    var dismissed = 0
    sheet.setDismissAction(.init(title: "Done") { dismissed += 1 })
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1_100, height: 800),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.orderOut(nil) }
    host.frame = NSRect(x: 80, y: 50, width: 900, height: 620)
    window.contentView?.addSubview(host)
    window.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
    let panel = sheet.panelFrameForTesting
    for point in [NSPoint(x: panel.midX, y: panel.midY),
      NSPoint(x: panel.minX + 8, y: panel.minY + 8), NSPoint(x: 8, y: 8)] {
      let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
        location: host.convert(point, to: nil), modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
      // Simulate an unhandled event arriving from a passive descendant.
      host.mouseDown(with: event)
      #expect(dismissed == (panel.contains(point) ? 0 : 1))
    }
  }

  @Test func sheetChromeHidesCloseAndShowsAFooterNote() {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 360)
    _ = sheet.view
    sheet.showsCloseButton = false
    sheet.setFooterNote("Double-click an item to add it instantly")
    sheet.view.layoutSubtreeIfNeeded()
    #expect(sheet.isCloseControlVisibleForTesting == false)
    #expect(sheet.footerNoteForTesting == "Double-click an item to add it instantly")
  }

  @Test func theFooterAccessorySharesTheCommitBarWithTheButtons() throws {
    _ = NSApplication.shared
    let sheet = MosaicSheetViewController(title: "Sheet", width: 560)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = sheet
    sheet.view.frame = NSRect(x: 0, y: 0, width: 900, height: 620)
    defer { window.orderOut(nil) }

    let accessory = NSTextField(labelWithString: "Identity name")
    sheet.setFooterAccessory(accessory)
    // The note and the accessory both want the footer's leading edge.
    sheet.setFooterNote("Replaced by the commit row")
    sheet.setActions(
      cancel: .init(title: "Cancel") {},
      confirm: .init(title: "Add Claude", style: .primary) {})
    window.layoutIfNeeded()
    sheet.view.layoutSubtreeIfNeeded()

    #expect(sheet.footerAccessoryForTesting === accessory)
    #expect(sheet.footerNoteIsHiddenForTesting)
    let cancel = try #require(sheet.cancelButton)
    let accessoryFrame = accessory.convert(accessory.bounds, to: sheet.view)
    let cancelFrame = cancel.convert(cancel.bounds, to: sheet.view)
    #expect(!accessoryFrame.isEmpty)
    // One row: the commit fields keep their own width and stop before the
    // buttons rather than pushing them off the plate.
    #expect(abs(accessoryFrame.midY - cancelFrame.midY) < 1)
    #expect(accessoryFrame.maxX <= cancelFrame.minX)
  }

  @Test func floatingChromeUsesTheLargeShadowAndHairline() {
    let sheet = MosaicSheetViewController(title: "Sheet", width: 360)
    _ = sheet.view
    sheet.applyTheme()
    let theme = MosaicTheme.standard
    let layer = sheet.panelLayerForTesting
    #expect(layer?.cornerRadius == theme.cornerRadiusLarge)
    #expect(layer?.borderWidth == 1)
    #expect(layer?.shadowOpacity == theme.shadowLarge.opacity)
    #expect(layer?.shadowRadius == theme.shadowLarge.radius)
    #expect(layer?.shadowOffset.height == theme.shadowLarge.offsetY)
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
@Suite
struct MosaicFloatingChromeTests {
  @Test func textFieldMatchesControlHeight() {
    let field = MosaicTextField(frame: .zero)
    field.translatesAutoresizingMaskIntoConstraints = false
    #expect(field.fittingSize.height == MosaicTheme.standard.controlHeight)
    #expect(field.layer?.cornerRadius == MosaicTheme.standard.cornerRadiusSmall)
  }

  @Test func glyphButtonUsesTheThreeSizesAndHoverWash() {
    let theme = MosaicTheme.standard
    let button = MosaicGlyphButton(
      systemImage: "xmark",
      accessibilityLabel: "Close",
      hoverTint: theme.colors.danger
    )
    #expect(button.size == .small)
    #expect(button.intrinsicContentSize == NSSize(width: 18, height: 18))
    button.setProminent(true)
    #expect(button.size == .medium)
    #expect(button.intrinsicContentSize.width == 22)

    let large = MosaicGlyphButton(
      systemImage: "sidebar.leading",
      accessibilityLabel: "Toggle Sidebar",
      size: .large,
      chrome: .floating
    )
    large.layoutSubtreeIfNeeded()
    #expect(large.intrinsicContentSize.width == 28)
    #expect(large.layer?.cornerRadius == theme.cornerRadiusLarge)
    #expect(large.layer?.borderWidth == 1)

    let hover = MosaicGlyphButton(
      systemImage: "xmark",
      accessibilityLabel: "Close",
      hoverTint: theme.colors.danger
    )
    hover.setFrameSize(NSSize(width: 18, height: 18))
    let event = NSEvent.enterExitEvent(
      with: .mouseEntered,
      location: .zero,
      modifierFlags: [],
      timestamp: 0,
      windowNumber: 0,
      context: nil,
      eventNumber: 0,
      trackingNumber: 0,
      userData: nil
    )!
    hover.mouseEntered(with: event)
    hover.withEffectiveAppearance {
      #expect(abs((hover.layer?.backgroundColor?.alpha ?? 0) - theme.alphaHover) < 0.001)
    }
  }

  @Test func glyphButtonsShareABox() throws {
    let gear = MosaicGlyphButton(systemImage: "gearshape", accessibilityLabel: "Settings")
    let close = MosaicGlyphButton(systemImage: "xmark", accessibilityLabel: "Close")
    for button in [gear, close] {
      button.setFrameSize(NSSize(width: 18, height: 18))
      button.layoutSubtreeIfNeeded()
    }
    let gearGlyph = try #require(gear.subviews.first as? NSImageView)
    let closeGlyph = try #require(close.subviews.first as? NSImageView)
    #expect(gearGlyph.frame.size == closeGlyph.frame.size)
    #expect(abs(gearGlyph.frame.midY - closeGlyph.frame.midY) < 0.01)
    #expect(abs(gearGlyph.frame.midX - closeGlyph.frame.midX) < 0.01)
  }

  @Test func panelUsesFloatingChromeTokens() {
    let panel = MosaicPanel(frame: .zero)
    panel.theme = .standard
    let theme = MosaicTheme.standard
    #expect(panel.layer?.cornerRadius == theme.cornerRadiusLarge)
    #expect(panel.layer?.borderWidth == 1)
    #expect(panel.layer?.shadowOpacity == theme.shadowSmall.opacity)
    #expect(panel.layer?.shadowRadius == theme.shadowSmall.radius)
  }

  @Test func toastUsesMediumChrome() {
    let toast = MosaicToastView(message: "Copied")
    let theme = MosaicTheme.standard
    #expect(toast.layer?.cornerRadius == theme.cornerRadiusMedium)
    #expect(toast.layer?.borderWidth == 1)
    #expect(toast.layer?.shadowOpacity == theme.shadowMedium.opacity)
    #expect(toast.layer?.shadowRadius == theme.shadowMedium.radius)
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

  @Test func playingShowsEqualizerBars() {
    _ = NSApplication.shared
    let mark = AppleMusicMarkView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    mark.apply(artwork: nil, isBound: true, isPlaying: true)
    mark.layoutSubtreeIfNeeded()
    #expect(mark.showsPlayingIndicator)
    #expect(mark.showsArtwork == false)

    mark.apply(artwork: nil, isBound: true, isPlaying: false)
    #expect(mark.showsPlayingIndicator == false)
  }

  @Test func repeatedRepaintsDoNotRestartTheEqualizer() {
    _ = NSApplication.shared
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 60, height: 60),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 60, height: 60))
    let mark = AppleMusicMarkView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    host.addSubview(mark)
    window.contentView = host
    window.makeKeyAndOrderFront(nil)

    mark.apply(artwork: nil, isBound: true, isPlaying: true)
    mark.layoutSubtreeIfNeeded()
    let started = mark.barAnimationStartsForTesting
    #expect(started == 1)

    for _ in 0..<8 {
      mark.apply(artwork: nil, isBound: true, isPlaying: true)
    }
    #expect(mark.barAnimationStartsForTesting == started)

    mark.apply(artwork: nil, isBound: true, isPlaying: false)
    mark.apply(artwork: nil, isBound: true, isPlaying: true)
    #expect(mark.barAnimationStartsForTesting == started + 1)
  }
}

func colorsMatch(_ lhs: NSColor, _ rhs: NSColor, epsilon: CGFloat = 0.02) -> Bool {
  guard let lhs = lhs.usingColorSpace(.sRGB), let rhs = rhs.usingColorSpace(.sRGB) else {
    return false
  }
  return abs(lhs.redComponent - rhs.redComponent) < epsilon
    && abs(lhs.greenComponent - rhs.greenComponent) < epsilon
    && abs(lhs.blueComponent - rhs.blueComponent) < epsilon
}
