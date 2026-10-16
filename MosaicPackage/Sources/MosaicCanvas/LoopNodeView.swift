import AppKit
import MosaicComponents
import MosaicCore

@MainActor
enum LoopDocChrome {
  static let stripHeight: CGFloat = 28
  static let stripGap: CGFloat = 8

  static func rowsOrigin(theme: MosaicTheme) -> Double {
    Double(TileChrome.titleBarHeight(theme: theme) + stripHeight + stripGap)
  }
}

private final class LoopStepListView: NSView {
  override var isFlipped: Bool { true }
}

@MainActor
final class LoopNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var onSelectRevision: ((UUID, Int) -> Void)?
  var onToggleCollapsed: ((UUID) -> Void)?
  var onTogglePinned: ((UUID) -> Void)?
  var onSelectReading: ((UUID, UUID) -> Void)?
  var onOpenNextStep: ((UUID) -> Void)?
  var onSelectAttempt: ((UUID, Int) -> Void)?
  var onRetry: ((LoopDecisionContext, String) -> Void)?
  var onAbandon: ((UUID, String) -> Void)?
  var onAdvance: ((LoopDecisionContext) -> Void)?
  var onLimitedAccept: ((LoopDecisionContext) -> Void)?
  var onAccept: ((LoopDecisionContext) -> Void)?
  var onReuseRecord: ((LoopDecisionContext) -> Void)?
  var onObserve: ((LoopDecisionContext, String) -> Void)?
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
  private let pinButton = NSButton(title: "钉住", target: nil, action: nil)
  private let promptField = NSTextField()
  private let actionButton = NSButton(title: "重做这一步", target: nil, action: nil)
  private let decisionButton = NSButton(title: "带限制接受", target: nil, action: nil)
  private var decisionButtonWidth: NSLayoutConstraint?
  private var decisionGap: NSLayoutConstraint?
  private let body = NSTextView()
  private let scroll = NSScrollView()
  private let stepsHost = LoopStepListView()
  private var stepLabels: [NSTextField] = []
  private var stepMarks: [LoopStepLayout.Mark] = []
  private var stepsHeight: NSLayoutConstraint?
  private var stepsGap: NSLayoutConstraint?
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
    stepsHost.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stepsHost)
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
    pinButton.target = self
    pinButton.action = #selector(pinChanged)
    pinButton.bezelStyle = .rounded
    pinButton.font = theme.fontCaption
    pinButton.setAccessibilityLabel("钉住")
    pinButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(pinButton)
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
    decisionButton.target = self
    decisionButton.action = #selector(decisionSubmitted)
    decisionButton.bezelStyle = .rounded
    decisionButton.font = theme.fontCaption
    decisionButton.translatesAutoresizingMaskIntoConstraints = false
    decisionButton.isHidden = true
    addSubview(decisionButton)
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
      revisions.heightAnchor.constraint(equalToConstant: LoopDocChrome.stripHeight),
      attemptsControl.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      attemptsControl.topAnchor.constraint(equalTo: topAnchor, constant: bar),
      foldButton.leadingAnchor.constraint(equalTo: revisions.trailingAnchor, constant: 8),
      foldButton.centerYAnchor.constraint(equalTo: revisions.centerYAnchor),
      pinButton.leadingAnchor.constraint(equalTo: foldButton.trailingAnchor, constant: 8),
      pinButton.centerYAnchor.constraint(equalTo: foldButton.centerYAnchor),
      stepsHost.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      stepsHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      scroll.topAnchor.constraint(equalTo: stepsHost.bottomAnchor, constant: LoopDocChrome.stripGap),
      promptField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      promptField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
      promptField.trailingAnchor.constraint(equalTo: actionButton.leadingAnchor, constant: -8),
      actionButton.centerYAnchor.constraint(equalTo: promptField.centerYAnchor),
      actionButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 88),
      decisionButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      decisionButton.centerYAnchor.constraint(equalTo: promptField.centerYAnchor),
      scroll.bottomAnchor.constraint(equalTo: promptField.topAnchor, constant: -8),
    ])
    let promptHeight = promptField.heightAnchor.constraint(equalToConstant: 24)
    promptBarHeight = promptHeight
    promptHeight.isActive = true
    let stepsTop = stepsHost.topAnchor.constraint(equalTo: revisions.bottomAnchor)
    stepsGap = stepsTop
    stepsTop.isActive = true
    let steps = stepsHost.heightAnchor.constraint(equalToConstant: 0)
    stepsHeight = steps
    steps.isActive = true
    let gap = actionButton.trailingAnchor.constraint(equalTo: decisionButton.leadingAnchor)
    decisionGap = gap
    gap.isActive = true
    let decisionWidth = decisionButton.widthAnchor.constraint(equalToConstant: 0)
    decisionButtonWidth = decisionWidth
    decisionWidth.isActive = true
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
    foldButton.isHidden = !showsBody || role != .doc
    pinButton.isHidden = !showsBody || role != .doc
    if role == .doc {
      foldButton.title = (binding?.collapsed == true) ? "Unfold" : "Fold"
      foldButton.setAccessibilityLabel(foldButton.title)
      pinButton.title = (binding?.pinned == true) ? "已钉住" : "钉住"
      pinButton.setAccessibilityLabel(pinButton.title)
    }
    if let task, showsPlan {
      revisions.segmentCount = task.revisions.count
      for index in task.revisions.indices { revisions.setLabel("v\(index + 1)", forSegment: index) }
      revisions.selectedSegment = task.selectedRevision
    }
    let projection = task.flatMap { LoopStepProjection.current($0) }
    let reading = task.flatMap { LoopStepProjection.reading($0) }
    let observing = showsBody && role == .verification && reading?.decision != nil
    let showAttempts = showsBody && role != .doc && (task?.attempts.count ?? 0) > 1
    attemptsControl.isHidden = !showAttempts
    if let task, showAttempts {
      attemptsControl.segmentCount = task.attempts.count
      for index in task.attempts.indices {
        attemptsControl.setLabel("\(index + 1)", forSegment: index)
      }
      attemptsControl.selectedSegment = task.selectedAttempt
    }
    let showPrompt = showsBody && (role == .doc || role == .code || observing)
    let rechecking = reading?.judgment == LoopStepProjection.recheck
    let deciding = showsBody && (role == .code || role == .verification) && (reading?.decision != nil || rechecking)
    promptField.isHidden = !showPrompt
    actionButton.isHidden = !showPrompt
    promptBarHeight?.constant = showPrompt ? 24 : 0
    decisionButton.isHidden = !deciding
    decisionButtonWidth?.constant = deciding ? 112 : 0
    decisionGap?.constant = deciding ? -8 : 0
    if deciding {
      if rechecking {
        decisionButton.title = "沿用记录"
      } else if case .accept = reading?.decision {
        decisionButton.title = "接受"
      } else {
        decisionButton.title = "带限制接受"
      }
      decisionButton.setAccessibilityLabel(decisionButton.title)
    }
    if role == .doc, let task, task.phase != .legacy {
      promptField.isHidden = true
      if task.phase == .paused, projection?.judgment == LoopStepProjection.recheck {
        actionButton.title = "沿用记录"
      } else if task.phase == .paused {
        actionButton.title = "保持暂停"
      } else if let projection, case .limitedAccept = projection.decision {
        actionButton.title = "带限制接受"
      } else if let projection, case .accept = projection.decision {
        actionButton.title = "接受"
      } else if task.canOpenNextStep {
        actionButton.title = "开始下一步"
      } else {
        actionButton.title = task.phase == .awaitingReview ? "结束本轮" : "开始这一步"
      }
      actionButton.isEnabled = (task.phase == .paused && projection?.judgment == LoopStepProjection.recheck)
        || (task.canOpenNextStep && task.selectedRevision == task.activeRevision)
        || (task.phase != .paused
          && (task.phase == .planReady || task.phase == .awaitingReview)
          && task.selectedRevision == task.activeRevision)
      actionButton.isHidden = !showsBody || task.phase == .completed
      actionButton.setAccessibilityLabel(actionButton.title)
    } else if observing {
      promptField.placeholderString = "记下这一次观察"
      actionButton.title = "记录人工观察"
      actionButton.setAccessibilityLabel("记录人工观察")
      promptField.isEnabled = true
      actionButton.isEnabled = true
    } else if role == .doc {
      promptField.placeholderString = "方案哪里不对"
      actionButton.title = task?.abandoned == true ? "恢复方案" : "放弃方案"
      actionButton.setAccessibilityLabel(actionButton.title)
      promptField.isEnabled = task?.abandoned != true
    } else if role == .code {
      promptField.placeholderString = "这一步哪里不对"
      actionButton.title = "重做这一步"
      actionButton.setAccessibilityLabel("重做这一步")
      promptField.isEnabled = task?.abandoned != true
      actionButton.isEnabled = task?.phase == .awaitingReview && task?.selectedAttempt == (task?.attempts.count ?? 0) - 1
    }
    maximizeButton.systemImage = isMaximized
      ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
    if task?.keptStep(forTile: nodeID.rawValue) != nil {
      promptField.isHidden = true
      actionButton.isHidden = true
      decisionButton.isHidden = true
      attemptsControl.isHidden = true
      promptBarHeight?.constant = 0
    }
    profileChrome.apply(node: node, title: titleLabel, theme: theme)
    paint()
    syncSteps()
    scheduleLiveRead()
  }

  private func currentDisplay() -> LoopDisplay {
    LoopDisplay(
      pinned: binding?.pinned == true,
      folded: binding?.collapsed == true,
      readingStepID: binding?.readingStepID
    )
  }

  @objc private func stepClicked(_ gesture: NSClickGestureRecognizer) {
    guard let label = gesture.view as? NSTextField,
      stepMarks.indices.contains(label.tag),
      let row = stepMarks[label.tag].row,
      let task
    else { return }
    onSelectReading?(task.id, row.id)
  }

  func outputPort(for stepID: UUID) -> CGPoint? {
    guard let index = stepMarks.firstIndex(where: { $0.row?.id == stepID && $0.row?.hasOutput == true })
    else { return nil }
    return CGPoint(
      x: bounds.width,
      y: LoopDocChrome.rowsOrigin(theme: theme) + (CGFloat(index) + 0.5) * CGFloat(LoopStepLayout.rowHeight)
    )
  }

  private func syncSteps() {
    let display = currentDisplay()
    let rows = role == .doc && tier != .thumbnail ? task.map { LoopStepProjection.rows($0, display: display) } ?? [] : []
    let marks = LoopStepLayout.marks(for: rows)
    stepMarks = marks
    stepLabels.forEach { $0.removeFromSuperview() }
    stepLabels = marks.enumerated().map { index, mark in
      let readingThis = mark.row?.id == display.readingStepID && mark.row?.hasOutput != true
      let text = readingThis ? "\(mark.text) · 正在阅读" : mark.text
      let label = NSTextField(labelWithString: text)
      let ownsWire = mark.row?.hasOutput == true
      label.font = ownsWire ? theme.fontCaptionSemibold : theme.fontCaption
      label.textColor = mark.row == nil ? theme.colors.tertiaryText : theme.colors.text
      label.lineBreakMode = .byTruncatingTail
      label.drawsBackground = false
      label.isEditable = false
      label.isSelectable = false
      label.isBezeled = false
      label.tag = index
      label.translatesAutoresizingMaskIntoConstraints = true
      if mark.row != nil {
        let click = NSClickGestureRecognizer(target: self, action: #selector(stepClicked(_:)))
        label.addGestureRecognizer(click)
      }
      stepsHost.addSubview(label)
      return label
    }
    let showsNote = rows.contains { $0.placed && !$0.hasOutput }
    if showsNote {
      let note = NSTextField(labelWithString: "未开始的步骤没有产出。")
      note.font = theme.fontMonoCaption
      note.textColor = theme.colors.tertiaryText
      note.lineBreakMode = .byTruncatingTail
      note.drawsBackground = false
      note.isEditable = false
      note.isSelectable = false
      note.isBezeled = false
      note.tag = marks.count
      note.translatesAutoresizingMaskIntoConstraints = true
      stepsHost.addSubview(note)
      stepLabels.append(note)
    }
    let rowHeight = CGFloat(LoopStepLayout.rowHeight)
    let noteHeight: CGFloat = showsNote ? 18 : 0
    stepsGap?.constant = marks.isEmpty ? 0 : LoopDocChrome.stripGap
    stepsHeight?.constant = marks.isEmpty ? 0 : rowHeight * CGFloat(marks.count) + noteHeight
    stepsHost.isHidden = marks.isEmpty
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let rowHeight = CGFloat(LoopStepLayout.rowHeight)
    let width = stepsHost.bounds.width
    for (index, label) in stepLabels.enumerated() {
      let height = label.tag == stepMarks.count ? 18 : rowHeight
      let y = label.tag == stepMarks.count ? rowHeight * CGFloat(stepMarks.count) : rowHeight * CGFloat(index)
      label.frame = CGRect(x: 0, y: y, width: width, height: height)
    }
  }

  private func roleFor(_ kind: CanvasNodeKind) -> LoopTileBinding.Role {
    switch kind {
    case .loopCode: .code
    case .loopVerification: .verification
    default: .doc
    }
  }

  private func presentedTask() -> LoopTask? {
    guard let task else { return nil }
    if let kept = task.keptStep(forTile: nodeID.rawValue) {
      return task.showing(kept)
    }
    return task
  }

  private func paint() {
    guard let task = presentedTask() else {
      body.string = "这份产出的记录不在了。"
      return
    }
    var blocks: [LoopBlock]
    let display = currentDisplay()
    switch role {
    case .doc:
      blocks = LoopPresentation.doc(task, display: display)
      if LoopStepProjection.rows(task, display: display).isEmpty == false {
        blocks.removeAll { $0.tone == .step || $0.text == "计划步骤" }
      }
    case .code: blocks = LoopPresentation.code(task, display: display)
    case .verification:
      blocks = LoopPresentation.verification(task, live: nil, display: display)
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
      case .body, .step:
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
    guard let task, task.keptStep(forTile: nodeID.rawValue) == nil,
      task.showsVerification, role == .verification || role == .code else { return }
    let directory = task.directory
    let readingCode = role == .code
    let display = currentDisplay()
    refreshTask = Task { [weak self] in
      let live = await Task.detached(priority: .utility) {
        LoopGit.liveSnapshot(directory: directory)
      }.value
      guard !Task.isCancelled, let self, let task = self.task else { return }
      let blocks = readingCode
        ? LoopPresentation.code(task, live: live, display: display)
        : LoopPresentation.verification(task, live: live, display: display)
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

  @objc private func pinChanged() {
    guard let task, role == .doc else { return }
    onTogglePinned?(task.id)
  }

  @objc private func decisionSubmitted() {
    guard let task, let step = LoopStepProjection.reading(task) else { return }
    if step.judgment == LoopStepProjection.recheck {
      onReuseRecord?(LoopDecisionContext(task))
    } else if case .limitedAccept = step.decision {
      onLimitedAccept?(LoopDecisionContext(task))
    } else if case .accept = step.decision {
      onAccept?(LoopDecisionContext(task))
    }
  }

  @objc private func promptSubmitted() {
    guard let task else { return }
    if role == .doc, task.phase != .legacy {
      if let step = LoopStepProjection.current(task), step.judgment == LoopStepProjection.recheck {
        onReuseRecord?(LoopDecisionContext(task))
      } else if let step = LoopStepProjection.current(task), case .limitedAccept = step.decision {
        onLimitedAccept?(LoopDecisionContext(task))
      } else if let step = LoopStepProjection.current(task), case .accept = step.decision {
        onAccept?(LoopDecisionContext(task))
      } else if task.canOpenNextStep {
        onOpenNextStep?(task.id)
      } else {
        onAdvance?(LoopDecisionContext(task))
      }
    } else if role == .verification {
      onObserve?(LoopDecisionContext(task), promptField.stringValue)
    } else if role == .doc {
      if task.abandoned {
        onRestore?(task.id)
      } else {
        onAbandon?(task.id, promptField.stringValue)
      }
    } else if role == .code {
      onRetry?(LoopDecisionContext(task), promptField.stringValue)
    }
    if role != .doc || task.abandoned == false {
      promptField.stringValue = ""
    }
  }
}
