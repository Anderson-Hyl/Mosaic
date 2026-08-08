import AppKit
import MosaicComponents
import MosaicCore

/// Note tile.
///
/// The three render tiers are genuinely different views, which is the whole
/// point of the tier system: only `.live` pays for the text system.
///
/// - `.thumbnail` — title only.
/// - `.preview` — title plus a static, non-editable body drawn by a text field.
/// - `.live` — a real `NSTextView`, created only for the focused tile.
@MainActor
final class NoteNodeView: NSView {
  var onContentChange: ((CanvasNodeID, String) -> Void)?
  var onEndEditing: ((CanvasNodeID) -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false

  private let titleLabel = NSTextField(labelWithString: "")
  private let bodyLabel = NSTextField(wrappingLabelWithString: "")
  private var scrollView: NSScrollView?
  private var textView: NoteTextView?

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    bodyLabel.font = .systemFont(ofSize: 12, weight: .regular)
    bodyLabel.lineBreakMode = .byWordWrapping
    bodyLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(bodyLabel)

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),

      bodyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      bodyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      bodyLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -padding),
    ])

    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  /// Splits the tile between the text view and the canvas.
  ///
  /// The title bar always belongs to the canvas, so an active tile can still be
  /// selected and dragged. Below it, an unfocused tile defers to the canvas —
  /// that is what lets a single click activate it — while a focused one hands
  /// everything to the text view, including scroll wheel and the scroller.
  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if titleBarRect.contains(local) || resizeHandleRect.contains(local) { return nil }
    guard tier == .live else { return nil }
    return super.hitTest(point)
  }

  /// Grab area reserved for the canvas: everything above the content.
  private var titleBarRect: NSRect {
    NSRect(x: 0, y: 0, width: bounds.width, height: titleLabel.frame.maxY + titleToBody)
  }

  /// Bottom-right corner, reserved for the canvas's resize handle. Matches
  /// `InfiniteCanvasNSView.resizeHandleSize`, in the same world units this view
  /// is laid out in.
  private var resizeHandleRect: NSRect {
    NSRect(x: bounds.maxX - 16, y: bounds.maxY - 16, width: 16, height: 16)
  }

  func apply(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme, isSelected: Bool) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected

    titleLabel.stringValue = node.title
    titleLabel.isHidden = false

    switch tier {
    case .thumbnail:
      teardownTextView()
      bodyLabel.isHidden = true

    case .preview:
      teardownTextView()
      bodyLabel.isHidden = false
      bodyLabel.stringValue = node.content

    case .live:
      bodyLabel.isHidden = true
      makeTextViewIfNeeded()
      // Never clobber what the user is typing.
      if let textView, textView.string != node.content, !textView.isUserEditing {
        textView.string = node.content
      }
    }

    applyColors()
    restoreFirstResponderIfNeeded()
  }

  /// Called when the tile takes focus so typing goes straight into the note.
  func beginEditing() {
    guard let textView else { return }
    window?.makeFirstResponder(textView)
    textView.setSelectedRange(NSRange(location: textView.string.count, length: 0))
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyColors()
    restoreFirstResponderIfNeeded()
  }

  /// Same problem terminals have: being culled and rebuilt drops first
  /// responder, leaving a note you were typing into keyboard-dead. `.live`
  /// means this node is focused, so it should hold the keyboard while on screen.
  private func restoreFirstResponderIfNeeded() {
    guard tier == .live,
      let textView,
      let window,
      textView.window === window,
      window.firstResponder !== textView
    else { return }
    window.makeFirstResponder(textView)
  }

  private func makeTextViewIfNeeded() {
    guard textView == nil else { return }

    let scroll = NSScrollView(frame: .zero)
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = false
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.borderType = .noBorder
    scroll.translatesAutoresizingMaskIntoConstraints = false

    let text = NoteTextView(frame: .zero)
    text.isEditable = true
    text.isSelectable = true
    // Plain text only: the body has to stay legible to the data layer, so no
    // font/colour attributes get baked into the stored string.
    text.isRichText = false
    text.allowsUndo = true
    text.drawsBackground = false
    text.isVerticallyResizable = true
    text.isHorizontallyResizable = false

    // Right-click inside an editing note gets the *text* menu — Cut/Copy/Paste,
    // Look Up, Spelling and Grammar, Substitutions, Transformations, Speech, and
    // Font (Show Fonts / Show Colors). The create menu still owns right-click on
    // the canvas and on non-editing tiles, so the two never compete.
    //
    // Defaults are tuned for a developer workspace: flag misspellings, but never
    // silently rewrite what was typed, since notes will hold code and paths.
    text.isContinuousSpellCheckingEnabled = true
    text.isGrammarCheckingEnabled = false
    text.isAutomaticSpellingCorrectionEnabled = false
    text.isAutomaticQuoteSubstitutionEnabled = false
    text.isAutomaticDashSubstitutionEnabled = false
    text.isAutomaticTextReplacementEnabled = false
    text.usesFindBar = true
    text.isIncrementalSearchingEnabled = true
    text.textContainerInset = NSSize(width: 0, height: 0)
    text.textContainer?.widthTracksTextView = true
    text.font = .systemFont(ofSize: 12, weight: .regular)
    text.onTextChange = { [weak self] string in
      guard let self else { return }
      self.onContentChange?(self.nodeID, string)
    }
    text.onEndEditing = { [weak self] in
      guard let self else { return }
      self.onEndEditing?(self.nodeID)
    }

    scroll.documentView = text
    addSubview(scroll)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
    ])

    scrollView = scroll
    textView = text
  }

  private func teardownTextView() {
    guard let scrollView else { return }
    scrollView.removeFromSuperview()
    self.scrollView = nil
    textView = nil
  }

  private func applyColors() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.background.cgColor
      switch tier {
      case .thumbnail:
        layer?.borderWidth = 1
        layer?.borderColor = theme.colors.subtleBorder.cgColor
      case .preview:
        layer?.borderWidth = 1
        layer?.borderColor =
          (isSelected ? theme.colors.accent : theme.colors.border).cgColor
      case .live:
        layer?.borderWidth = 2
        layer?.borderColor = theme.colors.accent.cgColor
      }
    }
    titleLabel.textColor = theme.colors.text
    bodyLabel.textColor = theme.colors.grayText
    textView?.textColor = theme.colors.text
    textView?.insertionPointColor = theme.colors.accent
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}

/// `NSTextView` that reports edits and hands Esc back to the canvas.
@MainActor
final class NoteTextView: NSTextView {
  var onTextChange: ((String) -> Void)?
  var onEndEditing: (() -> Void)?

  /// True while this view is first responder, so external state updates know
  /// not to overwrite in-progress typing.
  var isUserEditing: Bool {
    window?.firstResponder === self
  }

  override func didChangeText() {
    super.didChangeText()
    onTextChange?(string)
  }

  override func cancelOperation(_ sender: Any?) {
    onEndEditing?()
  }
}
