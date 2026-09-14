import AppKit
import MosaicComponents
import MosaicCore

/// Code tile: a window onto a file that stays on disk.
///
/// Read-only on purpose. The tile references a path rather than owning a copy,
/// so letting it be edited here would fork the file silently — writing back is
/// a separate decision, not a side effect of dropping something in.
@MainActor
final class CodeNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var onCopied: (() -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private var path = ""
  private var text: String?

  private let titleLabel = NSTextField(labelWithString: "")
  private let profileChrome = TileProfileChrome()
  private let shortcutBadge = TileChrome.makeShortcutBadge(theme: .standard)
  private let previewLabel = NSTextField(wrappingLabelWithString: "")
  private let emptyState = TileEmptyState()
  private var scrollView: NSScrollView?
  private var textView: NSTextView?
  private let copyButton = TileTitleBarButton(
    systemImage: "doc.on.doc",
    accessibilityLabel: "Copy File Contents"
  )
  private let settingsButton = TileTitleBarButton(
    systemImage: "gearshape",
    accessibilityLabel: "Tile Settings"
  )
  private let maximizeButton = TileTitleBarButton(
    systemImage: "arrow.up.left.and.arrow.down.right",
    accessibilityLabel: "Maximize"
  )
  private let closeButton = TileTitleBarButton(
    systemImage: "xmark",
    accessibilityLabel: "Close",
    hoverTint: MosaicTheme.standard.colors.danger
  )

  private let padding = TileChrome.padding
  private let titleToBody = TileChrome.titleToBody
  /// Lines the static preview draws. Enough to recognise a file, few enough
  /// that an unfocused tile costs almost nothing.
  private let previewLineLimit = 40

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingMiddle
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    previewLabel.font = theme.fontMono
    previewLabel.lineBreakMode = .byClipping
    previewLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(previewLabel)

    emptyState.translatesAutoresizingMaskIntoConstraints = false
    addSubview(emptyState)
    addSubview(shortcutBadge)

    copyButton.translatesAutoresizingMaskIntoConstraints = false
    settingsButton.translatesAutoresizingMaskIntoConstraints = false
    maximizeButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(copyButton)
    addSubview(settingsButton)
    addSubview(maximizeButton)
    addSubview(closeButton)
    copyButton.onActivate = { [weak self] in self?.copyContents() }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    NSLayoutConstraint.activate([
      profileChrome.titleLeadingConstraint(title: titleLabel, in: self, padding: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: copyButton.leadingAnchor,
        constant: -TileChrome.titleToButtons
      ),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: copyButton.leadingAnchor,
        constant: -TileChrome.titleToButtons
      ),

      previewLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      previewLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      previewLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      previewLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -padding),

      emptyState.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      emptyState.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      emptyState.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      emptyState.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.buttonTrailing),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      maximizeButton.trailingAnchor.constraint(
        equalTo: closeButton.leadingAnchor,
        constant: -TileChrome.buttonSpacing
      ),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      settingsButton.trailingAnchor.constraint(
        equalTo: maximizeButton.leadingAnchor,
        constant: -TileChrome.buttonSpacing
      ),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      copyButton.trailingAnchor.constraint(
        equalTo: settingsButton.leadingAnchor,
        constant: -TileChrome.buttonSpacing
      ),
      copyButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
    ])

    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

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
    profileChrome.apply(node: node, title: titleLabel, theme: theme, hidden: false)
    let chromeHidden = tier == .thumbnail
    TileChrome.applyShortcut(
      shortcutBadge,
      digit: node.shortcutDigit,
      hidden: chromeHidden,
      theme: theme
    )
    copyButton.isHidden = chromeHidden
    settingsButton.isHidden = chromeHidden
    maximizeButton.isHidden = chromeHidden
    closeButton.isHidden = chromeHidden
    copyButton.setProminent(isMaximized)
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    if path != node.content {
      path = node.content
      text = nil
    }

    switch tier {
    case .thumbnail:
      previewLabel.isHidden = true
      emptyState.isHidden = true
      teardownTextView()
    case .preview:
      teardownTextView()
      let missing = loadedText() == nil
      previewLabel.isHidden = missing
      emptyState.isHidden = !missing
      if missing {
        showMissingEmptyState()
      } else {
        previewLabel.stringValue = previewText()
      }
    case .live:
      previewLabel.isHidden = true
      let missing = loadedText() == nil
      emptyState.isHidden = !missing
      if missing {
        teardownTextView()
        showMissingEmptyState()
      } else {
        buildTextViewIfNeeded()
        textView?.string = loadedText() ?? ""
      }
    }

    applyColors()
  }

  private func loadedText() -> String? {
    if let text { return text }
    guard !path.isEmpty else { return nil }
    text = CanvasFileDrop.text(atPath: path)
    return text
  }

  private func missingText() -> String {
    path.isEmpty ? "No file" : "file not found · \(path)"
  }

  private func showMissingEmptyState() {
    emptyState.apply(
      symbol: "doc.text",
      message: missingText(),
      theme: theme,
      compact: TileChrome.isEmptyStateCompact(in: bounds)
    )
  }

  private func previewText() -> String {
    guard let text = loadedText() else { return missingText() }
    return text.split(separator: "\n", omittingEmptySubsequences: false)
      .prefix(previewLineLimit)
      .joined(separator: "\n")
  }

  private func buildTextViewIfNeeded() {
    guard scrollView == nil else { return }
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.translatesAutoresizingMaskIntoConstraints = false

    let view = NSTextView()
    view.isEditable = false
    view.isSelectable = true
    view.isRichText = false
    view.drawsBackground = false
    view.focusRingType = .none
    view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    view.textContainerInset = NSSize(width: 0, height: 2)
    scroll.documentView = view

    addSubview(scroll)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
    ])
    scrollView = scroll
    textView = view
  }

  private func teardownTextView() {
    scrollView?.removeFromSuperview()
    scrollView = nil
    textView = nil
  }

  /// The title bar belongs to the canvas so the tile stays draggable; below it,
  /// only a focused tile takes the pointer, which is what lets a single click
  /// activate one — and what makes scrolling work once it is active.
  /// Readable file body for the pasteboard — same text the tile shows.
  private func copyContents() {
    let text = loadedText() ?? textView?.string ?? ""
    guard !text.isEmpty else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    onCopied?()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if copyButton.frame.contains(local) || settingsButton.frame.contains(local)
      || maximizeButton.frame.contains(local) || closeButton.frame.contains(local)
    {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
    guard tier == .live else { return nil }
    return super.hitTest(point)
  }

  private var titleBarRect: NSRect {
    NSRect(x: 0, y: 0, width: bounds.width, height: titleLabel.frame.maxY + titleToBody)
  }

  private var resizeHandleRect: NSRect {
    NSRect(
      x: bounds.maxX - TileChrome.resizeHandle,
      y: bounds.maxY - TileChrome.resizeHandle,
      width: TileChrome.resizeHandle,
      height: TileChrome.resizeHandle
    )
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
    titleLabel.textColor = theme.colors.text
    shortcutBadge.textColor = theme.colors.tertiaryText
    previewLabel.textColor = theme.colors.grayText
    textView?.textColor = theme.colors.text
    emptyState.applyColors()
    copyButton.apply(tint: theme.colors.grayText)
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}
