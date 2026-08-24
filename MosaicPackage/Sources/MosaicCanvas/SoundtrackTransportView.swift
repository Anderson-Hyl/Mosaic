import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class SoundtrackTransportView: NSView {
  public var onTogglePlayback: (() -> Void)?
  public var onOpenPicker: (() -> Void)?

  public private(set) var isPlaying = false
  public private(set) var titleText = ""

  private let markView = AppleMusicMarkView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let playButton = TileTitleBarButton(
    systemImage: "pause.fill",
    accessibilityLabel: "Pause Soundtrack"
  )
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false
  private var titleToPlayConstraint: NSLayoutConstraint?
  private var titleToTrailingConstraint: NSLayoutConstraint?
  private var playTrailingConstraint: NSLayoutConstraint?

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    markView.translatesAutoresizingMaskIntoConstraints = false

    titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    playButton.translatesAutoresizingMaskIntoConstraints = false
    playButton.onActivate = { [weak self] in
      SoundtrackDebugLog.notice(
        "chrome play button isPlaying=\(self?.isPlaying == true) title=\(self?.titleText ?? "")"
      )
      self?.onTogglePlayback?()
    }

    addSubview(markView)
    addSubview(titleLabel)
    addSubview(playButton)

    titleToPlayConstraint = playButton.leadingAnchor.constraint(
      equalTo: titleLabel.trailingAnchor,
      constant: 6
    )
    playTrailingConstraint = playButton.trailingAnchor.constraint(
      equalTo: trailingAnchor,
      constant: -8
    )
    titleToTrailingConstraint = titleLabel.trailingAnchor.constraint(
      equalTo: trailingAnchor,
      constant: -12
    )

    NSLayoutConstraint.activate([
      markView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
      markView.centerYAnchor.constraint(equalTo: centerYAnchor),
      markView.widthAnchor.constraint(equalToConstant: 20),
      markView.heightAnchor.constraint(equalToConstant: 20),

      titleLabel.leadingAnchor.constraint(equalTo: markView.trailingAnchor, constant: 7),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 168),

      titleToPlayConstraint!,
      playTrailingConstraint!,
      playButton.centerYAnchor.constraint(equalTo: centerYAnchor),

      heightAnchor.constraint(equalToConstant: 28),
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
    setAccessibilityRole(.group)
    setAccessibilityLabel("Soundtrack")
    setAccessibilityChildren([playButton])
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
    theme: MosaicTheme
  ) {
    self.theme = theme
    self.isPlaying = phase == .loading || phase == .playing
    if let soundtrack {
      titleText = soundtrack.displayName
      titleLabel.stringValue = titleText
      markView.apply(artwork: artwork, isBound: true)
      playButton.isHidden = false
      titleToPlayConstraint?.isActive = true
      playTrailingConstraint?.isActive = true
      titleToTrailingConstraint?.isActive = false
      let control = Self.playControl(for: phase)
      playButton.setSystemImage(control.image, accessibilityLabel: control.label)
      toolTip = control.tooltip ?? soundtrack.displayName
      setAccessibilityLabel("Soundtrack, \(soundtrack.displayName)")
    } else {
      titleText = "Soundtrack"
      titleLabel.stringValue = "Soundtrack"
      markView.apply(artwork: nil, isBound: false)
      playButton.isHidden = true
      titleToPlayConstraint?.isActive = false
      playTrailingConstraint?.isActive = false
      titleToTrailingConstraint?.isActive = true
      toolTip = "Choose a soundtrack"
      setAccessibilityLabel("Soundtrack")
    }
    refresh()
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

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      theme.paintFloatingChrome(
        on: layer,
        plate: theme.colors.panelBackground,
        cornerRadius: theme.cornerRadiusLarge,
        shadow: theme.shadowSmall
      )
    }
    let engaged = isHovered || isPressed
    let glyph = engaged ? theme.colors.text : theme.colors.grayText
    titleLabel.textColor = glyph
    playButton.apply(tint: glyph)
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  public override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  public override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  public override func mouseDown(with event: NSEvent) {
    isPressed = true
    refresh()
  }

  public override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      SoundtrackDebugLog.notice("chrome pill open picker title=\(titleText)")
      onOpenPicker?()
    }
  }

  var showsBoundArtworkMark: Bool { markView.showsArtwork }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    let playPoint = convert(point, to: playButton)
    if !playButton.isHidden, playButton.bounds.contains(playPoint) {
      return playButton
    }
    return super.hitTest(point)
  }
}
