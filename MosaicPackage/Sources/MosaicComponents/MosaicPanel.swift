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

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyTheme()
  }

  private func applyTheme() {
    withEffectiveAppearance {
      // Floating plate, matched to the context menu: no stroke, depth from shadow.
      layer?.backgroundColor = theme.colors.panelBackground.cgColor
      layer?.cornerRadius = theme.cornerRadiusMedium
      layer?.borderWidth = 0
      layer?.shadowColor = NSColor.black.cgColor
      layer?.shadowOpacity = 0.22
      layer?.shadowRadius = 14
      layer?.shadowOffset = CGSize(width: 0, height: -2)
    }
  }
}
