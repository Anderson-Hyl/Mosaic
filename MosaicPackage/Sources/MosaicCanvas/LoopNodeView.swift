import AppKit
import MosaicComponents
import MosaicCore
import SwiftUI

@MainActor
enum LoopDocChrome {
  /// Content sits 24 pt from the tile edge: 12 pt chrome padding + 12 pt inset.
  static let contentInset: CGFloat = 12
  static let contentVerticalInset: CGFloat = 8
  static let maxReadingWidth: CGFloat = 680
  static let stripHeight: CGFloat = 28
  static let stripGap: CGFloat = 8
  static let summaryHeight: CGFloat = 132

  static func rowsOrigin(theme: MosaicTheme) -> Double {
    Double(TileChrome.titleBarHeight(theme: theme) + stripHeight + stripGap + summaryHeight + stripGap)
  }
}

private final class LoopStepListView: NSView {
  override var isFlipped: Bool { true }
}

private final class LoopColumnHost: NSView {
  override var isFlipped: Bool { true }
}

@MainActor
final class LoopNodeView: NSView, NSTextFieldDelegate {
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
  var onFeedback: ((LoopFeedbackContext, LoopFeedbackIntent, String) async throws -> Void)?
  var onAbandon: ((UUID, String) -> Void)?
  var onAdvance: ((LoopDecisionContext) -> Void)?
  var onLimitedAccept: ((LoopDecisionContext) -> Void)?
  var onAccept: ((LoopDecisionContext) -> Void)?
  var onReuseRecord: ((LoopDecisionContext) -> Void)?
  var onObserve: ((LoopDecisionContext, String) -> Bool)?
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
  private let stepsScroll = NSScrollView()
  private let diffReader = LoopDiffReadingView(frame: .zero)
  private let feedbackField = NSTextField()
  private let feedbackIntent = NSPopUpButton()
  private let feedbackSend = FirstMouseButton(title: "Send", target: nil, action: nil)
  private let feedbackContext = NSTextField(labelWithString: "")
  private let threadButton = FirstMouseButton(title: "Conversation", target: nil, action: nil)
  private var showingConversation = false
  private var sendingFeedback = false
  private var feedbackDraftContext: LoopFeedbackContext?
  private var scrollBottom: NSLayoutConstraint?
  private var summaryHeight: NSLayoutConstraint?
  private var stepsObserver: NSObjectProtocol?
  private var lastStepPointer: UUID?
  private var stepToReveal: UUID?
  private var htmlHost: LoopHTMLReadingView?
  private var messageHost: FirstMouseHostingView<LoopMessageSurface>?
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
    stepsScroll.drawsBackground = false
    stepsScroll.hasVerticalScroller = true
    stepsScroll.autohidesScrollers = true
    stepsScroll.documentView = stepsHost
    stepsScroll.translatesAutoresizingMaskIntoConstraints = false
    stepsScroll.contentView.postsBoundsChangedNotifications = true
    addSubview(stepsScroll)
    stepsObserver = NotificationCenter.default.addObserver(
      forName: NSView.boundsDidChangeNotification, object: stepsScroll.contentView, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.refreshStepWires() }
    }
    attemptsControl.trackingMode = .selectOne
    attemptsControl.setAccessibilityLabel("Attempt")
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
    diffReader.translatesAutoresizingMaskIntoConstraints = false
    diffReader.isHidden = true
    addSubview(diffReader)
    diffReader.onQuoteSelection = { [weak self] path, selection in
      guard let self, let context = self.feedbackTarget() else { return }
      if !self.feedbackField.stringValue.isEmpty,
        let draftContext = self.feedbackDraftContext, draftContext != context {
        self.feedbackContext.stringValue = "Return to the draft's version or clear it before quoting another version."
        return
      }
      self.feedbackDraftContext = context
      self.feedbackField.stringValue = "In \(path):\n```\n\(selection)\n```\n\n" + self.feedbackField.stringValue
      self.feedbackContext.stringValue = "Selected code attached · add your question or correction"
      self.window?.makeFirstResponder(self.feedbackField)
    }
    feedbackField.placeholderString = "Ask about this step, or describe a change…"
    feedbackField.font = theme.fontRegular
    feedbackField.delegate = self
    feedbackField.setAccessibilityLabel("Message to the agent about this step")
    feedbackIntent.addItems(withTitles: ["Ask", "Refine", "Rewrite"])
    feedbackIntent.font = theme.fontCaption
    feedbackIntent.target = self
    feedbackIntent.action = #selector(feedbackIntentChanged)
    feedbackIntent.menu?.autoenablesItems = false
    feedbackIntent.setAccessibilityLabel("Message intent")
    feedbackSend.target = self
    feedbackSend.action = #selector(feedbackSubmitted)
    feedbackSend.bezelStyle = .rounded
    feedbackSend.font = theme.fontCaption
    feedbackContext.font = theme.fontCaption
    feedbackContext.lineBreakMode = .byTruncatingTail
    threadButton.target = self
    threadButton.action = #selector(toggleConversation)
    threadButton.bezelStyle = .inline
    threadButton.font = theme.fontCaption
    for control in [feedbackField, feedbackIntent, feedbackSend, feedbackContext, threadButton] {
      control.translatesAutoresizingMaskIntoConstraints = false
      addSubview(control)
    }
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
      foldButton.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -8),
      foldButton.centerYAnchor.constraint(equalTo: revisions.centerYAnchor),
      pinButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      pinButton.centerYAnchor.constraint(equalTo: foldButton.centerYAnchor),
      stepsScroll.leadingAnchor.constraint(
        equalTo: leadingAnchor, constant: TileChrome.padding + LoopDocChrome.contentInset),
      stepsScroll.trailingAnchor.constraint(
        equalTo: trailingAnchor, constant: -(TileChrome.padding + LoopDocChrome.contentInset)),
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      scroll.topAnchor.constraint(equalTo: revisions.bottomAnchor, constant: LoopDocChrome.stripGap),
      diffReader.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
      diffReader.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
      diffReader.topAnchor.constraint(equalTo: scroll.topAnchor),
      diffReader.bottomAnchor.constraint(equalTo: promptField.topAnchor, constant: -8),
      columnHost.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
      columnHost.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
      columnHost.topAnchor.constraint(equalTo: scroll.topAnchor),
      columnHost.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
      promptField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      promptField.bottomAnchor.constraint(equalTo: feedbackContext.topAnchor, constant: -8),
      promptField.trailingAnchor.constraint(equalTo: actionButton.leadingAnchor, constant: -8),
      actionButton.centerYAnchor.constraint(equalTo: promptField.centerYAnchor),
      actionButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 88),
      decisionButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      decisionButton.centerYAnchor.constraint(equalTo: promptField.centerYAnchor),
      feedbackField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
      feedbackField.heightAnchor.constraint(equalToConstant: 28),
      feedbackIntent.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      feedbackIntent.centerYAnchor.constraint(equalTo: feedbackField.centerYAnchor),
      feedbackIntent.widthAnchor.constraint(equalToConstant: 82),
      feedbackField.leadingAnchor.constraint(equalTo: feedbackIntent.trailingAnchor, constant: 6),
      feedbackField.trailingAnchor.constraint(equalTo: feedbackSend.leadingAnchor, constant: -6),
      feedbackSend.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      feedbackSend.centerYAnchor.constraint(equalTo: feedbackField.centerYAnchor),
      feedbackSend.widthAnchor.constraint(equalToConstant: 56),
      feedbackContext.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding),
      feedbackContext.bottomAnchor.constraint(equalTo: feedbackField.topAnchor, constant: -6),
      feedbackContext.heightAnchor.constraint(equalToConstant: 18),
      feedbackContext.trailingAnchor.constraint(lessThanOrEqualTo: threadButton.leadingAnchor, constant: -8),
      threadButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding),
      threadButton.centerYAnchor.constraint(equalTo: feedbackContext.centerYAnchor),
    ])
    let bottom = scroll.bottomAnchor.constraint(equalTo: promptField.topAnchor, constant: -8)
    bottom.isActive = true
    scrollBottom = bottom
    summaryHeight = scroll.heightAnchor.constraint(equalToConstant: LoopDocChrome.summaryHeight)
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
    let stepsTop = stepsScroll.topAnchor.constraint(equalTo: scroll.bottomAnchor)
    stepsGap = stepsTop
    stepsTop.isActive = true
    let steps = stepsScroll.heightAnchor.constraint(equalToConstant: 0)
    stepsHeight = steps
    steps.isActive = true
    stepsScroll.bottomAnchor.constraint(lessThanOrEqualTo: promptField.topAnchor, constant: -8).isActive = true
    let gap = actionButton.trailingAnchor.constraint(equalTo: decisionButton.leadingAnchor)
    decisionGap = gap
    gap.isActive = true
    let decisionWidth = decisionButton.widthAnchor.constraint(equalToConstant: 0)
    decisionButtonWidth = decisionWidth
    decisionWidth.isActive = true
    apply(node: node, tier: tier, theme: theme, task: nil, isSelected: false, isMaximized: false)
  }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    if let host = messageHost, !host.isHidden, host.frame.contains(point) {
      return host.hitTest(point) ?? host
    }
    return super.hitTest(point)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    guard task != nil else { return }
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.backgroundColor = theme.colors.background.cgColor
      paint()
      configureFeedback()
      updateHTMLReading()
    }
  }

  deinit {
    MainActor.assumeIsolated {
      if let stepsObserver { NotificationCenter.default.removeObserver(stepsObserver) }
      refreshTask?.cancel()
    }
  }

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
    if sameTile, feedbackDraftContext == nil, !feedbackField.stringValue.isEmpty {
      feedbackDraftContext = feedbackTarget()
    }
    if !sameTile {
      readingFocus = .overview
      showingConversation = false
      feedbackField.stringValue = ""
      feedbackDraftContext = nil
      keepDocOffset = false
    }
    nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.task = task
    self.isMaximized = isMaximized
    binding = LoopTileBinding.parse(content: node.content)
    role = binding?.role ?? roleFor(node.kind)
    useHTMLReading = isMaximized && !showingConversation && tier != .thumbnail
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
      } else if task.canResumeReview {
        actionButton.title = "Resume review"
      } else if task.canStartRevisedStep {
        actionButton.title = "Implement revised step"
      } else if task.phase == .paused {
        actionButton.title = "Stay paused"
      } else if let projection, case .limitedAccept = projection.decision {
        actionButton.title = "Accept with limit"
      } else if let projection, case .accept = projection.decision {
        actionButton.title = "Accept"
      } else if task.canOpenNextStep {
        actionButton.title = "Review next step"
      } else {
        actionButton.title = task.phase == .awaitingReview ? "End this round" : "Start this step"
      }
      let activeProblem = task.repair == nil
        && (task.blockingIssue(onStep: task.activeStepID) != nil
          || task.blockingIssue(affecting: task.activeStepID) != nil)
      actionButton.isEnabled = repairStartable || recheckStepID != nil || (!activeProblem
        && ((task.phase == .paused && projection?.judgment == LoopStepProjection.recheck)
          || task.canResumeReview || task.canStartRevisedStep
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
    configureFeedback()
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
    guard !stepsScroll.isHidden, !showingConversation else { return nil }
    let point = CGPoint(x: stepsHost.bounds.width, y: (CGFloat(index) + 0.5) * CGFloat(LoopStepLayout.rowHeight))
    guard point.y >= stepsScroll.documentVisibleRect.minY,
      point.y <= stepsScroll.documentVisibleRect.maxY else { return nil }
    return CGPoint(x: bounds.width, y: convert(point, from: stepsHost).y)
  }

  private func refreshStepWires() {
    var ancestor = superview
    while let view = ancestor {
      if let canvas = view as? InfiniteCanvasNSView {
        canvas.refreshLoopBranches()
        return
      }
      ancestor = view.superview
    }
  }

  private func syncSteps() {
    let display = currentDisplay()
    let rows = role == .doc && tier != .thumbnail ? task.map { LoopStepProjection.rows($0, display: display) } ?? [] : []
    let marks = LoopStepLayout.marks(for: rows)
    stepMarks = marks
    let pointer = rows.first(where: \.isPointer)?.id
    if pointer != lastStepPointer {
      stepToReveal = pointer
      lastStepPointer = pointer
    }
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
    let showsNote = false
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
    let nativeDoc = role == .doc && tier != .thumbnail && !useHTMLReading && !showingConversation
    stepsHeight?.constant = nativeDoc ? min(112, rowHeight * CGFloat(marks.count) + noteHeight) : 0
    stepsScroll.isHidden = !nativeDoc || marks.isEmpty
    stepsHost.frame = CGRect(x: 0, y: 0, width: stepsScroll.contentSize.width,
      height: rowHeight * CGFloat(marks.count) + noteHeight)
    scrollBottom?.isActive = false
    summaryHeight?.isActive = false
    if nativeDoc { summaryHeight?.isActive = true }
    else { scrollBottom?.isActive = true }
    needsLayout = true
  }

  override func layout() {
    super.layout()
    if useHTMLReading && isMaximized { return }
    let rowHeight = CGFloat(LoopStepLayout.rowHeight)
    let width = stepsScroll.contentSize.width
    stepsHost.setFrameSize(NSSize(width: width, height: CGFloat(stepMarks.count) * rowHeight))
    for (index, label) in stepLabels.enumerated() {
      let height = label.tag == stepMarks.count ? 18 : rowHeight
      let y = label.tag == stepMarks.count ? rowHeight * CGFloat(stepMarks.count) : rowHeight * CGFloat(index)
      label.frame = CGRect(x: 0, y: y, width: width, height: height)
    }
    if let stepToReveal, let index = stepMarks.firstIndex(where: { $0.row?.id == stepToReveal }) {
      stepsHost.scrollToVisible(CGRect(x: 0, y: CGFloat(index) * rowHeight, width: width, height: rowHeight))
      self.stepToReveal = nil
    }
    let frame = currentFrame()
    if frame != readingFrame {
      applyReadingLayout(frame)
    } else if frame == .stack {
      fit(body, in: scroll)
    } else {
      layoutColumns()
    }
    if role == .doc { refreshStepWires() }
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

  private func updateMessageSurface() {
    guard role == .doc, tier != .thumbnail, let task = presentedTask() else {
      messageHost?.isHidden = true
      return
    }
    installMessageSurfaceIfNeeded(task: task)
    messageHost?.isHidden = false
    messageHost?.rootView = messageSurface(task: task)
    // The message surface replaces the native reading page. Hide the controls
    // behind it so they cannot take hit-testing or first responder away from
    // the SwiftUI composer and message cells.
    scroll.isHidden = true
    stepsScroll.isHidden = true
    columnHost.isHidden = true
    feedbackField.isHidden = true
    feedbackIntent.isHidden = true
    feedbackSend.isHidden = true
    feedbackContext.isHidden = true
    threadButton.isHidden = true
    promptField.isHidden = true
    actionButton.isHidden = true
    decisionButton.isHidden = true
    diffReader.isHidden = true
    revisions.isHidden = true
    attemptsControl.isHidden = true
    focusControl.isHidden = true
    foldButton.isHidden = true
    pinButton.isHidden = true
  }

  private func messageSurface(task: LoopTask) -> LoopMessageSurface {
    LoopMessageSurface(
      task: task, tileID: nodeID.rawValue, theme: theme,
      onFeedback: { [weak self] context, intent, text in
        guard let self, let feedback = self.onFeedback else {
          throw NSError(domain: "Mosaic.TaskLoop", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "The original agent service is not available. Your draft is kept."
          ])
        }
        try await feedback(context, intent, text)
      },
      onSelectReading: { [weak self] taskID, stepID in
        self?.onSelectReading?(taskID, stepID)
      },
      onReportIssue: { [weak self] taskID, stepID in
        self?.onReportIssue?(taskID, stepID)
      },
      primaryTitle: actionButton.isHidden ? nil : actionButton.title,
      primaryEnabled: actionButton.isEnabled,
      secondaryTitle: decisionButton.isHidden ? nil : decisionButton.title,
      onPrimaryAction: { [weak self] in self?.actionButton.performClick(nil) },
      onSecondaryAction: { [weak self] in self?.decisionButton.performClick(nil) }
    )
  }

  private func installMessageSurfaceIfNeeded(task: LoopTask) {
    guard messageHost == nil else { return }
    let host = FirstMouseHostingView(rootView: messageSurface(task: task))
    host.translatesAutoresizingMaskIntoConstraints = false
    addSubview(host, positioned: .above, relativeTo: nil)
    NSLayoutConstraint.activate([
      host.leadingAnchor.constraint(equalTo: leadingAnchor),
      host.trailingAnchor.constraint(equalTo: trailingAnchor),
      host.topAnchor.constraint(equalTo: topAnchor, constant: TileChrome.titleBarHeight(theme: theme)),
      host.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    messageHost = host
  }

  private func paint() {
    defer { updateMessageSurface() }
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
    if showingConversation {
      present(conversationBlocks(task))
      return
    }
    switch role {
    case .doc:
      if !isMaximized, tier != .thumbnail {
        let status = LoopStepProjection.current(task) ?? LoopStepProjection.reading(task)
        blocks = LoopPresentation.compactDoc(task, display: display)
        if blocks.count >= 3 {
          blocks.remove(at: 2) // Status has a dedicated first row.
          blocks.remove(at: 0) // The Goal itself establishes the reading target.
        }
        if let checks = blocks.firstIndex(where: { $0.tone == .title && $0.text == "Checks" }) {
          let next = blocks[(checks + 1)...].firstIndex { $0.tone == .title } ?? blocks.endIndex
          blocks.removeSubrange(checks..<next)
        }
        blocks.insert(LoopBlock(.current, status?.headline ?? task.phase.title), at: 0)
        if task.phase == .planning {
          blocks.insert(LoopBlock(.meta, "This is a draft; implementation cannot start yet."), at: 1)
        }
        if task.selectedRevision != task.activeRevision {
          blocks.insert(LoopBlock(.historical, "Viewing plan v\(task.selectedRevision + 1). The adopted plan is v\(task.activeRevision + 1). This page cannot approve anything; decisions stay bound to the adopted plan."), at: 0)
          blocks.append(LoopBlock(.meta, "A newer version is available."))
        }
      } else {
        blocks = LoopPresentation.doc(task, display: display)
        if LoopStepProjection.rows(task, display: display).isEmpty == false {
          blocks.removeAll { $0.tone == .step || $0.text == "Plan steps" }
        }
      }
    case .code:
      if !isMaximized && readingFocus == .overview {
        blocks = LoopPresentation.compactCode(task)
        if !blocks.contains(where: { $0.text == "Intent" }) {
          let intent = task.attempt.groups.map(\.intent).filter { !$0.isEmpty }.joined(separator: "\n\n")
          if !intent.isEmpty {
            blocks.insert(contentsOf: [LoopBlock(.title, "Intent"), LoopBlock(.body, intent)], at: min(1, blocks.count))
          }
        }
        // The overview describes the change. Source lines have their own reader.
        if let start = blocks.firstIndex(where: { $0.text == "Diff preview" }),
          let end = blocks[start...].firstIndex(where: { $0.text == "Checks" }) {
          blocks.removeSubrange(start..<end)
        } else if let start = blocks.firstIndex(where: { $0.text == "Diff preview" }) {
          blocks.removeSubrange(start..<blocks.count)
        }
        blocks.removeAll { $0.text == "Open this tile for the full diff." }
        let judgment = LoopStepProjection.reading(task)
        blocks.insert(LoopBlock(.current, judgment?.headline ?? task.phase.title), at: 0)
      } else if !isMaximized && readingFocus == .verification {
        blocks = LoopPresentation.verification(task, live: nil, display: display)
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
    if showingConversation || role == .code { return .stack }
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
    diffReader.isHidden = true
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
    if role == .code, readingFocus == .change, !showingConversation, let task = presentedTask() {
      scroll.isHidden = true
      columnHost.isHidden = true
      diffReader.isHidden = tier == .thumbnail
      let attempt = task.attempts.indices.contains(task.selectedAttempt) ? task.attempts[task.selectedAttempt] : task.attempts.last
      diffReader.configure(groups: attempt?.groups ?? [], theme: theme)
      return
    }
    switch frame {
    case .stack:
      columnHost.isHidden = true
      scroll.isHidden = !showsBody
      let origin = scroll.contentView.bounds.origin
      let keep = keepDocOffset
      keepDocOffset = false
      let rendered = attributed(zoneBlocks)
      if body.attributedString() != rendered { body.textStorage?.setAttributedString(rendered) }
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
    let show = tier != .thumbnail && role == .code && !useHTMLReading && !showingConversation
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
        font = .systemFont(ofSize: theme.fontSizeTitle, weight: .medium)
        color = theme.colors.text
      case .raw:
        font = .systemFont(ofSize: 13)
        color = theme.colors.text
      case .path:
        font = theme.fontMono
        color = theme.colors.grayText
      case .addition:
        font = theme.fontMono
        color = theme.colors.success
      case .deletion:
        font = theme.fontMono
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
    guard useHTMLReading, let task = presentedTask(),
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
    effectiveAppearance.performAsCurrentDrawingAppearance {
      host.render(html: LoopHTMLRenderer.render(doc, role: role, theme: theme))
    }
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
    guard !showingConversation else { return }
    guard let task, task.keptStep(forTile: nodeID.rawValue) == nil,
      task.showsVerification, role == .verification || role == .code else { return }
    let directory = task.directory
    let readingCode = role == .code
    let display = currentDisplay()
    refreshTask = Task { [weak self] in
      let live = await Task.detached(priority: .utility) {
        LoopGit.liveSnapshot(directory: directory)
      }.value
      guard !Task.isCancelled, let self, let task = self.task, !self.showingConversation else { return }
      if readingCode {
        if self.readingFocus == .verification, !self.isMaximized {
          self.present(LoopPresentation.verification(task, live: live, display: self.currentDisplay()))
        } else {
          self.paint()
        }
      } else {
        let blocks = self.isMaximized
          ? LoopPresentation.verification(task, live: live, display: display)
          : LoopPresentation.compactVerification(task)
        self.present(blocks)
      }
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
    paint()
  }

  private func feedbackTarget() -> LoopFeedbackContext? {
    guard let task = presentedTask() else { return nil }
    var context = LoopFeedbackContext(task: task, tileID: nodeID.rawValue, role: role)
    if role == .doc, let stepID = binding?.readingStepID { context.stepID = stepID }
    return context
  }

  private func configureFeedback() {
    let shows = tier != .thumbnail && task != nil
    for control in [feedbackField, feedbackIntent, feedbackSend, feedbackContext, threadButton] {
      control.isHidden = !shows
    }
    feedbackContext.textColor = theme.colors.grayText
    threadButton.contentTintColor = theme.colors.accent
    feedbackField.textColor = theme.colors.text
    feedbackField.backgroundColor = theme.colors.controlSurface
    guard let task = presentedTask(), let context = feedbackTarget() else { return }
    let row = LoopStepProjection.rows(task).first { $0.id == context.stepID }
    let prefix = role == .doc ? "Plan v\(context.viewedRevision + 1)" : "Step \(row?.number ?? 1) · Attempt \(task.selectedAttempt + 1)"
    let history = self.task?.keptStep(forTile: nodeID.rawValue) != nil
      || context.viewedRevision != task.activeRevision
      || task.selectedAttempt != task.attempts.count - 1
    feedbackContext.stringValue = prefix + (history ? " · Viewing history" : " · Original agent")
    feedbackContext.toolTip = "Messages stay attached to this step and the version you are reading."
    feedbackSend.isEnabled = !sendingFeedback
    feedbackIntent.isEnabled = !sendingFeedback
    threadButton.title = showingConversation ? "Back to \(role == .doc ? "goal" : "output")" : "Conversation"
    let observation = role != .doc && !history && canRecordObservation(task)
    let selectedIntent = feedbackIntent.titleOfSelectedItem
    let titles = ["Ask", "Refine", "Rewrite"] + ((observation || selectedIntent == "Observation") ? ["Observation"] : [])
    if feedbackIntent.itemTitles != titles {
      feedbackIntent.removeAllItems()
      feedbackIntent.addItems(withTitles: titles)
      if let selectedIntent, titles.contains(selectedIntent) { feedbackIntent.selectItem(withTitle: selectedIntent) }
    }
    feedbackIntent.item(withTitle: "Observation")?.isEnabled = observation
    if feedbackIntent.titleOfSelectedItem == "Observation", !observation {
      feedbackSend.isEnabled = false
      feedbackContext.stringValue = "This report changed. Your observation draft is kept."
    }
    if !feedbackField.stringValue.isEmpty, let draftContext = feedbackDraftContext, draftContext != context {
      feedbackSend.isEnabled = false
      feedbackContext.stringValue = "This page changed. Return to the draft's version or clear the draft."
    }
    // Execution decisions remain separate from sending a message.
    if role != .doc {
      promptField.isHidden = true
      actionButton.isHidden = !observation || !shows
      if observation {
        actionButton.title = "Record observation…"
        actionButton.setAccessibilityLabel("Record observation")
        actionButton.isEnabled = true
      }
    }
    if role != .doc, history {
      promptBarHeight?.constant = 28
      actionButton.isHidden = !shows
      actionButton.title = "Report problem…"
      actionButton.setAccessibilityLabel("Report a problem on this step")
      actionButton.isEnabled = true
    }
    if showingConversation {
      foldButton.isHidden = true
      pinButton.isHidden = true
      revisions.isHidden = true
      attemptsControl.isHidden = true
      focusControl.isHidden = true
    } else {
      foldButton.isHidden = !shows || role != .doc || useHTMLReading
      pinButton.isHidden = foldButton.isHidden
      revisions.isHidden = !shows || role != .doc || task.revisions.count <= 1
      attemptsControl.isHidden = !shows || role == .doc || task.attempts.count <= 1
        || self.task?.keptStep(forTile: nodeID.rawValue) != nil
    }
  }

  private func conversationBlocks(_ task: LoopTask) -> [LoopBlock] {
    let context = feedbackTarget()
    let messages = task.feedbackMessages.filter { role == .doc || $0.context.stepID == context?.stepID }
    var blocks = [LoopBlock(.title, "Conversation")]
    if messages.isEmpty {
      blocks.append(LoopBlock(.body, "Ask a question about this step, refine a detail, or request a rewrite. Questions keep the plan and execution position unchanged."))
    }
    for message in messages {
      blocks.append(LoopBlock(.current, "You · \(message.intent.rawValue.capitalized) · Plan v\(message.context.viewedRevision + 1)"))
      blocks.append(LoopBlock(.raw, message.text))
      if !message.reply.isEmpty {
        blocks.append(LoopBlock(.title, "Agent"))
        blocks.append(LoopBlock(.body, message.reply))
      } else {
        blocks.append(LoopBlock(.meta, message.status.rawValue))
      }
    }
    return blocks
  }

  private func canRecordObservation(_ task: LoopTask) -> Bool {
    guard task.selectedAttempt == task.attempts.count - 1,
      let decision = LoopStepProjection.current(task)?.decision else { return false }
    if case .limitedAccept = decision { return true }
    return false
  }

  @objc private func toggleConversation() {
    showingConversation.toggle()
    useHTMLReading = isMaximized && !showingConversation
    titleLabel.isHidden = isMaximized && useHTMLReading
    updateHTMLTopConstraint()
    paint()
    syncSteps()
    configureFeedback()
    updateHTMLReading()
    needsLayout = true
    refreshStepWires()
  }

  @objc private func feedbackSubmitted() {
    guard !sendingFeedback, let context = feedbackTarget() else { return }
    let text = feedbackField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    guard feedbackDraftContext == nil || feedbackDraftContext == context else {
      feedbackContext.stringValue = "This page changed. Return to the draft's version or clear the draft."
      return
    }
    feedbackDraftContext = context
    if feedbackIntent.titleOfSelectedItem == "Observation" {
      guard let task = presentedTask(), canRecordObservation(task), let onObserve else {
        feedbackContext.stringValue = "This report changed. Your observation draft is kept."
        return
      }
      guard onObserve(LoopDecisionContext(task), text) else {
        feedbackContext.stringValue = "This report changed. Your observation draft is kept."
        return
      }
      feedbackField.stringValue = ""
      feedbackDraftContext = nil
      feedbackContext.stringValue = "Observation recorded for this attempt"
      return
    }
    guard let onFeedback else {
      feedbackContext.stringValue = "The original agent is not connected. Your draft is kept."
      return
    }
    let intent: LoopFeedbackIntent = switch feedbackIntent.indexOfSelectedItem {
    case 1: .refine
    case 2: .rewrite
    default: .ask
    }
    sendingFeedback = true
    configureFeedback()
    Task { [weak self] in
      do {
        try await onFeedback(context, intent, text)
        guard let self else { return }
        self.sendingFeedback = false
        if self.nodeID.rawValue == context.tileID {
          if self.feedbackField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) == text {
            self.feedbackField.stringValue = ""
            self.feedbackDraftContext = nil
          }
          if !self.showingConversation { self.toggleConversation() }
          else { self.paint(); self.configureFeedback() }
        }
      } catch {
        guard let self else { return }
        self.sendingFeedback = false
        self.configureFeedback()
        self.feedbackContext.stringValue = error.localizedDescription
        self.feedbackContext.toolTip = error.localizedDescription
      }
    }
  }

  func controlTextDidChange(_ notification: Notification) {
    guard let field = notification.object as? NSTextField, field === feedbackField else { return }
    if field.stringValue.isEmpty { feedbackDraftContext = nil }
    else if feedbackDraftContext == nil { feedbackDraftContext = feedbackTarget() }
    configureFeedback()
  }

  @objc private func feedbackIntentChanged() {
    feedbackField.placeholderString = feedbackIntent.titleOfSelectedItem == "Observation"
      ? "Describe what you observed in the running feature…"
      : "Ask about this step, or describe a change…"
    configureFeedback()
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
    if role != .doc, actionButton.title == "Record observation…" {
      feedbackIntent.selectItem(withTitle: "Observation")
      feedbackField.placeholderString = "Describe what you observed in the running feature…"
      window?.makeFirstResponder(feedbackField)
      return
    }
    if role != .doc, actionButton.title == "Report problem…", let context = feedbackTarget(), let stepID = context.stepID {
      onReportIssue?(task.id, stepID)
      return
    }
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
