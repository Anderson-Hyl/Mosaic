import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class SoundtrackTransportView: NSView {
  public var onTogglePlayback: (() -> Void)?
  public var onOpenPicker: (() -> Void)?
  public var onSkipNext: (() -> Void)?
  public var onSkipPrevious: (() -> Void)?
  public var onSeek: ((TimeInterval) -> Void)?

  public private(set) var isPlaying = false
  public private(set) var isExpanded = false
  public private(set) var titleText = ""
  public private(set) var songTitleText = ""
  public private(set) var artistText = ""

  private let markView = AppleMusicMarkView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let artView = SoundtrackNowPlayingArtView(frame: .zero)
  private let songTitleLabel = NSTextField(labelWithString: "")
  private let artistLabel = NSTextField(labelWithString: "")
  private let skipBackButton = TileTitleBarButton(
    systemImage: "backward.end.fill",
    accessibilityLabel: "Previous Track",
    size: .medium
  )
  private let expandedPlayButton = TileTitleBarButton(
    systemImage: "pause.fill",
    accessibilityLabel: "Pause Soundtrack",
    size: .medium
  )
  private let skipForwardButton = TileTitleBarButton(
    systemImage: "forward.end.fill",
    accessibilityLabel: "Next Track",
    size: .medium
  )
  private let scrubber = SoundtrackScrubber(frame: .zero)
  private let elapsedLabel = NSTextField(labelWithString: "0:00")
  private let remainingLabel = NSTextField(labelWithString: "0:00")
  private let statusLabel = NSTextField(labelWithString: "")
  private let brandLabel = NSTextField(labelWithString: "Apple Music")
  private let textStack = NSStackView()
  private let controlsStack = NSStackView()
  private let topRow = NSStackView()
  private let timesRow = NSStackView()
  private let metaRow = NSStackView()
  private let expandedStack = NSStackView()

  private var theme = MosaicTheme.standard
  private var soundtrack: RoomSoundtrack?
  private var artwork: NSImage?
  private var phase: SoundtrackPlaybackPhase = .idle
  private var progress = SoundtrackPlaybackProgress.empty
  private var plateColor = SoundtrackNowPlayingPlate.fallback
  private var isHovered = false
  private var isPressed = false
  private var isScrubbing = false
  private var expansionWork: DispatchWorkItem?
  private var isPopoverContent = false

  /// The native popover owns visibility and dismissal; pointer movement must
  /// never collapse its transport while the user reaches for a control.
  public func usePopoverPresentation() {
    isPopoverContent = true
    expansionWork?.cancel()
    setExpanded(true, animated: false)
    refreshPlate()
  }

  private var titleToTrailingConstraint: NSLayoutConstraint?
  private var collapsedConstraints: [NSLayoutConstraint] = []
  private var expandedConstraints: [NSLayoutConstraint] = []

  static let expandedWidth: CGFloat = 320
  private static let artworkSize: CGFloat = 48
  private static let expansionDuration: TimeInterval = 0.14
  private static let hoverExpandDelay: TimeInterval = 0.08
  private static let hoverCollapseDelay: TimeInterval = 0.2

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false
    setContentHuggingPriority(.required, for: .vertical)
    setContentCompressionResistancePriority(.required, for: .vertical)

    markView.translatesAutoresizingMaskIntoConstraints = false

    titleLabel.font = theme.fontMedium
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    artView.translatesAutoresizingMaskIntoConstraints = false
    artView.setContentHuggingPriority(.required, for: .horizontal)
    artView.setContentCompressionResistancePriority(.required, for: .horizontal)

    songTitleLabel.lineBreakMode = .byTruncatingTail
    songTitleLabel.maximumNumberOfLines = 1
    songTitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    artistLabel.lineBreakMode = .byTruncatingTail
    artistLabel.maximumNumberOfLines = 1
    artistLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    skipBackButton.onActivate = { [weak self] in self?.onSkipPrevious?() }
    skipForwardButton.onActivate = { [weak self] in self?.onSkipNext?() }
    expandedPlayButton.onActivate = { [weak self] in
      SoundtrackDebugLog.notice(
        "chrome card play isPlaying=\(self?.isPlaying == true) title=\(self?.titleText ?? "")"
      )
      self?.onTogglePlayback?()
    }

    controlsStack.orientation = .horizontal
    controlsStack.alignment = .centerY
    controlsStack.spacing = 2
    controlsStack.setContentHuggingPriority(.required, for: .horizontal)
    controlsStack.addArrangedSubview(skipBackButton)
    controlsStack.addArrangedSubview(expandedPlayButton)
    controlsStack.addArrangedSubview(skipForwardButton)

    textStack.orientation = .vertical
    textStack.alignment = .leading
    textStack.spacing = 1
    textStack.addArrangedSubview(songTitleLabel)
    textStack.addArrangedSubview(artistLabel)
    textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    let spacer = NSView()
    spacer.setContentHuggingPriority(.fittingSizeCompression, for: .horizontal)

    topRow.orientation = .horizontal
    topRow.alignment = .centerY
    topRow.spacing = theme.spacingS
    topRow.addArrangedSubview(artView)
    topRow.addArrangedSubview(textStack)
    topRow.addArrangedSubview(spacer)
    topRow.addArrangedSubview(controlsStack)

    scrubber.translatesAutoresizingMaskIntoConstraints = false
    scrubber.onSeek = { [weak self] time in self?.onSeek?(time) }
    scrubber.onScrubbingChange = { [weak self] scrubbing in
      self?.isScrubbing = scrubbing
      if scrubbing {
        self?.isHovered = true
        self?.expansionWork?.cancel()
      }
    }

    elapsedLabel.setContentHuggingPriority(.required, for: .horizontal)
    remainingLabel.setContentHuggingPriority(.required, for: .horizontal)

    timesRow.orientation = .horizontal
    timesRow.alignment = .centerY
    timesRow.spacing = theme.spacingS
    timesRow.addArrangedSubview(elapsedLabel)
    timesRow.addArrangedSubview(NSView())
    timesRow.addArrangedSubview(remainingLabel)

    statusLabel.lineBreakMode = .byTruncatingTail
    statusLabel.maximumNumberOfLines = 1
    statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    brandLabel.setContentHuggingPriority(.required, for: .horizontal)
    brandLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

    metaRow.orientation = .horizontal
    metaRow.alignment = .centerY
    metaRow.spacing = theme.spacingS
    metaRow.addArrangedSubview(statusLabel)
    metaRow.addArrangedSubview(NSView())
    metaRow.addArrangedSubview(brandLabel)

    expandedStack.orientation = .vertical
    expandedStack.alignment = .leading
    expandedStack.spacing = theme.spacingS
    expandedStack.translatesAutoresizingMaskIntoConstraints = false
    expandedStack.addArrangedSubview(topRow)
    expandedStack.addArrangedSubview(scrubber)
    expandedStack.addArrangedSubview(timesRow)
    expandedStack.addArrangedSubview(metaRow)
    expandedStack.alphaValue = 0
    expandedStack.isHidden = true

    addSubview(markView)
    addSubview(titleLabel)
    addSubview(expandedStack)

    titleToTrailingConstraint = titleLabel.trailingAnchor.constraint(
      equalTo: trailingAnchor,
      constant: -12
    )

    collapsedConstraints = [
      heightAnchor.constraint(equalToConstant: theme.controlHeight)
    ]
    expandedConstraints = [
      widthAnchor.constraint(equalToConstant: Self.expandedWidth),
      expandedStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      expandedStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      expandedStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
      expandedStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
    ]

    NSLayoutConstraint.activate([
      markView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
      markView.centerYAnchor.constraint(
        equalTo: topAnchor,
        constant: MosaicTheme.standard.controlHeight / 2
      ),
      markView.widthAnchor.constraint(equalToConstant: 20),
      markView.heightAnchor.constraint(equalToConstant: 20),

      titleLabel.leadingAnchor.constraint(equalTo: markView.trailingAnchor, constant: 7),
      titleLabel.centerYAnchor.constraint(equalTo: markView.centerYAnchor),
      titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 168),

      artView.widthAnchor.constraint(equalToConstant: Self.artworkSize),
      artView.heightAnchor.constraint(equalToConstant: Self.artworkSize),
      scrubber.heightAnchor.constraint(equalToConstant: 12),
      scrubber.widthAnchor.constraint(equalTo: expandedStack.widthAnchor),

      topRow.widthAnchor.constraint(equalTo: expandedStack.widthAnchor),
      timesRow.widthAnchor.constraint(equalTo: expandedStack.widthAnchor),
      metaRow.widthAnchor.constraint(equalTo: expandedStack.widthAnchor),

      titleToTrailingConstraint!,
    ])
    NSLayoutConstraint.activate(collapsedConstraints)

    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("Soundtrack")
    setAccessibilityChildren([])
    toolTip = "Choose a soundtrack"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func apply(
    soundtrack: RoomSoundtrack?,
    artwork: NSImage?,
    phase: SoundtrackPlaybackPhase,
    theme: MosaicTheme,
    progress: SoundtrackPlaybackProgress = .empty
  ) {
    let artworkChanged = artwork !== self.artwork
    self.theme = theme
    self.soundtrack = soundtrack
    self.artwork = artwork
    self.phase = phase
    self.progress = progress
    self.isPlaying = soundtrack != nil && (phase == .loading || phase == .playing)
    if soundtrack == nil {
      plateColor = SoundtrackNowPlayingPlate.fallback
    } else if let artwork, artworkChanged {
      plateColor = SoundtrackNowPlayingPlate.color(from: artwork)
    }
    artView.apply(artwork: artwork, cornerRadius: theme.cornerRadiusNested)
    if let soundtrack {
      titleText = Self.pillTitle(soundtrack: soundtrack, progress: progress)
      titleLabel.stringValue = titleText
      songTitleText = Self.nonEmpty(progress.trackTitle)
        ?? soundtrack.startSongTitle
        ?? soundtrack.title
      let artist = Self.nonEmpty(progress.trackArtist)
        ?? Self.nonEmpty(soundtrack.artistName)
        ?? soundtrack.kind.label
      artistText = artist
      songTitleLabel.stringValue = songTitleText
      artistLabel.stringValue = artistText
      statusLabel.stringValue = Self.statusText(for: phase, soundtrack: soundtrack)
      markView.apply(artwork: artwork, isBound: true, isPlaying: isPlaying)
      let control = Self.playControl(for: phase)
      expandedPlayButton.setSystemImage(control.image, accessibilityLabel: control.label)
      toolTip = isExpanded ? nil : control.tooltip
      setAccessibilityLabel(Self.accessibilityTitle(soundtrack: soundtrack, phase: phase))
    } else {
      titleText = "Soundtrack"
      titleLabel.stringValue = "Soundtrack"
      songTitleText = ""
      artistText = ""
      songTitleLabel.stringValue = ""
      artistLabel.stringValue = ""
      statusLabel.stringValue = ""
      markView.apply(artwork: nil, isBound: false, isPlaying: false)
      toolTip = "Choose a soundtrack"
      setAccessibilityLabel("Soundtrack")
      setExpanded(false, animated: false)
    }
    applyProgress()
    applyFonts()
    applyPlayPlacement()
    refresh()
  }

  /// The collapsed pill names whatever the queue is on now, not the row that
  /// was picked when the room was bound — a container moves past that track.
  private static func pillTitle(
    soundtrack: RoomSoundtrack,
    progress: SoundtrackPlaybackProgress
  ) -> String {
    progress.nowPlayingTitle(for: soundtrack)
  }

  private static func playControl(for phase: SoundtrackPlaybackPhase) -> (
    image: String,
    label: String,
    tooltip: String?
  ) {
    switch phase {
    case .loading, .playing:
      (image: "pause.fill", label: "Pause Soundtrack", tooltip: nil)
    case .failed:
      (image: "play.fill", label: "Retry Soundtrack", tooltip: "Couldn't play. Click to retry.")
    case .idle, .paused, .ended:
      (image: "play.fill", label: "Play Soundtrack", tooltip: nil)
    }
  }

  private static func statusText(
    for phase: SoundtrackPlaybackPhase,
    soundtrack: RoomSoundtrack? = nil
  ) -> String {
    if soundtrack?.kind == .station, soundtrack?.isLive == true, phase != .failed {
      return "LIVE"
    }
    return switch phase {
    case .loading, .playing: "Playing"
    case .paused: "Paused"
    case .ended: "Ended"
    case .failed: "Couldn't play"
    case .idle: ""
    }
  }

  private static func accessibilityTitle(
    soundtrack: RoomSoundtrack,
    phase: SoundtrackPlaybackPhase
  ) -> String {
    let status = statusText(for: phase, soundtrack: soundtrack)
    if status.isEmpty {
      return "Soundtrack, \(soundtrack.displayName)"
    }
    return "Soundtrack, \(status), \(soundtrack.displayName)"
  }

  private static func nonEmpty(_ raw: String?) -> String? {
    let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    if let height = collapsedConstraints.first {
      height.constant = theme.controlHeight
    }
    applyFonts()
    refresh()
  }

  public override var intrinsicContentSize: NSSize {
    if isExpanded {
      expandedStack.layoutSubtreeIfNeeded()
      let stackHeight = expandedStack.fittingSize.height
      return NSSize(
        width: Self.expandedWidth,
        height: max(118, stackHeight + 24)
      )
    }
    return NSSize(width: NSView.noIntrinsicMetric, height: theme.controlHeight)
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  public override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  public override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refreshInk()
    scheduleExpanded(true)
  }

  public override func mouseExited(with event: NSEvent) {
    if isScrubbing { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) { return }
    isHovered = false
    isPressed = false
    refreshInk()
    scheduleExpanded(false)
  }

  public override func mouseMoved(with event: NSEvent) {
    let local = convert(event.locationInWindow, from: nil)
    guard bounds.contains(local) else { return }
    if !isHovered {
      isHovered = true
      refreshInk()
      scheduleExpanded(true)
    }
  }

  public override func mouseDown(with event: NSEvent) {
    isPressed = true
    refreshInk()
  }

  public override func mouseUp(with event: NSEvent) {
    guard !isPopoverContent else { return }
    let wasPressed = isPressed
    isPressed = false
    refreshInk()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      SoundtrackDebugLog.notice("chrome pill open picker title=\(titleText)")
      onOpenPicker?()
    }
  }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, frame.contains(point) else { return nil }
    if isExpanded {
      let hit = super.hitTest(point)
      if hit is NSTextField || hit is SoundtrackNowPlayingArtView || hit is NSStackView {
        return self
      }
      return hit ?? self
    }
    return self
  }

  var showsBoundArtworkMark: Bool { markView.showsArtwork }
  var showsPlayingIndicator: Bool { markView.showsPlayingIndicator }
  var accessibilityLabelForTesting: String {
    accessibilityLabel() ?? ""
  }

  func setHoveredForTesting(_ hovered: Bool) {
    isHovered = hovered
    isPressed = false
    expansionWork?.cancel()
    expansionWork = nil
    refreshInk()
    setExpanded(hovered && soundtrack != nil, animated: false)
  }

  var canSkipForwardForTesting: Bool { skipForwardButton.isEnabled }
  var canSkipBackForTesting: Bool { skipBackButton.isEnabled }
  var statusTextForTesting: String { statusLabel.stringValue }
  var brandTextForTesting: String { brandLabel.stringValue }
  var elapsedTextForTesting: String { elapsedLabel.stringValue }
  var remainingTextForTesting: String { remainingLabel.stringValue }
  var showsScrubberForTesting: Bool { !scrubber.isHidden }
  var plateColorForTesting: NSColor? {
    layer?.backgroundColor.flatMap { NSColor(cgColor: $0) }
  }

  private func scheduleExpanded(_ expanded: Bool) {
    guard !isPopoverContent else { return }
    expansionWork?.cancel()
    if expanded {
      guard soundtrack != nil else { return }
      if isExpanded { return }
      let work = DispatchWorkItem { [weak self] in
        self?.setExpanded(true)
      }
      expansionWork = work
      DispatchQueue.main.asyncAfter(
        deadline: .now() + Self.hoverExpandDelay,
        execute: work
      )
      return
    }
    guard isExpanded else { return }
    let work = DispatchWorkItem { [weak self] in
      guard let self, !self.isHovered, !self.isScrubbing else { return }
      self.setExpanded(false)
    }
    expansionWork = work
    DispatchQueue.main.asyncAfter(
      deadline: .now() + Self.hoverCollapseDelay,
      execute: work
    )
  }

  private func setExpanded(_ expanded: Bool, animated: Bool = true) {
    let next = isPopoverContent || (expanded && soundtrack != nil)
    guard next != isExpanded else {
      if !next { applyPlayPlacement() }
      return
    }
    isExpanded = next
    applyExpansion(animated: animated)
  }

  private func applyPlayPlacement() {
    titleToTrailingConstraint?.isActive = true
    skipBackButton.isEnabled = progress.canSkipPrevious
    skipForwardButton.isEnabled = progress.canSkipNext
  }

  private func applyExpansion(animated: Bool) {
    expansionWork?.cancel()
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let shouldAnimate = animated && !reduceMotion && window != nil
    markView.isHidden = false
    titleLabel.isHidden = false
    expandedStack.isHidden = false
    NSLayoutConstraint.deactivate(isExpanded ? collapsedConstraints : expandedConstraints)
    NSLayoutConstraint.activate(isExpanded ? expandedConstraints : collapsedConstraints)
    applyPlayPlacement()
    invalidateIntrinsicContentSize()

    let applyAlphas = {
      self.markView.alphaValue = self.isExpanded ? 0 : 1
      self.titleLabel.alphaValue = self.isExpanded ? 0 : 1
      self.expandedStack.alphaValue = self.isExpanded ? 1 : 0
      self.layoutSubtreeIfNeeded()
      self.superview?.layoutSubtreeIfNeeded()
    }

    if shouldAnimate {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = Self.expansionDuration
        context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        context.allowsImplicitAnimation = true
        applyAlphas()
      }
      let work = DispatchWorkItem { [weak self] in
        self?.finishExpansion()
      }
      expansionWork = work
      DispatchQueue.main.asyncAfter(
        deadline: .now() + Self.expansionDuration,
        execute: work
      )
    } else {
      applyAlphas()
      finishExpansion()
    }

    if isExpanded {
      toolTip = nil
      if let soundtrack {
        setAccessibilityLabel(Self.accessibilityTitle(soundtrack: soundtrack, phase: phase))
      }
      setAccessibilityChildren([
        skipBackButton, expandedPlayButton, skipForwardButton, scrubber,
      ])
    } else if soundtrack != nil {
      toolTip = nil
      setAccessibilityChildren([])
    } else {
      toolTip = "Choose a soundtrack"
      setAccessibilityChildren([])
    }
    refresh()
  }

  private func finishExpansion() {
    markView.isHidden = isExpanded
    titleLabel.isHidden = isExpanded
    expandedStack.isHidden = !isExpanded
    markView.alphaValue = 1
    titleLabel.alphaValue = 1
    expandedStack.alphaValue = 1
    invalidateIntrinsicContentSize()
    superview?.layoutSubtreeIfNeeded()
  }

  private func applyFonts() {
    titleLabel.font = theme.fontMedium
    songTitleLabel.font = theme.fontTitle
    artistLabel.font = theme.fontMenu
    elapsedLabel.font = theme.fontMonoCaption
    remainingLabel.font = theme.fontMonoCaption
    statusLabel.font = theme.fontCaption
    brandLabel.font = theme.fontCaption
    artView.apply(artwork: artwork, cornerRadius: theme.cornerRadiusNested)
  }

  private func applyProgress() {
    let isStation = soundtrack?.kind == .station
    let isLiveStation = isStation && soundtrack?.isLive == true
    let hasDuration = progress.duration.isFinite && progress.duration > 0.5
    let canShowTimeline = !isLiveStation && (!isStation || hasDuration)
    scrubber.isHidden = !canShowTimeline
    timesRow.isHidden = !canShowTimeline
    if !isScrubbing {
      scrubber.apply(elapsed: progress.elapsed, duration: progress.duration)
    }
    elapsedLabel.stringValue = Self.formatTime(progress.elapsed)
    if hasDuration {
      remainingLabel.stringValue = Self.formatTime(progress.duration)
    } else {
      remainingLabel.stringValue = "--:--"
    }
  }

  private static func formatTime(_ time: TimeInterval) -> String {
    guard time.isFinite, time >= 0 else { return "0:00" }
    let total = Int(time.rounded(.down))
    let minutes = total / 60
    let seconds = total % 60
    return "\(minutes):\(String(format: "%02d", seconds))"
  }

  private func refresh() {
    refreshPlate()
    refreshInk()
  }

  private func refreshPlate() {
    if isPopoverContent {
      layer?.backgroundColor = nil
      layer?.borderWidth = 0
      layer?.cornerRadius = 0
      layer?.shadowOpacity = 0
      return
    }
    withEffectiveAppearance {
      if isExpanded {
        layer?.backgroundColor = plateColor.cgColor
        layer?.cornerRadius = theme.cornerRadiusLarge
        layer?.borderWidth = 0
        if let layer {
          theme.paintShadow(theme.shadowSmall, on: layer)
        }
      } else {
        theme.paintFloatingChrome(
          on: layer,
          plate: theme.colors.panelBackground,
          cornerRadius: theme.cornerRadiusLarge,
          shadow: theme.shadowSmall
        )
      }
    }
  }

  private func refreshInk() {
    if isExpanded {
      let foreground: NSColor = isPopoverContent ? theme.colors.text : .white
      let secondary: NSColor = isPopoverContent ? theme.colors.grayText : .white.withAlphaComponent(0.72)
      songTitleLabel.textColor = foreground
      artistLabel.textColor = secondary
      elapsedLabel.textColor = secondary
      remainingLabel.textColor = secondary
      statusLabel.textColor = secondary
      brandLabel.textColor = secondary
      skipBackButton.hoverTint = foreground
      skipForwardButton.hoverTint = foreground
      expandedPlayButton.hoverTint = foreground
      skipBackButton.apply(tint: foreground)
      skipForwardButton.apply(tint: foreground)
      expandedPlayButton.apply(tint: foreground)
      scrubber.tint = foreground
      return
    }
    let engaged = isPlaying || isHovered || isPressed
    titleLabel.textColor = engaged ? theme.colors.text : theme.colors.grayText
  }
}

