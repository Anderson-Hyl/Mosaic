import AppKit
import MosaicComponents
import MosaicCore

@MainActor
final class TextNodeView: NSView {
  var onContentChange: ((CanvasNodeID, String) -> Void)?
  var onEndEditing: ((CanvasNodeID) -> Void)?
  var onRequestSettings: (() -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private var storedBody = ""
  private var paintedTheme: MosaicTheme?
  private var paintedTier: NodeRenderTier?
  private var paintedSelected: Bool?

  private let bodyLabel = NSTextField(wrappingLabelWithString: "")
  private let profileLabel = NSTextField(labelWithString: "")
  private let profileChrome = TileProfileChrome()
  private let settingsButton = TileTitleBarButton(systemImage: "gearshape", accessibilityLabel: "Tile Settings")
  private var bodyTop: NSLayoutConstraint?
  private var editorTop: NSLayoutConstraint?
  private var profileHeaderHeight: CGFloat = 0
  private var textView: NoteTextView?
  private var labelBottom: NSLayoutConstraint?

  private let padding = CGFloat(TextTileMetrics.horizontalPadding)
  private let verticalPadding = CGFloat(TextTileMetrics.verticalPadding)

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.masksToBounds = true

    bodyLabel.font = .systemFont(ofSize: TextTileMetrics.fontSize, weight: .medium)
    bodyLabel.lineBreakMode = .byWordWrapping
    bodyLabel.maximumNumberOfLines = 0
    bodyLabel.cell?.truncatesLastVisibleLine = false
    bodyLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(bodyLabel)
    profileLabel.translatesAutoresizingMaskIntoConstraints = false
    profileLabel.lineBreakMode = .byTruncatingTail
    profileLabel.font = theme.fontHeadline
    addSubview(profileLabel)
    settingsButton.translatesAutoresizingMaskIntoConstraints = false
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    addSubview(settingsButton)
    NSLayoutConstraint.activate([
      profileChrome.titleLeadingConstraint(title: profileLabel, in: self, padding: padding),
      profileLabel.topAnchor.constraint(equalTo: topAnchor, constant: verticalPadding),
      profileLabel.trailingAnchor.constraint(lessThanOrEqualTo: settingsButton.leadingAnchor, constant: -6),
      settingsButton.topAnchor.constraint(equalTo: topAnchor, constant: 4),
      settingsButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
    ])

    let bottom = bodyLabel.bottomAnchor.constraint(
      equalTo: bottomAnchor,
      constant: -verticalPadding
    )
    labelBottom = bottom
    let top = bodyLabel.topAnchor.constraint(equalTo: topAnchor, constant: verticalPadding)
    bodyTop = top
    NSLayoutConstraint.activate([
      bodyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      bodyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      top,
      bottom,
    ])

    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if !settingsButton.isHidden, settingsButton.frame.contains(local) { return settingsButton }
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
    guard tier == .live else { return nil }
    return super.hitTest(point)
  }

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
    storedBody = node.content
    profileHeaderHeight = node.effectiveProfile == nil ? 0 : TextTileMetrics.profileHeaderHeight
    bodyTop?.constant = verticalPadding + profileHeaderHeight
    editorTop?.constant = verticalPadding + profileHeaderHeight
    profileLabel.stringValue = node.effectiveProfile?.name ?? ""
    profileLabel.textColor = theme.colors.text
    profileLabel.isHidden = node.effectiveProfile == nil
    profileChrome.apply(node: node, title: profileLabel, theme: theme)
    settingsButton.isHidden = tier == .thumbnail || (!isSelected && tier != .live)
    settingsButton.apply(tint: theme.colors.grayText)

    switch tier {
    case .thumbnail, .preview:
      teardownTextView()
      bodyLabel.isHidden = false
      labelBottom?.isActive = true
      let display = node.content.trimmingCharacters(in: .whitespacesAndNewlines)
      TileChrome.applyBodyCopy(
        bodyLabel,
        string: display.isEmpty ? "Text" : display,
        color: display.isEmpty ? theme.colors.tertiaryText : theme.colors.text,
        lineHeightMultiple: TileChrome.textBodyLineHeightMultiple
      )
    case .live:
      bodyLabel.isHidden = true
      labelBottom?.isActive = false
      makeTextViewIfNeeded()
      if let textView, textView.string != node.content, !textView.isUserEditing {
        textView.string = node.content
        if let style = textView.defaultParagraphStyle, let storage = textView.textStorage {
          let range = NSRange(location: 0, length: storage.length)
          if range.length > 0 {
            storage.addAttribute(.paragraphStyle, value: style, range: range)
          }
        }
      }
    }

    applyColorsIfNeeded()
    restoreFirstResponderIfNeeded()
  }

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
    let text = NoteTextView(frame: .zero)
    text.isEditable = true
    text.isSelectable = true
    text.isRichText = false
    text.usesFontPanel = false
    text.allowsUndo = true
    text.drawsBackground = false
    text.focusRingType = .none
    text.isVerticallyResizable = true
    text.isHorizontallyResizable = false
    text.isContinuousSpellCheckingEnabled = false
    text.isAutomaticSpellingCorrectionEnabled = false
    text.isAutomaticQuoteSubstitutionEnabled = false
    text.isAutomaticDashSubstitutionEnabled = false
    text.isAutomaticTextReplacementEnabled = false
    text.textContainerInset = NSSize(width: 0, height: 0)
    text.textContainer?.widthTracksTextView = true
    text.textContainer?.lineFragmentPadding = 0
    let font = NSFont.systemFont(ofSize: TextTileMetrics.fontSize, weight: .medium)
    text.font = font
    text.defaultParagraphStyle = TileChrome.bodyParagraphStyle(
      lineHeightMultiple: TileChrome.textBodyLineHeightMultiple
    )
    var typing = text.typingAttributes
    typing[.font] = font
    typing[.paragraphStyle] = text.defaultParagraphStyle
    text.typingAttributes = typing
    text.translatesAutoresizingMaskIntoConstraints = false
    text.onTextChange = { [weak self] string in
      guard let self else { return }
      self.onContentChange?(self.nodeID, string)
    }
    text.onEndEditing = { [weak self] in
      guard let self else { return }
      self.onEndEditing?(self.nodeID)
    }
    addSubview(text)
    let top = text.topAnchor.constraint(equalTo: topAnchor, constant: verticalPadding + profileHeaderHeight)
    editorTop = top
    NSLayoutConstraint.activate([
      text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      top,
      text.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -verticalPadding),
    ])
    textView = text
  }

  private func teardownTextView() {
    textView?.removeFromSuperview()
    textView = nil
  }

  private func applyColorsIfNeeded() {
    guard paintedTheme != theme || paintedTier != tier || paintedSelected != isSelected else {
      return
    }
    paintedTheme = theme
    paintedTier = tier
    paintedSelected = isSelected
    applyColors()
  }

  private func applyColors() {
    withEffectiveAppearance {
      TileSelectionChrome.apply(
        to: layer,
        theme: theme,
        tier: tier,
        isSelected: isSelected
      )
    }
    let empty = storedBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    bodyLabel.textColor = empty ? theme.colors.tertiaryText : theme.colors.text
    if let textView {
      textView.textColor = theme.colors.text
      textView.insertionPointColor = theme.colors.accent
      if let style = textView.defaultParagraphStyle, let storage = textView.textStorage {
        let range = NSRange(location: 0, length: storage.length)
        if range.length > 0 {
          storage.addAttribute(.paragraphStyle, value: style, range: range)
        }
      }
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}
