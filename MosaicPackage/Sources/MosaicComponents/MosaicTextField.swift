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
    didSet {
      field.placeholderString = placeholder
      setAccessibilityLabel(placeholder)
    }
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
  /// Arrow keys while the field is first responder. Return true to consume.
  public var onCommand: ((MosaicTextFieldCommand) -> Bool)?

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

    setAccessibilityElement(true)
    setAccessibilityRole(.textField)
    setAccessibilityLabel(placeholder)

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

  public override var acceptsFirstResponder: Bool { isEnabled }

  public override func becomeFirstResponder() -> Bool {
    focus()
  }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, isEnabled, frame.contains(point) else { return nil }
    return self
  }

  /// Focus follows clicks anywhere in the box, not just on the text itself.
  public override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    window?.makeFirstResponder(field)
  }

  public override func keyDown(with event: NSEvent) {
    guard isEnabled else { return }
    window?.makeFirstResponder(field)
    field.keyDown(with: event)
  }

  /// Driver/script insertion: put characters through the field editor so
  /// `onChange` / commit fire the same way a keystroke does.
  public func insertCharacters(_ string: String) {
    guard isEnabled, !string.isEmpty else { return }
    focus()
    if let editor = window?.fieldEditor(true, for: field) as? NSTextView {
      editor.insertText(string, replacementRange: editor.selectedRange())
    } else {
      field.stringValue += string
    }
    onChange?(field.stringValue)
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
    if commandSelector == #selector(NSResponder.moveUp(_:)) {
      return onCommand?(.moveUp) ?? false
    }
    if commandSelector == #selector(NSResponder.moveDown(_:)) {
      return onCommand?(.moveDown) ?? false
    }
    if commandSelector == #selector(NSResponder.moveLeft(_:)) {
      return onCommand?(.moveLeft) ?? false
    }
    if commandSelector == #selector(NSResponder.moveRight(_:)) {
      return onCommand?(.moveRight) ?? false
    }
    return false
  }
}

public enum MosaicTextFieldCommand: Equatable, Sendable {
  case moveUp
  case moveDown
  case moveLeft
  case moveRight
}
