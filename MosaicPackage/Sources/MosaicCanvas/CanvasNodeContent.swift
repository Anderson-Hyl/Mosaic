import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public protocol CanvasNodeContentFactory: AnyObject {
  func makeContentView(for node: CanvasNode, tier: NodeRenderTier) -> NSView
  func updateContentView(_ view: NSView, node: CanvasNode, tier: NodeRenderTier)
  func supplementaryState(for node: CanvasNode) -> CanvasNodeSupplementaryState
}

/// Content stored outside CanvasNode must participate in the host's update
/// cache too. Otherwise an unchanged tile can keep displaying an old task.
public struct CanvasNodeSupplementaryState: Equatable {
  public var loopArmed = false
  public var loopTask: LoopTask?

  public init(loopArmed: Bool = false, loopTask: LoopTask? = nil) {
    self.loopArmed = loopArmed
    self.loopTask = loopTask
  }
}

public extension CanvasNodeContentFactory {
  func supplementaryState(for node: CanvasNode) -> CanvasNodeSupplementaryState { .init() }
}

@MainActor
public final class DefaultCanvasNodeContentFactory: CanvasNodeContentFactory {
  public var theme: MosaicTheme = .standard
  /// Selection is passed through the factory so content views can style their
  /// own borders without the host view drawing a second one on top.
  public var selection: Set<CanvasNodeID> = []
  public var onNoteContentChange: ((CanvasNodeID, String) -> Void)?
  public var onNoteEndEditing: ((CanvasNodeID) -> Void)?
  /// A swatch on a sticky tile was clicked.
  public var onStickyColorChange: ((CanvasNodeID, StickyColor) -> Void)?
  /// A tile rewrote durable configuration that rides in `content` (files,
  /// git, rain intensity). Same debounced persist path a note's typing takes.
  public var onFilesStateChange: ((CanvasNodeID, String) -> Void)?
  public var onPathFocused: ((CanvasNodeID, String) -> Void)?
  public var gitPlacementContext: ((CanvasNodeID) -> GitPlacementContext)?
  public var onGitFollowContainer: ((CanvasNodeID) -> Void)?
  public var onGitMoveIntoWorkspace: ((CanvasNodeID, UUID) -> Void)?
  public var onGitBindContainer: ((CanvasNodeID) -> Void)?
  /// Folder a terminal on this node should open in, resolved from its explicit
  /// workspace id and the room directory. Nil means this is a free tile.
  public var workingDirectoryForNode: ((CanvasNodeID) -> String?)?
  /// Session ids stored on other agent tiles, used so Codex adoption
  /// does not bind two tiles to the same conversation.
  public var boundAgentSessionIDs: (() -> Set<UUID>)?
  /// The tile currently shown large. Threaded through like `selection`, so a
  /// content view can swap its maximize button for a restore one.
  public var maximizedNodeID: CanvasNodeID?
  public var onNodeMaximizeToggleRequested: ((CanvasNodeID) -> Void)?
  public var onNodeCloseRequested: ((CanvasNodeID) -> Void)?
  /// The gear on a tile's title bar: opens the tile-settings menu.
  public var onNodeSettingsRequested: ((CanvasNodeID) -> Void)?
  /// A window-stream tile asking for the window picker. The picker is a sheet
  /// over the whole window, so it is presented above the canvas.
  public var onNodeChooseWindowRequested: ((CanvasNodeID) -> Void)?
  /// Address-bar Return on a web tile: durable homepage rewrite.
  public var onWebAddressSubmitted: ((CanvasNodeID, WebAddress) -> Void)?
  /// A web tile handing the keyboard back (Esc from page or address bar).
  public var onWebEndEditing: ((CanvasNodeID) -> Void)?
  /// Something was put on the pasteboard from a tile (copy buttons).
  public var onCopiedToPasteboard: (() -> Void)?
  public var loopTasks: [UUID: LoopTask] = [:]
  public var onLoopRevisionSelected: ((UUID, Int) -> Void)?
  public var onLoopRevisionHeld: ((UUID, Int) -> Void)?
  public var onLoopCollapseToggled: ((UUID) -> Void)?
  public var onLoopPinToggled: ((UUID) -> Void)?
  public var onLoopReadingSelected: ((UUID, UUID) -> Void)?
  public var onLoopNextStepOpened: ((UUID) -> Void)?
  public var onLoopIssueReportRequested: ((UUID, UUID) -> Void)?
  public var onLoopDependenciesEditRequested: ((UUID, UUID) -> Void)?
  public var onLoopKeyEditRequested: ((UUID, UUID) -> Void)?
  public var onLoopIssueDeferred: ((UUID, UUID) -> Void)?
  public var onLoopStartRepair: ((UUID, UUID) -> Void)?
  public var onLoopStartRecheck: ((UUID, UUID) -> Void)?
  public var onLoopRepairCancelled: ((UUID) -> Void)?
  public var onLoopAttemptSelected: ((UUID, Int) -> Void)?
  public var onLoopFeedback: ((LoopFeedbackContext, LoopFeedbackIntent, String) async throws -> Void)?
  public var onLoopRetry: ((LoopDecisionContext, String) -> Void)?
  public var onLoopAbandon: ((UUID, String) -> Void)?
  public var onLoopAdvance: ((LoopDecisionContext) -> Void)?
  public var onLoopLimitedAccept: ((LoopDecisionContext) -> Void)?
  public var onLoopAccept: ((LoopDecisionContext) -> Void)?
  public var onLoopReuseRecord: ((LoopDecisionContext) -> Void)?
  public var onLoopObserve: ((LoopDecisionContext, String) -> Bool)?
  public var onLoopRestore: ((UUID) -> Void)?
  public var loopArmed: Set<UUID> = []
  public var onLoopArmToggled: ((CanvasNodeID, Bool) -> Void)?

