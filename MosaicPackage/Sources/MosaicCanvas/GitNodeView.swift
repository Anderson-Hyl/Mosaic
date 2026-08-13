import AppKit
import MosaicComponents
import MosaicCore

/// Git inspect tile: branch, dirty files, recent commits for a checkout.
///
/// Read-only. Resolves the repo from a pinned path in content, else the
/// workspace/room directory (same inheritance rule as Files / Terminal).
@MainActor
final class GitNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var workingDirectory: ((CanvasNodeID) -> String?)?
  var defaultDirectory: String?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private var configuration = GitTileConfiguration()
  private var snapshot: GitSnapshot?
  private var lastProbePath = ""

  private let titleLabel = NSTextField(labelWithString: "")
  private let shortcutBadge = NSTextField(labelWithString: "")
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
    hoverTint: NSColor.systemRed
  )
  private let refreshButton = TileTitleBarButton(
    systemImage: "arrow.clockwise",
    accessibilityLabel: "Refresh"
  )

  private let branchLabel = NSTextField(labelWithString: "")
  private let pathLabel = NSTextField(labelWithString: "")
  private let summaryLabel = NSTextField(labelWithString: "")
  private let bodyScroll = NSScrollView()
  private let bodyText = NSTextView()
  private let previewLabel = NSTextField(wrappingLabelWithString: "")

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let titleBarButtonSize: CGFloat = 18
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

    shortcutBadge.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    shortcutBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
    addSubview(shortcutBadge)

    for button in [refreshButton, settingsButton, maximizeButton, closeButton] {
      button.translatesAutoresizingMaskIntoConstraints = false
      addSubview(button)
    }
    refreshButton.onActivate = { [weak self] in self?.reload(force: true) }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    branchLabel.font = .systemFont(ofSize: 12, weight: .semibold)
    branchLabel.lineBreakMode = .byTruncatingTail
    branchLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(branchLabel)

    pathLabel.font = .systemFont(ofSize: 10, weight: .regular)
    pathLabel.lineBreakMode = .byTruncatingMiddle
    pathLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(pathLabel)

    summaryLabel.font = .systemFont(ofSize: 11, weight: .medium)
    summaryLabel.lineBreakMode = .byTruncatingTail
    summaryLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(summaryLabel)

    previewLabel.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
    previewLabel.lineBreakMode = .byClipping
    previewLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(previewLabel)

    bodyText.isEditable = false
    bodyText.isSelectable = true
    bodyText.isRichText = false
    bodyText.drawsBackground = false
    bodyText.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    bodyText.textContainerInset = NSSize(width: 0, height: 2)

    bodyScroll.documentView = bodyText
    bodyScroll.hasVerticalScroller = true
    bodyScroll.autohidesScrollers = true
    bodyScroll.scrollerStyle = .overlay
    bodyScroll.drawsBackground = false
    bodyScroll.borderType = .noBorder
    bodyScroll.translatesAutoresizingMaskIntoConstraints = false
    addSubview(bodyScroll)

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: refreshButton.leadingAnchor,
        constant: -4
      ),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: refreshButton.leadingAnchor,
        constant: -4
      ),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      refreshButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -2),
      refreshButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      branchLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      branchLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      branchLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),

      pathLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      pathLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      pathLabel.topAnchor.constraint(equalTo: branchLabel.bottomAnchor, constant: 2),

      summaryLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      summaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      summaryLabel.topAnchor.constraint(equalTo: pathLabel.bottomAnchor, constant: 6),

      previewLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      previewLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      previewLabel.topAnchor.constraint(equalTo: summaryLabel.bottomAnchor, constant: 6),
      previewLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -padding),

      bodyScroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      bodyScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      bodyScroll.topAnchor.constraint(equalTo: summaryLabel.bottomAnchor, constant: 6),
      bodyScroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
    ])

    titleBarButtonSizeConstraints = [refreshButton, settingsButton, maximizeButton, closeButton]
      .flatMap { button in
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
    configuration = GitTileConfiguration.parse(content: node.content)

    titleLabel.stringValue = node.title.isEmpty ? "Git" : node.title
    if let digit = node.shortcutDigit {
      shortcutBadge.stringValue = "⌘\(digit)"
      shortcutBadge.isHidden = false
    } else {
      shortcutBadge.isHidden = true
    }

    let buttonSize = isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize
    for constraint in titleBarButtonSizeConstraints {
      constraint.constant = buttonSize
    }
    let hideChrome = tier == .thumbnail
    refreshButton.isHidden = hideChrome
    settingsButton.isHidden = hideChrome
    maximizeButton.isHidden = hideChrome
    closeButton.isHidden = hideChrome
    refreshButton.setProminent(isMaximized)
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    reload(force: false)

    switch tier {
    case .thumbnail:
      branchLabel.isHidden = false
      pathLabel.isHidden = true
      summaryLabel.isHidden = true
      previewLabel.isHidden = true
      bodyScroll.isHidden = true
    case .preview:
      branchLabel.isHidden = false
      pathLabel.isHidden = false
      summaryLabel.isHidden = false
      previewLabel.isHidden = false
      bodyScroll.isHidden = true
      previewLabel.stringValue = previewBody()
    case .live:
      branchLabel.isHidden = false
      pathLabel.isHidden = false
      summaryLabel.isHidden = false
      previewLabel.isHidden = true
      bodyScroll.isHidden = false
      bodyText.string = fullBody()
    }

    applyColors()
  }

  private func reload(force: Bool) {
    let base =
      TileDirectory.inherited(workspace: workingDirectory?(nodeID), room: defaultDirectory)
      ?? FileManager.default.homeDirectoryForCurrentUser.path
    let probe = configuration.resolvedProbePath(base: base)
    if !force, probe == lastProbePath, snapshot != nil { return }
    lastProbePath = probe
    snapshot = GitInspect.snapshot(probePath: probe)
    renderHeaders()
    if tier == .preview {
      previewLabel.stringValue = previewBody()
    } else if tier == .live {
      bodyText.string = fullBody()
    }
  }

  private func renderHeaders() {
    guard let snapshot else {
      branchLabel.stringValue = "Git"
      pathLabel.stringValue = lastProbePath
      summaryLabel.stringValue = ""
      return
    }
    if let error = snapshot.error {
      branchLabel.stringValue = error
      pathLabel.stringValue = snapshot.repositoryRoot.isEmpty ? lastProbePath : snapshot.repositoryRoot
      summaryLabel.stringValue = ""
      return
    }
    if snapshot.isDetached {
      branchLabel.stringValue = snapshot.branch.map { "detached @ \($0)" } ?? "detached HEAD"
    } else {
      var branch = snapshot.branch ?? "—"
      if let upstream = snapshot.upstream, !upstream.isEmpty {
        branch += " → \(upstream)"
      }
      branchLabel.stringValue = branch
    }
    pathLabel.stringValue = snapshot.repositoryRoot
    summaryLabel.stringValue = snapshot.headline
  }

  private func previewBody() -> String {
    guard let snapshot else { return "" }
    if let error = snapshot.error { return error }
    var lines: [String] = []
    if snapshot.statusLines.isEmpty {
      lines.append("clean working tree")
    } else {
      lines.append(contentsOf: snapshot.statusLines.prefix(12))
      if snapshot.statusLines.count > 12 {
        lines.append("… \(snapshot.statusLines.count - 12) more")
      }
    }
    return lines.joined(separator: "\n")
  }

  private func fullBody() -> String {
    guard let snapshot else { return "" }
    if let error = snapshot.error { return error }

    var sections: [String] = []

    if snapshot.statusLines.isEmpty {
      sections.append("## Status\n\nclean working tree")
    } else {
      var status = "## Status (\(snapshot.statusLines.count))\n\n"
      status += snapshot.statusLines.joined(separator: "\n")
      if snapshot.statusLines.count >= GitInspect.maxStatusLines {
        status += "\n… truncated"
      }
      sections.append(status)
    }

    if !snapshot.recentCommits.isEmpty {
      var log = "## Recent\n\n"
      log += snapshot.recentCommits.joined(separator: "\n")
      sections.append(log)
    }

    return sections.joined(separator: "\n\n")
  }

  private func applyColors() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.background.cgColor
      titleLabel.textColor = theme.colors.text
      shortcutBadge.textColor = theme.colors.grayText
      pathLabel.textColor = theme.colors.tertiaryText
      previewLabel.textColor = theme.colors.grayText
      bodyText.textColor = theme.colors.text

      if let snapshot, snapshot.error != nil {
        branchLabel.textColor = theme.colors.danger
        summaryLabel.textColor = theme.colors.danger
      } else if let snapshot, !snapshot.isClean {
        branchLabel.textColor = theme.colors.text
        summaryLabel.textColor = theme.colors.accent
      } else {
        branchLabel.textColor = theme.colors.text
        summaryLabel.textColor = theme.colors.grayText
      }

      switch tier {
      case .thumbnail:
        layer?.borderColor = (isSelected ? theme.colors.accent : theme.colors.subtleBorder).cgColor
        layer?.borderWidth = isSelected ? 2 : 1
      case .preview:
        layer?.borderColor = (isSelected ? theme.colors.accent : theme.colors.border).cgColor
        layer?.borderWidth = isSelected ? 2 : 1
      case .live:
        layer?.borderColor = theme.colors.accent.cgColor
        layer?.borderWidth = 2
      }
    }
  }
}
