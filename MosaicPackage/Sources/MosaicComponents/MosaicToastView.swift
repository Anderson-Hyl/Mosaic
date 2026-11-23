import AppKit

/// Transient notification card: a short message and an optional action button.
///
/// The view is passive — presentation, positioning and the dismissal timer
/// belong to whoever installs it. A status toast (copy succeeded, etc.) uses
/// a message alone; the undo card pairs a message with an action.
@MainActor
public final class MosaicToastView: NSView {
  public var onAction: (() -> Void)?
  public var onDismiss: (() -> Void)?

  public var message: String {
    didSet { messageLabel.stringValue = message }
  }

  private let iconView: NSImageView?
  private let messageLabel = NSTextField(labelWithString: "")
  private let actionButton: MosaicButton?
  private let dismissButton: MosaicButton?
  private let emphasizeBorder: Bool
  private var theme = MosaicTheme.standard

  public init(
    message: String,
    systemImage: String? = nil,
    actionTitle: String? = nil,
    actionStyle: MosaicButtonStyle = .secondary,
    dismissible: Bool = false
  ) {
    self.message = message
    self.emphasizeBorder = actionStyle == .primary
    if let systemImage, let image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil) {
      let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
      let view = NSImageView(image: image.withSymbolConfiguration(configuration) ?? image)
      view.imageScaling = .scaleProportionallyDown
      view.translatesAutoresizingMaskIntoConstraints = false
      self.iconView = view
    } else {
      self.iconView = nil
    }
    if let actionTitle {
      self.actionButton = MosaicButton(title: actionTitle, style: actionStyle)
    } else {
      self.actionButton = nil
    }
    if dismissible {
      let button = MosaicButton(title: "", systemImage: "xmark", style: .plain)
      button.setAccessibilityLabel("Dismiss")
      self.dismissButton = button
    } else {
      self.dismissButton = nil
    }
    super.init(frame: .zero)
    wantsLayer = true

    messageLabel.stringValue = message
    messageLabel.lineBreakMode = .byTruncatingTail
    messageLabel.maximumNumberOfLines = 1
    messageLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(messageLabel)

    var constraints: [NSLayoutConstraint] = [
      messageLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
    ]

    if let iconView {
      addSubview(iconView)
      constraints += [
        iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
        iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
        iconView.widthAnchor.constraint(equalToConstant: 16),
        iconView.heightAnchor.constraint(equalToConstant: 16),
        messageLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
      ]
    } else {
      let inset: CGFloat = actionButton != nil ? 14 : 16
      constraints.append(messageLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset))
    }

    if let actionButton {
      actionButton.onActivate = { [weak self] in self?.onAction?() }
      actionButton.translatesAutoresizingMaskIntoConstraints = false
      addSubview(actionButton)
      constraints += [
        actionButton.leadingAnchor.constraint(equalTo: messageLabel.trailingAnchor, constant: 12),
        actionButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        heightAnchor.constraint(equalToConstant: 44),
      ]
      if let dismissButton {
        dismissButton.onActivate = { [weak self] in self?.onDismiss?() }
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dismissButton)
        constraints += [
          dismissButton.leadingAnchor.constraint(equalTo: actionButton.trailingAnchor, constant: 4),
          dismissButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
          dismissButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ]
      } else {
        constraints.append(actionButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8))
      }
    } else if let dismissButton {
      dismissButton.onActivate = { [weak self] in self?.onDismiss?() }
      dismissButton.translatesAutoresizingMaskIntoConstraints = false
      addSubview(dismissButton)
      constraints += [
        dismissButton.leadingAnchor.constraint(equalTo: messageLabel.trailingAnchor, constant: 8),
        dismissButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
        dismissButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        heightAnchor.constraint(equalToConstant: 40),
      ]
    } else {
      constraints += [
        messageLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        heightAnchor.constraint(equalToConstant: 40),
      ]
    }

    NSLayoutConstraint.activate(constraints)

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
    iconView?.contentTintColor = theme.colors.accent
    actionButton?.theme = theme
    dismissButton?.theme = theme
    messageLabel.font = theme.fontRegular
    messageLabel.textColor = theme.colors.text
    withEffectiveAppearance {
      theme.paintFloatingChrome(
        on: layer,
        plate: theme.colors.panelBackground,
        cornerRadius: theme.cornerRadiusMedium,
        shadow: theme.shadowMedium
      )
      if emphasizeBorder {
        layer?.borderColor = theme.colors.accent.withAlphaComponent(0.45).cgColor
        layer?.borderWidth = 1
      }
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