@MainActor
private final class SoundtrackScrubber: NSView {
  var onSeek: ((TimeInterval) -> Void)?
  var onScrubbingChange: ((Bool) -> Void)?
  var tint: NSColor = .white {
    didSet { refresh() }
  }

  private var elapsed: TimeInterval = 0
  private var duration: TimeInterval = 0
  private let trackLayer = CALayer()
  private let fillLayer = CALayer()
  private let knobLayer = CALayer()
  private var isDragging = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false
    trackLayer.cornerRadius = 1.5
    fillLayer.cornerRadius = 1.5
    knobLayer.cornerRadius = 4
    layer?.addSublayer(trackLayer)
    layer?.addSublayer(fillLayer)
    layer?.addSublayer(knobLayer)
    setAccessibilityElement(true)
    setAccessibilityRole(.slider)
    setAccessibilityLabel("Soundtrack position")
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(elapsed: TimeInterval, duration: TimeInterval) {
    self.elapsed = max(0, elapsed)
    self.duration = max(0, duration)
    needsLayout = true
  }

  override var intrinsicContentSize: NSSize {
    NSSize(width: NSView.noIntrinsicMetric, height: 12)
  }

  override func layout() {
    super.layout()
    let trackHeight: CGFloat = 3
    let knob: CGFloat = 8
    let trackY = ((bounds.height - trackHeight) / 2).rounded()
    trackLayer.frame = NSRect(x: 0, y: trackY, width: bounds.width, height: trackHeight)
    let fraction: CGFloat
    if duration > 0.5 {
      fraction = CGFloat(min(1, max(0, elapsed / duration)))
    } else {
      fraction = 0
    }
    let fillWidth = max(trackHeight, (bounds.width * fraction).rounded())
    fillLayer.frame = NSRect(x: 0, y: trackY, width: fillWidth, height: trackHeight)
    let knobX = min(bounds.width - knob, max(0, fillWidth - knob / 2))
    knobLayer.frame = NSRect(
      x: knobX,
      y: ((bounds.height - knob) / 2).rounded(),
      width: knob,
      height: knob
    )
    refresh()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, frame.contains(point) else { return nil }
    return self
  }