  public func supplementaryState(for node: CanvasNode) -> CanvasNodeSupplementaryState {
    .init(
      loopArmed: loopArmed.contains(node.id.rawValue),
      loopTask: LoopTileBinding.parse(content: node.content).flatMap { loopTasks[$0.taskID] }
    )
  }
  /// Terminal sessions outlive the views that show them, so the store is passed
  /// in from above the canvas rather than created here.
  public let terminalSessions: TerminalSessionStore
  /// Capture sessions for window-stream tiles. Owned above the canvas for the
  /// same reason, though its lifetime rule is different — see the store.
  public let windowStreams: WindowStreamSessionStore
  /// Web pages for web tiles. Same lifetime rule as terminals: the page holds
  /// scroll position and form state only Mosaic has.
  public let webSessions: WebSessionStore
  /// Expansion state for files tiles, which must survive a canvas rebuild.
  public let filesSessions: FilesSessionStore

  public init(
    theme: MosaicTheme = .standard,
    terminalSessions: TerminalSessionStore = TerminalSessionStore(),
    windowStreams: WindowStreamSessionStore = WindowStreamSessionStore(),
    webSessions: WebSessionStore = WebSessionStore(),
    filesSessions: FilesSessionStore = FilesSessionStore()
  ) {
    self.theme = theme
    self.terminalSessions = terminalSessions
    self.windowStreams = windowStreams
    self.webSessions = webSessions
    self.filesSessions = filesSessions
  }

