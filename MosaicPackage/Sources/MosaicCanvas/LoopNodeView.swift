import AppKit
import MosaicComponents
import MosaicCore

@MainActor
enum LoopDocChrome {
  /// Content sits 24 pt from the tile edge: 12 pt chrome padding + 12 pt inset.
  static let contentInset: CGFloat = 12
  static let contentVerticalInset: CGFloat = 8
  static let maxReadingWidth: CGFloat = 680
  static let stripHeight: CGFloat = 28
  static let stripGap: CGFloat = 8

  static func rowsOrigin(theme: MosaicTheme) -> Double {
    Double(TileChrome.titleBarHeight(theme: theme) + stripHeight + stripGap)
  }
}

private final class LoopStepListView: NSView {
  override var isFlipped: Bool { true }
}

private final class LoopColumnHost: NSView {
  override var isFlipped: Bool { true }
}

@MainActor
final class LoopNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var onSelectRevision: ((UUID, Int) -> Void)?
  var onHoldRevision: ((UUID, Int) -> Void)?
  var onToggleCollapsed: ((UUID) -> Void)?
  var onTogglePinned: ((UUID) -> Void)?
  var onSelectReading: ((UUID, UUID) -> Void)?
  var onOpenNextStep: ((UUID) -> Void)?
  var onReportIssue: ((UUID, UUID) -> Void)?
  var onEditDependencies: ((UUID, UUID) -> Void)?
  var onEditKey: ((UUID, UUID) -> Void)?
  var onDeferIssue: ((UUID, UUID) -> Void)?
  var onStartRepair: ((UUID, UUID) -> Void)?
  var onStartRecheck: ((UUID, UUID) -> Void)?
  var onCancelRepair: ((UUID) -> Void)?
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
  private let focusControl = NSSegmentedControl()
  private let foldButton = FirstMouseButton(title: "Fold", target: nil, action: nil)
  private let pinButton = FirstMouseButton(title: "Pin", target: nil, action: nil)
  private let promptField = NSTextField()
  private let actionButton = FirstMouseButton(title: "Redo this step", target: nil, action: nil)
  private let decisionButton = FirstMouseButton(title: "Accept with limit", target: nil, action: nil)
  private var decisionButtonWidth: NSLayoutConstraint?
  private var decisionGap: NSLayoutConstraint?
  private let body = NSTextView()
  private let scroll = NSScrollView()
  private let columnHost = LoopColumnHost()
  private let headerScroll = NSScrollView()
  private let headerBody = NSTextView()
  private let changeScroll = NSScrollView()
  private let changeBody = NSTextView()
  private let verifyScroll = NSScrollView()
  private let verifyBody = NSTextView()
  private let columnDivider = NSView()
  private let stepsHost = LoopStepListView()
  private var htmlHost: LoopHTMLReadingView?
  private var htmlTopAfterSteps: NSLayoutConstraint?
  private var htmlTopUnderBar: NSLayoutConstraint?
  private var isMaximized = false
  private var useHTMLReading = false
  private var zoneBlocks: [LoopBlock] = []
  private var readingFocus: LoopReadingFocus = .overview
  private var readingFrame: ReadingFrame = .stack
  private var keepDocOffset = false
  private var focusLeadingToAttempts: NSLayoutConstraint?
  private var focusLeadingToEdge: NSLayoutConstraint?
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
    revisions.setAccessibilityLabel("Plan version")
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
    focusControl.segmentCount = 3
    focusControl.setLabel("Overview", forSegment: 0)
    focusControl.setLabel("Change", forSegment: 1)
    focusControl.setLabel("Verification", forSegment: 2)
    focusControl.trackingMode = .selectOne
    focusControl.selectedSegment = 0
    focusControl.target = self
    focusControl.action = #selector(focusChanged)
    focusControl.setAccessibilityLabel("Reading")
    focusControl.font = theme.fontCaption
    focusControl.translatesAutoresizingMaskIntoConstraints = false
    focusControl.isHidden = true
    addSubview(focusControl)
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
    pinButton.setAccessibilityLabel("Pin")
    pinButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(pinButton)
    promptField.placeholderString = "What is wrong with this step"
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
    configureReading(body, in: scroll)
    scroll.translatesAutoresizingMaskIntoConstraints = false
    addSubview(scroll)
    columnHost.translatesAutoresizingMaskIntoConstraints = false
    columnHost.isHidden = true
    addSubview(columnHost)
    configureReading(headerBody, in: headerScroll)
    configureReading(changeBody, in: changeScroll)
    configureReading(verifyBody, in: verifyScroll)
    headerBody.setAccessibilityLabel("Step judgment")
    changeScroll.setAccessibilityLabel("Change")
    verifyScroll.setAccessibilityLabel("Verification")
    columnDivider.wantsLayer = true
    columnHost.addSubview(headerScroll)
    columnHost.addSubview(changeScroll)
    columnHost.addSubview(verifyScroll)
    columnHost.addSubview(columnDivider)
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
      focusControl.topAnchor.constraint(equalTo: topAnchor, constant: bar),
      focusControl.heightAnchor.constraint(equalToConstant: LoopDocChrome.stripHeight),
      foldButton.leadingAnchor.constraint(equalTo: revisions.trailingAnchor, constant: 8),
      foldButton.centerYAnchor.constraint(equalTo: revisions.centerYAnchor),
      pinButton.leadingAnchor.constraint(equalTo: foldButton.trailingAnchor, constant: 8),
      pinButton.centerYAnchor.constraint(equalTo: foldButton.centerYAnchor),
      stepsHost.leadingAnchor.constraint(
        equalTo: leadingAnchor, constant: TileChrome.padding + LoopDocChrome.contentInset),
      stepsHost.trailingAnchor.constraint(
        equalTo: trailingAnchor, constant: -(TileChrome.padding + LoopDocChrome.contentInset)),
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      scroll.topAnchor.constraint(equalTo: stepsHost.bottomAnchor, constant: LoopDocChrome.stripGap),
      columnHost.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
      columnHost.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
      columnHost.topAnchor.constraint(equalTo: scroll.topAnchor),
      columnHost.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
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
    let focusAfterAttempts = focusControl.leadingAnchor.constraint(
      equalTo: attemptsControl.trailingAnchor, constant: 8)
    let focusAtLeading = focusControl.leadingAnchor.constraint(
      equalTo: leadingAnchor, constant: TileChrome.padding)
    focusAfterAttempts.isActive = false
    focusAtLeading.isActive = true
    focusLeadingToAttempts = focusAfterAttempts
    focusLeadingToEdge = focusAtLeading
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
    let sameTile = node.id == nodeID
    let prior = sameTile ? self.task : nil
    let priorPinned = sameTile && role == .doc && docPinnedToBottom()
    if !sameTile {
      readingFocus = .overview
      keepDocOffset = false
    }
    nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.task = task
    self.isMaximized = isMaximized
    binding = LoopTileBinding.parse(content: node.content)
    role = binding?.role ?? roleFor(node.kind)
    useHTMLReading = (isMaximized || tier == .live) && tier != .thumbnail
      && (role == .doc || role == .code || role == .verification)
    htmlHost?.onEscape = isMaximized ? { [weak self] in self?.onRequestToggleMaximize?() } : nil
    titleLabel.stringValue = node.profileTitle
    titleLabel.textColor = theme.colors.text
    titleLabel.isHidden = isMaximized && useHTMLReading
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""
    shortcutBadge.textColor = theme.colors.tertiaryText
    layer?.backgroundColor = theme.colors.background.cgColor
    layer?.borderWidth = isSelected ? 1 : 0
    layer?.borderColor = theme.colors.accent.cgColor
    columnDivider.layer?.backgroundColor = theme.colors.subtleBorder.cgColor
    let showsBody = tier != .thumbnail
    scroll.isHidden = !showsBody || useHTMLReading
    htmlHost?.isHidden = !useHTMLReading
    updateHTMLTopConstraint()
    if useHTMLReading {
      columnHost.isHidden = true
      focusControl.isHidden = true
      if isMaximized {
        stepsHost.isHidden = true
        foldButton.isHidden = true
        pinButton.isHidden = true
      }
    }
    let showsPlan = showsBody && role == .doc && (task?.revisions.count ?? 0) > 1
    revisions.isHidden = !showsPlan
    foldButton.isHidden = !showsBody || role != .doc
    pinButton.isHidden = !showsBody || role != .doc
    if role == .doc {
      foldButton.title = (binding?.collapsed == true) ? "Unfold" : "Fold"
      foldButton.setAccessibilityLabel(foldButton.title)
      pinButton.title = (binding?.pinned == true) ? "Pinned" : "Pin"
      pinButton.setAccessibilityLabel(pinButton.title)
    }
    if let task, showsPlan {
      revisions.segmentCount = task.revisions.count
      for index in task.revisions.indices {
        let current = index == task.activeRevision ? " · current" : ""
        revisions.setLabel("v\(index + 1)\(current)", forSegment: index)
      }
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
    let repairActive = task?.repair != nil
    let repairStartable = showsBody && role == .doc && !repairActive && task?.canStartRepair == true
    let recheckStepID = (repairActive || task?.unresolvedIssues.isEmpty == false) ? nil : task?.recheckStepIDs.first
    let deferringIssue = showsBody && role == .doc && !repairActive
      && task?.unresolvedIssues.first != nil
    let canCancelRepair = showsBody && role == .doc && repairActive
      && task?.phase != .implementing
    promptField.isHidden = !showPrompt
    actionButton.isHidden = !showPrompt
    promptBarHeight?.constant = showPrompt ? 24 : 0
    decisionButton.isHidden = !deciding && !deferringIssue && !canCancelRepair
    decisionButtonWidth?.constant = deciding ? 112 : (deferringIssue ? 168 : (canCancelRepair ? 132 : 0))
    decisionGap?.constant = (deciding || deferringIssue || canCancelRepair) ? -8 : 0
    if deciding {
      if rechecking {
        decisionButton.title = "Reuse record"
      } else if case .accept = reading?.decision {
        decisionButton.title = "Accept"
      } else {
        decisionButton.title = "Accept with limit"
      }
      decisionButton.setAccessibilityLabel(decisionButton.title)
    } else if deferringIssue, let issue = task?.unresolvedIssues.first {
      decisionButton.title = "Continue with problem"
      decisionButton.setAccessibilityLabel("Continue with the known problem \(issue.text)")
    } else if canCancelRepair {
      decisionButton.title = task?.repair?.kind == .recheck ? "Cancel recheck" : "Cancel repair"
      decisionButton.setAccessibilityLabel(decisionButton.title)
    }
    if role == .doc, let task, task.phase != .legacy {
      promptField.isHidden = true
      if repairStartable {
        actionButton.title = "Start repair"
      } else if recheckStepID != nil {
        actionButton.title = "Recheck affected step"
      } else if task.phase == .paused, projection?.judgment == LoopStepProjection.recheck {
        actionButton.title = "Reuse record"
      } else if task.phase == .paused {
        actionButton.title = "Stay paused"
      } else if let projection, case .limitedAccept = projection.decision {
        actionButton.title = "Accept with limit"
      } else if let projection, case .accept = projection.decision {
        actionButton.title = "Accept"
      } else if task.canOpenNextStep {
        actionButton.title = "Start next step"
      } else {
        actionButton.title = task.phase == .awaitingReview ? "End this round" : "Start this step"
      }
      let activeProblem = task.repair == nil
        && (task.blockingIssue(onStep: task.activeStepID) != nil
          || task.blockingIssue(affecting: task.activeStepID) != nil)
      actionButton.isEnabled = repairStartable || recheckStepID != nil || (!activeProblem
        && ((task.phase == .paused && projection?.judgment == LoopStepProjection.recheck)
          || (task.canOpenNextStep && task.selectedRevision == task.activeRevision)
          || (task.phase != .paused
            && (task.phase == .planReady || task.phase == .awaitingReview)
            && task.selectedRevision == task.activeRevision)))
      if task.phase == .planning {
        actionButton.title = "Not ready to start"
        actionButton.isEnabled = false
      } else if task.selectedRevision != task.activeRevision {
        actionButton.title = "Cannot approve this page"
        actionButton.isEnabled = false
      }
      actionButton.isHidden = !showsBody || task.phase == .completed
      actionButton.setAccessibilityLabel(actionButton.title)
    } else if observing {
      promptField.placeholderString = "Record this observation"
      actionButton.title = "Record observation"
      actionButton.setAccessibilityLabel("Record observation")
      promptField.isEnabled = true
      actionButton.isEnabled = true
    } else if role == .doc {
      promptField.placeholderString = "What is wrong with the plan"
      actionButton.title = task?.abandoned == true ? "Restore plan" : "Abandon plan"
      actionButton.setAccessibilityLabel(actionButton.title)
      promptField.isEnabled = task?.abandoned != true
    } else if role == .code {
      promptField.placeholderString = "What is wrong with this step"
      actionButton.title = "Redo this step"
      actionButton.setAccessibilityLabel("Redo this step")
      promptField.isEnabled = task?.abandoned != true
      actionButton.isEnabled = task?.repair == nil && task?.phase == .awaitingReview
        && task?.selectedAttempt == (task?.attempts.count ?? 0) - 1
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
    if let task, let prior, !priorPinned, role == .doc, prior.id == task.id,
      prior.selectedRevision == prior.activeRevision,
      task.activeRevision != prior.activeRevision,
      task.selectedRevision == task.activeRevision {
      keepDocOffset = true
      onHoldRevision?(task.id, prior.activeRevision)
      if onHoldRevision != nil { return }
      keepDocOffset = false
    }
    if useHTMLReading {
      scroll.isHidden = true
      columnHost.isHidden = true
      focusControl.isHidden = true
      if isMaximized {
        stepsHost.isHidden = true
        foldButton.isHidden = true
        pinButton.isHidden = true
      }
    }
    paint()
    syncSteps()
    updateHTMLReading()
    scheduleLiveRead()
  }

  private func docPinnedToBottom() -> Bool {
    guard let document = scroll.documentView else { return true }
    let visible = scroll.contentView.documentVisibleRect
    let height = document.frame.height
    if height <= visible.height + 8 { return true }
    return visible.maxY >= height - 8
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
      let text = readingThis ? "\(mark.text) · reading" : mark.text
      let label = NSTextField(labelWithString: text)
      let ownsWire = mark.row?.hasOutput == true
      let current = mark.row?.isPointer == true
      label.font = (ownsWire || current)
        ? NSFont.systemFont(ofSize: 12, weight: .semibold)
        : NSFont.systemFont(ofSize: 12, weight: .regular)
      if mark.row == nil {
        label.textColor = theme.colors.tertiaryText
      } else if current {
        label.textColor = theme.colors.accent
      } else if mark.row?.status.lowercased().contains("accepted") == true {
        label.textColor = theme.colors.grayText
      } else {
        label.textColor = theme.colors.text
      }
      label.lineBreakMode = .byTruncatingTail
      if let reason = mark.row?.keyReason { label.toolTip = "Key: \(reason)" }
      if let row = mark.row, row.placed {
        let menu = NSMenu()
        if row.hasOutput {
          let item = NSMenuItem(
            title: "Report a problem…", action: #selector(reportProblem(_:)), keyEquivalent: ""
          )
          item.target = self
          item.representedObject = row.id
          menu.addItem(item)
        }
        let dependencies = NSMenuItem(
          title: "Dependencies…", action: #selector(editDependencies(_:)), keyEquivalent: ""
        )
        dependencies.target = self
        dependencies.representedObject = row.id
        if let task {
          dependencies.isEnabled = task.canEditDependencies && (row.number ?? 0) > 1
          dependencies.toolTip = (row.number ?? 0) <= 1
            ? "The first step has no upstream steps."
            : task.dependencyEditBlockReason
        }
        menu.addItem(dependencies)
        let key = NSMenuItem(
          title: row.isKey ? "Remove key marker" : "Mark as key…",
          action: #selector(editKey(_:)), keyEquivalent: ""
        )
        key.target = self
        key.representedObject = row.id
        if let task {
          key.isEnabled = task.canEditKey
          key.toolTip = task.keyEditBlockReason
        }
        menu.addItem(key)
        label.menu = menu
      }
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
      let note = NSTextField(labelWithString: "Steps that have not started have no output.")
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
    stepsHeight?.constant = (useHTMLReading && isMaximized) ? 0 : (marks.isEmpty ? 0 : rowHeight * CGFloat(marks.count) + noteHeight)
    stepsHost.isHidden = (useHTMLReading && isMaximized) || marks.isEmpty
    needsLayout = true
  }

  override func layout() {
    super.layout()
    if useHTMLReading && isMaximized { return }
    let rowHeight = CGFloat(LoopStepLayout.rowHeight)
    let width = stepsHost.bounds.width
    for (index, label) in stepLabels.enumerated() {
      let height = label.tag == stepMarks.count ? 18 : rowHeight
      let y = label.tag == stepMarks.count ? rowHeight * CGFloat(stepMarks.count) : rowHeight * CGFloat(index)
      label.frame = CGRect(x: 0, y: y, width: width, height: height)
    }
    let frame = currentFrame()
    if frame != readingFrame {
      applyReadingLayout(frame)
    } else if frame == .stack {
      fit(body, in: scroll)
    } else {
      layoutColumns()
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
      zoneBlocks = []
      readingFrame = .stack
      columnHost.isHidden = true
      focusControl.isHidden = true
      scroll.isHidden = tier == .thumbnail
      body.string = "The record for this output is gone."
      return
    }
    var blocks: [LoopBlock]
    let display = currentDisplay()
    switch role {
    case .doc:
      if !isMaximized, tier != .thumbnail {
        blocks = LoopPresentation.compactDoc(task, display: display)
      } else {
        blocks = LoopPresentation.doc(task, display: display)
        if LoopStepProjection.rows(task, display: display).isEmpty == false {
          blocks.removeAll { $0.tone == .step || $0.text == "Plan steps" }
        }
      }
    case .code:
      if !isMaximized {
        blocks = LoopPresentation.compactCode(task)
      } else {
        blocks = LoopPresentation.code(task, display: display)
      }
    case .verification:
      if !isMaximized {
        blocks = LoopPresentation.compactVerification(task)
      } else {
        blocks = LoopPresentation.verification(task, live: nil, display: display)
      }
    }
    present(blocks)
  }

  private var readingWidth: CGFloat {
    let width = scroll.bounds.width
    if width > 1 { return width }
    return max(0, bounds.width - TileChrome.padding * 2)
  }

  private enum ReadingFrame: Equatable {
    case stack
    case columns
    case focus(LoopReadingFocus)
  }

  private func currentFrame() -> ReadingFrame {
    let zones = LoopZoneLayout.split(zoneBlocks)
    guard role == .code, tier != .thumbnail, zones.hasPair else { return .stack }
    switch readingFocus {
    case .overview:
      return zones.usesColumns(width: readingWidth) ? .columns : .stack
    case .change:
      return .focus(.change)
    case .verification:
      return .focus(.verification)
    }
  }

  private func present(_ blocks: [LoopBlock]) {
    zoneBlocks = blocks
    applyReadingLayout(currentFrame())
    needsLayout = true
  }

  private func applyReadingLayout(_ frame: ReadingFrame) {
    if useHTMLReading {
      scroll.isHidden = true
      columnHost.isHidden = true
      if isMaximized { stepsHost.isHidden = true }
      return
    }
    readingFrame = frame
    let showsBody = tier != .thumbnail
    let zones = LoopZoneLayout.split(zoneBlocks)
    syncReadingFocus(zones)
    switch frame {
    case .stack:
      columnHost.isHidden = true
      scroll.isHidden = !showsBody
      let origin = scroll.contentView.bounds.origin
      let keep = keepDocOffset
      keepDocOffset = false
      body.textStorage?.setAttributedString(attributed(zoneBlocks))
      if keep {
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
      }
    case .columns:
      scroll.isHidden = true
      columnHost.isHidden = !showsBody
      headerScroll.isHidden = false
      changeScroll.isHidden = false
      verifyScroll.isHidden = false
      columnDivider.isHidden = false
      headerBody.textStorage?.setAttributedString(attributed(zones.header))
      changeBody.textStorage?.setAttributedString(attributed(zones.change))
      verifyBody.textStorage?.setAttributedString(attributed(zones.verification))
      layoutColumns()
    case .focus(let focus):
      scroll.isHidden = true
      columnHost.isHidden = !showsBody
      headerScroll.isHidden = false
      columnDivider.isHidden = true
      changeScroll.isHidden = focus != .change
      verifyScroll.isHidden = focus != .verification
      headerBody.textStorage?.setAttributedString(attributed(zones.header))
      if focus == .verification {
        verifyBody.textStorage?.setAttributedString(attributed(zones.verification))
      } else {
        changeBody.textStorage?.setAttributedString(attributed(zones.change))
      }
      layoutColumns()
    }
  }

  private func syncReadingFocus(_ zones: LoopZoneLayout) {
    let show = tier != .thumbnail && role == .code && zones.hasPair
    focusControl.isHidden = !show
    if show {
      switch readingFocus {
      case .overview: focusControl.selectedSegment = 0
      case .change: focusControl.selectedSegment = 1
      case .verification: focusControl.selectedSegment = 2
      }
    }
    let besideAttempts = show && !attemptsControl.isHidden
    focusLeadingToAttempts?.isActive = false
    focusLeadingToEdge?.isActive = false
    if besideAttempts {
      focusLeadingToAttempts?.isActive = true
    } else {
      focusLeadingToEdge?.isActive = true
    }
  }

  private func layoutColumns() {
    let bounds = columnHost.bounds
    guard bounds.width > 1, bounds.height > 1 else { return }
    let headerLimit = floor(bounds.height * 0.4)
    let measured = textHeight(headerBody, width: bounds.width)
    let headerHeight = min(max(measured, 1), max(headerLimit, 1))
    headerScroll.frame = NSRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
    fit(headerBody, in: headerScroll)
    let top = headerHeight
    let height = bounds.height - top
    guard height > 1 else { return }
    switch readingFrame {
    case .stack:
      return
    case .columns:
      changeScroll.isHidden = false
      verifyScroll.isHidden = false
      columnDivider.isHidden = false
      let divider: CGFloat = 1
      let changeWidth = floor((bounds.width - divider) * 0.58)
      changeScroll.frame = NSRect(x: 0, y: top, width: changeWidth, height: height)
      columnDivider.frame = NSRect(x: changeWidth, y: top, width: divider, height: height)
      let verifyX = changeWidth + divider
      verifyScroll.frame = NSRect(x: verifyX, y: top, width: bounds.width - verifyX, height: height)
      fit(changeBody, in: changeScroll)
      fit(verifyBody, in: verifyScroll)
    case .focus(let focus):
      columnDivider.isHidden = true
      changeScroll.isHidden = focus != .change
      verifyScroll.isHidden = focus != .verification
      let zone = NSRect(x: 0, y: top, width: bounds.width, height: height)
      if focus == .verification {
        verifyScroll.frame = zone
        fit(verifyBody, in: verifyScroll)
      } else {
        changeScroll.frame = zone
        fit(changeBody, in: changeScroll)
      }
    }
  }

  private func configureReading(_ text: NSTextView, in scroll: NSScrollView) {
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .noBorder
    text.isEditable = false
    text.isSelectable = true
    text.drawsBackground = false
    text.textContainerInset = NSSize(
      width: LoopDocChrome.contentInset, height: LoopDocChrome.contentVerticalInset)
    text.isVerticallyResizable = true
    text.isHorizontallyResizable = false
    text.textContainer?.widthTracksTextView = true
    scroll.documentView = text
  }

  private func textHeight(_ text: NSTextView, width: CGFloat) -> CGFloat {
    guard let container = text.textContainer, let manager = text.layoutManager else { return 0 }
    let inset = text.textContainerInset
    container.containerSize = NSSize(
      width: max(1, width - inset.width * 2), height: .greatestFiniteMagnitude
    )
    manager.ensureLayout(for: container)
    return ceil(manager.usedRect(for: container).height + inset.height * 2)
  }

  private func fit(_ text: NSTextView, in scroll: NSScrollView) {
    let inset = text.textContainerInset.width * 2
    let available = max(scroll.contentSize.width, scroll.bounds.width)
    let width = min(available, LoopDocChrome.maxReadingWidth + inset)
    let height = max(scroll.contentSize.height, textHeight(text, width: width))
    text.frame = NSRect(x: 0, y: 0, width: width, height: height)
  }

  private func attributed(_ blocks: [LoopBlock]) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for block in blocks {
      if block.tone == .body {
        result.append(MarkdownReading.attributed(block.text, theme: theme))
        continue
      }
      let font: NSFont
      let color: NSColor
      switch block.tone {
      case .title:
        font = theme.fontHeadline
        color = theme.colors.text
      case .body:
        font = theme.fontRegular
        color = theme.colors.text
      case .step:
        font = .systemFont(ofSize: 13)
        color = theme.colors.text
      case .goal:
        font = NSFont(name: "NewYork-Regular", size: 18)
          ?? .systemFont(ofSize: 18, weight: .regular)
        color = theme.colors.text
      case .raw:
        font = .systemFont(ofSize: 13)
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
      var attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
      ]
      if block.tone == .raw {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 6
        paragraph.paragraphSpacing = 12
        attributes[.paragraphStyle] = paragraph
      } else if block.tone == .goal {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        paragraph.paragraphSpacing = 8
        attributes[.paragraphStyle] = paragraph
      }
      result.append(NSAttributedString(string: block.text + "\n", attributes: attributes))
    }
    return result
  }

  private func ensureHTMLHost() -> LoopHTMLReadingView {
    if let htmlHost { return htmlHost }
    let host = LoopHTMLReadingView()
    host.translatesAutoresizingMaskIntoConstraints = false
    host.isHidden = true
    addSubview(host)
    host.onSelectStep = { [weak self] stepID in
      guard let self, let task = self.task else { return }
      self.onSelectReading?(task.id, stepID)
    }
    host.onStepMenu = { [weak self] stepID, point in
      self?.showHTMLStepMenu(stepID, at: point)
    }
    host.onEscape = isMaximized ? { [weak self] in self?.onRequestToggleMaximize?() } : nil
    let afterSteps = host.topAnchor.constraint(equalTo: stepsHost.bottomAnchor, constant: 8)
    let underBar = host.topAnchor.constraint(
      equalTo: topAnchor, constant: TileChrome.titleBarHeight(theme: theme) + 8)
    afterSteps.isActive = true
    underBar.isActive = false
    NSLayoutConstraint.activate([
      host.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      host.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      host.bottomAnchor.constraint(equalTo: promptField.topAnchor, constant: -8),
    ])
    htmlTopAfterSteps = afterSteps
    htmlTopUnderBar = underBar
    htmlHost = host
    updateHTMLTopConstraint()
    return host
  }

  private func updateHTMLTopConstraint() {
    let underBar = useHTMLReading && isMaximized
    htmlTopAfterSteps?.isActive = !underBar
    htmlTopUnderBar?.isActive = underBar
  }

  private func updateHTMLReading() {
    guard useHTMLReading, let task,
      let doc = LoopHTMLDocument.make(
        task: task, role: role, display: currentDisplay(), includePlan: isMaximized)
    else {
      htmlHost?.isHidden = true
      htmlHost?.clear()
      return
    }
    let host = ensureHTMLHost()
    host.isHidden = false
    host.onOpenLink = { url in
      guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
      NSWorkspace.shared.open(url)
    }
    host.render(html: LoopHTMLRenderer.render(doc, role: role, theme: theme))
  }

  private func showHTMLStepMenu(_ stepID: UUID, at point: NSPoint) {
    guard let task, let row = LoopStepProjection.rows(task, display: currentDisplay())
      .first(where: { $0.id == stepID }) else { return }
    let menu = NSMenu()
    if row.hasOutput {
      let report = NSMenuItem(
        title: "Report a problem…", action: #selector(reportProblem(_:)), keyEquivalent: "")
      report.target = self
      report.representedObject = stepID
      menu.addItem(report)
    }
    let dependencies = NSMenuItem(
      title: "Dependencies…", action: #selector(editDependencies(_:)), keyEquivalent: "")
    dependencies.target = self
    dependencies.representedObject = stepID
    dependencies.isEnabled = task.canEditDependencies && (row.number ?? 0) > 1
    dependencies.toolTip = (row.number ?? 0) <= 1
      ? "The first step has no upstream steps." : task.dependencyEditBlockReason
    menu.addItem(dependencies)
    let key = NSMenuItem(
      title: row.isKey ? "Remove key marker" : "Mark as key…",
      action: #selector(editKey(_:)), keyEquivalent: ""
    )
    key.target = self
    key.representedObject = row.id
    key.isEnabled = task.canEditKey
    key.toolTip = task.keyEditBlockReason
    menu.addItem(key)
    guard !menu.items.isEmpty else { return }
    guard let host = htmlHost else { return }
    let local = host.convert(point, to: nil)
    let screen = window?.convertPoint(toScreen: local) ?? local
    menu.popUp(positioning: nil, at: screen, in: nil)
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
        ? (self.isMaximized
          ? LoopPresentation.code(task, live: live, display: display)
          : LoopPresentation.compactCode(task))
        : (self.isMaximized
          ? LoopPresentation.verification(task, live: live, display: display)
          : LoopPresentation.compactVerification(task))
      self.present(blocks)
      self.updateHTMLReading()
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

  @objc private func focusChanged() {
    let focus: LoopReadingFocus
    switch focusControl.selectedSegment {
    case 1: focus = .change
    case 2: focus = .verification
    default: focus = .overview
    }
    guard focus != readingFocus else { return }
    readingFocus = focus
    guard !zoneBlocks.isEmpty else { return }
    present(zoneBlocks)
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
    guard let task else { return }
    if role == .doc, task.repair != nil {
      onCancelRepair?(task.id)
      return
    }
    if role == .doc, let issue = task.unresolvedIssues.first {
      onDeferIssue?(task.id, issue.id)
      return
    }
    guard let step = LoopStepProjection.reading(task) else { return }
    if step.judgment == LoopStepProjection.recheck {
      onReuseRecord?(LoopDecisionContext(task))
    } else if case .limitedAccept = step.decision {
      onLimitedAccept?(LoopDecisionContext(task))
    } else if case .accept = step.decision {
      onAccept?(LoopDecisionContext(task))
    }
  }

  @objc private func reportProblem(_ sender: NSMenuItem) {
    guard let task, let stepID = sender.representedObject as? UUID else { return }
    onReportIssue?(task.id, stepID)
  }

  @objc private func editDependencies(_ sender: NSMenuItem) {
    guard let task, let stepID = sender.representedObject as? UUID else { return }
    onEditDependencies?(task.id, stepID)
  }

  @objc private func editKey(_ sender: NSMenuItem) {
    guard let task, let stepID = sender.representedObject as? UUID else { return }
    onEditKey?(task.id, stepID)
  }

  @objc private func promptSubmitted() {
    guard let task else { return }
    if role == .doc, task.phase != .legacy {
      if task.repair == nil, task.canStartRepair, let issue = task.unresolvedIssues.first {
        onStartRepair?(task.id, issue.id)
        return
      }
      if task.repair == nil, task.unresolvedIssues.isEmpty, let stepID = task.recheckStepIDs.first {
        onStartRecheck?(task.id, stepID)
        return
      }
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