  override func mouseDown(with event: NSEvent) {
    isDragging = true
    onScrubbingChange?(true)
    seek(at: event)
  }

  override func mouseDragged(with event: NSEvent) {
    guard isDragging else { return }
    seek(at: event)
  }

  override func mouseUp(with event: NSEvent) {
    guard isDragging else { return }
    seek(at: event)
    isDragging = false
    onScrubbingChange?(false)
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private func seek(at event: NSEvent) {
    guard duration > 0.5, bounds.width > 0 else { return }
    let local = convert(event.locationInWindow, from: nil)
    let fraction = min(1, max(0, local.x / bounds.width))
    elapsed = duration * TimeInterval(fraction)
    needsLayout = true
    onSeek?(elapsed)
  }

  private func refresh() {
    trackLayer.backgroundColor = tint.withAlphaComponent(0.28).cgColor
    fillLayer.backgroundColor = tint.cgColor
    knobLayer.backgroundColor = tint.cgColor
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    trackLayer.contentsScale = scale
    fillLayer.contentsScale = scale
    knobLayer.contentsScale = scale
  }
}

@MainActor
private final class SoundtrackNowPlayingArtView: NSView {
  private let artworkLayer = CALayer()
  private let noteView = NSImageView(frame: .zero)
  private var artworkSource: NSImage?
  private var hasAppliedArtwork = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true
    artworkLayer.contentsGravity = .resizeAspectFill
    artworkLayer.isHidden = true
    layer?.addSublayer(artworkLayer)

