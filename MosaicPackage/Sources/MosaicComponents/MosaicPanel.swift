import AppKit

@MainActor
public final class MosaicPanel: NSView {
  public var theme: MosaicTheme = .standard {
    didSet { applyTheme() }
  }

  public let contentView = NSView(frame: .zero)

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    wantsLayer = true
    contentView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(contentView)
    NSLayoutConstraint.activate([
      contentView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      contentView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      contentView.topAnchor.constraint(equalTo: topAnchor, constant: 12),
      contentView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
    ])
    applyTheme()
  }

  private func applyTheme() {
    layer?.backgroundColor = theme.colors.panelBackground.cgColor
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.borderWidth = 1
    layer?.borderColor = theme.colors.subtleBorder.cgColor
    layer?.shadowColor = NSColor.black.cgColor
    layer?.shadowOpacity = 0.08
    layer?.shadowRadius = 10
    layer?.shadowOffset = CGSize(width: 0, height: -1)
  }
}
