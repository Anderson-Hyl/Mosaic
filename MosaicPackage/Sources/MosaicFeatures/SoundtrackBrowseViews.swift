import AppKit
import MosaicComponents

@MainActor
protocol SoundtrackArtworkHost: AnyObject {
  var artworkURL: URL? { get set }
  func setArtwork(_ image: NSImage?)
}

@MainActor
final class SoundtrackPosterView: NSView {
  var onPlay: (() -> Void)?
  var playBadgeFill = SoundtrackPosterView.neutralPlayFill {
    didSet { refreshOverlay() }
  }
  var cornerRadius: CGFloat = 4 {
    didSet { layer?.cornerRadius = cornerRadius }
  }

  private let artworkView = NSImageView(frame: .zero)
  private let playBadge = NSView(frame: .zero)
  private let playShape = CAShapeLayer()
  private var isHovered = false
  private var isPressed = false
  private var showsPlaceholder = true
  private var placeholderTint: NSColor?

  static let neutralPlayFill = NSColor(
    srgbRed: 71 / 255,
    green: 71 / 255,
    blue: 70 / 255,
    alpha: 1
  )

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true
    layer?.cornerRadius = cornerRadius

    artworkView.imageScaling = .scaleProportionallyDown
    artworkView.imageAlignment = .alignCenter
    artworkView.translatesAutoresizingMaskIntoConstraints = false

    playBadge.wantsLayer = true
    playBadge.layer?.masksToBounds = true
    playBadge.isHidden = true
    playShape.fillColor = NSColor.white.cgColor
    playBadge.layer?.addSublayer(playShape)