    noteView.imageScaling = .scaleProportionallyDown
    noteView.imageAlignment = .alignCenter
    noteView.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
    noteView.contentTintColor = .white
    noteView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(noteView)
    NSLayoutConstraint.activate([
      noteView.centerXAnchor.constraint(equalTo: centerXAnchor),
      noteView.centerYAnchor.constraint(equalTo: centerYAnchor),
      noteView.widthAnchor.constraint(equalToConstant: 16),
      noteView.heightAnchor.constraint(equalToConstant: 16),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(artwork: NSImage?, cornerRadius: CGFloat) {
    layer?.cornerRadius = cornerRadius
    guard !hasAppliedArtwork || artwork !== artworkSource else { return }
    if artwork == nil, artworkLayer.contents != nil {
      return
    }
    hasAppliedArtwork = true
    artworkSource = artwork
    if let artwork, let cgImage = Self.cgImage(from: artwork) {
      artworkLayer.contents = cgImage
      artworkLayer.isHidden = false
      noteView.isHidden = true
      layer?.backgroundColor = nil
    } else {
      artworkLayer.contents = nil
      artworkLayer.isHidden = true
      noteView.isHidden = false
      layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
    }
    needsLayout = true
  }

  override func layout() {
    super.layout()
    artworkLayer.frame = bounds
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    layer?.contentsScale = scale
    artworkLayer.contentsScale = scale
  }

  private static func cgImage(from image: NSImage) -> CGImage? {
    var rect = CGRect(origin: .zero, size: image.size)
    return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
  }
}

private enum SoundtrackNowPlayingPlate {
  static let fallback = MosaicPalette.color(MosaicBrand.appleMusicTint)

  static func color(from image: NSImage?) -> NSColor {
    guard let image, let sampled = averageColor(of: image) else { return fallback }
    return playable(sampled)
  }

  static func averageColor(of image: NSImage) -> NSColor? {
    let side = 8
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: side,
        pixelsHigh: side,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
      )
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context
    image.draw(
      in: NSRect(x: 0, y: 0, width: side, height: side),
      from: NSRect(origin: .zero, size: image.size),
      operation: .copy,
      fraction: 1
    )
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    var count: CGFloat = 0
    for x in 0..<side {
      for y in 0..<side {
        guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        r += color.redComponent
        g += color.greenComponent
        b += color.blueComponent
        a += color.alphaComponent
        count += 1
      }
    }
    guard count > 0, a / count > 0.05 else { return nil }
    return NSColor(srgbRed: r / count, green: g / count, blue: b / count, alpha: 1)
  }

  static func playable(_ color: NSColor) -> NSColor {
    guard let rgb = color.usingColorSpace(.sRGB) else { return fallback }
    var hue: CGFloat = 0
    var saturation: CGFloat = 0
    var brightness: CGFloat = 0
    var alpha: CGFloat = 0
    rgb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
    if saturation < 0.12 { return fallback }
    let sat = min(1, max(0.50, saturation * 1.12))
    let bri = min(0.62, max(0.38, brightness * 0.85))
    return NSColor(hue: hue, saturation: sat, brightness: bri, alpha: 1)
      .usingColorSpace(.sRGB) ?? fallback
  }
}
