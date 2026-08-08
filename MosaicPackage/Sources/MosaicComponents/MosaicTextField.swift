import AppKit

/// Themed single-line input.
///
/// Follows TGUIKit's model of an explicit control state driving appearance:
/// normal, hover and focused each get their own border, rather than relying on
/// the system focus ring.
@MainActor
public final class MosaicTextField: NSView {
  public var theme: MosaicTheme = .standard {
    didSet { applyTheme() }
  }

  public var placeholder: String = "" {
    didSet { field.placeholderString = placeholder }
  }

  public var text: String {
    get { field.stringValue }
    set {
      guard field.stringValue != newValue else { return }
      field.stringValue = newValue
    }
  }

  public var isEnabled: Bool = true {
    didSet {
      field.isEnabled = isEnabled
      refreshAppearance()
    }
  }

  public var onChange: ((String) -> Void)?
  /// Return key.
  public var onCommit: ((String) -> Void)?

  private let field = NSTextField(string: "")
  private var isHovered = false
  private var isFocused = false
  private var heightConstraint: NSLayoutConstraint?

  private let horizontalPadding: CGFloat = 10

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
    layer?.masksToBounds = true

    field.isBordered = false
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.lineBreakMode = .byTruncatingTail
    field.delegate = self
    field.translatesAutoresizingMaskIntoConstraints = false
    addSubview(field)

    let height = heightAnchor.constraint(equalToConstant: 34)
    heightConstraint = height
    NSLayoutConstraint.activate([
      height,
      field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
      field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalPadding),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    applyTheme()
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshAppearance()
  }

  private func applyTheme() {
    field.font = .systemFont(ofSize: 13, weight: .regular)
    refreshAppearance()
  }

  private func refreshAppearance() {
    let border: NSColor =
      if !isEnabled {
        theme.colors.subtleBorder
      } else if isFocused {
        theme.colors.accent
      } else if isHovered {
        theme.colors.border
      } else {
        theme.colors.subtleBorder
      }

    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusSmall
      layer?.backgroundColor = theme.colors.controlTrack.cgColor
      layer?.borderWidth = isFocused ? 2 : 1
      layer?.borderColor = border.cgColor
    }
    field.textColor = isEnabled ? theme.colors.text : theme.colors.tertiaryText
  }

  /// Focus follows clicks anywhere in the box, not just on the text itself.
  public override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    window?.makeFirstResponder(field)
  }

  public override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refreshAppearance()
  }

  public override func mouseExited(with event: NSEvent) {
    isHovered = false
    refreshAppearance()
  }

  @discardableResult
  public func focus() -> Bool {
    window?.makeFirstResponder(field) ?? false
  }
}

extension MosaicTextField: NSTextFieldDelegate {
  public func controlTextDidChange(_ obj: Notification) {
    onChange?(field.stringValue)
  }

  public func controlTextDidBeginEditing(_ obj: Notification) {
    isFocused = true
    refreshAppearance()
  }

  public func controlTextDidEndEditing(_ obj: Notification) {
    isFocused = false
    refreshAppearance()
  }

  public func control(
    _ control: NSControl,
    textView: NSTextView,
    doCommandBy commandSelector: Selector
  ) -> Bool {
    if commandSelector == #selector(NSResponder.insertNewline(_:)) {
      onCommit?(field.stringValue)
      return true
    }
    return false
  }
}