  public func makeContentView(for node: CanvasNode, tier: NodeRenderTier) -> NSView {
    switch node.kind {
    case .note:
      let view = NoteNodeView(node: node, tier: tier, theme: theme)
      view.onContentChange = { [weak self] id, content in
        self?.onNoteContentChange?(id, content)
      }
      view.onEndEditing = { [weak self] id in
        self?.onNoteEndEditing?(id)
      }
      view.onCopied = { [weak self] in
        self?.onCopiedToPasteboard?()
      }
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      return view
    case .sticky:
      let view = StickyNodeView(node: node, tier: tier, theme: theme)
      view.onContentChange = { [weak self] id, content in
        self?.onNoteContentChange?(id, content)
      }
      view.onEndEditing = { [weak self] id in
        self?.onNoteEndEditing?(id)
      }
      view.onColorChange = { [weak self] id, color in
        self?.onStickyColorChange?(id, color)
      }
      view.onCopied = { [weak self] in
        self?.onCopiedToPasteboard?()
      }
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      return view
    case .text:
      let view = TextNodeView(node: node, tier: tier, theme: theme)
      view.onRequestSettings = { [weak self] in self?.onNodeSettingsRequested?(node.id) }
      view.onContentChange = { [weak self] id, content in
        self?.onNoteContentChange?(id, content)
      }
      view.onEndEditing = { [weak self] id in
        self?.onNoteEndEditing?(id)
      }
      return view
    case .files:
      let view = FilesNodeView(node: node, tier: tier, theme: theme, sessions: filesSessions)
      view.workingDirectory = { [weak self] id in
        self?.workingDirectoryForNode?(id)
      }
      view.onStateChange = { [weak self] id, content in
        self?.onFilesStateChange?(id, content)
      }
      view.onPathFocused = { [weak self] id, path in
        self?.onPathFocused?(id, path)
      }
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      return view
    case .rain:
      let view = RainNodeView(node: node, tier: tier, theme: theme)
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      return view
    case .drops:
      let view = ParticleNodeView(node: node, tier: tier, theme: theme)
      view.onWeatherChange = { [weak self] id, weather in
        self?.onFilesStateChange?(id, weather.contentValue)
      }
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      return view
    case .noise:
      let view = NoiseNodeView(node: node, tier: tier, theme: theme)
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      return view
    case .git:
      let view = GitNodeView(node: node, tier: tier, theme: theme)
      view.defaultDirectory = filesSessions.defaultDirectory
      view.workingDirectory = { [weak self] id in
        self?.workingDirectoryForNode?(id)
      }
      view.placementContext = { [weak self] id in
        self?.gitPlacementContext?(id) ?? GitPlacementContext()
      }
      view.onStateChange = { [weak self] id, content in
        self?.onFilesStateChange?(id, content)
      }
      view.onPathFocused = { [weak self] id, path in
        self?.onPathFocused?(id, path)
      }
      view.onFollowContainer = { [weak self] id in
        self?.onGitFollowContainer?(id)
      }
      view.onMoveIntoWorkspace = { [weak self] id, workspaceID in
        self?.onGitMoveIntoWorkspace?(id, workspaceID)
      }
      view.onBindContainer = { [weak self] id in
        self?.onGitBindContainer?(id)
      }
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      return view
    case .terminal, .agent:
      if ManagedAgentConfiguration.parse(node.content) != nil {
        let managed = ManagedAgentNodeView(node: node, armed: loopArmed.contains(node.id.rawValue))
        managed.onClose = { [weak self] in self?.onNodeCloseRequested?(node.id) }
        managed.onMaximize = { [weak self] in self?.onNodeMaximizeToggleRequested?(node.id) }
        managed.onLoopChanged = { [weak self] enabled in self?.onLoopArmToggled?(node.id, enabled) }
        return managed
      }
      let terminal = TerminalNodeView(
        node: node,
        tier: tier,
        theme: theme,
        sessions: terminalSessions
      )
      terminal.workingDirectory = { [weak self] id in
        self?.workingDirectoryForNode?(id)
      }
      terminal.boundSessionIDs = { [weak self] in
        self?.boundAgentSessionIDs?() ?? []
      }
      terminal.onSessionBound = { [weak self] content in
        self?.onFilesStateChange?(node.id, content)
      }
      terminal.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      terminal.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      terminal.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      terminal.onLoopArmToggled = { [weak self] enabled in
        self?.onLoopArmToggled?(node.id, enabled)
      }
      terminal.loopArmed = loopArmed.contains(node.id.rawValue)
      return terminal
    case .code:
      let view = CodeNodeView(node: node, tier: tier, theme: theme)
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      view.onCopied = { [weak self] in
        self?.onCopiedToPasteboard?()
      }
      return view
    case .image:
      let view = ImageNodeView(node: node, tier: tier, theme: theme)
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      return view
    case .windowStream:
      let stream = WindowStreamNodeView(
        node: node,
        tier: tier,
        theme: theme,
        sessions: windowStreams
      )
      stream.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      stream.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      stream.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      stream.onRequestChooseWindow = { [weak self] in
        self?.onNodeChooseWindowRequested?(node.id)
      }
      return stream
    case .web:
      let web = WebNodeView(
        node: node,
        tier: tier,
        theme: theme,
        sessions: webSessions
      )
      web.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      web.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      web.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      web.onAddressSubmitted = { [weak self] address in
        self?.onWebAddressSubmitted?(node.id, address)
      }
      web.onEndEditing = { [weak self] in
        self?.onWebEndEditing?(node.id)
      }
      return web
    case .loopDoc:
      let view = LoopMessageNodeView(node: node, tier: tier, theme: theme)
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      view.onSelectReading = { [weak self] taskID, stepID in
        self?.onLoopReadingSelected?(taskID, stepID)
      }
      view.onOpenNextStep = { [weak self] taskID in
        self?.onLoopNextStepOpened?(taskID)
      }
      view.onReportIssue = { [weak self] taskID, stepID in
        self?.onLoopIssueReportRequested?(taskID, stepID)
      }
      view.onFeedback = { [weak self] context, intent, text in
        guard let feedback = self?.onLoopFeedback else {
          throw NSError(domain: "Mosaic.TaskLoop", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "The original agent service is not available. Your draft is kept."
          ])
        }
        try await feedback(context, intent, text)
      }
      view.onAdvance = { [weak self] taskID in self?.onLoopAdvance?(taskID) }
      view.onLimitedAccept = { [weak self] taskID in self?.onLoopLimitedAccept?(taskID) }
      view.onAccept = { [weak self] taskID in self?.onLoopAccept?(taskID) }
      return view
    case .loopCode, .loopVerification:
      let view = LoopNodeView(node: node, tier: tier, theme: theme)
      view.onRequestToggleMaximize = { [weak self] in
        self?.onNodeMaximizeToggleRequested?(node.id)
      }
      view.onRequestClose = { [weak self] in
        self?.onNodeCloseRequested?(node.id)
      }
      view.onRequestSettings = { [weak self] in
        self?.onNodeSettingsRequested?(node.id)
      }
      view.onSelectRevision = { [weak self] taskID, index in
        self?.onLoopRevisionSelected?(taskID, index)
      }
      view.onHoldRevision = { [weak self] taskID, index in
        self?.onLoopRevisionHeld?(taskID, index)
      }
      view.onToggleCollapsed = { [weak self] taskID in
        self?.onLoopCollapseToggled?(taskID)
      }
      view.onTogglePinned = { [weak self] taskID in
        self?.onLoopPinToggled?(taskID)
      }
      view.onSelectReading = { [weak self] taskID, stepID in
        self?.onLoopReadingSelected?(taskID, stepID)
      }
      view.onOpenNextStep = { [weak self] taskID in
        self?.onLoopNextStepOpened?(taskID)
      }
      view.onReportIssue = { [weak self] taskID, stepID in
        self?.onLoopIssueReportRequested?(taskID, stepID)
      }
      view.onEditKey = { [weak self] taskID, stepID in
        self?.onLoopKeyEditRequested?(taskID, stepID)
      }
      view.onEditDependencies = { [weak self] taskID, stepID in
        self?.onLoopDependenciesEditRequested?(taskID, stepID)
      }
      view.onDeferIssue = { [weak self] taskID, issueID in
        self?.onLoopIssueDeferred?(taskID, issueID)
      }
      view.onStartRepair = { [weak self] taskID, issueID in
        self?.onLoopStartRepair?(taskID, issueID)
      }
      view.onStartRecheck = { [weak self] taskID, stepID in
        self?.onLoopStartRecheck?(taskID, stepID)
      }
      view.onCancelRepair = { [weak self] taskID in
        self?.onLoopRepairCancelled?(taskID)
      }
      view.onSelectAttempt = { [weak self] taskID, index in
        self?.onLoopAttemptSelected?(taskID, index)
      }
      view.onFeedback = { [weak self] context, intent, text in
        guard let feedback = self?.onLoopFeedback else {
          throw NSError(domain: "Mosaic.TaskLoop", code: 1, userInfo: [NSLocalizedDescriptionKey: "The original agent service is not available. Your draft is kept."])
        }
        try await feedback(context, intent, text)
      }
      view.onRetry = { [weak self] taskID, prompt in
        self?.onLoopRetry?(taskID, prompt)
      }
      view.onAbandon = { [weak self] taskID, prompt in
        self?.onLoopAbandon?(taskID, prompt)
      }
      view.onAdvance = { [weak self] taskID in self?.onLoopAdvance?(taskID) }
      view.onLimitedAccept = { [weak self] taskID in self?.onLoopLimitedAccept?(taskID) }
      view.onAccept = { [weak self] taskID in self?.onLoopAccept?(taskID) }
      view.onReuseRecord = { [weak self] taskID in self?.onLoopReuseRecord?(taskID) }
      view.onObserve = { [weak self] taskID, text in self?.onLoopObserve?(taskID, text) ?? false }
      view.onRestore = { [weak self] taskID in
        self?.onLoopRestore?(taskID)
      }
      return view
    // `.agent` is a terminal above: an agent tile is a shell with an agent
    // running in it, not a kind of view of its own.
    case .placeholder:
      let view = PlaceholderNodeView(frame: .zero)
      view.onRequestSettings = { [weak self] in self?.onNodeSettingsRequested?(node.id) }
      updateContentView(view, node: node, tier: tier)
      return view
    }
  }

  public func updateContentView(_ view: NSView, node: CanvasNode, tier: NodeRenderTier) {
    if let managed = view as? ManagedAgentNodeView {
      managed.apply(node: node, armed: loopArmed.contains(node.id.rawValue))
      return
    }
    if let note = view as? NoteNodeView {
      note.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let sticky = view as? StickyNodeView {
      sticky.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let text = view as? TextNodeView {
      text.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let files = view as? FilesNodeView {
      files.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let rain = view as? RainNodeView {
      rain.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let particles = view as? ParticleNodeView {
      particles.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let noise = view as? NoiseNodeView {
      noise.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let git = view as? GitNodeView {
      git.defaultDirectory = filesSessions.defaultDirectory
      git.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let terminal = view as? TerminalNodeView {
      terminal.loopArmed = loopArmed.contains(node.id.rawValue)
      terminal.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let code = view as? CodeNodeView {
      code.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let image = view as? ImageNodeView {
      image.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let stream = view as? WindowStreamNodeView {
      stream.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let web = view as? WebNodeView {
      web.apply(
        node: node,
        tier: tier,
        theme: theme,
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let loop = view as? LoopNodeView {
      let taskID = LoopTileBinding.parse(content: node.content)?.taskID
      loop.apply(
        node: node,
        tier: tier,
        theme: theme,
        task: taskID.flatMap { loopTasks[$0] },
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    if let loop = view as? LoopMessageNodeView {
      let taskID = LoopTileBinding.parse(content: node.content)?.taskID
      loop.apply(
        node: node,
        tier: tier,
        theme: theme,
        task: taskID.flatMap { loopTasks[$0] },
        isSelected: selection.contains(node.id),
        isMaximized: node.id == maximizedNodeID
      )
      return
    }
    guard let view = view as? PlaceholderNodeView else { return }
    view.apply(node: node, tier: tier, theme: theme, isSelected: selection.contains(node.id))
  }

  /// Hands the keyboard to a focused tile — caret for notes, shell for terminals.
  public func beginEditing(_ view: NSView) {
    (view as? NoteNodeView)?.beginEditing()
    (view as? StickyNodeView)?.beginEditing()
    (view as? TextNodeView)?.beginEditing()
    (view as? TerminalNodeView)?.beginEditing()
    (view as? WebNodeView)?.beginEditing()
  }
}

@MainActor
final class PlaceholderNodeView: NSView {
  var onRequestSettings: (() -> Void)?
  private let profileChrome = TileProfileChrome()
  private let settingsButton = TileTitleBarButton(systemImage: "gearshape", accessibilityLabel: "Tile Settings")
  private let titleLabel = NSTextField(labelWithString: "")
  private let kindLabel = NSTextField(labelWithString: "")
  private let tierLabel = NSTextField(labelWithString: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = MosaicTheme.standard.cornerRadiusMedium
    layer?.borderWidth = 1

    titleLabel.font = MosaicTheme.standard.fontHeadline
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1

    kindLabel.font = .systemFont(
      ofSize: MosaicTheme.standard.fontSizeCaption,
      weight: .medium
    )

    tierLabel.font = MosaicTheme.standard.fontCaption
    settingsButton.translatesAutoresizingMaskIntoConstraints = false
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    addSubview(settingsButton)

    for label in [titleLabel, kindLabel, tierLabel] {
      label.translatesAutoresizingMaskIntoConstraints = false
      addSubview(label)
    }

    NSLayoutConstraint.activate([
      profileChrome.titleLeadingConstraint(title: titleLabel, in: self, padding: 12),
      titleLabel.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -6),
      settingsButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      kindLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      kindLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      kindLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),

      tierLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      tierLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      tierLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme, isSelected: Bool = false) {
    titleLabel.stringValue = node.title
    profileChrome.apply(node: node, title: titleLabel, theme: theme)
    settingsButton.isHidden = tier == .thumbnail
    settingsButton.apply(tint: theme.colors.grayText)
    titleLabel.textColor = theme.colors.text
    kindLabel.stringValue = node.kind.rawValue.capitalized
    kindLabel.textColor = theme.colors.grayText
    tierLabel.stringValue = tierLabelText(tier)
    tierLabel.textColor = theme.colors.tertiaryText

    let isThumbnail = tier == .thumbnail
    kindLabel.isHidden = isThumbnail
    tierLabel.isHidden = isThumbnail

    withEffectiveAppearance {
      TileSelectionChrome.apply(
        to: layer,
        theme: theme,
        tier: tier,
        isSelected: isSelected
      )
    }
  }

  private func tierLabelText(_ tier: NodeRenderTier) -> String {
    switch tier {
    case .thumbnail: "Thumbnail"
    case .preview: "Preview"
    case .live: "Live"
    }
  }
}
