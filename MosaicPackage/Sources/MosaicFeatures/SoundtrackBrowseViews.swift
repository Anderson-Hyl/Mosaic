import AppKit
import MosaicCanvas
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
  private let dimView = NSView(frame: .zero)
  private let playBadge = NSView(frame: .zero)
  private let playShape = CAShapeLayer()
  private var isHovered = false
  private var isPressed = false
  private var showsPlaceholder = true
  private var placeholderTint: NSColor?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true
    layer?.cornerRadius = cornerRadius

    artworkView.imageScaling = .scaleProportionallyDown
    artworkView.imageAlignment = .alignCenter
    artworkView.translatesAutoresizingMaskIntoConstraints = false

    dimView.wantsLayer = true
    dimView.translatesAutoresizingMaskIntoConstraints = false
    dimView.isHidden = true

    playBadge.wantsLayer = true
    playBadge.layer?.masksToBounds = true
    playBadge.isHidden = true
    playShape.fillColor = NSColor.white.cgColor
    playBadge.layer?.addSublayer(playShape)

    addSubview(artworkView)
    addSubview(dimView)
    addSubview(playBadge)
    NSLayoutConstraint.activate([
      artworkView.leadingAnchor.constraint(equalTo: leadingAnchor),
      artworkView.trailingAnchor.constraint(equalTo: trailingAnchor),
      artworkView.topAnchor.constraint(equalTo: topAnchor),
      artworkView.bottomAnchor.constraint(equalTo: bottomAnchor),

      dimView.leadingAnchor.constraint(equalTo: leadingAnchor),
      dimView.trailingAnchor.constraint(equalTo: trailingAnchor),
      dimView.topAnchor.constraint(equalTo: topAnchor),
      dimView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel("Play soundtrack")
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
    playBadge.layer?.borderWidth = 0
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

  static let neutralPlayFill = NSColor(
    srgbRed: 71 / 255,
    green: 71 / 255,
    blue: 70 / 255,
    alpha: 1
  )

  private func refreshOverlay() {
    dimView.isHidden = true
    playBadge.isHidden = !isHovered
    withEffectiveAppearance {
      playBadge.layer?.backgroundColor = playBadgeFill.cgColor
      playBadge.layer?.borderWidth = 0
      playShape.fillColor = NSColor.white.cgColor
    }
    playBadge.alphaValue = isPressed ? 0.82 : 1
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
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
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      SoundtrackDebugLog.notice("cover mouseUp play")
      onPlay?()
    }
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    frame.contains(point) ? self : nil
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  var hoverPlayFrameForTesting: NSRect { playBadge.frame }
  var hoverPlayFillForTesting: NSColor? {
    playBadge.layer?.backgroundColor.map { NSColor(cgColor: $0) ?? playBadgeFill }
  }
  var hoverPlayHasOutlineForTesting: Bool { (playBadge.layer?.borderWidth ?? 0) > 0.01 }
  var hoverPlayCentroidForTesting: CGPoint {
    CGPoint(x: playBadge.bounds.midX, y: playBadge.bounds.midY)
  }
  var isHoverPlayVisibleForTesting: Bool { !playBadge.isHidden }

  func setHoveredForTesting(_ hovered: Bool) {
    isHovered = hovered
    refreshOverlay()
  }
}

@MainActor
final class SoundtrackCoverCard: NSView, SoundtrackArtworkHost {
  private let artworkPoster = SoundtrackPosterView(frame: .zero)
  private let titleField = NSTextField(labelWithString: "")
  private let artistField = NSTextField(labelWithString: "")
  private let skeletonTitleBar = NSView(frame: .zero)
  private let skeletonArtistBar = NSView(frame: .zero)
  private var isPressed = false
  private var isHovered = false
  private var isSkeleton = false

  var pickID: String?
  var artworkURL: URL?
  var onSelect: (() -> Void)?
  var onPlay: (() -> Void)? {
    didSet { artworkPoster.onPlay = onPlay }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityIdentifier(MosaicSheetViewController.pickAccessibilityIdentifier)

    artworkPoster.cornerRadius = MosaicTheme.standard.cornerRadiusSmall
    artworkPoster.translatesAutoresizingMaskIntoConstraints = false

    titleField.lineBreakMode = .byTruncatingTail
    titleField.font = .systemFont(ofSize: 12, weight: .medium)
    titleField.translatesAutoresizingMaskIntoConstraints = false

    artistField.lineBreakMode = .byTruncatingTail
    artistField.font = .systemFont(ofSize: 11, weight: .regular)
    artistField.translatesAutoresizingMaskIntoConstraints = false

    for bar in [skeletonTitleBar, skeletonArtistBar] {
      bar.wantsLayer = true
      bar.isHidden = true
      bar.translatesAutoresizingMaskIntoConstraints = false
      addSubview(bar)
    }

    addSubview(artworkPoster)
    addSubview(titleField)
    addSubview(artistField)
    NSLayoutConstraint.activate([
      artworkPoster.leadingAnchor.constraint(equalTo: leadingAnchor),
      artworkPoster.trailingAnchor.constraint(equalTo: trailingAnchor),
      artworkPoster.topAnchor.constraint(equalTo: topAnchor),
      artworkPoster.heightAnchor.constraint(equalTo: artworkPoster.widthAnchor),

      titleField.leadingAnchor.constraint(equalTo: leadingAnchor),
      titleField.trailingAnchor.constraint(equalTo: trailingAnchor),
      titleField.topAnchor.constraint(equalTo: artworkPoster.bottomAnchor, constant: 6),

      artistField.leadingAnchor.constraint(equalTo: leadingAnchor),
      artistField.trailingAnchor.constraint(equalTo: trailingAnchor),
      artistField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 1),
      artistField.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),

      skeletonTitleBar.leadingAnchor.constraint(equalTo: leadingAnchor),
      skeletonTitleBar.topAnchor.constraint(equalTo: artworkPoster.bottomAnchor, constant: 8),
      skeletonTitleBar.heightAnchor.constraint(equalToConstant: 7),
      skeletonTitleBar.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.72),

      skeletonArtistBar.leadingAnchor.constraint(equalTo: leadingAnchor),
      skeletonArtistBar.topAnchor.constraint(equalTo: skeletonTitleBar.bottomAnchor, constant: 5),
      skeletonArtistBar.heightAnchor.constraint(equalToConstant: 6),
      skeletonArtistBar.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.5),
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

  func apply(pick: SoundtrackPick, theme: MosaicTheme, selected: Bool) {
    isSkeleton = false
    pickID = pick.id
    titleField.stringValue = pick.title
    titleField.textColor = theme.colors.text
    titleField.isHidden = false
    artistField.stringValue = pick.artistName
    artistField.textColor = theme.colors.grayText
    artistField.isHidden = pick.artistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    skeletonTitleBar.isHidden = true
    skeletonArtistBar.isHidden = true
    setAccessibilityElement(true)
    setAccessibilityLabel(pick.displayName)
    artworkPoster.setSkeleton(false, fill: .clear)
    artworkPoster.setArtwork(nil, placeholderTint: theme.colors.grayText)
    artworkPoster.setSelected(selected, accent: theme.colors.accent)
  }

  func applySkeleton(theme: MosaicTheme) {
    isSkeleton = true
    pickID = nil
    artworkURL = nil
    titleField.isHidden = true
    artistField.isHidden = true
    skeletonTitleBar.isHidden = false
    skeletonArtistBar.isHidden = false
    setAccessibilityElement(false)
    let fill = theme.colors.controlTrack
    artworkPoster.setSkeleton(true, fill: fill)
    artworkPoster.setSelected(false, accent: theme.colors.accent)
    withEffectiveAppearance {
      skeletonTitleBar.layer?.backgroundColor = fill.cgColor
      skeletonTitleBar.layer?.cornerRadius = 3
      skeletonArtistBar.layer?.backgroundColor = fill.cgColor
      skeletonArtistBar.layer?.cornerRadius = 3
    }
  }

  func setArtwork(_ image: NSImage?) {
    artworkPoster.setArtwork(image)
  }

  func setSelected(_ selected: Bool, accent: NSColor) {
    artworkPoster.setSelected(selected, accent: accent)
  }

  var posterForTesting: SoundtrackPosterView { artworkPoster }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }

  override func mouseEntered(with event: NSEvent) {
    guard !isSkeleton else { return }
    isHovered = true
    MosaicHoverLift.apply(to: self, lifted: !isPressed)
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    MosaicHoverLift.apply(to: self, lifted: false)
  }

  override func mouseDown(with event: NSEvent) {
    guard !isSkeleton else { return }
    isPressed = true
    MosaicHoverLift.apply(to: self, lifted: false)
  }

  override func mouseUp(with event: NSEvent) {
    guard !isSkeleton else { return }
    let wasPressed = isPressed
    isPressed = false
    MosaicHoverLift.apply(to: self, lifted: isHovered)
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onSelect?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class SoundtrackCoverGridView: NSView {
  static let minColumns = 3
  static let gutter: CGFloat = 10
  static let captionGap: CGFloat = 6
  static let captionHeight: CGFloat = 36
  static let targetCover: CGFloat = 148

  private(set) var cards: [SoundtrackCoverCard] = []
  private(set) var isShowingSkeletons = false
  var selectedID: String? {
    didSet { refreshSelection() }
  }
  var theme: MosaicTheme = .standard {
    didSet { refreshSelection() }
  }
  var onSelect: ((Int) -> Void)?
  var onPlay: ((Int) -> Void)?
  var onReveal: ((Int) -> Void)?

  private var heightConstraint: NSLayoutConstraint?

  override var isFlipped: Bool { true }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    translatesAutoresizingMaskIntoConstraints = false
    let height = heightAnchor.constraint(equalToConstant: 1)
    height.priority = .required
    heightConstraint = height
    height.isActive = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  func apply(picks: [SoundtrackPick]) {
    isShowingSkeletons = false
    resizeCards(to: picks.count)
    for (index, pick) in picks.enumerated() {
      let card = cards[index]
      card.apply(pick: pick, theme: theme, selected: pick.id == selectedID)
      card.onSelect = { [weak self] in self?.onSelect?(index) }
      card.onPlay = { [weak self] in self?.onPlay?(index) }
    }
    refreshContentHeight(forWidth: bounds.width)
    needsLayout = true
  }

  func showSkeletons(count: Int) {
    isShowingSkeletons = true
    selectedID = nil
    resizeCards(to: max(count, SoundtrackCoverGridView.minColumns))
    for card in cards {
      card.onSelect = nil
      card.onPlay = nil
      card.applySkeleton(theme: theme)
    }
    refreshContentHeight(forWidth: bounds.width)
    needsLayout = true
  }

  private func resizeCards(to count: Int) {
    while cards.count > count {
      cards.removeLast().removeFromSuperview()
    }
    while cards.count < count {
      let card = SoundtrackCoverCard(frame: .zero)
      addSubview(card)
      cards.append(card)
    }
  }

  func visibleHosts(matching url: URL) -> [SoundtrackArtworkHost] {
    cards.filter { $0.artworkURL == url }
  }

  func visibleIndices(in rect: NSRect) -> [Int] {
    cards.enumerated().compactMap { index, card in
      card.frame.intersects(rect) ? index : nil
    }
  }

  func revealVisibleCards() {
    let visible = visibleRect
    guard visible.width > 0, visible.height > 0 else { return }
    for index in visibleIndices(in: visible) {
      onReveal?(index)
    }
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
    revealVisibleCards()
  }

  override func updateConstraints() {
    refreshContentHeight(forWidth: bounds.width)
    super.updateConstraints()
  }

  override func layout() {
    super.layout()
    let width = bounds.width
    guard width > 0 else { return }
    let columns = Self.columns(forWidth: width)
    let gutter = Self.gutter
    refreshContentHeight(forWidth: width)
    let cover = Self.coverSide(forWidth: width)
    let cellHeight = cover + Self.captionGap + Self.captionHeight
    for (index, card) in cards.enumerated() {
      let column = index % columns
      let row = index / columns
      let x = CGFloat(column) * (cover + gutter)
      let y = CGFloat(row) * (cellHeight + gutter)
      card.frame = NSRect(x: x, y: y, width: cover, height: cellHeight)
    }
    revealVisibleCards()
  }

  func contentHeight(forWidth width: CGFloat) -> CGFloat {
    guard !cards.isEmpty, width > 0 else { return 0 }
    let columns = Self.columns(forWidth: width)
    let cover = Self.coverSide(forWidth: width)
    let cellHeight = cover + Self.captionGap + Self.captionHeight
    let rows = (cards.count + columns - 1) / columns
    return CGFloat(rows) * cellHeight + CGFloat(max(rows - 1, 0)) * Self.gutter
  }

  static func columns(forWidth width: CGFloat) -> Int {
    guard width > 0 else { return minColumns }
    let count = Int(floor((width + gutter) / (targetCover + gutter)))
    return max(minColumns, count)
  }

  static func coverSide(forWidth width: CGFloat) -> CGFloat {
    guard width > 0 else { return 0 }
    let columns = columns(forWidth: width)
    return floor((width - gutter * CGFloat(columns - 1)) / CGFloat(columns))
  }

  private func refreshContentHeight(forWidth width: CGFloat) {
    guard width > 0 else { return }
    let height = max(contentHeight(forWidth: width), 1)
    if abs((heightConstraint?.constant ?? 0) - height) > 0.5 {
      heightConstraint?.constant = height
    }
  }

  @objc private func clipViewBoundsChanged(_ notification: Notification) {
    revealVisibleCards()
  }

  private func refreshSelection() {
    let accent = theme.colors.accent
    for card in cards {
      card.setSelected(card.pickID == selectedID, accent: accent)
    }
  }
}
