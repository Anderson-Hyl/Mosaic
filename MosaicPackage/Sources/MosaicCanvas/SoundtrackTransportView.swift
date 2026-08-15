import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class SoundtrackTransportView: NSView {
  public var onTogglePlayback: (() -> Void)?
  public var onOpenSettings: (() -> Void)?

  public private(set) var isPlaying = false
  public private(set) var titleText = ""

  private let artworkView = NSImageView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let playButton = TileTitleBarButton(
    systemImage: "pause.fill",
    accessibilityLabel: "Pause Soundtrack"
  )
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    artworkView.imageScaling = .scaleProportionallyUpOrDown
    artworkView.wantsLayer = true
    artworkView.layer?.cornerRadius = 4
    artworkView.layer?.masksToBounds = true
    artworkView.translatesAutoresizingMaskIntoConstraints = false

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

    addSubview(artworkView)
    addSubview(titleLabel)
    addSubview(playButton)

    NSLayoutConstraint.activate([
      artworkView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      artworkView.centerYAnchor.constraint(equalTo: centerYAnchor),
      artworkView.widthAnchor.constraint(equalToConstant: 18),
      artworkView.heightAnchor.constraint(equalToConstant: 18),

      titleLabel.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: 7),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 168),

      playButton.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      playButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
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
    setAccessibilityLabel("Room Soundtrack")
    setAccessibilityChildren([playButton])
    toolTip = "Room soundtrack"
    isHidden = true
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
      artworkView.image =
        artwork
        ?? NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
      playButton.setSystemImage(
        isPlaying ? "pause.fill" : "play.fill",
        accessibilityLabel: isPlaying ? "Pause Soundtrack" : "Play Soundtrack"
      )
      toolTip = soundtrack.displayName
      setAccessibilityLabel("Room Soundtrack, \(soundtrack.displayName)")
      isHidden = false
    } else {
      titleText = ""
      titleLabel.stringValue = ""
      artworkView.image = nil
      isHidden = true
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
      layer?.cornerRadius = 14
      layer?.shadowColor = NSColor.black.cgColor
      layer?.shadowOpacity = 0.22
      layer?.shadowRadius = 10
      layer?.shadowOffset = CGSize(width: 0, height: -2)
    }
    let engaged = isHovered || isPressed
    let glyph = engaged ? theme.colors.text : theme.colors.grayText
    titleLabel.textColor = glyph
    artworkView.contentTintColor = glyph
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
      SoundtrackDebugLog.notice("chrome pill open settings title=\(titleText)")
      onOpenSettings?()
    }
  }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    let playPoint = convert(point, to: playButton)
    if !playButton.isHidden, playButton.bounds.contains(playPoint) {
      return playButton
    }
    return super.hitTest(point)
  }
}
