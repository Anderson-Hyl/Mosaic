import AppKit

/// Transient notification card: a short message and an optional action button,
/// styled like the rest of the floating chrome (panel plate, shadow, no stroke).
///
/// The view is passive — presentation, positioning and the dismissal timer
/// belong to whoever installs it. A status toast (copy succeeded, etc.) uses
/// a message alone; the undo card pairs a message with an action.
@MainActor
public final class MosaicToastView: NSView {
  public var onAction: (() -> Void)?

  public var message: String {
    didSet { messageLabel.stringValue = message }
  }

  private let messageLabel = NSTextField(labelWithString: "")
  private let actionButton: MosaicButton?
  private var theme = MosaicTheme.standard

  public init(message: String, actionTitle: String? = nil) {
    self.message = message
    if let actionTitle {
      self.actionButton = MosaicButton(title: actionTitle, style: .secondary)
    } else {
      self.actionButton = nil
    }
    super.init(frame: .zero)
    wantsLayer = true

    messageLabel.stringValue = message
    messageLabel.lineBreakMode = .byTruncatingTail
    messageLabel.maximumNumberOfLines = 1
    messageLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(messageLabel)

    if let actionButton {
      actionButton.onActivate = { [weak self] in self?.onAction?() }
      actionButton.translatesAutoresizingMaskIntoConstraints = false
      addSubview(actionButton)
      NSLayoutConstraint.activate([
        messageLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
        messageLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 360),

        actionButton.leadingAnchor.constraint(
          equalTo: messageLabel.trailingAnchor,
          constant: 12
        ),
        actionButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        actionButton.centerYAnchor.constraint(equalTo: centerYAnchor),

        heightAnchor.constraint(equalToConstant: 44),
      ])
    } else {
      NSLayoutConstraint.activate([
        messageLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
        messageLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        messageLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
        heightAnchor.constraint(equalToConstant: 40),
      ])
    }

    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    apply(theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    actionButton?.theme = theme
    messageLabel.font = theme.fontRegular
    messageLabel.textColor = theme.colors.text
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.panelBackground.cgColor
      layer?.cornerRadius = theme.cornerRadiusMedium
      layer?.shadowColor = NSColor.black.cgColor
      layer?.shadowOpacity = 0.28
      layer?.shadowRadius = 14
      layer?.shadowOffset = CGSize(width: 0, height: -2)
    }
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    apply(theme: theme)
  }

  /// The card floats over the canvas; a click on it must not fall through.
  public override func mouseDown(with event: NSEvent) {}

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
