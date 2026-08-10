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
  var onContentChange: ((CanvasNodeID, String, Data?) -> Void)?
  var onEndEditing: ((CanvasNodeID) -> Void)?
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  /// The colour this view last painted onto unstyled runs, which is what tells
  /// them apart from runs the user coloured deliberately.
  private var themeTextColor: NSColor?

  private let titleLabel = NSTextField(labelWithString: "")
  private let bodyLabel = NSTextField(wrappingLabelWithString: "")
  private var scrollView: NSScrollView?
  private var textView: NoteTextView?
  private let maximizeButton = TileTitleBarButton(
    systemImage: "arrow.up.left.and.arrow.down.right",
    accessibilityLabel: "Maximize"
  )
  private let closeButton = TileTitleBarButton(
    systemImage: "xmark",
    accessibilityLabel: "Close",
    hoverTint: NSColor.systemRed
  )

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let titleBarButtonSize: CGFloat = 18
  /// At window scale the 18pt buttons read too small; a maximized tile steps
  /// them up.
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []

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

    maximizeButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(maximizeButton)
    addSubview(closeButton)
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: maximizeButton.leadingAnchor,
        constant: -4
      ),

      bodyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      bodyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      bodyLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -padding),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
    ])
    titleBarButtonSizeConstraints = [maximizeButton, closeButton].flatMap { button in
      [
        button.widthAnchor.constraint(equalToConstant: titleBarButtonSize),
        button.heightAnchor.constraint(equalToConstant: titleBarButtonSize),
      ]
    }
    NSLayoutConstraint.activate(titleBarButtonSizeConstraints)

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
    if maximizeButton.frame.contains(local) || closeButton.frame.contains(local) {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    // A maximized tile's own frame is a rendering fiction — the canvas's resize
    // handle would be grabbing geometry the tile is not actually laid out at, so
    // the corner belongs to the content instead while maximized.
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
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

  func apply(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    isSelected: Bool,
    isMaximized: Bool = false
  ) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized

    titleLabel.stringValue = node.title
    titleLabel.isHidden = false
    // Too small at `.thumbnail` for the buttons to mean anything.
    maximizeButton.isHidden = tier == .thumbnail
    closeButton.isHidden = tier == .thumbnail
    // A maximized tile is laid out at window size, where the small canvas
    // buttons read undersized.
    let buttonSize = isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize
    for constraint in titleBarButtonSizeConstraints {
      constraint.constant = buttonSize
    }
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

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
        load(node, into: textView)
      }
      // A note at canvas size is mostly note; the ruler and the inspector bar
      // would leave almost none of a 240×160 tile for text. Maximized it has a
      // window to spend, so that is where the editing chrome appears.
      textView?.isRulerVisible = isMaximized
      // No inspector bar, though this is where it would belong. Turning it on
      // makes the scroll view claim ~36pt the maximized layout has not budgeted
      // for, so the tile overflows the viewport it is supposed to fill exactly
      // (TileMaximizeTests catches it). A formatting toolbar the tile lays out
      // itself is the way in, not one AppKit inserts behind the layout's back.
    }

    applyColors()
    restoreFirstResponderIfNeeded()
  }

  /// Restores a note into the text view: its formatting when it has any, its
  /// plain body when it does not. The plain body stays authoritative — a note
  /// whose RTF fails to decode is still a readable note, never an empty one.
  private func load(_ node: CanvasNode, into textView: NoteTextView) {
    guard
      let data = node.richContent,
      let restored = NSAttributedString(rtf: data, documentAttributes: nil),
      restored.string == node.content
    else {
      textView.string = node.content
      applyDefaultTextColor(to: textView)
      return
    }
    textView.textStorage?.setAttributedString(restored)
    applyDefaultTextColor(to: textView)
  }

  /// Paints the theme's colour onto every run that never chose one of its own.
  ///
  /// Which runs those are is remembered as `themeTextColor` rather than
  /// inferred: once the colour is in the text storage it is indistinguishable
  /// from a colour the user picked, so the previous theme colour is what
  /// identifies them when the appearance changes.
  private func applyDefaultTextColor(to textView: NoteTextView) {
    guard let storage = textView.textStorage else { return }
    let colour = theme.colors.text
    let whole = NSRange(location: 0, length: storage.length)
    storage.beginEditing()
    storage.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
      let existing = value as? NSColor
      guard existing == nil || existing == themeTextColor else { return }
      storage.addAttribute(.foregroundColor, value: colour, range: range)
    }
    storage.endEditing()
    themeTextColor = colour
    textView.typingAttributes[.foregroundColor] = colour
  }

  /// The note's formatting, with the theme's own colour left out.
  ///
  /// Storing it would bake this appearance into the note: text typed in the
  /// dark theme would stay pale in the light one. A colour the user actually
  /// chose is theirs and is kept.
  private func richContent(of textView: NoteTextView) -> Data? {
    guard let storage = textView.textStorage, storage.length > 0 else { return nil }
    let copy = NSMutableAttributedString(attributedString: storage)
    let whole = NSRange(location: 0, length: copy.length)
    if let themeTextColor {
      copy.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
        guard let colour = value as? NSColor, colour == themeTextColor else { return }
        copy.removeAttribute(.foregroundColor, range: range)
      }
    }
    return copy.rtf(from: whole, documentAttributes: [:])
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
    // Formatting is kept in `richContent` as RTF, beside the plain body rather
    // than instead of it — so the stored text stays legible to the data layer
    // and a note still names itself from its first line.
    text.isRichText = true
    text.importsGraphics = false
    // Explicit, not the default: whether AppKit offers the Font submenu in the
    // context menu rides on this, and its default has proven unstable across
    // processes for plain-text views. The system panels stay available even
    // though storage is plain.
    text.usesFontPanel = true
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
      guard let self, let textView = self.textView else { return }
      self.onContentChange?(self.nodeID, string, self.richContent(of: textView))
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
    if let textView { applyDefaultTextColor(to: textView) }
    textView?.insertionPointColor = theme.colors.accent
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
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
