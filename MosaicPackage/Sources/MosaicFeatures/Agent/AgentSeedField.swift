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

  let field = NSTextField(string: "")
  private let prefix = NSTextField(labelWithString: "seed://")
  private let shuffle = MosaicButton(
    title: "Shuffle", systemImage: "arrow.triangle.2.circlepath", style: .plain)
  private let separator = NSView(frame: .zero)
  private var heightConstraint: NSLayoutConstraint?
  private var isHovered = false
  private var isFocused = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true

    prefix.translatesAutoresizingMaskIntoConstraints = false
    prefix.setContentHuggingPriority(.required, for: .horizontal)

    field.translatesAutoresizingMaskIntoConstraints = false
    field.isBordered = false
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.lineBreakMode = .byTruncatingMiddle
    field.delegate = self
    field.setAccessibilityLabel("Avatar seed")

    separator.wantsLayer = true
    separator.translatesAutoresizingMaskIntoConstraints = false

    shuffle.translatesAutoresizingMaskIntoConstraints = false
    shuffle.onActivate = { [weak self] in self?.onShuffle?() }

    for view in [prefix, field, separator, shuffle] { addSubview(view) }

    let height = heightAnchor.constraint(equalToConstant: theme.controlHeight)
    heightConstraint = height
    NSLayoutConstraint.activate([
      height,
      prefix.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
      prefix.centerYAnchor.constraint(equalTo: centerYAnchor),
      field.leadingAnchor.constraint(equalTo: prefix.trailingAnchor, constant: 7),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
      separator.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: 9),
      separator.widthAnchor.constraint(equalToConstant: 1),
      separator.topAnchor.constraint(equalTo: topAnchor),
      separator.bottomAnchor.constraint(equalTo: bottomAnchor),
      shuffle.leadingAnchor.constraint(equalTo: separator.trailingAnchor),
      shuffle.trailingAnchor.constraint(equalTo: trailingAnchor),
      shuffle.topAnchor.constraint(equalTo: topAnchor),
      shuffle.bottomAnchor.constraint(equalTo: bottomAnchor),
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

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshAppearance()
  }

  private func applyTheme() {
    heightConstraint?.constant = theme.controlHeight
    prefix.font = theme.fontMono
    prefix.textColor = theme.colors.grayText
    field.font = theme.fontMono
    shuffle.theme = theme
    refreshAppearance()
  }

  private func refreshAppearance() {
    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusSmall
      layer?.backgroundColor = theme.colors.controlTrack.cgColor
      layer?.borderWidth = isFocused ? 2 : 1
      layer?.borderColor = (isFocused
        ? theme.colors.accent
        : isHovered ? theme.colors.border : theme.colors.subtleBorder).cgColor
      separator.layer?.backgroundColor = theme.colors.subtleBorder.cgColor
    }
    if field.currentEditor() == nil {
      field.textColor = theme.colors.text
    }
  }

  /// Focus follows clicks anywhere in the box, not just on the text itself.
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(field)
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refreshAppearance()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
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
