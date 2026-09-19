import AppKit
import MosaicComponents
import MosaicCore

/// Chrome inbox for waiting process tiles. Hidden when the count is 0.
@MainActor
public final class AttentionPillView: NSView {
  public var onJump: (() -> Void)?

  public private(set) var count = 0

  private let dot = TileAttentionDot()
  private let label = NSTextField(labelWithString: "")
  private let keyCap = NSTextField(labelWithString: "⌥`")
  private let avatar = AgentAvatarView(frame: .zero)
  private let name = NSTextField(labelWithString: "")
  private let identity = NSStackView()
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false
  private var collapsedWidth: NSLayoutConstraint?
  private var lastCount = 0

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false

    dot.translatesAutoresizingMaskIntoConstraints = false
    label.font = .systemFont(ofSize: MosaicTheme.standard.fontSizeCaption, weight: .medium)
    label.lineBreakMode = .byTruncatingTail
    label.maximumNumberOfLines = 1
    label.translatesAutoresizingMaskIntoConstraints = false
    keyCap.font = MosaicTheme.standard.fontMonoCaption
    keyCap.translatesAutoresizingMaskIntoConstraints = false

    avatar.translatesAutoresizingMaskIntoConstraints = false
    name.lineBreakMode = .byTruncatingTail
    name.maximumNumberOfLines = 1
    name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    identity.orientation = .horizontal
    identity.alignment = .centerY
    identity.spacing = 6
    identity.addArrangedSubview(avatar)
    identity.addArrangedSubview(name)
    identity.isHidden = true
    let row = NSStackView(views: [dot, identity, label, keyCap])
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 8
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)

    collapsedWidth = widthAnchor.constraint(equalToConstant: 0)
    collapsedWidth?.priority = .required

    let leading = row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12)
    let trailing = row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12)
    leading.priority = .defaultHigh
    trailing.priority = .defaultHigh
    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: MosaicTheme.standard.controlHeight),
      leading,
      row.centerYAnchor.constraint(equalTo: centerYAnchor),
      dot.widthAnchor.constraint(equalToConstant: TileAttentionDot.side),
      dot.heightAnchor.constraint(equalToConstant: TileAttentionDot.side),
      avatar.widthAnchor.constraint(equalToConstant: 20),
      avatar.heightAnchor.constraint(equalToConstant: 20),
      name.widthAnchor.constraint(lessThanOrEqualToConstant: 88),
      trailing,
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
    setAccessibilityLabel("Waiting")
    isHidden = true
    collapsedWidth?.isActive = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func apply(count: Int, titles: [String], theme: MosaicTheme,
    nextProfile: AgentProfile? = nil, nextTitle: String? = nil) {
    let previous = lastCount
    self.theme = theme
    self.count = count
    lastCount = count
    label.stringValue = TileAttentionCopy.pillLabel(count: count)
    avatar.profile = nextProfile
    avatar.theme = theme
    name.stringValue = nextProfile?.name ?? ""
    identity.isHidden = nextProfile == nil || count == 0
    let next = nextTitle.map { "Next: \($0)" }
    let summary = TileAttentionCopy.pillLabel(count: count)
    setAccessibilityLabel([summary, next].compactMap { $0 }.joined(separator: ". "))
    let hints = ([next] + (titles.isEmpty ? [] : [TileAttentionCopy.tooltip(titles: titles)]))
      .compactMap { $0 }
    toolTip = hints.isEmpty ? nil : hints.joined(separator: "\n")
    dot.apply(status: count > 0 ? .waiting : .quiet, theme: theme)
    let visible = count > 0
    let wasHidden = isHidden
    setVisible(visible)
    refresh()
    if visible, count > previous, !wasHidden || previous == 0 {
      flashNewWaiting()
    }
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func setVisible(_ visible: Bool) {
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let animate = window != nil && !reduceMotion
    let changes = {
      self.isHidden = !visible
      self.collapsedWidth?.isActive = !visible
      self.alphaValue = visible ? 1 : 0
    }
    if animate {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.2
        context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        context.allowsImplicitAnimation = true
        changes()
        self.superview?.layoutSubtreeIfNeeded()
      }
    } else {
      changes()
    }
  }

  private func refresh() {
    avatar.theme = theme
    name.font = theme.fontCaption
    name.textColor = theme.colors.text
    withEffectiveAppearance {
      let plate: NSColor
      if isPressed {
        plate = MosaicPalette.dynamic(
          dark: MosaicPalette.slate600,
          light: MosaicPalette.slate200
        )
      } else if isHovered {
        plate = MosaicPalette.dynamic(
          dark: MosaicPalette.slate700,
          light: MosaicPalette.slate100
        )
      } else {
        plate = theme.colors.panelBackground
      }
      theme.paintFloatingChrome(
        on: layer,
        plate: plate,
        cornerRadius: theme.cornerRadiusLarge,
        shadow: theme.shadowSmall
      )
      layer?.borderColor = theme.colors.waiting.withAlphaComponent(0.45).cgColor
    }
    label.textColor = theme.colors.text
    keyCap.textColor = theme.colors.tertiaryText
  }

  private func flashNewWaiting() {
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    withEffectiveAppearance {
      if reduceMotion {
        layer?.borderColor = theme.colors.waiting.cgColor
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
          self?.refresh()
        }
        return
      }
      let flash = CABasicAnimation(keyPath: "borderColor")
      flash.fromValue = theme.colors.waiting.cgColor
      flash.toValue = theme.colors.waiting.withAlphaComponent(0.45).cgColor
      flash.duration = 0.6
      flash.timingFunction = CAMediaTimingFunction(name: .easeOut)
      layer?.add(flash, forKey: "mosaic.attention.flash")
    }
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
      onJump?()
    }
  }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func accessibilityPerformPress() -> Bool {
    guard count > 0 else { return false }
    onJump?()
    return true
  }
}
