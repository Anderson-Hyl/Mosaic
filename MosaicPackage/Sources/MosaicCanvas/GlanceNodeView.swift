import AppKit
import MosaicComponents
import MosaicCore

/// Identity card drawn in the host's screen box during room overview.
///
/// Lives outside the world-scaled content so the icon and title stay
/// readable when the camera is below the thumbnail floor.
@MainActor
final class GlanceNodeView: NSView {
  private let icon = NSImageView()
  private let avatar = AgentAvatarView(frame: .zero)
  private let title = NSTextField(labelWithString: "")
  private let statusLine = NSTextField(labelWithString: "")
  private let dot = TileAttentionDot()
  private var theme = MosaicTheme.standard
  private var nodeID = CanvasNodeID()
  private var status: TileAttentionStatus = .quiet
  private var isHovered = false
  private var attention: TileAttentionStore?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false

    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.translatesAutoresizingMaskIntoConstraints = false
    addSubview(icon)
    avatar.translatesAutoresizingMaskIntoConstraints = false
    addSubview(avatar)

    title.font = theme.fontCaption
    title.alignment = .center
    title.lineBreakMode = .byTruncatingTail
    title.maximumNumberOfLines = 2
    title.translatesAutoresizingMaskIntoConstraints = false
    addSubview(title)

    statusLine.font = theme.fontCaption
    statusLine.alignment = .center
    statusLine.lineBreakMode = .byTruncatingTail
    statusLine.maximumNumberOfLines = 1
    statusLine.translatesAutoresizingMaskIntoConstraints = false
    addSubview(statusLine)

    dot.translatesAutoresizingMaskIntoConstraints = false
    addSubview(dot)

    NSLayoutConstraint.activate([
      icon.centerXAnchor.constraint(equalTo: centerXAnchor),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -10),
      icon.widthAnchor.constraint(equalToConstant: 22),
      icon.heightAnchor.constraint(equalToConstant: 22),
      avatar.centerXAnchor.constraint(equalTo: icon.centerXAnchor),
      avatar.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
      avatar.widthAnchor.constraint(equalTo: icon.widthAnchor),
      avatar.heightAnchor.constraint(equalTo: icon.heightAnchor),

      title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      title.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 6),

      statusLine.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      statusLine.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      statusLine.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),

      dot.topAnchor.constraint(equalTo: topAnchor, constant: 8),
      dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      dot.widthAnchor.constraint(equalToConstant: TileAttentionDot.side),
      dot.heightAnchor.constraint(equalToConstant: TileAttentionDot.side),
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
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    MainActor.assumeIsolated {
      attention?.unobserve(nodeID)
    }
  }

  func apply(
    node: CanvasNode,
    theme: MosaicTheme,
    attention: TileAttentionStore?
  ) {
    if nodeID != node.id {
      self.attention?.unobserve(nodeID)
    }
    nodeID = node.id
    self.theme = theme
    self.attention = attention
    attention?.observe(node.id) { [weak self] in
      self?.refreshStatus()
    }
    let label = node.title.isEmpty ? node.kind.rawValue.capitalized : node.title
    title.stringValue = node.effectiveProfile.map { "\($0.name) · \(label)" } ?? label
    title.font = theme.fontCaption
    icon.image = NSImage(systemSymbolName: node.kind.systemImage, accessibilityDescription: label)
    icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
    avatar.profile = node.effectiveProfile
    avatar.theme = theme
    setAccessibilityLabel(label)
    refreshStatus()
    paint()
  }

  override func layout() {
    super.layout()
    paint()
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    paint()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    paint()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    paint()
  }

  override var isFlipped: Bool { true }

  private func refreshStatus() {
    let record = attention?.record(for: nodeID)
    status = record?.status ?? .quiet
    if let record, let copy = TileAttentionCopy.tag(for: record, now: attention?.now() ?? Date()) {
      statusLine.stringValue = copy
      statusLine.isHidden = false
    } else {
      statusLine.stringValue = ""
      statusLine.isHidden = true
    }
    dot.apply(status: status, theme: theme)
    setAccessibilityValue(status == .quiet ? nil : statusLine.stringValue)
    paint()
  }

  var isIconHiddenForTesting: Bool { icon.isHidden }

  private func paint() {
    let hasSize = bounds.width > 1 && bounds.height > 1
    let compact = hasSize && (bounds.height < 56 || bounds.width < 72)
    title.isHidden = compact
    statusLine.isHidden = compact || statusLine.stringValue.isEmpty
    let hidesPortrait = compact && bounds.height < 28
    icon.isHidden = avatar.profile != nil || hidesPortrait
    avatar.isHidden = avatar.profile == nil || hidesPortrait
    withEffectiveAppearance {
      guard let layer else { return }
      layer.cornerRadius = theme.cornerRadiusMedium
      layer.backgroundColor = theme.colors.controlSurface.cgColor
      title.textColor = theme.colors.text
      statusLine.textColor = theme.colors.tertiaryText
      icon.contentTintColor = theme.colors.grayText
      let waiting = status == .waiting
      let ring: NSColor
      if waiting {
        ring = theme.colors.waiting
      } else if isHovered {
        ring = theme.colors.accent
      } else {
        ring = theme.colors.subtleBorder
      }
      layer.borderWidth = waiting || isHovered ? 2 : 1
      layer.borderColor = (waiting ? ring : ring.withAlphaComponent(isHovered ? 1 : 0.8))
        .cgColor
      if waiting {
        theme.paintShadow(theme.shadowSmall, on: layer)
      } else {
        layer.shadowOpacity = 0
      }
    }
  }
}