    addSubview(artworkView)
    addSubview(playBadge)
    NSLayoutConstraint.activate([
      artworkView.leadingAnchor.constraint(equalTo: leadingAnchor),
      artworkView.trailingAnchor.constraint(equalTo: trailingAnchor),
      artworkView.topAnchor.constraint(equalTo: topAnchor),
      artworkView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    refreshPlaceholderSymbol()
    layoutPlayBadge()
  }

  func setArtwork(_ image: NSImage?, placeholderTint: NSColor? = nil) {
    if let placeholderTint {
      self.placeholderTint = placeholderTint
    }
    if let image {
      showsPlaceholder = false
      artworkView.imageScaling = .scaleProportionallyUpOrDown
      artworkView.symbolConfiguration = nil
      artworkView.contentTintColor = nil
      artworkView.image = image
    } else {
      showsPlaceholder = true
      artworkView.imageScaling = .scaleProportionallyDown
      artworkView.contentTintColor = self.placeholderTint
      artworkView.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
      refreshPlaceholderSymbol()
    }
  }

  func setSelected(_ selected: Bool, accent: NSColor) {
    layer?.borderWidth = selected ? 2 : 0
    layer?.borderColor = selected ? accent.cgColor : nil
  }

  func setSkeleton(_ skeleton: Bool, fill: NSColor) {
    if skeleton {
      showsPlaceholder = false
      artworkView.image = nil
      withEffectiveAppearance {
        layer?.backgroundColor = fill.cgColor
      }
      isHovered = false
      refreshOverlay()
    } else {
      withEffectiveAppearance {
        layer?.backgroundColor = nil
      }
    }
  }

  private func refreshPlaceholderSymbol() {
    guard showsPlaceholder else { return }
    let side = min(bounds.width, bounds.height)
    let point = min(22, max(11, (side * 0.28).rounded()))
    artworkView.symbolConfiguration = .init(pointSize: point, weight: .regular)
  }

  private func layoutPlayBadge() {
    let side = min(bounds.width, bounds.height)
    guard side > 0 else { return }
    let badge = min(32, max(22, (side * 0.21).rounded()))
    let inset = max(7, (side * 0.08).rounded())
    playBadge.frame = NSRect(
      x: bounds.maxX - inset - badge,
      y: bounds.minY + inset,
      width: badge,
      height: badge
    )
    playBadge.layer?.cornerRadius = badge / 2
    playShape.frame = playBadge.bounds
    playShape.path = Self.centeredPlayPath(in: playBadge.bounds)
    playShape.contentsScale = window?.backingScaleFactor ?? 2
  }

  private static func centeredPlayPath(in bounds: CGRect) -> CGPath {
    let side = min(bounds.width, bounds.height)
    let height = side * 0.34
    let base = height * 1.18
    let cx = bounds.midX
    let cy = bounds.midY
    let left = cx - height / 3
    let right = cx + height * 2 / 3
    let top = cy + base / 2
    let bottom = cy - base / 2
    let path = CGMutablePath()
    path.move(to: CGPoint(x: left, y: top))
    path.addLine(to: CGPoint(x: right, y: cy))
    path.addLine(to: CGPoint(x: left, y: bottom))
    path.closeSubpath()
    return path
  }

  private func refreshOverlay() {
    playBadge.isHidden = onPlay == nil || !isHovered
    withEffectiveAppearance {
      playBadge.layer?.backgroundColor = playBadgeFill.cgColor
      playShape.fillColor = NSColor.white.cgColor
    }
    playBadge.alphaValue = isPressed ? 0.82 : 1
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refreshOverlay()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refreshOverlay()
  }

  override func mouseDown(with event: NSEvent) {
    isPressed = true
    refreshOverlay()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refreshOverlay()
    guard wasPressed, onPlay != nil else { return }
    let local = convert(event.locationInWindow, from: nil)
    if playBadge.frame.contains(local) {
      onPlay?()
    }
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard onPlay != nil, isHovered else { return nil }
    let local = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
    return playBadge.frame.contains(local) ? self : nil
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  var hoverPlayFrameForTesting: NSRect { playBadge.frame }
  var hoverPlayFillForTesting: NSColor? {
    playBadge.layer?.backgroundColor.map { NSColor(cgColor: $0) ?? playBadgeFill }
  }
  var isHoverPlayVisibleForTesting: Bool { !playBadge.isHidden }

  func setHoveredForTesting(_ hovered: Bool) {
    isHovered = hovered
    refreshOverlay()
  }

  func syncHoverFromMouse() {
    guard let window else {
      if isHovered {
        isHovered = false
        isPressed = false
        refreshOverlay()
      }
      return
    }
    let local = convert(window.mouseLocationOutsideOfEventStream, from: nil)
    let hovered = bounds.contains(local)
    if hovered != isHovered {
      isHovered = hovered
      if !hovered { isPressed = false }
      refreshOverlay()
    }
  }
}

@MainActor
final class SoundtrackAlbumPageView: NSView {
  static let artSize: CGFloat = 80
  static let headerHeight: CGFloat = 96
  static let rowHeight: CGFloat = 36

  var onPlayContainer: (() -> Void)?
  var onSelectTrack: ((Int) -> Void)?

  private let artwork = SoundtrackPosterView(frame: .zero)
  private let titleField = NSTextField(labelWithString: "")
  private let artistField = NSTextField(labelWithString: "")
  private let playButton = MosaicButton(title: "Play", style: .primary)
  private var rows: [SoundtrackTrackRow] = []
  private var heightConstraint: NSLayoutConstraint?
  private var theme = MosaicTheme.standard
  private(set) var tracks: [SoundtrackTrack] = []
  /// -1 is the record itself — the row that plays it from the top.
  private(set) var selectedTrack = -1
  override var isFlipped: Bool { true }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    translatesAutoresizingMaskIntoConstraints = false
    let height = heightAnchor.constraint(equalToConstant: 1)
    height.priority = .required
    heightConstraint = height
    height.isActive = true

    artwork.cornerRadius = MosaicTheme.standard.cornerRadiusSmall
    artwork.translatesAutoresizingMaskIntoConstraints = false

    titleField.font = .systemFont(ofSize: 16, weight: .semibold)
    titleField.lineBreakMode = .byTruncatingTail
    titleField.translatesAutoresizingMaskIntoConstraints = false

    artistField.font = .systemFont(ofSize: 12, weight: .regular)
    artistField.lineBreakMode = .byTruncatingTail
    artistField.translatesAutoresizingMaskIntoConstraints = false

    playButton.translatesAutoresizingMaskIntoConstraints = false
    playButton.onActivate = { [weak self] in self?.onPlayContainer?() }

    addSubview(artwork)
    addSubview(titleField)
    addSubview(artistField)
    addSubview(playButton)

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    NSLayoutConstraint.activate([
      artwork.leadingAnchor.constraint(equalTo: leadingAnchor),
      artwork.topAnchor.constraint(equalTo: topAnchor, constant: 4),
      artwork.widthAnchor.constraint(equalToConstant: Self.artSize),
      artwork.heightAnchor.constraint(equalToConstant: Self.artSize),

      titleField.leadingAnchor.constraint(equalTo: artwork.trailingAnchor, constant: 12),
      titleField.trailingAnchor.constraint(equalTo: trailingAnchor),
      titleField.topAnchor.constraint(equalTo: artwork.topAnchor, constant: 8),

      artistField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
      artistField.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
      artistField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 2),

      playButton.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
      playButton.bottomAnchor.constraint(equalTo: artwork.bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    NotificationCenter.default.removeObserver(
      self,
      name: NSView.boundsDidChangeNotification,
      object: nil
    )
    guard window != nil, let clip = enclosingScrollView?.contentView else { return }
    clip.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(clipViewBoundsChanged),
      name: NSView.boundsDidChangeNotification,
      object: clip
    )
    syncRowHoverFromMouse()
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  override func mouseMoved(with event: NSEvent) {
    syncRowHover(at: convert(event.locationInWindow, from: nil))
  }

  override func mouseEntered(with event: NSEvent) {
    syncRowHover(at: convert(event.locationInWindow, from: nil))
  }

  override func mouseExited(with event: NSEvent) {
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      syncRowHover(at: local)
    } else {
      syncRowHover(at: nil)
    }
  }

  func apply(
    pick: SoundtrackPick,
    tracks: [SoundtrackTrack],
    artworkImage: NSImage?,
    theme: MosaicTheme
  ) {
    self.theme = theme
    self.tracks = tracks
    playButton.theme = theme
    titleField.stringValue = pick.title
    titleField.textColor = theme.colors.text
    artistField.stringValue = pick.artistName
    artistField.textColor = theme.colors.grayText
    artistField.isHidden = pick.artistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    artwork.setArtwork(artworkImage, placeholderTint: theme.colors.grayText)

    while rows.count > tracks.count {
      rows.removeLast().removeFromSuperview()
    }
    while rows.count < tracks.count {
      let row = SoundtrackTrackRow(frame: .zero)
      addSubview(row)
      rows.append(row)
    }
    for (index, track) in tracks.enumerated() {
      rows[index].apply(track: track, theme: theme)
      rows[index].onSelect = { [weak self] in self?.onSelectTrack?(index) }
    }
    selectedTrack = -1
    refreshSelection()
    needsLayout = true
    refreshHeight(forWidth: bounds.width)
  }

  func setArtwork(_ image: NSImage?) {
    artwork.setArtwork(image)
  }

  @discardableResult
  func moveSelection(by step: Int) -> Bool {
    let next = selectedTrack + step
    guard next >= -1, next < tracks.count else { return false }
    selectedTrack = next
    refreshSelection()
    scrollSelectionIntoView()
    return true
  }

  /// Plays what the cursor is on: the record from the top, or one track.
  func activateSelection() {
    if selectedTrack < 0 {
      onPlayContainer?()
    } else {
      onSelectTrack?(selectedTrack)
    }
  }

  private func refreshSelection() {
    playButton.style = selectedTrack < 0 ? .primary : .secondary
    for (index, row) in rows.enumerated() {
      row.setSelected(index == selectedTrack)
    }
  }

  private func scrollSelectionIntoView() {
    guard selectedTrack >= 0, rows.indices.contains(selectedTrack) else {
      scrollToVisible(NSRect(x: 0, y: 0, width: bounds.width, height: Self.headerHeight))
      return
    }
    scrollToVisible(rows[selectedTrack].frame.insetBy(dx: 0, dy: -8))
  }

  override func layout() {
    super.layout()
    let width = bounds.width
    guard width > 0 else { return }
    refreshHeight(forWidth: width)
    let startY = Self.headerHeight
    for (index, row) in rows.enumerated() {
      row.frame = NSRect(
        x: 0,
        y: startY + CGFloat(index) * Self.rowHeight,
        width: width,
        height: Self.rowHeight
      )
      row.layoutSubtreeIfNeeded()
    }
    if window != nil {
      syncRowHoverFromMouse()
    }
  }

  @objc private func clipViewBoundsChanged(_ notification: Notification) {
    syncRowHoverFromMouse()
  }

  func syncRowHoverFromMouse() {
    guard let window else {
      syncRowHover(at: nil)
      return
    }
    syncRowHover(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
  }

  func syncRowHover(at pointInPage: NSPoint?) {
    for row in rows {
      let hovered: Bool
      if let pointInPage {
        let local = row.convert(pointInPage, from: self)
        hovered = row.bounds.contains(local)
      } else {
        hovered = false
      }
      row.setHovered(hovered)
    }
  }

  private func refreshHeight(forWidth width: CGFloat) {
    guard width > 0 else { return }
    let height = Self.headerHeight + CGFloat(rows.count) * Self.rowHeight
    if abs((heightConstraint?.constant ?? 0) - height) > 0.5 {
      heightConstraint?.constant = max(height, 1)
    }
  }

  var trackRowsForTesting: [SoundtrackTrackRow] { rows }
  var playButtonForTesting: MosaicButton { playButton }
  var selectedTrackForTesting: Int { selectedTrack }
}

@MainActor
final class SoundtrackTrackRow: NSView {
  var onSelect: (() -> Void)?

  private let indexSlot = NSView(frame: .zero)
  private let numberField = NSTextField(labelWithString: "")
  private let playIcon = NSImageView(frame: .zero)
  private let titleField = NSTextField(labelWithString: "")
  private let durationField = NSTextField(labelWithString: "")
  private var isHovered = false
  private var isPressed = false
  private var isSelected = false
  private var theme = MosaicTheme.standard
  private var trackNumber = 0

  static let indexWidth: CGFloat = 28

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    setAccessibilityRole(.button)

    numberField.alignment = .left
    numberField.maximumNumberOfLines = 1
    numberField.setContentHuggingPriority(.required, for: .horizontal)
    numberField.setContentCompressionResistancePriority(.required, for: .horizontal)
    numberField.translatesAutoresizingMaskIntoConstraints = false

    playIcon.imageScaling = .scaleProportionallyDown
    playIcon.imageAlignment = .alignCenter
    playIcon.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Play")
    playIcon.isHidden = true
    playIcon.translatesAutoresizingMaskIntoConstraints = false

    indexSlot.translatesAutoresizingMaskIntoConstraints = false

    titleField.lineBreakMode = .byTruncatingTail
    titleField.maximumNumberOfLines = 1
    titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    titleField.translatesAutoresizingMaskIntoConstraints = false

    durationField.alignment = .right
    durationField.maximumNumberOfLines = 1
    durationField.setContentHuggingPriority(.required, for: .horizontal)
    durationField.setContentCompressionResistancePriority(.required, for: .horizontal)
    durationField.translatesAutoresizingMaskIntoConstraints = false

    indexSlot.addSubview(numberField)
    indexSlot.addSubview(playIcon)
    addSubview(indexSlot)
    addSubview(titleField)
    addSubview(durationField)
    NSLayoutConstraint.activate([
      indexSlot.leadingAnchor.constraint(
        equalTo: leadingAnchor,
        constant: MosaicTheme.standard.spacingS
      ),
      indexSlot.centerYAnchor.constraint(equalTo: centerYAnchor),
      indexSlot.widthAnchor.constraint(equalToConstant: Self.indexWidth),
      indexSlot.heightAnchor.constraint(equalToConstant: Self.indexWidth),

      numberField.leadingAnchor.constraint(equalTo: indexSlot.leadingAnchor),
      numberField.centerYAnchor.constraint(equalTo: indexSlot.centerYAnchor),
      numberField.trailingAnchor.constraint(
        lessThanOrEqualTo: indexSlot.trailingAnchor
      ),

      playIcon.leadingAnchor.constraint(equalTo: indexSlot.leadingAnchor),
      playIcon.centerYAnchor.constraint(equalTo: indexSlot.centerYAnchor),
      playIcon.widthAnchor.constraint(equalToConstant: 14),
      playIcon.heightAnchor.constraint(equalToConstant: 14),

      titleField.leadingAnchor.constraint(
        equalTo: indexSlot.trailingAnchor,
        constant: MosaicTheme.standard.spacingS
      ),
      titleField.firstBaselineAnchor.constraint(equalTo: numberField.firstBaselineAnchor),

      durationField.leadingAnchor.constraint(
        equalTo: titleField.trailingAnchor,
        constant: MosaicTheme.standard.spacingM
      ),
      durationField.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -MosaicTheme.standard.spacingM
      ),
      durationField.firstBaselineAnchor.constraint(equalTo: numberField.firstBaselineAnchor),
      durationField.widthAnchor.constraint(greaterThanOrEqualToConstant: 36),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(track: SoundtrackTrack, theme: MosaicTheme) {
    self.theme = theme
    trackNumber = track.trackNumber
    numberField.font = .monospacedDigitSystemFont(ofSize: theme.fontSizeBody, weight: .regular)
    titleField.font = .systemFont(ofSize: theme.fontSizeHeadline, weight: .regular)
    durationField.font = .monospacedDigitSystemFont(ofSize: theme.fontSizeBody, weight: .regular)
    playIcon.symbolConfiguration = .init(pointSize: theme.fontSizeBody, weight: .regular)
    numberField.stringValue = "\(track.trackNumber)"
    titleField.stringValue = track.title
    durationField.stringValue = track.durationText
    setAccessibilityLabel(track.title)
    refresh()
  }

  func setSelected(_ selected: Bool) {
    guard selected != isSelected else { return }
    isSelected = selected
    refresh()
  }

  private func refresh() {
    let cued = isHovered || isSelected
    withEffectiveAppearance {
      let fill: NSColor? =
        isSelected
        ? theme.colors.accentMuted
        : (isHovered ? theme.colors.controlTrack : nil)
      layer?.backgroundColor = fill?.cgColor
      layer?.cornerRadius = theme.cornerRadiusNested
    }
    let secondary = theme.colors.grayText
    numberField.stringValue = "\(trackNumber)"
    numberField.textColor = secondary
    numberField.isHidden = cued
    numberField.alphaValue = cued ? 0 : 1
    playIcon.isHidden = !cued
    playIcon.alphaValue = cued ? 1 : 0
    playIcon.contentTintColor = theme.colors.text
    durationField.textColor = secondary
    titleField.textColor = theme.colors.text
  }

  var isSelectedForTesting: Bool { isSelected }

  var showsHoverPlayForTesting: Bool { !playIcon.isHidden }
  var showsTrackNumberForTesting: Bool { !numberField.isHidden }
  var trackNumberFrameForTesting: NSRect { indexSlot.frame }
  var hoverPlayFrameForTesting: NSRect { indexSlot.frame }
  var titleLeadingForTesting: CGFloat {
    titleField.alignmentRect(forFrame: titleField.frame).minX
  }
  var numberLeadingForTesting: CGFloat {
    let rect = numberField.alignmentRect(forFrame: numberField.bounds)
    return numberField.convert(NSPoint(x: rect.minX, y: 0), to: self).x
  }
  var durationTrailingForTesting: CGFloat {
    let rect = durationField.alignmentRect(forFrame: durationField.bounds)
    return durationField.convert(NSPoint(x: rect.maxX, y: 0), to: self).x
  }
  var titleBaselineForTesting: CGFloat {
    titleField.convert(
      NSPoint(x: 0, y: titleField.firstBaselineOffsetFromTop),
      to: self
    ).y
  }
  var numberBaselineForTesting: CGFloat {
    numberField.convert(
      NSPoint(x: 0, y: numberField.firstBaselineOffsetFromTop),
      to: self
    ).y
  }

  func setHoveredForTesting(_ hovered: Bool) {
    setHovered(hovered)
  }

  func setHovered(_ hovered: Bool) {
    guard hovered != isHovered else { return }
    isHovered = hovered
    if !hovered { isPressed = false }
    refresh()
  }

  override func mouseEntered(with event: NSEvent) {
    setHovered(true)
  }

  override func mouseExited(with event: NSEvent) {
    guard let window else {
      setHovered(false)
      return
    }
    let local = convert(window.mouseLocationOutsideOfEventStream, from: nil)
    setHovered(bounds.contains(local))
  }

  override func mouseDown(with event: NSEvent) {
    isPressed = true
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onSelect?()
    }
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
