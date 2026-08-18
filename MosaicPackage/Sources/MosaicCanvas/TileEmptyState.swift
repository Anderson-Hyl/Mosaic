import AppKit
import MosaicComponents

@MainActor
final class TileEmptyState: NSView {
  var onAction: (() -> Void)?

  private let iconView = NSImageView(frame: .zero)
  private let label = NSTextField(labelWithString: "")
  private let button = TileActionButton(frame: .zero)
  private let stack = NSStackView()
  private var theme = MosaicTheme.standard

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.symbolConfiguration = .init(
      pointSize: TileChrome.emptyIconPointSize,
      weight: .regular
    )

    label.font = .systemFont(ofSize: MosaicTheme.standard.fontSizeCaption, weight: .medium)
    label.alignment = .center
    label.lineBreakMode = .byTruncatingTail
    label.maximumNumberOfLines = 2

    button.onActivate = { [weak self] in self?.onAction?() }

    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = TileChrome.emptyStackSpacing
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(iconView)
    stack.addArrangedSubview(label)
    stack.addArrangedSubview(button)
    addSubview(stack)

    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
      stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
      stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
      stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(
    symbol: String,
    message: String,
    actionTitle: String? = nil,
    actionSymbol: String? = nil,
    theme: MosaicTheme,
    compact: Bool
  ) {
    self.theme = theme
    iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    label.stringValue = message
    label.isHidden = compact
    button.title = actionTitle ?? ""
    button.systemImage = actionSymbol
    button.isHidden = compact || actionTitle == nil
    applyColors()
  }

  func applyColors() {
    label.textColor = theme.colors.grayText
    iconView.contentTintColor = theme.colors.tertiaryText
    button.apply(theme: theme)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}
