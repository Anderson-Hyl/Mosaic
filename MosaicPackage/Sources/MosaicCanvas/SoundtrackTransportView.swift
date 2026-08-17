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
      playButton.widthAnchor.constraint(equalToConstant: 18),
      playButton.heightAnchor.constraint(equalToConstant: 18),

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
    isPlaying: Bool,
    theme: MosaicTheme
  ) {
    self.theme = theme
    self.isPlaying = isPlaying
    if let soundtrack {
      titleText = soundtrack.displayName
      titleLabel.stringValue = titleText
      markView.apply(artwork: artwork, isBound: true)
      playButton.isHidden = false
      titleToPlayConstraint?.isActive = true
      playTrailingConstraint?.isActive = true
      titleToTrailingConstraint?.isActive = false
      playButton.setSystemImage(
        isPlaying ? "pause.fill" : "play.fill",
        accessibilityLabel: isPlaying ? "Pause Soundtrack" : "Play Soundtrack"
      )
      toolTip = soundtrack.displayName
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

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.panelBackground.cgColor
      layer?.cornerRadius = theme.cornerRadiusLarge
      layer?.shadowColor = NSColor.black.cgColor
      layer?.shadowOpacity = 0.22
      layer?.shadowRadius = 10
      layer?.shadowOffset = CGSize(width: 0, height: -2)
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
