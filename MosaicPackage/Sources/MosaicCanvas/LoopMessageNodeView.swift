import AppKit
import MosaicComponents
import MosaicCore
import SwiftUI

/// The Goal tile's chat surface. Unlike the reading-oriented LoopNodeView, this
/// view has no native scroll/feedback controls: the SwiftUI message surface is
/// the only content below the title bar, so clicks and keyboard focus go to the
/// conversation rather than to hidden AppKit controls.
@MainActor
final class LoopMessageNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var onSelectReading: ((UUID, UUID) -> Void)?
  var onOpenNextStep: ((UUID) -> Void)?
  var onReportIssue: ((UUID, UUID) -> Void)?
  var onFeedback: ((LoopFeedbackContext, LoopFeedbackIntent, String) async throws -> Void)?
  var onAdvance: ((LoopDecisionContext) -> Void)?
  var onLimitedAccept: ((LoopDecisionContext) -> Void)?
  var onAccept: ((LoopDecisionContext) -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var task: LoopTask?
  private let titleLabel = NSTextField(labelWithString: "")
  private let summaryLabel = NSTextField(labelWithString: "")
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
  private var host: FirstMouseHostingView<LoopMessageSurface>?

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
    summaryLabel.font = theme.fontRegular
    summaryLabel.textColor = theme.colors.grayText
    summaryLabel.lineBreakMode = .byTruncatingTail
    summaryLabel.maximumNumberOfLines = 3
    summaryLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(summaryLabel)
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
      summaryLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.padding + 12),
      summaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TileChrome.padding - 12),
      summaryLabel.topAnchor.constraint(equalTo: topAnchor, constant: TileChrome.titleBarHeight(theme: theme) + 12),
    ])
    apply(node: node, tier: tier, theme: theme, task: nil, isSelected: false, isMaximized: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if let host, !host.isHidden, host.frame.contains(local) {
      return host
    }
    return super.hitTest(point)
  }

  func apply(
    node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme, task: LoopTask?,
    isSelected: Bool, isMaximized: Bool
  ) {
    nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.task = task
    titleLabel.stringValue = node.profileTitle
    titleLabel.textColor = theme.colors.text
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""
    shortcutBadge.textColor = theme.colors.tertiaryText
    layer?.backgroundColor = theme.colors.background.cgColor
    layer?.borderWidth = isSelected ? 1 : 0
    layer?.borderColor = theme.colors.accent.cgColor
    profileChrome.apply(node: node, title: titleLabel, theme: theme)
    maximizeButton.systemImage = isMaximized
      ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
    guard let task, tier != .thumbnail else {
      host?.isHidden = true
      summaryLabel.isHidden = tier != .thumbnail
      summaryLabel.stringValue = task?.adoptedPlan?.goal ?? "No plan published yet."
      return
    }
    summaryLabel.isHidden = true
    installHostIfNeeded(task: task)
    host?.isHidden = false
    host?.rootView = surface(task: task)
  }

  private func installHostIfNeeded(task: LoopTask) {
    guard host == nil else { return }
    let view = FirstMouseHostingView(rootView: surface(task: task))
    view.translatesAutoresizingMaskIntoConstraints = false
    addSubview(view)
    NSLayoutConstraint.activate([
      view.leadingAnchor.constraint(equalTo: leadingAnchor),
      view.trailingAnchor.constraint(equalTo: trailingAnchor),
      view.topAnchor.constraint(equalTo: topAnchor, constant: TileChrome.titleBarHeight(theme: theme)),
      view.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    host = view
  }

  private func surface(task: LoopTask) -> LoopMessageSurface {
    var current = task
    if current.selectedRevision != current.activeRevision {
      current.selectedRevision = current.activeRevision
    }
    let action = primaryAction(current)
    return LoopMessageSurface(
      task: current, tileID: nodeID.rawValue, theme: theme,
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
      primaryTitle: action.title,
      primaryEnabled: action.enabled,
      secondaryTitle: nil,
      onPrimaryAction: action.run,
      onSecondaryAction: {}
    )
  }

  private struct PrimaryAction {
    var title: String?
    var enabled: Bool
    var run: () -> Void
  }

  private func primaryAction(_ task: LoopTask) -> PrimaryAction {
    let decision = LoopStepProjection.current(task)?.decision
    if task.repair != nil {
      return PrimaryAction(title: "Cancel repair", enabled: true) { [weak self] in
        self?.onAdvance?(LoopDecisionContext(task))
      }
    }
    switch task.phase {
    case .planReady:
      return PrimaryAction(
        title: "Start this step",
        enabled: task.selectedRevision == task.activeRevision
      ) { [weak self] in
        self?.onOpenNextStep?(task.id)
      }
    case .awaitingReview:
      if case .accept = decision {
        return PrimaryAction(title: "Accept", enabled: true) { [weak self] in
          self?.onAccept?(LoopDecisionContext(task))
        }
      }
      if case .limitedAccept = decision {
        return PrimaryAction(title: "Accept with limit", enabled: true) { [weak self] in
          self?.onLimitedAccept?(LoopDecisionContext(task))
        }
      }
      return PrimaryAction(title: "Continue", enabled: true) { [weak self] in
        self?.onAdvance?(LoopDecisionContext(task))
      }
    case .paused:
      return PrimaryAction(title: "Resume", enabled: true) { [weak self] in
        self?.onAdvance?(LoopDecisionContext(task))
      }
    default:
      return PrimaryAction(title: nil, enabled: false, run: {})
    }
  }
}
