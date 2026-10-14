import AppKit
import MosaicComponents
import MosaicCore

@MainActor
final class LoopNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var onSelectRevision: ((UUID, Int) -> Void)?
  var onToggleCollapsed: ((UUID) -> Void)?
  var onSelectAttempt: ((UUID, Int) -> Void)?
  var onRetry: ((UUID, String) -> Void)?
  var onAbandon: ((UUID, String) -> Void)?
  var onRestore: ((UUID) -> Void)?
  var liveSnapshot: ((String) -> LoopSnapshot?)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var task: LoopTask?
  private var binding: LoopTileBinding?
  private var role: LoopTileBinding.Role = .doc
  private var refreshTask: Task<Void, Never>?

  private let titleLabel = NSTextField(labelWithString: "")
  private let profileChrome = TileProfileChrome()
  private let shortcutBadge = NSTextField(labelWithString: "")
  private let settingsButton = TileTitleBarButton(
    systemImage: "gearshape", accessibilityLabel: "Tile Settings"
  )
  private let maximizeButton = TileTitleBarButton(
    systemImage: "arrow.up.left.and.arrow.down.right", accessibilityLabel: "Maximize"
  )
  private let closeButton = TileTitleBarButton(
    systemImage: "xmark", accessibilityLabel: "Close",
    hoverTint: MosaicTheme.standard.colors.danger
  )
  private let revisions = NSSegmentedControl()
  private let attemptsControl = NSSegmentedControl()
  private let foldButton = NSButton(title: "Fold", target: nil, action: nil)
  private let promptField = NSTextField()
  private let actionButton = NSButton(title: "重做这一步", target: nil, action: nil)
  private let body = NSTextView()
  private let scroll = NSScrollView()
  private var promptBarHeight: NSLayoutConstraint?

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    nodeID = node.id
    self.tier = tier
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusMedium
    titleLabel.font = theme.fontHeadline
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)
    shortcutBadge.font = theme.fontMonoCaptionMedium
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    addSubview(shortcutBadge)
    for button in [settingsButton, maximizeButton, closeButton] {
      button.translatesAutoresizingMaskIntoConstraints = false
      addSubview(button)
    }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }
    revisions.segmentCount = 2
    revisions.setLabel("v1", forSegment: 0)
    revisions.setLabel("v2", forSegment: 1)
    revisions.trackingMode = .selectOne
    revisions.target = self
    revisions.action = #selector(revisionChanged)
    revisions.translatesAutoresizingMaskIntoConstraints = false
    addSubview(revisions)
    attemptsControl.trackingMode = .selectOne
    attemptsControl.target = self
    attemptsControl.action = #selector(attemptChanged)
    attemptsControl.translatesAutoresizingMaskIntoConstraints = false
    addSubview(attemptsControl)
    foldButton.target = self
    foldButton.action = #selector(foldChanged)
    foldButton.bezelStyle = .rounded
    foldButton.font = theme.fontCaption
    foldButton.setAccessibilityLabel("Fold")
    foldButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(foldButton)
    promptField.placeholderString = "这一步哪里不对"
    promptField.font = theme.fontCaption
    promptField.translatesAutoresizingMaskIntoConstraints = false
    addSubview(promptField)
    actionButton.target = self
    actionButton.action = #selector(promptSubmitted)
    actionButton.bezelStyle = .rounded
    actionButton.font = theme.fontCaption
    actionButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(actionButton)
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.translatesAutoresizingMaskIntoConstraints = false
    body.isEditable = false
    body.isSelectable = true
    body.drawsBackground = false
    body.textContainerInset = NSSize(width: 2, height: 4)
    body.isVerticallyResizable = true
    body.isHorizontallyResizable = false
    body.textContainer?.widthTracksTextView = true
    scroll.documentView = body
    addSubview(scroll)
    let bar = TileChrome.titleBarHeight(theme: theme)
    NSLayoutConstraint.activate([
      profileChrome.titleLeadingConstraint(title: titleLabel, in: self, padding: TileChrome.padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: TileChrome.padding),
      titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: shortcutBadge.leadingAnchor, constant: -8),
      shortcutBadge.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.buttonTrailing),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -TileChrome.buttonSpacing),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -TileChrome.buttonSpacing),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      shortcutBadge.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -6),
      revisions.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      revisions.topAnchor.constraint(equalTo: topAnchor, constant: bar),
      attemptsControl.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      attemptsControl.topAnchor.constraint(equalTo: topAnchor, constant: bar),
      foldButton.leadingAnchor.constraint(equalTo: revisions.trailingAnchor, constant: 8),
      foldButton.centerYAnchor.constraint(equalTo: revisions.centerYAnchor),
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      scroll.topAnchor.constraint(equalTo: revisions.bottomAnchor, constant: 8),
      promptField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      promptField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
      promptField.trailingAnchor.constraint(equalTo: actionButton.leadingAnchor, constant: -8),
      actionButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      actionButton.centerYAnchor.constraint(equalTo: promptField.centerYAnchor),
      actionButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 88),
      scroll.bottomAnchor.constraint(equalTo: promptField.topAnchor, constant: -8),
    ])
    let promptHeight = promptField.heightAnchor.constraint(equalToConstant: 24)
    promptBarHeight = promptHeight
    promptHeight.isActive = true
    apply(node: node, tier: tier, theme: theme, task: nil, isSelected: false, isMaximized: false)
  }

  override var isFlipped: Bool { true }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func apply(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    task: LoopTask?,
    isSelected: Bool,
    isMaximized: Bool
  ) {
    nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.task = task
    binding = LoopTileBinding.parse(content: node.content)
    role = binding?.role ?? roleFor(node.kind)
    titleLabel.stringValue = node.profileTitle
    titleLabel.textColor = theme.colors.text
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""
    shortcutBadge.textColor = theme.colors.tertiaryText
    layer?.backgroundColor = theme.colors.background.cgColor
    layer?.borderWidth = isSelected ? 1 : 0
    layer?.borderColor = theme.colors.accent.cgColor
    let showsBody = tier != .thumbnail
    scroll.isHidden = !showsBody
    let showsPlan = showsBody && role == .doc && (task?.revisions.count ?? 0) > 1
    revisions.isHidden = !showsPlan
    foldButton.isHidden = !showsPlan
    if let task, showsPlan {
      revisions.selectedSegment = task.selectedRevision
      foldButton.title = (binding?.collapsed == true) ? "Unfold" : "Fold"
      foldButton.setAccessibilityLabel(foldButton.title)
    }
    let showAttempts = showsBody && role != .doc && (task?.attempts.count ?? 0) > 1
    attemptsControl.isHidden = !showAttempts
    if let task, showAttempts {
      attemptsControl.segmentCount = task.attempts.count
      for index in task.attempts.indices {
        attemptsControl.setLabel("\(index + 1)", forSegment: index)
      }
      attemptsControl.selectedSegment = task.selectedAttempt
    }
    let showPrompt = showsBody && (role == .doc || role == .code)
    promptField.isHidden = !showPrompt
    actionButton.isHidden = !showPrompt
    promptBarHeight?.constant = showPrompt ? 24 : 0
    if role == .doc {
      promptField.placeholderString = "方案哪里不对"
      actionButton.title = task?.abandoned == true ? "恢复方案" : "放弃方案"
      actionButton.setAccessibilityLabel(actionButton.title)
      promptField.isEnabled = task?.abandoned != true
    } else if role == .code {
      promptField.placeholderString = "这一步哪里不对"
      actionButton.title = "重做这一步"
      actionButton.setAccessibilityLabel("重做这一步")
      promptField.isEnabled = task?.abandoned != true
      actionButton.isEnabled = task?.abandoned != true
    }
    maximizeButton.systemImage = isMaximized
      ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
    profileChrome.apply(node: node, title: titleLabel, theme: theme)
    paint()
    scheduleLiveRead()
  }

  private func roleFor(_ kind: CanvasNodeKind) -> LoopTileBinding.Role {
    switch kind {
    case .loopCode: .code
    case .loopVerification: .verification
    default: .doc
    }
  }

  private func paint() {
    guard let task else {
      body.string = "这份产出的记录不在了。"
      return
    }
    let blocks: [LoopBlock]
    switch role {
    case .doc: blocks = LoopPresentation.doc(task)
    case .code: blocks = LoopPresentation.code(task)
    case .verification:
      blocks = LoopPresentation.verification(task, live: nil)
    }
    body.textStorage?.setAttributedString(attributed(blocks))
  }

  private func attributed(_ blocks: [LoopBlock]) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for block in blocks {
      let font: NSFont
      let color: NSColor
      switch block.tone {
      case .title:
        font = theme.fontCaptionSemibold
        color = theme.colors.text
      case .body:
        font = theme.fontRegular
        color = theme.colors.text
      case .path:
        font = theme.fontMonoCaption
        color = theme.colors.grayText
      case .addition:
        font = theme.fontMonoCaption
        color = theme.colors.success
      case .deletion:
        font = theme.fontMonoCaption
        color = theme.colors.danger
      case .meta:
        font = theme.fontMonoCaption
        color = theme.colors.tertiaryText
      case .historical:
        font = theme.fontCaptionSemibold
        color = theme.colors.text
      case .current:
        font = theme.fontCaptionSemibold
        color = theme.colors.accent
      }
      result.append(NSAttributedString(string: block.text + "\n", attributes: [
        .font: font,
        .foregroundColor: color,
      ]))
    }
    return result
  }

  private func scheduleLiveRead() {
    refreshTask?.cancel()
    guard role == .verification, let directory = task?.directory else { return }
    let recorded = task?.snapshot
    let verdict = task?.checks.first { $0.name == "采集" }?.verdict ?? "未采集"
    refreshTask = Task { [weak self] in
      let live = await Task.detached(priority: .utility) {
        LoopGit.liveSnapshot(directory: directory)
      }.value
      guard !Task.isCancelled, let self, let recorded, let task = self.task else { return }
      let currency = LoopCurrency.judge(recorded: recorded, live: live, verdict: verdict)
      var blocks = LoopPresentation.verification(task, live: live)
      if let index = blocks.lastIndex(where: { $0.tone == .current }) {
        blocks[index] = LoopBlock(.current, currency.currentLine)
      }
      if let index = blocks.lastIndex(where: { $0.tone == .historical }) {
        blocks[index] = LoopBlock(.historical, currency.historical)
      }
      self.body.textStorage?.setAttributedString(self.attributed(blocks))
    }
  }

  @objc private func revisionChanged() {
    guard let task, role == .doc else { return }
    onSelectRevision?(task.id, revisions.selectedSegment)
  }

  @objc private func attemptChanged() {
    guard let task else { return }
    onSelectAttempt?(task.id, attemptsControl.selectedSegment)
  }

  @objc private func foldChanged() {
    guard let task, role == .doc else { return }
    onToggleCollapsed?(task.id)
  }

  @objc private func promptSubmitted() {
    guard let task else { return }
    if role == .doc {
      if task.abandoned {
        onRestore?(task.id)
      } else {
        onAbandon?(task.id, promptField.stringValue)
      }
    } else if role == .code {
      onRetry?(task.id, promptField.stringValue)
    }
    if role != .doc || task.abandoned == false {
      promptField.stringValue = ""
    }
  }
}
