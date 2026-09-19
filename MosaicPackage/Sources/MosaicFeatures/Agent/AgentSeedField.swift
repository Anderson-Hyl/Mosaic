import AppKit
import MosaicComponents
import MosaicCore

/// The seed and its Shuffle as **one** control: the seed is the only input that
/// changes a face, so its value stays legible and editable in the field and the
/// button that regenerates it sits inside the same box.
///
/// The seed is free-form text — the artwork only hashes it — so the field is
/// mono and truncates in the middle rather than pretending to be a word.
@MainActor
final class AgentSeedField: NSView {
  var onChange: ((String) -> Void)?
  var onShuffle: (() -> Void)?

  var theme: MosaicTheme = .standard {
    didSet {
      guard theme != oldValue else { return }
      applyTheme()
    }
  }

  var value: String {
    get { field.stringValue }
    set {
      guard field.stringValue != newValue else { return }
      field.stringValue = newValue
    }
  }

  var placeholder: String {
    get { field.placeholderString ?? "" }
    set { field.placeholderString = newValue }
  }

  /// Driver/script insertion: put characters through the field editor so
  /// `onChange` fires the same way a keystroke does.
  func insertCharacters(_ string: String) {
    guard !string.isEmpty else { return }
    window?.makeFirstResponder(field)
    if let editor = window?.fieldEditor(true, for: field) as? NSTextView {
      editor.insertText(string, replacementRange: editor.selectedRange())
    } else {
      field.stringValue += string
      onChange?(field.stringValue)
    }
  }

  var accentColor: NSColor? {
    didSet { refreshAppearance() }
  }

  let field = NSTextField(string: "")
  private let starPrefix = NSTextField(labelWithString: "✦")
  private let pillBox = NSView(frame: .zero)
  private let shuffle = MosaicButton(
    title: "Shuffle", systemImage: "arrow.triangle.2.circlepath", style: .secondary)
  private var heightConstraint: NSLayoutConstraint?
  private var isPillHovered = false
  private var isFocused = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    shuffle.translatesAutoresizingMaskIntoConstraints = false
    shuffle.onActivate = { [weak self] in self?.onShuffle?() }

    pillBox.wantsLayer = true
    pillBox.layer?.masksToBounds = true
    pillBox.translatesAutoresizingMaskIntoConstraints = false

    starPrefix.translatesAutoresizingMaskIntoConstraints = false
    starPrefix.setContentHuggingPriority(.required, for: .horizontal)

    field.translatesAutoresizingMaskIntoConstraints = false
    field.isBordered = false
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.lineBreakMode = .byTruncatingMiddle
    field.delegate = self
    field.setAccessibilityLabel("Avatar seed")

    pillBox.addSubview(starPrefix)
    pillBox.addSubview(field)

    addSubview(shuffle)
    addSubview(pillBox)

    let height = heightAnchor.constraint(equalToConstant: theme.controlHeight)
    heightConstraint = height
    NSLayoutConstraint.activate([
      height,

      shuffle.leadingAnchor.constraint(equalTo: leadingAnchor),
      shuffle.topAnchor.constraint(equalTo: topAnchor),
      shuffle.bottomAnchor.constraint(equalTo: bottomAnchor),
      shuffle.widthAnchor.constraint(equalToConstant: 95),

      pillBox.leadingAnchor.constraint(equalTo: shuffle.trailingAnchor, constant: 8),
      pillBox.trailingAnchor.constraint(equalTo: trailingAnchor),
      pillBox.topAnchor.constraint(equalTo: topAnchor),
      pillBox.bottomAnchor.constraint(equalTo: bottomAnchor),

      starPrefix.leadingAnchor.constraint(equalTo: pillBox.leadingAnchor, constant: 10),
      starPrefix.centerYAnchor.constraint(equalTo: pillBox.centerYAnchor),

      field.leadingAnchor.constraint(equalTo: starPrefix.trailingAnchor, constant: 6),
      field.trailingAnchor.constraint(equalTo: pillBox.trailingAnchor, constant: -8),
      field.centerYAnchor.constraint(equalTo: pillBox.centerYAnchor),
    ])

    pillBox.addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    applyTheme()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshAppearance()
  }

  private func applyTheme() {
    heightConstraint?.constant = theme.controlHeight
    starPrefix.font = theme.fontRegular
    field.font = theme.fontMono
    shuffle.theme = theme
    refreshAppearance()
  }

  private func refreshAppearance() {
    withEffectiveAppearance {
      let corner = theme.cornerRadiusSmall
      pillBox.layer?.cornerRadius = corner
      pillBox.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      let accent = accentColor ?? theme.colors.accent
      pillBox.layer?.borderWidth = isFocused ? 2 : 1
      pillBox.layer?.borderColor = (isFocused
        ? accent
        : isPillHovered ? theme.colors.border : theme.colors.subtleBorder).cgColor

      starPrefix.textColor = accent
      field.textColor = theme.colors.text
    }
  }

  /// Focus follows clicks anywhere in the pill box.
  override func mouseDown(with event: NSEvent) {
    let location = convert(event.locationInWindow, from: nil)
    if pillBox.frame.contains(location) {
      window?.makeFirstResponder(field)
    }
  }

  override func mouseEntered(with event: NSEvent) {
    isPillHovered = true
    refreshAppearance()
  }

  override func mouseExited(with event: NSEvent) {
    isPillHovered = false
    refreshAppearance()
  }
}

extension AgentSeedField: NSTextFieldDelegate {
  func controlTextDidChange(_ obj: Notification) {
    onChange?(field.stringValue)
  }

  func controlTextDidBeginEditing(_ obj: Notification) {
    isFocused = true
    refreshAppearance()
  }

  func controlTextDidEndEditing(_ obj: Notification) {
    isFocused = false
    refreshAppearance()
  }
}
