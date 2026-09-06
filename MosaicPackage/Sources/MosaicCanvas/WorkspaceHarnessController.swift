import AppKit
import MosaicComponents
import MosaicCore

/// Presentation-only rollout switch for the workspace canvas.
///
/// The legacy rectangle renderer remains the default. Harness mode projects
/// explicit workspace membership and owns hub/wire pointer interactions.
public enum WorkspaceRendererMode: String, Equatable, Sendable {
  case legacyRegions
  case harness
}

/// One view-space command consumed by the harness' single Core Graphics pass.
public struct WorkspaceHarnessWireCommand {
  public var curve: CubicBezier
  public var color: CGColor
  public var lineWidth: CGFloat
  public var isWaiting: Bool

  public init(
    curve: CubicBezier,
    color: CGColor,
    lineWidth: CGFloat,
    isWaiting: Bool = false
  ) {
    self.curve = curve
    self.color = color
    self.lineWidth = lineWidth
    self.isWaiting = isWaiting
  }
}

/// Batch wire renderer. The layer owns no per-wire layer/view objects: each
/// projection is a value command list rendered in one Core Graphics display.
public final class WorkspaceHarnessLayer: CALayer {
  private var commands: [WorkspaceHarnessWireCommand] = []
  private var drawingScale: CGFloat = 2
  private(set) public var displayPassCount = 0

  public override init() {
    super.init()
    contentsScale = drawingScale
    needsDisplayOnBoundsChange = true
    name = "mosaic.workspaceHarness.wires"
  }

  public override init(layer: Any) {
    if let other = layer as? WorkspaceHarnessLayer {
      commands = other.commands
      drawingScale = other.drawingScale
      displayPassCount = other.displayPassCount
    }
    super.init(layer: layer)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func setCommands(_ commands: [WorkspaceHarnessWireCommand], scale: CGFloat) {
    self.commands = commands
    drawingScale = max(1, scale)
    contentsScale = drawingScale
    setNeedsDisplay()
  }

  public func clearCommands() {
    guard !commands.isEmpty else { return }
    commands.removeAll(keepingCapacity: true)
    setNeedsDisplay()
  }

  public var commandCount: Int { commands.count }
  public var commandsForTesting: [WorkspaceHarnessWireCommand] { commands }

  public override func draw(in context: CGContext) {
    displayPassCount += 1
    context.saveGState()
    defer { context.restoreGState() }
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.setLineCap(.round)
    for command in commands {
      let path = CGMutablePath()
      path.move(to: cgPoint(command.curve.start))
      path.addCurve(
        to: cgPoint(command.curve.end),
        control1: cgPoint(command.curve.control1),
        control2: cgPoint(command.curve.control2)
      )
      context.addPath(path)
      context.setStrokeColor(command.color)
      context.setLineWidth(max(1, command.lineWidth))
      context.strokePath()
    }
  }

  private func cgPoint(_ point: CanvasPoint) -> CGPoint {
    CGPoint(x: point.x, y: point.y)
  }
}

enum WorkspaceWireInk {
  static let lineWidth: CGFloat = 1.5
  static let differentiatedWaitingLineWidth: CGFloat = 3
  static let expandedOpacity: CGFloat = 0.75
  static let waitingOpacity: CGFloat = 0.9
  static let collapsedOpacity: CGFloat = 0.35
  static let idleOpacity: CGFloat = 0.45
  static let exitedOpacity: CGFloat = 0.35

  static var differentiatesWithoutColor: Bool {
    NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
  }
}

public struct WorkspaceFootprintCommand {
  public var rect: CGRect
  public var color: CGColor

  public init(rect: CGRect, color: CGColor) {
    self.rect = rect
    self.color = color
  }
}

/// Overview's passive member silhouettes share one draw pass. They are never
/// controls and never instantiate tile content.
public final class WorkspaceFootprintLayer: CALayer {
  private var commands: [WorkspaceFootprintCommand] = []
  private var drawingScale: CGFloat = 2

  public override init() {
    super.init()
    name = "mosaic.workspaceHarness.footprints"
    needsDisplayOnBoundsChange = true
  }

  public override init(layer: Any) {
    if let other = layer as? WorkspaceFootprintLayer {
      commands = other.commands
      drawingScale = other.drawingScale
    }
    super.init(layer: layer)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public var commandCount: Int { commands.count }

  public func setCommands(_ commands: [WorkspaceFootprintCommand], scale: CGFloat) {
    self.commands = commands
    drawingScale = max(1, scale)
    contentsScale = drawingScale
    setNeedsDisplay()
  }

  public func clearCommands() {
    guard !commands.isEmpty else { return }
    commands.removeAll(keepingCapacity: true)
    setNeedsDisplay()
  }

  public override func draw(in context: CGContext) {
    context.saveGState()
    defer { context.restoreGState() }
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    for command in commands {
      context.setFillColor(command.color)
      context.fill(command.rect)
    }
  }
}

public enum WorkspaceHubViewMode: Equatable, Sendable {
  case collapsed
  case expanded
  case foldedCollapsed
  case foldedExpanded
  case thumbnail
  case foldedThumbnail
  case overview

  var isExpanded: Bool { self == .expanded || self == .foldedExpanded }
  var isFolded: Bool {
    self == .foldedCollapsed || self == .foldedExpanded || self == .foldedThumbnail
  }
  var isCompact: Bool { !isExpanded && self != .overview }
}

public struct WorkspaceHubPortPresentation: Equatable, Sendable {
  public var nodeID: CanvasNodeID
  public var title: String
  public var shortcutDigit: Int?
  public var center: CGPoint
  public var edge: PortEdge?
  public var lamp: WorkspacePortLampKind
  public var isWaiting: Bool
  public var isRevealed: Bool
  public var isDirectoryLagging: Bool
  public var isFocused: Bool
  public var isArmed: Bool

  public init(
    nodeID: CanvasNodeID,
    title: String = "Workspace member",
    shortcutDigit: Int? = nil,
    center: CGPoint,
    edge: PortEdge? = nil,
    lamp: WorkspacePortLampKind = .idle,
    isWaiting: Bool,
    isRevealed: Bool,
    isDirectoryLagging: Bool = false,
    isFocused: Bool = false,
    isArmed: Bool = false
  ) {
    self.nodeID = nodeID
    self.title = title
    self.shortcutDigit = shortcutDigit
    self.center = center
    self.edge = edge
    self.lamp = lamp
    self.isWaiting = isWaiting
    self.isRevealed = isRevealed
    self.isDirectoryLagging = isDirectoryLagging
    self.isFocused = isFocused
    self.isArmed = isArmed
  }
}

@MainActor
private final class WorkspaceVacantPortControl: NSView {
  var onDragBegan: (() -> Void)?
  var onDragChanged: ((CGPoint) -> Void)?
  var onDragEnded: ((CGPoint) -> Void)?
  var onDragCancelled: (() -> Void)?

  private let socketLayer = CAShapeLayer()
  private let seatLayer = CAShapeLayer()
  private var downWindowPoint: CGPoint?
  private var dragStarted = false
  private var theme = MosaicTheme.standard
  private var accent = MosaicRGBA(red: 0.2, green: 0.45, blue: 0.8, alpha: 1)
  private let dragSlop: CGFloat = 3

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false
    socketLayer.name = "mosaic.workspacePort.socket"
    seatLayer.name = "mosaic.workspacePort.socketSeat"
    layer?.addSublayer(socketLayer)
    layer?.addSublayer(seatLayer)
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  func update(accent: MosaicRGBA, theme: MosaicTheme, label: String) {
    self.accent = accent
    self.theme = theme
    setAccessibilityLabel(label)
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    socketLayer.contentsScale = scale
    seatLayer.contentsScale = scale
    socketLayer.frame = bounds
    seatLayer.frame = bounds
    WorkspacePortLampChrome.paintSocket(
      ring: socketLayer,
      dot: seatLayer,
      at: CGPoint(x: bounds.midX, y: bounds.midY),
      theme: theme,
      accent: accent
    )
    CATransaction.commit()
  }

  override func mouseDown(with event: NSEvent) {
    downWindowPoint = event.locationInWindow
    dragStarted = false
  }

  override func mouseDragged(with event: NSEvent) {
    guard let downWindowPoint else { return }
    let current = event.locationInWindow
    let delta = CGPoint(x: current.x - downWindowPoint.x, y: current.y - downWindowPoint.y)
    if !dragStarted, hypot(delta.x, delta.y) > dragSlop {
      dragStarted = true
      onDragBegan?()
    }
    if dragStarted { onDragChanged?(current) }
  }

  override func mouseUp(with event: NSEvent) {
    let current = event.locationInWindow
    defer {
      downWindowPoint = nil
      dragStarted = false
    }
    if dragStarted {
      onDragEnded?(current)
    }
  }

  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 {
      cancelIfNeeded()
      return
    }
    super.keyDown(with: event)
  }

  func cancelIfNeeded() {
    guard downWindowPoint != nil || dragStarted else { return }
    onDragCancelled?()
    downWindowPoint = nil
    dragStarted = false
  }
}

@MainActor
private final class WorkspaceQuickAddButton: NSButton {
  private var theme = MosaicTheme.standard
  private var hovering = false

  init(title: String) {
    super.init(frame: .zero)
    self.title = title
    wantsLayer = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func applyChrome(theme: MosaicTheme) {
    self.theme = theme
    font = theme.fontCaption
    layer?.cornerRadius = theme.cornerRadiusSmall
    layer?.borderWidth = 0
    layer?.borderColor = nil
    paintHoverState()
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: bounds,
        options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  override func mouseEntered(with event: NSEvent) {
    hovering = true
    paintHoverState()
  }

  override func mouseExited(with event: NSEvent) {
    hovering = false
    paintHoverState()
  }

  private func paintHoverState() {
    contentTintColor = hovering ? theme.colors.text : theme.colors.grayText
    layer?.backgroundColor = hovering
      ? MosaicPalette.color(MosaicPalette.slate300, alpha: theme.alphaHover).cgColor
      : NSColor.clear.cgColor
  }
}

@MainActor
private final class WorkspaceMemberControl: NSButton {
  var nodeID: CanvasNodeID?
  var onPress: ((CanvasNodeID) -> Void)?
  var onHover: ((CanvasNodeID?) -> Void)?
  var onShowMenu: ((CanvasNodeID, NSEvent) -> Void)?

  private let lampLayer = CAShapeLayer()
  private let haloLayer = CAShapeLayer()
  private let ringLayer = CAShapeLayer()
  private let chipLabel = NSTextField(labelWithString: "")
  private let digitLabel = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard
  private var accent = MosaicRGBA(red: 0.2, green: 0.45, blue: 0.8, alpha: 1)
  private var lamp: WorkspacePortLampKind = .idle
  private var showsChipChrome = false
  private var showsFacingDigit = false
  private var usesCollapsedLamp = false
  private var edge: PortEdge?
  private var lampCenter: CGPoint = .zero
  private var externalHover = false
  private var isPointerInside = false
  private var isKeyFocused = false
  private var isArmedTarget = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false
    target = self
    action = #selector(pressed)
    isBordered = false
    bezelStyle = .inline
    title = ""
    image = nil
    font = .systemFont(ofSize: MosaicTheme.standard.fontSizeCaption, weight: .semibold)
    focusRingType = .exterior
    haloLayer.name = "mosaic.workspacePort.halo"
    lampLayer.name = "mosaic.workspacePort.lamp"
    ringLayer.name = "mosaic.workspacePort.ring"
    layer?.addSublayer(haloLayer)
    layer?.addSublayer(lampLayer)
    layer?.addSublayer(ringLayer)
    for label in [chipLabel, digitLabel] {
      label.lineBreakMode = .byTruncatingTail
      label.maximumNumberOfLines = 1
      label.isHidden = true
      addSubview(label)
    }
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(
    lamp: WorkspacePortLampKind,
    title: String,
    shortcutDigit: Int?,
    accent: MosaicRGBA,
    theme: MosaicTheme,
    chipChrome: Bool,
    waitingChip: Bool,
    edge: PortEdge? = nil,
    facingDigit: Bool = false,
    hovered: Bool = false,
    armed: Bool = false,
    collapsedLamp: Bool = false
  ) {
    self.lamp = lamp
    self.accent = accent
    self.theme = theme
    showsChipChrome = chipChrome
    showsFacingDigit = facingDigit && !chipChrome
    usesCollapsedLamp = collapsedLamp && !chipChrome
    externalHover = hovered
    isArmedTarget = armed
    self.edge = edge
    let digit = shortcutDigit.map { "⌘\($0)" }
    if chipChrome {
      let name = title.isEmpty ? "Member" : title
      chipLabel.stringValue = digit.map { "\(name)  \($0)" } ?? name
      chipLabel.font = theme.fontCaption
      chipLabel.textColor = waitingChip ? theme.colors.waiting : theme.colors.text
      chipLabel.isHidden = false
      digitLabel.isHidden = true
      layer?.cornerRadius = theme.cornerRadiusSmall
      layer?.backgroundColor = waitingChip
        ? theme.colors.waitingMuted.cgColor
        : theme.colors.controlSurface.cgColor
      layer?.borderWidth = 1
      layer?.borderColor = waitingChip
        ? theme.colors.waiting.cgColor
        : theme.colors.subtleBorder.cgColor
    } else if showsFacingDigit, let digit {
      chipLabel.isHidden = true
      digitLabel.stringValue = digit
      digitLabel.font = theme.fontMono
      digitLabel.alignment = .center
      digitLabel.textColor = theme.colors.tertiaryText
      digitLabel.isHidden = false
      layer?.cornerRadius = 0
      layer?.backgroundColor = nil
      layer?.borderWidth = 0
      layer?.borderColor = nil
    } else {
      chipLabel.isHidden = true
      chipLabel.stringValue = ""
      digitLabel.isHidden = true
      digitLabel.stringValue = ""
      layer?.cornerRadius = 0
      layer?.backgroundColor = nil
      layer?.borderWidth = 0
      layer?.borderColor = nil
    }
    paintLamp()
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let side = WorkspacePortLampChrome.boxSide
    if showsChipChrome {
      let lampX = theme.spacingS
      lampCenter = CGPoint(x: lampX + side / 2, y: bounds.midY)
      chipLabel.frame = CGRect(
        x: lampX + side + theme.spacingXS,
        y: 0,
        width: max(0, bounds.width - lampX - side - theme.spacingS),
        height: bounds.height
      )
      digitLabel.frame = .zero
    } else {
      lampCenter = CGPoint(x: bounds.midX, y: bounds.midY)
      chipLabel.frame = .zero
      if showsFacingDigit, !digitLabel.isHidden {
        let digitWidth = ceil(
          (digitLabel.stringValue as NSString)
            .size(withAttributes: [.font: digitLabel.font ?? theme.fontMono]).width
        ) + theme.spacingXS
        let digitHeight = theme.fontSizeCaption + theme.spacingXS
        let inward = edge?.inwardVector ?? CanvasPoint(x: -1, y: 0)
        let reach = WorkspacePortLampChrome.digitOutboard
        if abs(inward.x) > abs(inward.y) {
          digitLabel.frame = CGRect(
            x: lampCenter.x + CGFloat(inward.x) * reach - digitWidth / 2,
            y: lampCenter.y - digitHeight / 2,
            width: digitWidth,
            height: digitHeight
          )
        } else {
          digitLabel.frame = CGRect(
            x: lampCenter.x - digitWidth / 2,
            y: lampCenter.y + CGFloat(inward.y) * reach - digitHeight / 2,
            width: digitWidth,
            height: digitHeight
          )
        }
      } else {
        digitLabel.frame = .zero
      }
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    for shape in [haloLayer, lampLayer, ringLayer] {
      shape.frame = bounds
      shape.contentsScale = scale
    }
    paintLamp()
    CATransaction.commit()
  }

  private func paintLamp() {
    WorkspacePortLampChrome.paint(
      lamp: lamp,
      core: lampLayer,
      halo: haloLayer,
      ring: ringLayer,
      at: lampCenter,
      theme: theme,
      accent: accent,
      hovered: externalHover || isPointerInside || isKeyFocused,
      armed: isArmedTarget,
      collapsed: usesCollapsedLamp
    )
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: bounds,
        options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  override func mouseEntered(with event: NSEvent) {
    isPointerInside = true
    paintLamp()
    if let nodeID { onHover?(nodeID) }
  }

  override func mouseExited(with event: NSEvent) {
    isPointerInside = false
    paintLamp()
    onHover?(nil)
  }

  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted {
      isKeyFocused = true
      paintLamp()
    }
    return accepted
  }

  override func resignFirstResponder() -> Bool {
    let resigned = super.resignFirstResponder()
    if resigned {
      isKeyFocused = false
      paintLamp()
    }
    return resigned
  }

  override func rightMouseDown(with event: NSEvent) {
    presentMemberMenu(with: event)
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    presentMemberMenu(with: event)
    return nil
  }

  override func accessibilityPerformShowMenu() -> Bool {
    guard let nodeID, let window else { return false }
    let location = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil)
    guard
      let event = NSEvent.mouseEvent(
        with: .rightMouseDown,
        location: location,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 0,
        clickCount: 1,
        pressure: 1
      )
    else { return false }
    onHover?(nil)
    onShowMenu?(nodeID, event)
    return true
  }

  @objc private func pressed() {
    guard let nodeID else { return }
    onHover?(nil)
    onPress?(nodeID)
  }

  private func presentMemberMenu(with event: NSEvent) {
    guard let nodeID else { return }
    onHover?(nil)
    onShowMenu?(nodeID, event)
  }
}

@MainActor
public final class WorkspaceHubView: NSView {
  public private(set) var hubID: UUID?
  public private(set) var waitingMemberCount = 0
  public private(set) var memberCount = 0
  public private(set) var mode = WorkspaceHubViewMode.collapsed
  public private(set) var memberOrder: [CanvasNodeID] = []
  public private(set) var portPresentations: [WorkspaceHubPortPresentation] = []
  public private(set) var isClampedProxy = false

  public var onSelect: ((UUID) -> Void)?
  public var onNavigationRequested: ((UUID) -> Void)?
  public var onOverviewSelect: ((UUID) -> Void)?
  public var onFold: ((UUID) -> Void)?
  public var onNavigate: ((UUID, CanvasNodeID) -> Void)?
  public var onRevealToggle: ((UUID, CanvasNodeID) -> Void)?
  public var onMemberMenu: ((UUID, CanvasNodeID, NSEvent) -> Void)?
  public var onHoverMember: ((UUID, CanvasNodeID?) -> Void)?
  public var onTraverse: ((UUID, Bool) -> Void)?
  public var onFocusExit: (() -> Void)?
  public var onDragBegan: ((UUID, Bool) -> Void)?
  public var onDragChanged: ((UUID, CGPoint) -> Void)?
  public var onDragEnded: ((UUID) -> Void)?
  public var onDragCancelled: ((UUID) -> Void)?
  public var onVacantPortBegan: ((UUID) -> Void)?
  public var onVacantPortChanged: ((UUID, CGPoint) -> Void)?
  public var onVacantPortEnded: ((UUID, CGPoint) -> Void)?
  public var onVacantPortCancelled: ((UUID) -> Void)?
  public var onCancelWire: (() -> Bool)?
  public var onQuickAdd: ((UUID, CanvasNodeKind, AgentTool?) -> Void)?

  static let railWidth: CGFloat = 3
  static let railEndInset: CGFloat = 14
  static let waitingPillHeight: CGFloat = 18
  static let waitingPillDot: CGFloat = 6
  static let identitySide: CGFloat = 8
  static let identityRadius: CGFloat = 2
  static let armedWashOpacity: CGFloat = 0.07
  static let collapsedLampPitch: CGFloat = 9

  private let plateLayer = CAShapeLayer()
  private let railLayer = CAShapeLayer()
  private let armedWashLayer = CAShapeLayer()
  private let waitingPillLayer = CAShapeLayer()
  private let waitingPillDotLayer = CAShapeLayer()
  private let identityDotLayer = CALayer()
  private let waitingMarkLayer = CALayer()
  private let titleLabel = NSTextField(labelWithString: "")
  private let shortcutLabel = NSTextField(labelWithString: "")
  private let countLabel = NSTextField(labelWithString: "")
  private let pathLabel = NSTextField(labelWithString: "")
  private let waitingLabel = NSTextField(labelWithString: "")
  private let foldButton = NSButton(title: "", target: nil, action: nil)
  private let shellAddButton = WorkspaceQuickAddButton(title: "+ Shell")
  private let agentAddButton = WorkspaceQuickAddButton(title: "+ Agent")
  private let filesAddButton = WorkspaceQuickAddButton(title: "+ Files")
  private var memberControls: [CanvasNodeID: WorkspaceMemberControl] = [:]
  private let vacantPortControl = WorkspaceVacantPortControl(frame: .zero)
  private var ports: [WorkspaceHubPortPresentation] = []
  private var vacantPortCenter: CGPoint?
  private var preferredWidth: CGFloat = 96
  private var theme = MosaicTheme.standard
  private var accent = MosaicRGBA(red: 0.2, green: 0.45, blue: 0.8, alpha: 1)
  private var directoryPath: String?
  private var gitCaption: String?
  private var shortcutDigit: Int?
  private var downPoint: CGPoint?
  private var dragStarted = false
  private var optionDragFrozen = false
  private let dragSlop: CGFloat = 3
  private var connectArmed = false

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false
    plateLayer.zPosition = -1
    armedWashLayer.strokeColor = nil
    waitingPillLayer.strokeColor = nil
    waitingPillDotLayer.strokeColor = nil
    railLayer.strokeColor = nil
    identityDotLayer.name = "mosaic.workspaceHub.identity"
    waitingMarkLayer.name = "mosaic.workspaceHub.waitingMark"
    layer?.addSublayer(plateLayer)
    layer?.addSublayer(armedWashLayer)
    layer?.addSublayer(railLayer)
    layer?.addSublayer(waitingPillLayer)
    layer?.addSublayer(waitingPillDotLayer)
    layer?.addSublayer(identityDotLayer)
    layer?.addSublayer(waitingMarkLayer)
    plateLayer.name = "mosaic.workspaceHub.pill"
    railLayer.name = "mosaic.workspaceHub.rail"
    armedWashLayer.name = "mosaic.workspaceHub.armedWash"
    waitingPillLayer.name = "mosaic.workspaceHub.waitingPill"
    waitingPillDotLayer.name = "mosaic.workspaceHub.waitingPillDot"

    for label in [titleLabel, shortcutLabel, countLabel, pathLabel, waitingLabel] {
      label.lineBreakMode = .byTruncatingTail
      label.maximumNumberOfLines = 1
      addSubview(label)
    }
    foldButton.target = self
    foldButton.action = #selector(foldPressed)
    foldButton.isBordered = false
    foldButton.bezelStyle = .inline
    foldButton.focusRingType = .exterior
    foldButton.setAccessibilityElement(true)
    foldButton.setAccessibilityRole(.button)
    addSubview(foldButton)
    configureQuickAdd(shellAddButton, action: #selector(shellAddPressed))
    configureQuickAdd(agentAddButton, action: #selector(agentAddPressed))
    configureQuickAdd(filesAddButton, action: #selector(filesAddPressed))
    for button in [shellAddButton, agentAddButton, filesAddButton] {
      addSubview(button)
    }
    vacantPortControl.isHidden = true
    vacantPortControl.onDragBegan = { [weak self] in
      guard let self, let hubID = self.hubID else { return }
      self.onVacantPortBegan?(hubID)
    }
    vacantPortControl.onDragChanged = { [weak self] point in
      guard let self, let hubID = self.hubID else { return }
      self.onVacantPortChanged?(hubID, point)
    }
    vacantPortControl.onDragEnded = { [weak self] point in
      guard let self, let hubID = self.hubID else { return }
      self.onVacantPortEnded?(hubID, point)
    }
    vacantPortControl.onDragCancelled = { [weak self] in
      guard let self, let hubID = self.hubID else { return }
      self.onVacantPortCancelled?(hubID)
    }
    addSubview(vacantPortControl)
    focusRingType = .exterior
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }
  public override var acceptsFirstResponder: Bool { mode.isExpanded }
  public override var focusRingMaskBounds: NSRect { bounds }
  public override func drawFocusRingMask() {
    NSBezierPath(
      roundedRect: bounds,
      xRadius: theme.cornerRadiusLarge,
      yRadius: theme.cornerRadiusLarge
    ).fill()
  }

  public var portHitOverhang: CGFloat {
    mode.isExpanded ? WorkspacePortLampChrome.hitSide : 0
  }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    if let hit = super.hitTest(point) { return hit }
    guard !isHidden, mode.isExpanded else { return nil }
    let local = convert(point, from: superview)
    if !vacantPortControl.isHidden, vacantPortControl.frame.contains(local) {
      return vacantPortControl.hitTest(local) ?? vacantPortControl
    }
    for control in memberControls.values
    where !control.isHidden && control.frame.contains(local) {
      return control.hitTest(local) ?? control
    }
    return nil
  }

  public override func becomeFirstResponder() -> Bool {
    let accepted = mode.isExpanded && super.becomeFirstResponder()
    if accepted { needsDisplay = true }
    return accepted
  }

  public override func resignFirstResponder() -> Bool {
    let resigned = super.resignFirstResponder()
    if resigned { needsDisplay = true }
    return resigned
  }

  public override func accessibilityPerformPress() -> Bool {
    guard let hubID else { return false }
    if mode == .overview {
      onOverviewSelect?(hubID)
    } else {
      onSelect?(hubID)
    }
    return true
  }

  public override var intrinsicContentSize: NSSize {
    NSSize(width: preferredWidth, height: theme.controlHeight)
  }

  public func memberControlFrame(in target: NSView, nodeID: CanvasNodeID) -> CGRect? {
    guard !isHidden, let control = memberControls[nodeID], !control.isHidden else { return nil }
    return target.convert(control.bounds, from: control)
  }

  public var memberControlFrames: [CanvasNodeID: CGRect] {
    memberControls.reduce(into: [:]) { result, pair in
      if !pair.value.isHidden { result[pair.key] = pair.value.frame }
    }
  }

  static func compactTitleFont(theme: MosaicTheme) -> NSFont {
    .systemFont(ofSize: theme.fontSizeCaption, weight: .semibold)
  }

  public static func measuredWidth(
    for hub: Hub,
    waitingMemberCount: Int,
    theme: MosaicTheme = .standard
  ) -> CGFloat {
    let title = hub.name.isEmpty ? "Untitled Workspace" : hub.name
    let titleWidth = ceil(
      (title as NSString)
        .size(withAttributes: [.font: compactTitleFont(theme: theme)])
        .width
    )
    let shortcutWidth: CGFloat
    if let digit = hub.shortcutDigit {
      let text = "⌘⇧\(digit)"
      shortcutWidth = ceil((text as NSString).size(withAttributes: [.font: theme.fontCaption]).width)
        + theme.spacingS
    } else {
      shortcutWidth = 0
    }
    let count = "\(hub.memberCount)"
    let countWidth = ceil((count as NSString).size(withAttributes: [.font: theme.fontCaption]).width)
    let lampWidth: CGFloat = hub.memberCount > 0
      ? WorkspacePortLampChrome.boxSide + CGFloat(max(0, hub.memberCount - 1)) * 9
      : 0
    let waitingWidth: CGFloat = waitingMemberCount > 0 ? 10 : 0
    return min(
      220,
      max(
        84,
        ceil(
          titleWidth + shortcutWidth + countWidth + lampWidth + waitingWidth
            + theme.spacingL * 2 + theme.spacingM
        )
      )
    )
  }

  public func update(
    hub: Hub,
    mode: WorkspaceHubViewMode = .collapsed,
    waitingMemberCount: Int,
    ports: [WorkspaceHubPortPresentation] = [],
    vacantPortCenter: CGPoint? = nil,
    clampedProxy: Bool = false,
    gitCaption: String? = nil,
    theme: MosaicTheme = .standard
  ) {
    hubID = hub.id
    memberCount = hub.memberCount
    self.waitingMemberCount = waitingMemberCount
    self.mode = mode
    self.ports = ports
    portPresentations = ports
    self.vacantPortCenter = vacantPortCenter
    memberOrder = ports.map(\.nodeID)
    isClampedProxy = clampedProxy
    self.theme = theme
    accent = hub.accent.rgba
    shortcutDigit = hub.shortcutDigit
    self.gitCaption = gitCaption
    titleLabel.stringValue = hub.name.isEmpty ? "Untitled Workspace" : hub.name
    titleLabel.font = mode.isExpanded || mode == .overview
      ? theme.fontHeadline
      : Self.compactTitleFont(theme: theme)
    shortcutLabel.font = theme.fontMono
    countLabel.font = theme.fontCaption
    countLabel.alignment = mode.isExpanded ? .right : .natural
    pathLabel.font = theme.fontMono
    waitingLabel.font = NSFont.systemFont(ofSize: theme.fontSizeCaption, weight: .medium)
    directoryPath = hub.subtitle
    let tileWord = hub.memberCount == 1 ? "tile" : "tiles"
    let countText = "\(hub.memberCount) \(tileWord)"
    if mode == .overview, let subtitle = hub.subtitle, !subtitle.isEmpty {
      countLabel.stringValue = "\(Self.abbreviatedPath(subtitle)) · \(countText)"
    } else if mode.isCompact {
      countLabel.stringValue = "\(hub.memberCount)"
    } else {
      countLabel.stringValue = countText
    }
    if let digit = hub.shortcutDigit {
      shortcutLabel.stringValue = "⌘⇧\(digit)"
      shortcutLabel.isHidden = false
    } else {
      shortcutLabel.stringValue = ""
      shortcutLabel.isHidden = true
    }
    let pathBase = Self.abbreviatedPath(hub.subtitle ?? "")
    if mode.isExpanded {
      if let gitCaption, !gitCaption.isEmpty, !pathBase.isEmpty {
        pathLabel.stringValue = "\(pathBase) · \(gitCaption)"
      } else if let gitCaption, !gitCaption.isEmpty {
        pathLabel.stringValue = gitCaption
      } else {
        pathLabel.stringValue = pathBase
      }
    } else {
      pathLabel.stringValue = ""
    }
    if waitingMemberCount > 0 {
      waitingLabel.stringValue =
        waitingMemberCount == 1 ? "1 waiting" : "\(waitingMemberCount) waiting"
    } else {
      waitingLabel.stringValue = ""
    }
    let ink = theme.colors.text
    titleLabel.textColor = ink
    shortcutLabel.textColor = theme.colors.tertiaryText
    countLabel.textColor = MosaicPalette.color(MosaicPalette.slate500)
    pathLabel.textColor = theme.colors.grayText
    waitingLabel.textColor = theme.colors.waiting
    preferredWidth = Self.measuredWidth(
      for: hub,
      waitingMemberCount: waitingMemberCount,
      theme: theme
    )

    let folded = mode.isFolded
    foldButton.title = folded ? "▸" : "▾"
    foldButton.font = NSFont.systemFont(ofSize: theme.fontSizeBody, weight: .semibold)
    foldButton.contentTintColor = ink
    foldButton.isHidden = mode == .overview || mode.isCompact
    foldButton.setAccessibilityIdentifier("workspace-hub-fold-\(hub.id.uuidString)")
    foldButton.setAccessibilityLabel(folded ? "Unfold \(titleLabel.stringValue)" : "Fold \(titleLabel.stringValue)")
    foldButton.setAccessibilityHelp("Shows or hides the workspace's tile surfaces")

    let showQuickAdd = mode == .expanded && !isClampedProxy
    for button in [shellAddButton, agentAddButton, filesAddButton] {
      button.isHidden = !showQuickAdd
      button.applyChrome(theme: theme)
    }
    shellAddButton.setAccessibilityIdentifier("workspace-hub-quick-shell-\(hub.id.uuidString)")
    agentAddButton.setAccessibilityIdentifier("workspace-hub-quick-agent-\(hub.id.uuidString)")
    filesAddButton.setAccessibilityIdentifier("workspace-hub-quick-files-\(hub.id.uuidString)")
    pathLabel.isHidden = !(mode.isExpanded && !pathLabel.stringValue.isEmpty)
    waitingLabel.isHidden = !(mode.isExpanded && !waitingLabel.stringValue.isEmpty)

    setAccessibilityIdentifier(
      mode == .overview
        ? "workspace-overview-card-\(hub.id.uuidString)"
        : "workspace-hub-\(hub.id.uuidString)"
    )
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(titleLabel.stringValue)
    setAccessibilityHelp(
      mode == .overview
        ? "Focus this workspace"
        : "Select this workspace. Double-click or press Return to fit."
    )
    setAccessibilityCustomActions(mode == .overview ? [] : [
      NSAccessibilityCustomAction(name: "Fit Workspace", handler: { [weak self] in
        guard let self, let hubID = self.hubID, let navigate = self.onNavigationRequested else {
          return false
        }
        navigate(hubID)
        return true
      })
    ])
    var accessValue = "\(countLabel.stringValue), \(folded ? "folded" : "unfolded")"
    if let digit = hub.shortcutDigit {
      accessValue += ", ⌘⇧\(digit)"
    }
    if waitingMemberCount > 0 {
      accessValue += ", \(waitingLabel.stringValue)"
    }
    setAccessibilityValue(accessValue)
    syncMemberControls()
    syncVacantPort(name: titleLabel.stringValue)
    applyShape()
    needsLayout = true
    needsDisplay = true
  }

  public func setConnectArmed(_ armed: Bool) {
    guard connectArmed != armed else { return }
    connectArmed = armed
    applyShape()
    needsDisplay = true
  }

  public func clearDragStateForCancel() {
    downPoint = nil
    dragStarted = false
    optionDragFrozen = false
  }

  public var vacantPortFrameInSuperview: CGRect? {
    guard !vacantPortControl.isHidden else { return nil }
    return vacantPortControl.frame
  }

  public func clear() {
    downPoint = nil
    dragStarted = false
    optionDragFrozen = false
    connectArmed = false
    hubID = nil
    waitingMemberCount = 0
    memberCount = 0
    ports = []
    portPresentations = []
    vacantPortCenter = nil
    memberOrder = []
    gitCaption = nil
    shortcutDigit = nil
    memberControls.values.forEach { $0.isHidden = true }
    vacantPortControl.isHidden = true
    isHidden = true
  }

  public override func mouseDown(with event: NSEvent) {
    if mode == .overview {
      if let hubID { onOverviewSelect?(hubID) }
      return
    }
    guard !isClampedProxy else {
      if let hubID {
        if event.clickCount == 2 {
          onNavigationRequested?(hubID)
        } else if event.clickCount == 1 {
          onSelect?(hubID)
        }
      }
      return
    }
    downPoint = superview?.convert(event.locationInWindow, from: nil)
    dragStarted = false
    optionDragFrozen = false
  }

  public override func mouseDragged(with event: NSEvent) {
    guard let hubID, let downPoint,
      let current = superview?.convert(event.locationInWindow, from: nil)
    else { return }
    let delta = CGPoint(x: current.x - downPoint.x, y: current.y - downPoint.y)
    if !dragStarted, hypot(delta.x, delta.y) > dragSlop {
      dragStarted = true
      optionDragFrozen = event.modifierFlags.contains(.option)
      onDragBegan?(hubID, optionDragFrozen)
    }
    if dragStarted { onDragChanged?(hubID, delta) }
  }

  public override func mouseUp(with event: NSEvent) {
    guard let hubID, downPoint != nil else { return }
    defer {
      downPoint = nil
      dragStarted = false
      optionDragFrozen = false
    }
    if dragStarted {
      onDragEnded?(hubID)
    } else if event.clickCount == 2 {
      onNavigationRequested?(hubID)
    } else if event.clickCount == 1 {
      onSelect?(hubID)
    }
  }

  public override func keyDown(with event: NSEvent) {
    let flags = event.modifierFlags.intersection([.shift, .command, .option, .control])
    if (event.keyCode == 36 || event.keyCode == 76), flags.isEmpty, let hubID {
      guard !event.isARepeat else { return }
      if mode == .overview {
        onOverviewSelect?(hubID)
      } else {
        onNavigationRequested?(hubID)
      }
      return
    }
    if event.keyCode == 48 || event.charactersIgnoringModifiers == "\t" {
      guard flags.isEmpty || flags == .shift, let hubID else {
        super.keyDown(with: event)
        return
      }
      onTraverse?(hubID, flags == .shift)
      return
    }
    if event.keyCode == 53 {
      if dragStarted {
        cancelDragIfNeeded()
      } else if onCancelWire?() == true {
        return
      } else {
        vacantPortControl.cancelIfNeeded()
        onFocusExit?()
      }
      return
    }
    super.keyDown(with: event)
  }

  public override func layout() {
    super.layout()
    let inset = theme.spacingM
    let control = max(24, theme.controlHeight - theme.spacingXS)
    let facingEdge = ports.first?.edge ?? .right
    let facingSpan = facingEdge.isHorizontal ? bounds.width : bounds.height
    let facingGutter = mode.isExpanded ? facingLaneInset(span: facingSpan) + 20 : 0
    let headerTop: CGFloat =
      mode.isExpanded && facingEdge == .top ? facingGutter : 0
    let headerHeight = min(
      max(0, bounds.height - headerTop),
      theme.controlHeight + theme.spacingS
    )
    let identitySide = Self.identitySide
    let showsRail = mode.isExpanded
    let showIdentity = mode != .overview && !showsRail
    identityDotLayer.isHidden = !showIdentity
    if showIdentity {
      identityDotLayer.frame = CGRect(
        x: inset,
        y: mode.isCompact
          ? (bounds.height - identitySide) / 2
          : headerTop + (headerHeight * 0.55 - identitySide) / 2,
        width: identitySide,
        height: identitySide
      )
      identityDotLayer.cornerRadius = Self.identityRadius
    }
    railLayer.isHidden = !showsRail
    if showsRail {
      railLayer.path = Self.railPath(
        height: bounds.height,
        width: Self.railWidth,
        endInset: Self.railEndInset
      )
    } else {
      railLayer.path = nil
    }
    let leadingInset = inset + (showsRail ? Self.railWidth + theme.spacingXS : 0)
    let identityLeading = showIdentity ? identitySide + theme.spacingXS : 0
    foldButton.frame = CGRect(
      x: max(inset, bounds.width - inset - control),
      y: headerTop + max(0, (headerHeight - control) / 2),
      width: control,
      height: control
    )
    let showsWaitingPill = mode.isExpanded && !waitingLabel.isHidden
    let waitingPillWidth: CGFloat = showsWaitingPill
      ? theme.spacingS - 1 + Self.waitingPillDot + 5 + textWidth(of: waitingLabel)
        + theme.spacingS - 1
      : 0
    let showTrailingWaiting = mode.isCompact && !mode.isFolded && waitingMemberCount > 0
    waitingMarkLayer.isHidden = !showTrailingWaiting
    let waitingMarkSide: CGFloat = 6
    if showTrailingWaiting {
      let markX = foldButton.isHidden
        ? bounds.width - inset - waitingMarkSide
        : foldButton.frame.minX - theme.spacingXS - waitingMarkSide
      waitingMarkLayer.frame = CGRect(
        x: markX,
        y: (bounds.height - waitingMarkSide) / 2,
        width: waitingMarkSide,
        height: waitingMarkSide
      )
      waitingMarkLayer.cornerRadius = waitingMarkSide / 2
    }
    let shortcutWidth = shortcutLabel.isHidden
      ? 0
      : min(max(0, bounds.width / 4), max(theme.spacingL, textWidth(of: shortcutLabel)))
    let countWidth = min(
      max(0, bounds.width / 2),
      max(theme.spacingL * 2, textWidth(of: countLabel))
    )
    let lampStripWidth: CGFloat = {
      guard mode.isCompact, !mode.isFolded, !ports.isEmpty else { return 0 }
      return WorkspacePortLampChrome.boxSide
        + CGFloat(max(0, ports.count - 1)) * Self.collapsedLampPitch
        + theme.spacingS
    }()
    let trailingReserve = (foldButton.isHidden ? inset : bounds.width - foldButton.frame.minX + theme.spacingS)
      + shortcutWidth
      + (showTrailingWaiting ? waitingMarkSide + theme.spacingXS : 0)
      + (showsWaitingPill ? waitingPillWidth + theme.spacingS : 0)
      + lampStripWidth
    let labelWidth = max(0, bounds.width - leadingInset - identityLeading - trailingReserve)
    if mode.isCompact {
      if mode.isFolded {
        titleLabel.frame = .zero
        countLabel.frame = .zero
        shortcutLabel.frame = .zero
      } else {
        let compactCount = min(countWidth, labelWidth * 0.42)
        titleLabel.frame = CGRect(
          x: leadingInset + identityLeading, y: 0,
          width: max(0, labelWidth - compactCount - theme.spacingS),
          height: bounds.height
        )
        countLabel.frame = CGRect(
          x: titleLabel.frame.maxX + theme.spacingS,
          y: 0,
          width: compactCount,
          height: bounds.height
        )
        if !shortcutLabel.isHidden {
          let trailingAnchor = showTrailingWaiting
            ? waitingMarkLayer.frame.minX
            : (foldButton.isHidden ? bounds.width - inset : foldButton.frame.minX)
          shortcutLabel.frame = CGRect(
            x: max(
              inset,
              trailingAnchor - theme.spacingXS - shortcutWidth
            ),
            y: 0,
            width: shortcutWidth,
            height: bounds.height
          )
        } else {
          shortcutLabel.frame = .zero
        }
      }
      waitingLabel.frame = .zero
      pathLabel.frame = .zero
    } else {
      let titleWidth = max(0, labelWidth - shortcutWidth - theme.spacingS)
      let titleRowHeight = headerHeight * 0.55
      titleLabel.frame = CGRect(
        x: leadingInset + identityLeading,
        y: headerTop,
        width: titleWidth,
        height: titleRowHeight
      )
      if !shortcutLabel.isHidden {
        shortcutLabel.frame = CGRect(
          x: titleLabel.frame.maxX + theme.spacingS,
          y: headerTop,
          width: shortcutWidth,
          height: titleRowHeight
        )
      } else {
        shortcutLabel.frame = .zero
      }
      if mode == .overview {
        countLabel.frame = CGRect(
          x: max(inset, bounds.width - inset - countWidth),
          y: max(0, headerHeight - theme.fontSizeCaption - theme.spacingXS),
          width: countWidth,
          height: theme.fontSizeCaption + theme.spacingXS
        )
      } else {
        countLabel.frame = .zero
      }
    }

    waitingPillLayer.isHidden = !showsWaitingPill
    waitingPillDotLayer.isHidden = !showsWaitingPill
    if showsWaitingPill {
      let pillHeight = Self.waitingPillHeight
      let pillPadding = theme.spacingS - 1
      let dot = Self.waitingPillDot
      let pillX = max(
        leadingInset,
        (foldButton.isHidden ? bounds.width - inset : foldButton.frame.minX - theme.spacingXS)
          - waitingPillWidth
      )
      let pillRect = CGRect(
        x: pillX,
        y: headerTop + max(0, (headerHeight * 0.55 - pillHeight) / 2),
        width: waitingPillWidth,
        height: pillHeight
      )
      waitingPillLayer.path = CGPath(
        roundedRect: pillRect,
        cornerWidth: pillHeight / 2,
        cornerHeight: pillHeight / 2,
        transform: nil
      )
      waitingPillDotLayer.path = WorkspacePortLampChrome.circlePath(
        at: CGPoint(x: pillRect.minX + pillPadding + dot / 2, y: pillRect.midY),
        radius: dot / 2
      )
      waitingLabel.frame = CGRect(
        x: pillRect.minX + pillPadding + dot + 5,
        y: pillRect.minY,
        width: max(0, waitingPillWidth - pillPadding * 2 - dot - 5),
        height: pillHeight
      )
    } else {
      waitingPillLayer.path = nil
      waitingPillDotLayer.path = nil
      waitingLabel.frame = .zero
    }

    let chipChrome = mode.isFolded
    for port in ports {
      guard let controlView = memberControls[port.nodeID], !controlView.isHidden else { continue }
      if chipChrome {
        let width = foldedChipWidth(for: port)
        let height: CGFloat = 22
        controlView.frame = CGRect(
          x: port.center.x - width / 2,
          y: port.center.y - height / 2,
          width: width,
          height: height
        )
      } else if mode.isExpanded {
        let side = WorkspacePortLampChrome.hitSide
        controlView.frame = CGRect(
          x: port.center.x - side / 2,
          y: port.center.y - side / 2,
          width: side,
          height: side
        )
      } else {
        let side: CGFloat = 12
        controlView.frame = CGRect(
          x: port.center.x - side / 2,
          y: port.center.y - side / 2,
          width: side,
          height: side
        )
      }
    }
    if let vacantPortCenter, !vacantPortControl.isHidden {
      let size: CGFloat = 24
      vacantPortControl.frame = CGRect(
        x: vacantPortCenter.x - size / 2,
        y: vacantPortCenter.y - size / 2,
        width: size,
        height: size
      )
    }
    if mode.isExpanded {
      let contentLeading: CGFloat
      let contentTrailing: CGFloat
      switch facingEdge {
      case .right:
        contentLeading = leadingInset
        contentTrailing = facingGutter
      case .left:
        contentLeading = max(leadingInset, facingGutter)
        contentTrailing = inset
      case .top, .bottom:
        contentLeading = leadingInset
        contentTrailing = inset
      }
      let contentBottom = facingEdge == .bottom
        ? bounds.height - facingGutter
        : bounds.height - theme.spacingM
      let contentWidth = max(0, bounds.width - contentLeading - contentTrailing)
      let metaTop = headerTop + headerHeight + theme.spacingXS
      let metaHeight = theme.fontSizeCaption + theme.spacingXS
      if !pathLabel.isHidden {
        pathLabel.frame = CGRect(
          x: contentLeading,
          y: metaTop,
          width: contentWidth,
          height: metaHeight
        )
      } else {
        pathLabel.frame = .zero
      }
      let buttonHeight: CGFloat = 22
      let buttonTop = max(headerTop, contentBottom - buttonHeight)
      var buttonX = contentLeading - theme.spacingXS
      for button in [shellAddButton, agentAddButton, filesAddButton] where !button.isHidden {
        let width = ceil(button.intrinsicContentSize.width) + theme.spacingM
        button.frame = CGRect(x: buttonX, y: buttonTop, width: width, height: buttonHeight)
        buttonX = button.frame.maxX + 2
      }
      let footerCountWidth = min(countWidth, contentWidth)
      countLabel.frame = CGRect(
        x: contentLeading + contentWidth - footerCountWidth,
        y: buttonTop,
        width: footerCountWidth,
        height: buttonHeight
      )
    } else {
      pathLabel.frame = .zero
      for button in [shellAddButton, agentAddButton, filesAddButton] {
        button.frame = .zero
      }
    }
    for shape in [plateLayer, railLayer, armedWashLayer, waitingPillLayer, waitingPillDotLayer] {
      shape.frame = bounds
    }
    plateLayer.path = CGPath(
      roundedRect: bounds,
      cornerWidth: theme.cornerRadiusLarge,
      cornerHeight: theme.cornerRadiusLarge,
      transform: nil
    )
    armedWashLayer.path = CGPath(
      roundedRect: bounds.insetBy(dx: 3, dy: 3),
      cornerWidth: theme.cornerRadiusNested,
      cornerHeight: theme.cornerRadiusNested,
      transform: nil
    )
  }

  static func railPath(height: CGFloat, width: CGFloat, endInset: CGFloat) -> CGPath? {
    let top = min(endInset, height / 2)
    let bottom = max(top, height - endInset)
    guard bottom > top else { return nil }
    let radius: CGFloat = 2
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 0, y: top))
    path.addLine(to: CGPoint(x: width - radius, y: top))
    path.addArc(
      tangent1End: CGPoint(x: width, y: top),
      tangent2End: CGPoint(x: width, y: top + radius),
      radius: radius
    )
    path.addLine(to: CGPoint(x: width, y: bottom - radius))
    path.addArc(
      tangent1End: CGPoint(x: width, y: bottom),
      tangent2End: CGPoint(x: width - radius, y: bottom),
      radius: radius
    )
    path.addLine(to: CGPoint(x: 0, y: bottom))
    path.closeSubpath()
    return path
  }

  public override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    guard mode == .overview else { return }
    for port in ports {
      let ink = WorkspacePortLampChrome.collapsedInk(
        for: port.lamp,
        theme: theme,
        accent: accent
      )
      let radius = WorkspacePortLampChrome.collapsedRadius
      let path = NSBezierPath(
        ovalIn: CGRect(
          x: port.center.x - radius,
          y: port.center.y - radius,
          width: radius * 2,
          height: radius * 2
        )
      )
      ink.fill.setFill()
      path.fill()
      if let stroke = ink.stroke, ink.strokeWidth > 0 {
        stroke.setStroke()
        path.lineWidth = ink.strokeWidth
        path.stroke()
      }
    }
  }

  private func syncMemberControls() {
    let needsControls = mode != .overview
    let live = needsControls ? Set(ports.map(\.nodeID)) : []
    for (id, control) in memberControls where !live.contains(id) {
      control.isHidden = true
    }
    guard needsControls else { return }
    for port in ports {
      let control = memberControls[port.nodeID] ?? makeMemberControl(port.nodeID)
      control.isHidden = false
      control.apply(
        lamp: port.lamp,
        title: port.title,
        shortcutDigit: port.shortcutDigit,
        accent: accent,
        theme: theme,
        chipChrome: mode.isFolded,
        waitingChip: port.isWaiting,
        edge: port.edge,
        facingDigit: mode.isExpanded && expandedPortScreenPitch() >= 22,
        hovered: port.isFocused,
        armed: port.isArmed,
        collapsedLamp: mode.isCompact && !mode.isFolded
      )
      let kind = mode.isFolded ? "chip" : "port"
      control.setAccessibilityIdentifier(
        "workspace-hub-\(kind)-\(hubID?.uuidString ?? "unknown")-\(port.nodeID.rawValue.uuidString)"
      )
      control.setAccessibilityLabel(port.title.isEmpty ? "Workspace member" : port.title)
      control.setAccessibilityHelp(
        mode.isFolded && port.isRevealed
          ? "Hide this revealed workspace member"
          : "Reveal and navigate to this workspace member"
      )
      var value = WorkspacePortLampChrome.accessibilityValue(for: port.lamp)
      if port.isRevealed { value += ", revealed" }
      if let digit = port.shortcutDigit { value += ", ⌘\(digit)" }
      control.setAccessibilityValue(value)
    }
  }

  static func abbreviatedPath(_ path: String) -> String {
    let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    let home = NSHomeDirectory()
    if trimmed == home { return "~" }
    if trimmed.hasPrefix(home + "/") {
      return "~" + trimmed.dropFirst(home.count)
    }
    return trimmed
  }

  private func configureQuickAdd(_ button: NSButton, action: Selector) {
    button.target = self
    button.action = action
    button.isBordered = false
    button.bezelStyle = .inline
    button.focusRingType = .exterior
    button.isHidden = true
    button.setAccessibilityElement(true)
    button.setAccessibilityRole(.button)
  }

  @objc private func shellAddPressed() {
    guard let hubID else { return }
    onQuickAdd?(hubID, .terminal, nil)
  }

  @objc private func agentAddPressed() {
    guard let hubID else { return }
    onQuickAdd?(hubID, .agent, nil)
  }

  @objc private func filesAddPressed() {
    guard let hubID else { return }
    onQuickAdd?(hubID, .files, nil)
  }

  private func syncVacantPort(name: String) {
    let show = mode == .expanded && !isClampedProxy && vacantPortCenter != nil
    vacantPortControl.isHidden = !show
    guard show else { return }
    vacantPortControl.update(
      accent: accent,
      theme: theme,
      label: "Connect a tile to \(name)"
    )
    vacantPortControl.setAccessibilityIdentifier(
      "workspace-hub-vacant-\(hubID?.uuidString ?? "unknown")"
    )
  }

  private func makeMemberControl(_ id: CanvasNodeID) -> WorkspaceMemberControl {
    let control = WorkspaceMemberControl(frame: .zero)
    control.nodeID = id
    control.onPress = { [weak self] nodeID in
      guard let self, let hubID = self.hubID else { return }
      if self.mode.isFolded && self.ports.first(where: { $0.nodeID == nodeID })?.isRevealed == true {
        self.onRevealToggle?(hubID, nodeID)
      } else {
        self.onNavigate?(hubID, nodeID)
      }
    }
    control.onShowMenu = { [weak self] nodeID, event in
      guard let self, let hubID = self.hubID, self.mode != .overview else { return }
      self.onMemberMenu?(hubID, nodeID, event)
    }
    control.onHover = { [weak self] nodeID in
      guard let self, let hubID = self.hubID else { return }
      self.onHoverMember?(hubID, nodeID)
    }
    memberControls[id] = control
    addSubview(control)
    return control
  }

  @objc private func foldPressed() {
    guard let hubID else { return }
    onFold?(hubID)
  }

  private func cancelDragIfNeeded() {
    guard let hubID, downPoint != nil || dragStarted else { return }
    onDragCancelled?(hubID)
    downPoint = nil
    dragStarted = false
    optionDragFrozen = false
  }

  private func applyShape() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      let accentColor = NSColor(
        srgbRed: accent.red,
        green: accent.green,
        blue: accent.blue,
        alpha: 1
      )
      plateLayer.fillColor = theme.colors.panelBackground.cgColor
      plateLayer.strokeColor = connectArmed
        ? accentColor.cgColor
        : theme.colors.sheetHairline.cgColor
      plateLayer.lineWidth = connectArmed ? 2 : 1
      theme.paintShadow(
        mode.isExpanded || mode == .overview ? theme.shadowMedium : theme.shadowSmall,
        on: plateLayer
      )
      armedWashLayer.isHidden = !connectArmed
      armedWashLayer.fillColor = accentColor
        .withAlphaComponent(Self.armedWashOpacity)
        .cgColor
      railLayer.fillColor = accentColor.cgColor
      waitingPillLayer.fillColor = theme.colors.waitingMuted.cgColor
      waitingPillDotLayer.fillColor = theme.colors.waiting.cgColor
      identityDotLayer.backgroundColor = accentColor.cgColor
      waitingMarkLayer.backgroundColor = theme.colors.waiting.cgColor
    }
  }

  private func textWidth(of label: NSTextField) -> CGFloat {
    let font = label.font ?? theme.fontCaption
    return ceil((label.stringValue as NSString).size(withAttributes: [.font: font]).width)
  }

  private func facingLaneInset(span: CGFloat) -> CGFloat {
    min(32, max(4, span * 0.12))
  }

  private func expandedPortScreenPitch() -> CGFloat {
    let alongCenters = ports.compactMap { port -> CGFloat? in
      guard let edge = port.edge else { return nil }
      return edge.isHorizontal ? port.center.x : port.center.y
    }
    .sorted()
    guard alongCenters.count >= 2 else { return 28 }
    var minimum = CGFloat.greatestFiniteMagnitude
    for index in 1..<alongCenters.count {
      minimum = min(minimum, alongCenters[index] - alongCenters[index - 1])
    }
    return minimum
  }

  private func foldedChipWidth(for port: WorkspaceHubPortPresentation) -> CGFloat {
    let label = port.title.isEmpty ? "Member" : port.title
    let digit = port.shortcutDigit.map { "⌘\($0)" } ?? ""
    let text = digit.isEmpty ? label : "\(label)  \(digit)"
    return min(
      120,
      max(
        48,
        ceil((text as NSString).size(withAttributes: [.font: theme.fontCaption]).width)
          + WorkspacePortLampChrome.boxSide + theme.spacingM * 2
      )
    )
  }
}

@MainActor
private final class WorkspaceMemberPreviewView: NSView {
  private let label = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    setAccessibilityIdentifier("workspace-member-preview")
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    label.maximumNumberOfLines = 3
    label.lineBreakMode = .byTruncatingTail
    addSubview(label)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func update(text: String, theme: MosaicTheme) {
    self.theme = theme
    label.stringValue = text
    label.font = theme.fontCaption
    label.textColor = theme.colors.text
    layer?.backgroundColor = theme.colors.elevatedBackground.cgColor
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.borderWidth = 1
    layer?.borderColor = theme.colors.subtleBorder.cgColor
    setAccessibilityLabel(text)
    needsLayout = true
  }

  override func layout() {
    super.layout()
    label.frame = bounds.insetBy(dx: theme.spacingM, dy: theme.spacingS)
  }
}

/// Runtime owner for cached world harness geometry and its view projection.
@MainActor
public final class WorkspaceHarnessController {
  public struct Metrics: Equatable, Sendable {
    public var worldRecomputeCount: Int
    public var projectionPassCount: Int
    public var visibleHubCount: Int
    public var visibleWireCount: Int
    public var visiblePortCount: Int

    public init(
      worldRecomputeCount: Int = 0,
      projectionPassCount: Int = 0,
      visibleHubCount: Int = 0,
      visibleWireCount: Int = 0,
      visiblePortCount: Int = 0
    ) {
      self.worldRecomputeCount = worldRecomputeCount
      self.projectionPassCount = projectionPassCount
      self.visibleHubCount = visibleHubCount
      self.visibleWireCount = visibleWireCount
      self.visiblePortCount = visiblePortCount
    }

    public var worldRecomputes: Int { worldRecomputeCount }
    public var projections: Int { projectionPassCount }
    public var visibleHubs: Int { visibleHubCount }
    public var visibleWires: Int { visibleWireCount }
    public var visiblePorts: Int { visiblePortCount }
  }

  public let harnessLayer = WorkspaceHarnessLayer()
  public let footprintLayer = WorkspaceFootprintLayer()
  public let hubOverlay = WorkspaceHubOverlayView(frame: .zero)
  public var isCirclePreview: Bool {
#if DEBUG
    circlePreviewEnabled
#else
    false
#endif
  }
#if DEBUG
  var circlePreviewEnabled = ProcessInfo.processInfo.arguments.contains("-MosaicDebugCirclePreview")
  let circlePreview = WorkspaceCirclePreviewView(frame: .zero)
  var circleAggregatedWorkspaceIDs: Set<UUID> = []
  private(set) var circleRouteCache = WorkspaceCircleRouteCache()
  private var circleRoutesDirty = true
  private var circleCommands: [WorkspaceHarnessWireCommand] = []
  private var circleCommandScale: CGFloat = 0
  private(set) var circleProjectionMilliseconds: [Double] = []
#endif
  public var wireLayer: WorkspaceHarnessLayer { harnessLayer }

  /// Standalone controller instances are enabled by default for focused
  /// renderer tests. The canvas switches this off while legacy regions are the
  /// active presentation, so attention callbacks never reveal hidden harness
  /// chrome during the rollout.
  public var isEnabled = true {
    didSet {
      guard isEnabled != oldValue else { return }
      if !isEnabled { resetTransientPresentation() }
      if isEnabled, geometryFingerprint == nil {
        resolveCurrentGeometry()
      }
      projectCurrentFrame()
    }
  }

  public private(set) var worldScene = Scene.empty
  public private(set) var visibility = Visibility()
  public private(set) var metrics = Metrics()
  public private(set) var workspaceValues: [CanvasWorkspace] = []
  public private(set) var nodes: [CanvasNode] = []

  public var presentation: WorkspaceHubRuntimePresentation = .empty {
    didSet {
      guard presentation != oldValue else { return }
      dismissPreview()
      if presentation.expandedWorkspaceID != oldValue.expandedWorkspaceID {
        navigationCursor = nil
        if let id = hubDrag?.workspaceID { cancelHubDrag(id) }
      }
      projectCurrentFrame()
    }
  }

  public var scene: Scene { worldScene }
  public var worldGeometry: Scene { worldScene }

  public var theme: MosaicTheme = .standard {
    didSet {
      guard theme != oldValue else { return }
      restyleHubs()
    }
  }

  public var attention: TileAttentionStore? {
    didSet {
      if oldAttention === attention {
        projectCurrentFrame()
        return
      }
      if let oldAttentionObserver {
        oldAttention?.unobserveAll(oldAttentionObserver)
      }
      oldAttention = attention
      knownWaitingIDs = Set(attention?.allWaitingIDs() ?? [])
      oldAttentionObserver = attention?.observeAll { [weak self] in
        guard let self else { return }
        let waiting = Set(self.attention?.allWaitingIDs() ?? [])
        let newlyWaiting = waiting.subtracting(self.knownWaitingIDs)
        self.knownWaitingIDs = waiting
        for id in newlyWaiting {
          self.pulseWaitingWire(for: id)
        }
        self.projectCurrentFrame()
        self.onAttentionChanged?()
      }
      projectCurrentFrame()
    }
  }

  deinit {
    MainActor.assumeIsolated {
      previewTimer?.invalidate()
      if let oldAttentionObserver {
        oldAttention?.unobserveAll(oldAttentionObserver)
      }
      for task in gitCaptionTasks.values { task.cancel() }
      pulseLayer?.removeFromSuperlayer()
    }
  }

  public var onAttentionChanged: (() -> Void)?
  public var onWorkspaceSelected: ((UUID) -> Void)?
  public var onWorkspaceNavigationRequested: ((UUID) -> Void)?
  public var onWorkspaceAnchorCommitted:
    ((UUID, CanvasPoint, [CanvasNodeFrameUpdate]) -> Void)?
  public var onWorkspaceFocusExitRequested: (() -> Void)?
  public var onFoldToggleRequested: ((UUID) -> Void)?
  public var onMemberNavigationRequested: ((UUID, CanvasNodeID) -> Void)?
  public var onMemberRevealToggleRequested: ((UUID, CanvasNodeID) -> Void)?
  public var onMemberMenuRequested: ((UUID, CanvasNodeID, NSEvent) -> Void)?
  public var onOverviewWorkspacePickRequested: ((UUID) -> Void)?
  public var onWorkspaceMembershipAssigned:
    (([CanvasNodeID], UUID?, [CanvasNodeFrameUpdate]) -> Void)?
  public var onWireCreateAtBlank: ((UUID, CanvasPoint, NSEvent?) -> Void)?
  public var onQuickAdd: ((UUID, CanvasNodeKind, AgentTool?) -> Void)?
  public var onTransientMemberFramesChanged: (([CanvasNodeFrameUpdate]) -> Void)?
  public var onWireSessionChanged: ((WorkspaceWireSession?) -> Void)?
  /// Produces passive text only. The canvas adapter may read an already-live
  /// terminal, but this callback must never materialize content or a session.
  public var previewTextProvider: ((CanvasNodeID) -> String?)?

  public private(set) var navigationCursor: CanvasNodeID?
  public private(set) var visibleSignpostCount = 0
  public private(set) var isPreviewVisible = false
  public private(set) var wireSession: WorkspaceWireSession?
  public let wireChrome = WorkspaceWireDraftChrome()
  public private(set) var armedHubCardID: UUID?

  private weak var oldAttention: TileAttentionStore?
  private var oldAttentionObserver: UUID?
  private var knownWaitingIDs = Set<CanvasNodeID>()
  private weak var installedIn: NSView?
  private var currentViewport = CanvasViewport.default
  private var currentViewSize = CanvasSize.zero
  private var currentSelection: Set<CanvasNodeID> = []
  private var currentFocusedNodeID: CanvasNodeID?
  private var currentOverviewing = false
  private var currentPresenting = false
  private var geometryFingerprint: GeometryFingerprint?
  private var hubViews: [UUID: WorkspaceHubView] = [:]
  private var signpostViews: [ConnectionID: WorkspaceMemberControl] = [:]
  private let previewView = WorkspaceMemberPreviewView(frame: .zero)
  private var previewTimer: Timer?
  private var previewIdentity: ConnectionID?
  private struct GitCaptionCache {
    var path: String
    var caption: String
  }
  private var gitCaptions: [UUID: GitCaptionCache] = [:]
  private var gitCaptionTasks: [UUID: Task<Void, Never>] = [:]
  private var pulseLayer: CAShapeLayer?
  public var gitCaptionProvider: (@Sendable (String) -> String?)?
  public static let waitingWirePulseDuration: CFTimeInterval = 0.6
  private struct HubDrag {
    var workspaceID: UUID
    var sourceAnchor: CanvasPoint
    var latestAnchor: CanvasPoint
    var movesMembers: Bool
    var sourceMemberFrames: [CanvasNodeID: CanvasRect]
  }
  private var hubDrag: HubDrag?
  private var hubCardArmTimer: Timer?
  private var hubCardArmCandidate: UUID?
  private struct ProjectedHub {
    var hub: Hub
    var mode: WorkspaceHubViewMode
    var frame: CGRect
    var ports: [WorkspaceHubPortPresentation]
    var vacantPortCenter: CGPoint?
    var isClampedProxy: Bool
  }

  public init(theme: MosaicTheme = .standard) {
    self.theme = theme
    superInitOverlay()
  }

  /// Calling this repeatedly is harmless and never creates duplicate harness layers.
  public func install(in view: NSView) {
    if !view.wantsLayer { view.wantsLayer = true }
    installedIn = view
    if harnessLayer.superlayer !== view.layer {
      harnessLayer.removeFromSuperlayer()
      view.layer?.addSublayer(harnessLayer)
    }
    harnessLayer.zPosition = -0.5
    harnessLayer.frame = view.bounds
    if footprintLayer.superlayer !== view.layer {
      footprintLayer.removeFromSuperlayer()
      view.layer?.addSublayer(footprintLayer)
    }
    footprintLayer.zPosition = -0.45
    footprintLayer.frame = view.bounds
    if hubOverlay.superview !== view {
      hubOverlay.removeFromSuperview()
      view.addSubview(hubOverlay)
    }
    hubOverlay.frame = view.bounds
    hubOverlay.autoresizingMask = [.width, .height]
    if previewView.superview !== hubOverlay {
      previewView.removeFromSuperview()
      hubOverlay.addSubview(previewView)
    }
    previewView.isHidden = true
    hubOverlay.isHidden = true
    wireChrome.install(in: view)
#if DEBUG
    if circlePreview.superview !== view { view.addSubview(circlePreview) }
    circlePreview.frame = view.bounds
    circlePreview.autoresizingMask = [.width, .height]
    circlePreview.wantsLayer = true
    circlePreview.layer?.zPosition = -0.4
    circlePreview.onAccessibilityActivate = { [weak self] id, navigate in
      self?.activateCircleHub(id, navigate: navigate)
      _ = self?.claimNavigationFocus()
    }
    circlePreview.isHidden = true
#endif
  }

  public func uninstall() {
#if DEBUG
    circlePreview.removeFromSuperview()
    circleRouteCache = WorkspaceCircleRouteCache()
    circleRoutesDirty = true
    circleProjectionMilliseconds = []
#endif
    hubOverlay.removeFromSuperview()
    harnessLayer.removeFromSuperlayer()
    footprintLayer.removeFromSuperlayer()
    resetTransientPresentation()
    installedIn = nil
  }

  public func apply(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    diff: SceneDiff? = nil,
    forceGeometry: Bool = false
  ) {
    refreshGeometryIfNeeded(
      workspaces: workspaces,
      nodes: nodes,
      diff: diff,
      forceGeometry: forceGeometry
    )
    projectCurrentFrame()
  }

  /// Refreshes the source-side fingerprint without projecting another frame.
  /// The canvas calls this immediately before a camera projection so transient
  /// local tile frames (which exist before the store echo) move their cached
  /// endpoints too. A viewport-only call only compares the fingerprint and
  /// therefore does not walk the geometry.
  func refreshGeometryIfNeeded(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    diff: SceneDiff? = nil,
    forceGeometry: Bool = false
  ) {
    // Member preview updates re-enter through the canvas snapshot, whose
    // workspace anchor is still committed state. Keep the gesture-owned
    // anchor until commit/cancel; do not let that echo rewind the hub.
    let workspaces = workspaces.map { workspace in
      guard let drag = hubDrag, drag.workspaceID == workspace.id else { return workspace }
      var projected = workspace
      projected.anchor = drag.latestAnchor
      return projected
    }
    let priorFold = workspaceValues.reduce(into: [UUID: Bool]()) {
      if $0[$1.id] == nil { $0[$1.id] = $1.isFolded }
    }
    let nextFold = workspaces.reduce(into: [UUID: Bool]()) {
      if $0[$1.id] == nil { $0[$1.id] = $1.isFolded }
    }
    if priorFold != nextFold { dismissPreview() }
    let fingerprint = GeometryFingerprint(workspaces: workspaces, nodes: nodes)
    // SceneDiff is intentionally broad because legacy host/region animation
    // needs every model insertion/removal/move. Harness geometry has a
    // narrower canonical gate below: free/orphan nodes and source ordering do
    // not belong to the cached relation graph, so the blanket flag must never
    // force a world-path walk.
    _ = diff
    let shouldResolve = forceGeometry || geometryFingerprint != fingerprint
#if DEBUG
    if shouldResolve { circleRoutesDirty = true }
#endif
    self.workspaceValues = workspaces
    self.nodes = nodes
    guard isEnabled else {
      // Legacy presentation remains the default rollout. Keep the latest
      // source values, but defer the path walk until harness mode is enabled.
      geometryFingerprint = nil
      return
    }
    if shouldResolve {
      resolveCurrentGeometry(fingerprint: fingerprint)
    } else {
      let metadata = Dictionary(uniqueKeysWithValues: workspaces.map { ($0.id, $0) })
      worldScene.hubs = worldScene.hubs.map { hub in
        guard let workspace = metadata[hub.id] else { return hub }
        var updated = hub
        updated.name = workspace.name
        updated.accent = workspace.accent
        updated.shortcutDigit = workspace.shortcutDigit
        let subtitle = workspace.directoryPath ?? workspace.summary
        updated.subtitle = subtitle.isEmpty ? nil : String(subtitle.prefix(120))
        return updated
      }
    }
  }

  private func resolveCurrentGeometry(fingerprint: GeometryFingerprint? = nil) {
#if DEBUG
    circleRoutesDirty = true
#endif
    let fingerprint = fingerprint ?? GeometryFingerprint(
      workspaces: workspaceValues,
      nodes: nodes
    )
    let previous = Dictionary(uniqueKeysWithValues: worldScene.wires.map { ($0.id, $0.edge) })
    let previousFront = worldScene.expandedLayouts.mapValues(\.frontEdge)
    worldScene = WorkspaceHarnessGeometry.resolve(
      workspaces: workspaceValues,
      nodes: nodes,
      previousPortEdges: previous,
      previousFrontEdges: previousFront
    )
    geometryFingerprint = fingerprint
    metrics.worldRecomputeCount += 1
  }

  public func apply(
    snapshot: CanvasSceneSnapshot,
    diff: SceneDiff? = nil,
    forceGeometry: Bool = false
  ) {
    if currentOverviewing != snapshot.isOverviewing {
      if let id = hubDrag?.workspaceID { cancelHubDrag(id) }
      navigationCursor = nil
      dismissPreview()
    } else if currentFocusedNodeID != snapshot.focusedNodeID {
      dismissPreview()
    }
    currentViewport = snapshot.viewport
    currentSelection = snapshot.selection
    currentFocusedNodeID = snapshot.focusedNodeID
    currentOverviewing = snapshot.isOverviewing
    currentPresenting = snapshot.isPresentingMaximize
    apply(
      workspaces: snapshot.workspaces.map(\.workspace),
      nodes: snapshot.nodes,
      diff: diff,
      forceGeometry: forceGeometry
    )
    projectCurrentFrame()
  }

  public func project(
    viewport: CanvasViewport,
    viewSize: CanvasSize,
    selection: Set<CanvasNodeID> = [],
    focusedNodeID: CanvasNodeID? = nil,
    isOverviewing: Bool = false,
    isPresenting: Bool = false
  ) {
    let cameraOrModeChanged = currentViewport != viewport
      || currentViewSize != viewSize
      || currentOverviewing != isOverviewing
      || currentPresenting != isPresenting
    if cameraOrModeChanged {
      dismissPreview()
    }
    if currentOverviewing != isOverviewing || currentPresenting != isPresenting,
      let id = hubDrag?.workspaceID
    {
      cancelHubDrag(id)
    }
    currentViewport = viewport
    currentViewSize = viewSize
    currentSelection = selection
    currentFocusedNodeID = focusedNodeID
    currentOverviewing = isOverviewing
    currentPresenting = isPresenting
    projectCurrentFrame()
  }

  public func clearPresentation() {
    currentPresenting = true
    projectCurrentFrame()
  }

  public func setPresenting(_ presenting: Bool) {
    if currentPresenting != presenting {
      dismissPreview()
      if let id = hubDrag?.workspaceID { cancelHubDrag(id) }
    }
    currentPresenting = presenting
    projectCurrentFrame()
  }

  public var visibleHubViews: [WorkspaceHubView] {
    hubViews.values.filter { !$0.isHidden }
  }

  /// Claims keyboard ownership only for a materialized, logically expanded
  /// hub. Thumbnail presentation deliberately cannot own traversal focus.
  @discardableResult
  public func claimNavigationFocus() -> Bool {
#if DEBUG
    if isCirclePreview {
      guard circleNavigationAvailable, let host = installedIn, let window = host.window else { return false }
      return window.makeFirstResponder(host)
    }
#endif
    guard let id = presentation.expandedWorkspaceID,
      let layout = worldScene.expandedLayouts[id],
      !WorkspaceHubProjection.isThumbnail(
        expandedFrame: layout.frame,
        viewport: currentViewport
      ),
      let view = hubViews[id],
      !view.isHidden,
      let window = view.window
    else { return false }
    return window.makeFirstResponder(view)
  }

  /// A fresh canonical workspace focus/refit restarts traversal even when the
  /// same logical workspace was already expanded.
  public func prepareForWorkspaceFocus() {
    navigationCursor = nil
    dismissPreview()
  }

  private func projectCurrentFrame() {
#if DEBUG
    if !circlePreviewEnabled { circlePreview.isHidden = true }
#endif
    guard isEnabled, !currentViewSize.isEmpty else {
      clearProjectedPresentation()
      return
    }
    guard !currentPresenting else {
      metrics.projectionPassCount += 1
      clearProjectedPresentation()
      return
    }
#if DEBUG
    if circlePreviewEnabled {
      projectCirclePreview()
      return
    }
#endif

    let waiting = Set(attention?.allWaitingIDs() ?? [])
    let transform = CanvasTransform(viewport: currentViewport, viewSize: currentViewSize)
    let screenBounds = CanvasRect(x: 0, y: 0, width: currentViewSize.width, height: currentViewSize.height)
    let visibleWorld = currentViewport.visibleWorldRect(viewSize: currentViewSize)
    let cullWorld = visibleWorld.expanded(by: 64)
    let workspaceByID = workspaceValues.reduce(into: [UUID: CanvasWorkspace]()) {
      if $0[$1.id] == nil { $0[$1.id] = $1 }
    }
    let nodeByID = nodes.reduce(into: [CanvasNodeID: CanvasNode]()) {
      if $0[$1.id] == nil { $0[$1.id] = $1 }
    }
    let hidden = WorkspaceHubProjection.hiddenMemberIDs(
      workspaces: workspaceValues,
      nodes: nodes,
      revealedIDs: presentation.revealedMemberIDs
    )

    var projectedHubs: [ProjectedHub] = []
    var visibleHubs: [Hub] = []
    var visibleWires: [Wire] = []
    var visiblePortIDs = Set<ConnectionID>()
    var tiers: [CanvasNodeID: NodeRenderTier] = [:]
    var commands: [WorkspaceHarnessWireCommand] = []
    var footprintCommands: [WorkspaceFootprintCommand] = []

    if currentOverviewing {
      let overview = WorkspaceHubProjection.overviewLayout(
        workspaces: workspaceValues,
        nodes: nodes,
        expandedLayouts: worldScene.expandedLayouts
      )
      for card in overview.cards {
        guard let hub = worldScene.hubs.first(where: { $0.id == card.workspaceID }) else {
          continue
        }
        let frame = transform.viewRect(for: card.frame)
        guard frame.intersects(CGRect(screenBounds).insetBy(dx: -64, dy: -64)) else { continue }
        let ports = overviewPortPresentations(
          card: card,
          frame: frame,
          waiting: waiting,
          nodeByID: nodeByID
        )
        projectedHubs.append(
          ProjectedHub(
            hub: hub,
            mode: .overview,
            frame: frame,
            ports: ports,
            vacantPortCenter: nil,
            isClampedProxy: false
          )
        )
        visibleHubs.append(hub)
        let accent = workspaceByID[hub.id]?.accent.rgba ?? hub.accent.rgba
        let color = NSColor(
          srgbRed: accent.red,
          green: accent.green,
          blue: accent.blue,
          alpha: theme.alphaSubtle
        ).cgColor
        footprintCommands.append(contentsOf: card.footprintFrames.map {
          WorkspaceFootprintCommand(rect: transform.viewRect(for: $0), color: color)
        })
      }
    } else {
      for hub in worldScene.hubs {
        guard let workspace = workspaceByID[hub.id],
          let layout = worldScene.expandedLayouts[hub.id]
        else { continue }
        let logicallyExpanded = presentation.expandedWorkspaceID == hub.id
        let thumbnail = logicallyExpanded
          && WorkspaceHubProjection.isThumbnail(
            expandedFrame: layout.frame,
            viewport: currentViewport
          )
        let mode: WorkspaceHubViewMode
        if logicallyExpanded && !thumbnail {
          mode = workspace.isFolded ? .foldedExpanded : .expanded
        } else if thumbnail {
          mode = workspace.isFolded ? .foldedThumbnail : .thumbnail
        } else {
          mode = workspace.isFolded ? .foldedCollapsed : .collapsed
        }

        let waitingCount = hub.memberIDs.filter { waiting.contains($0) }.count
        let measured = WorkspaceHubView.measuredWidth(
          for: hub,
          waitingMemberCount: waitingCount,
          theme: theme
        )
        var frame: CGRect
        if mode.isExpanded {
          frame = transform.viewRect(for: layout.frame)
        } else {
          var width = measured
          if mode.isFolded {
            let chipTotal = layout.ports.reduce(CGFloat(0)) { partial, port in
              let node = nodeByID[port.nodeID]
              let title = {
                let value = node?.title ?? ""
                return value.isEmpty ? "Member" : value
              }()
              let digit = node?.shortcutDigit.map { "⌘\($0)" } ?? ""
              let text = digit.isEmpty ? title : "\(title)  \(digit)"
              let chip = min(
                120,
                max(
                  48,
                  ceil((text as NSString).size(withAttributes: [.font: theme.fontCaption]).width)
                    + WorkspacePortLampChrome.boxSide + theme.spacingM * 2
                )
              )
              return partial + chip
            }
            let gaps = theme.spacingXS * CGFloat(max(0, layout.ports.count - 1))
            width = max(width, chipTotal + gaps + theme.spacingL * 2)
          }
          let point = transform.viewPoint(for: hub.anchor)
          frame = CGRect(
            x: point.x - width / 2,
            y: point.y - theme.controlHeight / 2,
            width: width,
            height: theme.controlHeight
          )
        }

        let activeCompact = presentation.activeWorkspaceID == hub.id && !mode.isExpanded
        var clamped = false
        if activeCompact {
          let projected = WorkspaceHubProjection.clampScreenPill(
            CanvasRect(frame),
            into: screenBounds,
            inset: Double(theme.spacingM)
          )
          let clampedFrame = CGRect(projected)
          clamped = !rectsNearlyEqual(frame, clampedFrame)
          frame = clampedFrame
        }
        guard activeCompact || frame.intersects(CGRect(screenBounds).insetBy(dx: -64, dy: -64))
        else { continue }

        let ports = hubPortPresentations(
          hub: hub,
          layout: layout,
          mode: mode,
          frame: frame,
          transform: transform,
          waiting: waiting,
          nodeByID: nodeByID
        )
        if mode.isExpanded {
          requestGitCaptionIfNeeded(for: workspace)
        }
        let vacantCenter: CGPoint?
        if mode == .expanded {
          vacantCenter = facingPortCenter(
            worldPoint: layout.vacantPort.point,
            edge: layout.frontEdge,
            frame: frame,
            transform: transform
          )
        } else {
          vacantCenter = nil
        }
        projectedHubs.append(
          ProjectedHub(
            hub: hub,
            mode: mode,
            frame: frame,
            ports: ports,
            vacantPortCenter: vacantCenter,
            isClampedProxy: clamped
          )
        )
        visibleHubs.append(hub)
        if mode.isExpanded {
          visiblePortIDs.formUnion(layout.ports.map(\.connectionID))
        }
      }

      let projectedHubByID = Dictionary(uniqueKeysWithValues: projectedHubs.map { ($0.hub.id, $0) })

      for collapsedWire in worldScene.wires {
        guard let workspace = workspaceByID[collapsedWire.workspaceID],
          let node = nodeByID[collapsedWire.nodeID],
          let layout = worldScene.expandedLayouts[workspace.id]
        else { continue }
        let isWaiting = waiting.contains(node.id)
        let tier = NodeRenderTierResolver.tier(
          for: node,
          viewport: currentViewport,
          isSelected: currentSelection.contains(node.id),
          isFocused: currentFocusedNodeID == node.id
        )
        tiers[node.id] = tier
        guard !hidden.contains(node.id), isWaiting || tier != .thumbnail else { continue }
        let mode = projectedHubByID[workspace.id]?.mode
          ?? workspaceHubMode(for: workspace, layout: layout)
        let useExpanded = mode.isExpanded
        let wire = useExpanded
          ? worldScene.expandedWires[collapsedWire.id] ?? collapsedWire
          : collapsedWire
        guard wire.bounds.intersects(cullWorld) else { continue }
        visibleWires.append(wire)
        visiblePortIDs.insert(wire.id)
        let hubFrame = projectedHubByID[workspace.id]?.frame
          ?? compactHubFrame(
            for: worldScene.hubs.first(where: { $0.id == workspace.id })
              ?? Hub(
                id: workspace.id,
                name: workspace.name,
                subtitle: nil,
                accent: workspace.accent,
                shortcutDigit: workspace.shortcutDigit,
                anchor: workspace.anchor ?? .zero,
                memberIDs: []
              ),
            waitingMemberCount: layout.memberIDs.filter { waiting.contains($0) }.count,
            transform: transform
          )
        let projectedCurve = projectedWireCurve(
          collapsedWire: collapsedWire,
          expandedWire: worldScene.expandedWires[collapsedWire.id],
          layout: layout,
          mode: mode,
          frame: hubFrame,
          transform: transform
        )
        let lamp = WorkspacePortLamp.resolve(
          status: attention?.status(for: node.id) ?? .quiet,
          isDirectoryLagging: presentation.laggingMemberIDs.contains(node.id),
          kind: node.kind
        )
        let opacity: CGFloat
        switch lamp {
        case .waiting: opacity = WorkspaceWireInk.waitingOpacity
        case .exited: opacity = WorkspaceWireInk.exitedOpacity
        case .idle: opacity = WorkspaceWireInk.idleOpacity
        case .running, .lagging:
          opacity = useExpanded
            ? WorkspaceWireInk.expandedOpacity
            : WorkspaceWireInk.collapsedOpacity
        }
        commands.append(
          WorkspaceHarnessWireCommand(
            curve: projectedCurve,
            color: (isWaiting
              ? theme.colors.waiting
              : MosaicPalette.color(workspace.accent.rgba))
              .withAlphaComponent(isWaiting ? WorkspaceWireInk.waitingOpacity : opacity)
              .cgColor,
            lineWidth: isWaiting && WorkspaceWireInk.differentiatesWithoutColor
              ? WorkspaceWireInk.differentiatedWaitingLineWidth
              : WorkspaceWireInk.lineWidth,
            isWaiting: isWaiting
          )
        )
      }
    }

    visibility = Visibility(
      hubs: visibleHubs,
      wires: visibleWires,
      portIDs: visiblePortIDs,
      tiers: tiers,
      viewportWorldRect: visibleWorld
    )
    harnessLayer.frame = installedIn?.bounds ?? harnessLayer.frame
    footprintLayer.frame = installedIn?.bounds ?? footprintLayer.frame
    harnessLayer.isHidden = commands.isEmpty
    footprintLayer.isHidden = footprintCommands.isEmpty
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    harnessLayer.setCommands(
      commands,
      scale: installedIn?.window?.backingScaleFactor ?? 2
    )
    footprintLayer.setCommands(
      footprintCommands,
      scale: installedIn?.window?.backingScaleFactor ?? 2
    )
    CATransaction.commit()
    layoutHubViews(projectedHubs, waiting: waiting)
    layoutSignposts(
      transform: transform,
      screenBounds: screenBounds,
      workspaceByID: workspaceByID,
      nodeByID: nodeByID,
      waiting: waiting,
      hidden: hidden,
      projectedHubs: Dictionary(uniqueKeysWithValues: projectedHubs.map { ($0.hub.id, $0) })
    )
    metrics.projectionPassCount += 1
    metrics.visibleHubCount = visibleHubs.count
    metrics.visibleWireCount = visibleWires.count
    metrics.visiblePortCount = visiblePortIDs.count
  }

  private func workspaceHubMode(
    for workspace: CanvasWorkspace,
    layout: ExpandedWorkspaceLayout
  ) -> WorkspaceHubViewMode {
    let logicallyExpanded = presentation.expandedWorkspaceID == workspace.id
    let thumbnail = logicallyExpanded
      && WorkspaceHubProjection.isThumbnail(
        expandedFrame: layout.frame,
        viewport: currentViewport
      )
    if logicallyExpanded && !thumbnail {
      return workspace.isFolded ? .foldedExpanded : .expanded
    }
    if thumbnail {
      return workspace.isFolded ? .foldedThumbnail : .thumbnail
    }
    return workspace.isFolded ? .foldedCollapsed : .collapsed
  }

  private func compactHubFrame(
    for hub: Hub,
    waitingMemberCount: Int,
    transform: CanvasTransform
  ) -> CGRect {
    let width = WorkspaceHubView.measuredWidth(
      for: hub,
      waitingMemberCount: waitingMemberCount,
      theme: theme
    )
    let point = transform.viewPoint(for: hub.anchor)
    return CGRect(
      x: point.x - width / 2,
      y: point.y - theme.controlHeight / 2,
      width: width,
      height: theme.controlHeight
    )
  }

  private func projectedWireCurve(
    collapsedWire: Wire,
    expandedWire: Wire?,
    layout: ExpandedWorkspaceLayout,
    mode: WorkspaceHubViewMode,
    frame: CGRect,
    transform: CanvasTransform
  ) -> CubicBezier {
    if mode.isExpanded {
      return transform.curve(for: expandedWire?.curve ?? collapsedWire.curve)
    }

    let start: CGPoint
    switch layout.frontEdge {
    case .right:
      start = CGPoint(x: frame.maxX, y: frame.midY)
    case .left:
      start = CGPoint(x: frame.minX, y: frame.midY)
    case .top:
      start = CGPoint(x: frame.midX, y: frame.minY)
    case .bottom:
      start = CGPoint(x: frame.midX, y: frame.maxY)
    }
    let end = transform.viewPoint(for: collapsedWire.tilePoint)
    let outward = layout.frontEdge.outwardVector
    let tileOutward = collapsedWire.edge.outwardVector
    let controlDistance: CGFloat
    if layout.frontEdge.isHorizontal {
      controlDistance = min(96, max(18, abs(end.x - start.x) * 0.35))
      return CubicBezier(
        start: CanvasPoint(x: start.x, y: start.y),
        control1: CanvasPoint(
          x: start.x + CGFloat(outward.x) * controlDistance,
          y: start.y
        ),
        control2: CanvasPoint(
          x: end.x + CGFloat(tileOutward.x) * controlDistance,
          y: end.y
        ),
        end: CanvasPoint(x: end.x, y: end.y)
      )
    }

    controlDistance = min(96, max(18, abs(end.y - start.y) * 0.35))
    return CubicBezier(
      start: CanvasPoint(x: start.x, y: start.y),
      control1: CanvasPoint(
        x: start.x,
        y: start.y + CGFloat(outward.y) * controlDistance
      ),
      control2: CanvasPoint(
        x: end.x,
        y: end.y + CGFloat(tileOutward.y) * controlDistance
      ),
      end: CanvasPoint(x: end.x, y: end.y)
    )
  }

  private func layoutHubViews(_ projected: [ProjectedHub], waiting: Set<CanvasNodeID>) {
    hubOverlay.isHidden = false
    let visibleIDs = Set(projected.map(\.hub.id))
    for (id, view) in hubViews where !visibleIDs.contains(id) {
      if hubDrag?.workspaceID == id { cancelHubDrag(id) }
      view.isHidden = true
      releaseNavigationFocus(from: view)
    }
    let backing = installedIn?.window?.backingScaleFactor ?? 2
    for item in projected {
      let view = hubViews[item.hub.id] ?? makeHubView(id: item.hub.id)
      let waitingCount = item.hub.memberIDs.filter { waiting.contains($0) }.count
      view.update(
        hub: item.hub,
        mode: item.mode,
        waitingMemberCount: waitingCount,
        ports: item.ports,
        vacantPortCenter: item.vacantPortCenter,
        clampedProxy: item.isClampedProxy,
        gitCaption: item.mode.isExpanded ? gitCaptions[item.hub.id]?.caption : nil,
        theme: theme
      )
      view.setConnectArmed(armedHubCardID == item.hub.id)
      view.isHidden = false
      view.frame = item.frame.alignedToBackingScale(backing)
      view.layoutSubtreeIfNeeded()
      if !item.mode.isExpanded { releaseNavigationFocus(from: view) }
    }
    if !isPreviewVisible { hubOverlay.addSubview(previewView) }
  }

  private func releaseNavigationFocus(from view: WorkspaceHubView) {
    guard let window = view.window, window.firstResponder === view else { return }
    if !window.makeFirstResponder(installedIn) {
      window.makeFirstResponder(nil)
    }
  }

  private func facingPortCenter(
    worldPoint: CanvasPoint,
    edge: PortEdge,
    frame: CGRect,
    transform: CanvasTransform
  ) -> CGPoint {
    let absolute = transform.viewPoint(for: worldPoint)
    let localX = absolute.x - frame.minX
    let localY = absolute.y - frame.minY
    let edgeInset: CGFloat = 0
    switch edge {
    case .right, .left:
      let inset = facingLaneInset(span: frame.height)
      let y = min(max(inset, localY), max(inset, frame.height - inset))
      return CGPoint(
        x: edge == .right ? frame.width - edgeInset : edgeInset,
        y: y
      )
    case .bottom, .top:
      let inset = facingLaneInset(span: frame.width)
      let x = min(max(inset, localX), max(inset, frame.width - inset))
      return CGPoint(
        x: x,
        y: edge == .bottom ? frame.height - edgeInset : edgeInset
      )
    }
  }

  private func facingLaneInset(span: CGFloat) -> CGFloat {
    min(32, max(4, span * 0.12))
  }

  private func hubPortPresentations(
    hub: Hub,
    layout: ExpandedWorkspaceLayout,
    mode: WorkspaceHubViewMode,
    frame: CGRect,
    transform: CanvasTransform,
    waiting: Set<CanvasNodeID>,
    nodeByID: [CanvasNodeID: CanvasNode]
  ) -> [WorkspaceHubPortPresentation] {
    let compact = !mode.isExpanded
    let count = layout.ports.count
    let foldedWidths: [CGFloat] = mode.isFolded
      ? layout.ports.map { port in
        let node = nodeByID[port.nodeID]
        let title = {
          let value = node?.title ?? ""
          return value.isEmpty ? "Workspace member" : value
        }()
        let digit = node?.shortcutDigit.map { "⌘\($0)" } ?? ""
        let text = digit.isEmpty ? title : "\(title)  \(digit)"
        return min(
          120,
          max(
            48,
            ceil((text as NSString).size(withAttributes: [.font: theme.fontCaption]).width)
              + WorkspacePortLampChrome.boxSide + theme.spacingM * 2
          )
        )
      }
      : []
    let foldedGap = theme.spacingXS
    let foldedTotal = foldedWidths.reduce(0, +) + foldedGap * CGFloat(max(0, count - 1))
    var foldedCenters: [CGPoint] = []
    if mode.isFolded, !foldedWidths.isEmpty {
      foldedCenters.reserveCapacity(foldedWidths.count)
      var cursor = (frame.width - foldedTotal) / 2
      for width in foldedWidths {
        foldedCenters.append(CGPoint(x: cursor + width / 2, y: frame.height / 2))
        cursor += width + foldedGap
      }
    }
    return layout.ports.enumerated().map { index, port in
      let center: CGPoint
      if compact {
        if mode.isFolded {
          center = foldedCenters[index]
        } else {
          let pitch = min(
            WorkspaceHubView.collapsedLampPitch,
            max(8, (frame.width - theme.spacingL * 2) / CGFloat(max(1, count + 1)))
          )
          let lampSpan = CGFloat(max(0, count - 1)) * pitch
          let shortcutWidth: CGFloat = hub.shortcutDigit.map { digit in
            ceil(
              ("⌘⇧\(digit)" as NSString)
                .size(withAttributes: [.font: theme.fontCaption])
                .width
            ) + theme.spacingS
          } ?? 0
          let hasWaitingMark = !mode.isFolded
            && layout.memberIDs.contains(where: waiting.contains)
          let waitingMarkReserve: CGFloat = hasWaitingMark
            ? 6 + theme.spacingXS
            : 0
          let rightBoundary = frame.width - theme.spacingM
            - waitingMarkReserve
            - (shortcutWidth > 0 ? shortcutWidth + theme.spacingXS : 0)
          let startX = max(
            theme.spacingM + theme.spacingL + WorkspacePortLampChrome.boxSide / 2,
            rightBoundary - lampSpan - WorkspacePortLampChrome.boxSide / 2
          )
          center = CGPoint(
            x: startX + CGFloat(index) * pitch,
            y: frame.height / 2
          )
        }
      } else {
        center = facingPortCenter(
          worldPoint: port.point,
          edge: port.edge,
          frame: frame,
          transform: transform
        )
      }
      let node = nodeByID[port.nodeID]
      let lagging = presentation.laggingMemberIDs.contains(port.nodeID)
      let status = attention?.status(for: port.nodeID) ?? .quiet
      let lamp = WorkspacePortLamp.resolve(
        status: status,
        isDirectoryLagging: lagging,
        kind: node?.kind ?? .placeholder
      )
      return WorkspaceHubPortPresentation(
        nodeID: port.nodeID,
        title: {
          let value = node?.title ?? ""
          return value.isEmpty ? "Workspace member" : value
        }(),
        shortcutDigit: node?.shortcutDigit,
        center: center,
        edge: port.edge,
        lamp: lamp,
        isWaiting: waiting.contains(port.nodeID),
        isRevealed: presentation.revealedMemberIDs.contains(port.nodeID),
        isDirectoryLagging: lagging,
        isFocused: navigationCursor == port.nodeID,
        isArmed: isWireCandidate(port.nodeID)
      )
    }
  }

  private func isWireCandidate(_ nodeID: CanvasNodeID) -> Bool {
    guard case let .tile(candidateID, _, _) = wireSession?.candidate else { return false }
    return candidateID == nodeID
  }

  private func overviewPortPresentations(
    card: WorkspaceHubProjection.OverviewHubCard,
    frame: CGRect,
    waiting: Set<CanvasNodeID>,
    nodeByID: [CanvasNodeID: CanvasNode]
  ) -> [WorkspaceHubPortPresentation] {
    let count = card.memberIDs.count
    let pitch = min(18, max(6, (frame.width - theme.spacingL * 2) / CGFloat(max(1, count))))
    return card.memberIDs.enumerated().map { index, id in
      let node = nodeByID[id]
      let lagging = presentation.laggingMemberIDs.contains(id)
      let status = attention?.status(for: id) ?? .quiet
      let lamp = WorkspacePortLamp.resolve(
        status: status,
        isDirectoryLagging: lagging,
        kind: node?.kind ?? .placeholder
      )
      return WorkspaceHubPortPresentation(
        nodeID: id,
        title: {
          let value = node?.title ?? ""
          return value.isEmpty ? "Workspace member" : value
        }(),
        shortcutDigit: node?.shortcutDigit,
        center: CGPoint(
          x: frame.width / 2 + (CGFloat(index) - (CGFloat(count) - 1) / 2) * pitch,
          y: max(theme.spacingM, frame.height - theme.spacingM)
        ),
        lamp: lamp,
        isWaiting: waiting.contains(id),
        isRevealed: false,
        isDirectoryLagging: lagging
      )
    }
  }

  private func layoutSignposts(
    transform: CanvasTransform,
    screenBounds: CanvasRect,
    workspaceByID: [UUID: CanvasWorkspace],
    nodeByID: [CanvasNodeID: CanvasNode],
    waiting: Set<CanvasNodeID>,
    hidden: Set<CanvasNodeID>,
    projectedHubs: [UUID: ProjectedHub]
  ) {
    guard !currentOverviewing else {
      signpostViews.values.forEach { $0.isHidden = true }
      visibleSignpostCount = 0
      return
    }
    let comfortableWorld = WorkspaceHubProjection.comfortableWorldRect(
      viewport: currentViewport,
      viewSize: currentViewSize
    )
    var candidates: [WorkspaceHubProjection.SignpostCandidate] = []
    for collapsed in worldScene.wires {
      guard let workspace = workspaceByID[collapsed.workspaceID],
        let node = nodeByID[collapsed.nodeID],
        !node.frame.isEmpty,
        !WorkspaceHubProjection.containsCompleteFrame(node.frame, in: comfortableWorld)
      else { continue }
      let isWaiting = waiting.contains(node.id)
      let isOrdinary = presentation.expandedWorkspaceID == workspace.id
        && !hidden.contains(node.id)
      guard isWaiting || isOrdinary else { continue }

      guard let layout = worldScene.expandedLayouts[workspace.id] else { continue }
      let mode = projectedHubs[workspace.id]?.mode
        ?? workspaceHubMode(for: workspace, layout: layout)
      let hubFrame = projectedHubs[workspace.id]?.frame
        ?? compactHubFrame(
          for: worldScene.hubs.first(where: { $0.id == workspace.id })
            ?? Hub(
              id: workspace.id,
              name: workspace.name,
              subtitle: nil,
              accent: workspace.accent,
              shortcutDigit: workspace.shortcutDigit,
              anchor: workspace.anchor ?? .zero,
              memberIDs: []
            ),
          waitingMemberCount: layout.memberIDs.filter { waiting.contains($0) }.count,
          transform: transform
        )
      let projectedCurve = projectedWireCurve(
        collapsedWire: collapsed,
        expandedWire: worldScene.expandedWires[collapsed.id],
        layout: layout,
        mode: mode,
        frame: hubFrame,
        transform: transform
      )
      guard let exit = WorkspaceHubProjection.viewportExit(
        for: projectedCurve,
        viewportRect: screenBounds
      ) else { continue }
      var center = exit.point
      switch exit.edge {
      case .left: center.x = 16
      case .right: center.x = screenBounds.maxX - 16
      case .top: center.y = 12
      case .bottom: center.y = screenBounds.maxY - 12
      }
      let title = node.title.isEmpty ? "Member" : node.title
      let digit = node.shortcutDigit
      let label = digit.map { "\(title)  ⌘\($0)" } ?? title
      let labelWidth = ceil(
        (label as NSString).size(withAttributes: [.font: theme.fontCaption]).width
      )
      let width = min(160, max(56, labelWidth + WorkspacePortLampChrome.boxSide + theme.spacingM * 2))
      let height: CGFloat = 24
      var originX = center.x - width / 2
      originX = min(max(8, originX), CGFloat(screenBounds.maxX) - width - 8)
      let originY = center.y - height / 2
      candidates.append(
        WorkspaceHubProjection.SignpostCandidate(
          workspaceID: workspace.id,
          nodeID: node.id,
          rect: CanvasRect(
            x: Double(originX),
            y: Double(originY),
            width: Double(width),
            height: Double(height)
          ),
          crossing: exit.point,
          edge: exit.edge,
          isWaiting: isWaiting,
          waitingTimestamp: attention?.record(for: node.id)?.updatedAt,
          isActiveExpanded: presentation.expandedWorkspaceID == workspace.id
        )
      )
    }

    let resolved = WorkspaceHubProjection.resolveSignposts(candidates)
    let live = Set(resolved.map { ConnectionID(workspaceID: $0.workspaceID, nodeID: $0.nodeID) })
    for (id, view) in signpostViews where !live.contains(id) { view.isHidden = true }
    for candidate in resolved {
      let id = ConnectionID(workspaceID: candidate.workspaceID, nodeID: candidate.nodeID)
      let control = signpostViews[id] ?? makeSignpostView(id)
      control.nodeID = candidate.nodeID
      let member = nodeByID[candidate.nodeID]
      let title = member?.title ?? ""
      let displayTitle = title.isEmpty ? "Member" : title
      let digit = member?.shortcutDigit
      let lagging = presentation.laggingMemberIDs.contains(candidate.nodeID)
      let status = attention?.status(for: candidate.nodeID) ?? .quiet
      let lamp = WorkspacePortLamp.resolve(
        status: status,
        isDirectoryLagging: lagging,
        kind: member?.kind ?? .placeholder
      )
      control.apply(
        lamp: lamp,
        title: displayTitle,
        shortcutDigit: digit,
        accent: workspaceByID[candidate.workspaceID]?.accent.rgba
          ?? MosaicRGBA(red: 0.2, green: 0.45, blue: 0.8, alpha: 1),
        theme: theme,
        chipChrome: true,
        waitingChip: candidate.isWaiting
      )
      control.frame = CGRect(candidate.rect)
      control.isHidden = false
      control.setAccessibilityIdentifier(
        "workspace-signpost-\(candidate.workspaceID.uuidString)-\(candidate.nodeID.rawValue.uuidString)"
      )
      control.setAccessibilityLabel(title.isEmpty ? "Offscreen workspace member" : title)
      control.setAccessibilityHelp("Reveal and navigate to this offscreen workspace member")
      var value = candidate.isWaiting ? "waiting" : "offscreen"
      if let digit { value += ", ⌘\(digit)" }
      control.setAccessibilityValue(value)
    }
    visibleSignpostCount = resolved.count
    if isPreviewVisible { hubOverlay.addSubview(previewView) }
  }

  private func makeSignpostView(_ id: ConnectionID) -> WorkspaceMemberControl {
    let control = WorkspaceMemberControl(frame: .zero)
    control.nodeID = id.nodeID
    control.onPress = { [weak self] nodeID in
      self?.navigate(id.workspaceID, to: nodeID)
    }
    control.onShowMenu = { [weak self] nodeID, event in
      self?.onMemberMenuRequested?(id.workspaceID, nodeID, event)
    }
    control.onHover = { [weak self] nodeID in
      self?.hover(id.workspaceID, nodeID: nodeID)
    }
    signpostViews[id] = control
    hubOverlay.addSubview(control)
    return control
  }

  private func requestGitCaptionIfNeeded(for workspace: CanvasWorkspace) {
    guard let path = workspace.directoryPath?.trimmingCharacters(in: .whitespacesAndNewlines),
      !path.isEmpty
    else { return }
    if let cached = gitCaptions[workspace.id] {
      if cached.path == path { return }
      gitCaptions[workspace.id] = nil
    }
    if gitCaptionTasks[workspace.id] != nil { return }
    let workspaceID = workspace.id
    let provider = gitCaptionProvider
    gitCaptionTasks[workspaceID] = Task { [weak self] in
      let caption: String
      if let provider {
        caption = provider(path) ?? ""
      } else {
        caption = await Task.detached(priority: .utility) {
          GitInspect.hubCaption(directoryPath: path) ?? ""
        }.value
      }
      guard let self else { return }
      self.gitCaptionTasks[workspaceID] = nil
      let currentPath = self.workspaceValues
        .first { $0.id == workspaceID }?
        .directoryPath?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard currentPath == path else { return }
      guard self.presentation.expandedWorkspaceID == workspaceID else { return }
      self.gitCaptions[workspaceID] = GitCaptionCache(path: path, caption: caption)
      self.projectCurrentFrame()
    }
  }

  public func pulseWaitingWire(for nodeID: CanvasNodeID) {
    if isCirclePreview {
      pulseLayer?.removeFromSuperlayer()
      pulseLayer = nil
      return
    }
    guard isEnabled else { return }
    guard let host = installedIn else { return }
    let transform = CanvasTransform(viewport: currentViewport, viewSize: currentViewSize)
    guard let collapsedWire = worldScene.wires.first(where: { $0.nodeID == nodeID }),
      let workspace = workspaceValues.first(where: { $0.id == collapsedWire.workspaceID }),
      let layout = worldScene.expandedLayouts[workspace.id]
    else { return }
    let mode = workspaceHubMode(for: workspace, layout: layout)
    let hub = worldScene.hubs.first(where: { $0.id == workspace.id })
      ?? Hub(
        id: workspace.id,
        name: workspace.name,
        subtitle: nil,
        accent: workspace.accent,
        shortcutDigit: workspace.shortcutDigit,
        anchor: workspace.anchor ?? .zero,
        memberIDs: []
      )
    let hubFrame = hubViews[workspace.id]?.frame
      ?? compactHubFrame(for: hub, waitingMemberCount: 1, transform: transform)
    let curve = projectedWireCurve(
      collapsedWire: collapsedWire,
      expandedWire: worldScene.expandedWires[collapsedWire.id],
      layout: layout,
      mode: mode,
      frame: hubFrame,
      transform: transform
    )
    pulseLayer?.removeFromSuperlayer()
    pulseLayer = nil
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    let layer = CAShapeLayer()
    layer.name = "mosaic.workspaceWire.pulse"
    layer.fillColor = nil
    layer.strokeColor = theme.colors.waiting.cgColor
    layer.lineWidth = 4
    layer.lineCap = .round
    layer.lineJoin = .round
    layer.zPosition = 60
    let path = CGMutablePath()
    path.move(to: CGPoint(x: curve.start.x, y: curve.start.y))
    path.addCurve(
      to: CGPoint(x: curve.end.x, y: curve.end.y),
      control1: CGPoint(x: curve.control1.x, y: curve.control1.y),
      control2: CGPoint(x: curve.control2.x, y: curve.control2.y)
    )
    layer.path = path
    layer.strokeStart = 0
    layer.strokeEnd = 0
    host.layer?.addSublayer(layer)
    pulseLayer = layer
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self, weak layer] in
      layer?.removeFromSuperlayer()
      if let self, let layer, self.pulseLayer === layer {
        self.pulseLayer = nil
      }
    }
    let animation = CABasicAnimation(keyPath: "strokeEnd")
    animation.fromValue = 0
    animation.toValue = 1
    animation.duration = Self.waitingWirePulseDuration
    animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    animation.fillMode = .forwards
    animation.isRemovedOnCompletion = false
    layer.add(animation, forKey: "mosaic.workspaceWire.pulse")
    CATransaction.commit()
  }

  public var activePulseLayerForTesting: CAShapeLayer? { pulseLayer }

  private func selectWorkspace(_ id: UUID) {
    dismissPreview()
    navigationCursor = nil
    onWorkspaceSelected?(id)
  }

  private func requestWorkspaceNavigation(_ id: UUID) {
    dismissPreview()
    navigationCursor = nil
    onWorkspaceNavigationRequested?(id)
  }

  private func selectOverviewWorkspace(_ id: UUID) {
    dismissPreview()
    onOverviewWorkspacePickRequested?(id)
  }

  private func requestFold(_ id: UUID) {
    dismissPreview()
    navigationCursor = nil
    onFoldToggleRequested?(id)
  }

  private func navigate(_ workspaceID: UUID, to nodeID: CanvasNodeID) {
    guard worldScene.expandedLayouts[workspaceID]?.memberIDs.contains(nodeID) == true else {
      return
    }
    dismissPreview()
    navigationCursor = nodeID
    onMemberNavigationRequested?(workspaceID, nodeID)
#if DEBUG
    if isCirclePreview {
      _ = claimNavigationFocus()
      return
    }
#endif
    if let view = hubViews[workspaceID], view.mode.isExpanded {
      _ = view.window?.makeFirstResponder(view)
    }
  }

  private func toggleReveal(_ workspaceID: UUID, nodeID: CanvasNodeID) {
    guard worldScene.expandedLayouts[workspaceID]?.memberIDs.contains(nodeID) == true else {
      return
    }
    dismissPreview()
    navigationCursor = nodeID
    onMemberRevealToggleRequested?(workspaceID, nodeID)
  }

  private func traverse(_ workspaceID: UUID, backwards: Bool) {
    guard presentation.expandedWorkspaceID == workspaceID,
      let order = worldScene.expandedLayouts[workspaceID]?.memberIDs,
      !order.isEmpty
    else { return }
#if DEBUG
    if isCirclePreview {
      guard circleNavigationAvailable else { return }
    } else {
      guard hubViews[workspaceID]?.mode.isExpanded == true else { return }
    }
#else
    guard hubViews[workspaceID]?.mode.isExpanded == true else { return }
#endif
    let target: CanvasNodeID
    let seed = navigationCursor ?? currentFocusedNodeID
    if let seed, let index = order.firstIndex(of: seed) {
      let delta = backwards ? -1 : 1
      target = order[(index + delta + order.count) % order.count]
    } else {
      target = backwards ? order[order.count - 1] : order[0]
    }
    navigate(workspaceID, to: target)
  }

  private func focusExit() {
    if cancelWireSession() { return }
    dismissPreview()
    navigationCursor = nil
    onWorkspaceFocusExitRequested?()
  }

  public var isWiring: Bool { wireSession != nil }

  @discardableResult
  public func cancelActiveHubDrag() -> Bool {
    guard let id = hubDrag?.workspaceID else { return false }
    cancelHubDrag(id)
    if let view = hubViews[id] {
      view.clearDragStateForCancel()
    }
    return true
  }

  @discardableResult
  public func cancelWireSession() -> Bool {
    guard wireSession != nil else { return false }
    wireSession = nil
    wireChrome.clear()
    onWireSessionChanged?(nil)
    return true
  }

  public func beginVacantPortWire(workspaceID: UUID, atWorld point: CanvasPoint) {
    guard !currentOverviewing, !currentPresenting,
      hubViews[workspaceID]?.mode == .expanded,
      hubViews[workspaceID]?.isClampedProxy != true
    else { return }
    dismissPreview()
    disarmHubCard()
    wireSession = WorkspaceWireSession(
      origin: .vacantPort(workspaceID: workspaceID),
      pointerWorld: point,
      startWorld: point
    )
    onWireSessionChanged?(wireSession)
    refreshWireChrome()
  }

  public func beginTilePortWire(
    nodeID: CanvasNodeID,
    workspaceID: UUID,
    atWorld point: CanvasPoint
  ) {
    guard !currentOverviewing, !currentPresenting,
      hubViews[workspaceID]?.mode == .expanded,
      hubViews[workspaceID]?.isClampedProxy != true
    else { return }
    dismissPreview()
    disarmHubCard()
    wireSession = WorkspaceWireSession(
      origin: .tilePort(nodeID: nodeID, workspaceID: workspaceID),
      pointerWorld: point,
      startWorld: point
    )
    onWireSessionChanged?(wireSession)
    refreshWireChrome()
  }

  public func updateWirePointer(
    atWorld point: CanvasPoint,
    viewPoint: CGPoint,
    transform: CanvasTransform
  ) {
    guard var session = wireSession else { return }
    session.pointerWorld = point
    let previousSnap = session.didSnap
    session = resolveWireCandidate(session, transform: transform)
    wireSession = session
    onWireSessionChanged?(session)
    if session.didSnap, !previousSnap {
      let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      wireChrome.fireSnapHaptic(reduceMotion: reduceMotion)
    }
    refreshWireChrome(viewPoint: viewPoint, transform: transform)
  }

  @discardableResult
  public func finishWire(
    atWorld point: CanvasPoint,
    viewPoint: CGPoint,
    transform: CanvasTransform,
    event: NSEvent?
  ) -> WorkspaceWireCommit {
    guard var session = wireSession else { return .cancelled }
    session.pointerWorld = point
    session = resolveWireCandidate(session, transform: transform)
    wireSession = nil
    wireChrome.clear()
    onWireSessionChanged?(nil)

    switch session.origin {
    case let .vacantPort(workspaceID):
      switch session.candidate {
      case let .tile(nodeID, _, currentWorkspaceID):
        if currentWorkspaceID == workspaceID { return .cancelled }
        onWorkspaceMembershipAssigned?([nodeID], workspaceID, [])
        return .membership(nodeIDs: [nodeID], workspaceID: workspaceID, frameUpdates: [])
      case .blank:
        onWireCreateAtBlank?(workspaceID, point, event)
        return .createAtBlank(workspaceID: workspaceID, point: point)
      case .vacantPort, nil:
        return .cancelled
      }
    case let .tilePort(nodeID, sourceWorkspaceID):
      switch session.candidate {
      case let .vacantPort(targetID):
        if targetID == sourceWorkspaceID { return .cancelled }
        onWorkspaceMembershipAssigned?([nodeID], targetID, [])
        return .membership(nodeIDs: [nodeID], workspaceID: targetID, frameUpdates: [])
      case .blank:
        onWorkspaceMembershipAssigned?([nodeID], nil, [])
        return .membership(nodeIDs: [nodeID], workspaceID: nil, frameUpdates: [])
      case .tile, nil:
        return .cancelled
      }
    }
  }

  public func vacantPortHitTest(atViewPoint point: CGPoint) -> UUID? {
    guard !currentOverviewing, !currentPresenting else { return nil }
    for (id, view) in hubViews where !view.isHidden && view.mode == .expanded && !view.isClampedProxy {
      guard let localFrame = view.vacantPortFrameInSuperview else { continue }
      let frame = hubOverlay.convert(localFrame, to: installedIn)
      let hit = CGRect(x: frame.midX - 12, y: frame.midY - 12, width: 24, height: 24)
      if hit.contains(point) { return id }
    }
    return nil
  }

  public func wireSegmentHitTest(
    atViewPoint point: CGPoint,
    transform: CanvasTransform
  ) -> (workspaceID: UUID, nodeID: CanvasNodeID)? {
    guard !isCirclePreview else { return nil }
    guard !currentOverviewing, !currentPresenting,
      let expandedID = presentation.expandedWorkspaceID,
      let view = hubViews[expandedID],
      view.mode == .expanded,
      !view.isClampedProxy
    else { return nil }
    let probe = CanvasPoint(x: Double(point.x), y: Double(point.y))
    var best: (UUID, CanvasNodeID, Double)?
    for (connection, wire) in worldScene.expandedWires
    where connection.workspaceID == expandedID {
      if let node = nodes.first(where: { $0.id == wire.nodeID }),
        transform.viewRect(for: node.frame).contains(point)
      {
        continue
      }
      let viewCurve = transform.curve(for: wire.curve)
      let distance = viewCurve.distance(to: probe)
      if distance <= 8, best == nil || distance < best!.2 {
        best = (expandedID, wire.nodeID, distance)
      }
    }
    guard let best else { return nil }
    return (best.0, best.1)
  }

  public func nextFrontColumnFrame(
    for workspaceID: UUID,
    nodeID: CanvasNodeID? = nil,
    size: CanvasSize
  ) -> CanvasRect? {
    guard let layout = worldScene.expandedLayouts[workspaceID],
      let anchor = uniqueWorkspace(workspaceID)?.anchor
    else { return nil }
    let members = nodes.filter {
      $0.workspaceID == workspaceID && !$0.frame.isEmpty && $0.id != nodeID
    }
    return WorkspaceHarnessGeometry.nextFrontColumnFrame(
      layout: layout,
      anchor: anchor,
      members: members,
      size: size
    )
  }

  public func updateHubCardArming(
    atViewPoint point: CGPoint,
    draggingNodeIDs: [CanvasNodeID]
  ) {
    guard draggingNodeIDs.count == 1,
      !currentOverviewing,
      !currentPresenting,
      wireSession == nil
    else {
      disarmHubCard()
      return
    }
    let hitID = hubViews.first(where: { _, view in
      !view.isHidden
        && !view.isClampedProxy
        && view.mode != .overview
        && view.frame.contains(hubOverlay.convert(point, from: installedIn))
    })?.key
    guard let hitID else {
      disarmHubCard()
      return
    }
    if hubCardArmCandidate != hitID {
      hubCardArmCandidate = hitID
      if armedHubCardID != nil { disarmHubCard(keepCandidate: true) }
      scheduleHubCardArm(for: hitID, near: point)
      return
    }
    if armedHubCardID == hitID { return }
    if hubCardArmTimer == nil {
      scheduleHubCardArm(for: hitID, near: point)
    }
  }

  public func consumeArmedHubCard() -> UUID? {
    let id = armedHubCardID
    disarmHubCard()
    return id
  }

  public func disarmHubCard(keepCandidate: Bool = false) {
    hubCardArmTimer?.invalidate()
    hubCardArmTimer = nil
    if let armedHubCardID {
      hubViews[armedHubCardID]?.setConnectArmed(false)
    }
    armedHubCardID = nil
    if !keepCandidate {
      hubCardArmCandidate = nil
    }
    if wireSession == nil {
      wireChrome.updateFeedback(text: nil, theme: theme, near: .zero)
    }
  }

  private func scheduleHubCardArm(for id: UUID, near point: CGPoint) {
    hubCardArmTimer?.invalidate()
    let timer = Timer(timeInterval: 0.25, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.hubCardArmCandidate == id else { return }
        self.armHubCard(id, near: point)
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    hubCardArmTimer = timer
  }

  private func armHubCard(_ id: UUID, near point: CGPoint) {
    guard armedHubCardID != id else { return }
    armedHubCardID = id
    hubViews[id]?.setConnectArmed(true)
    let name = uniqueWorkspace(id)?.name.isEmpty == false
      ? uniqueWorkspace(id)!.name
      : "Untitled Workspace"
    wireChrome.updateFeedback(
      text: "接到 \(name)",
      theme: theme,
      near: point
    )
  }

  private func resolveWireCandidate(
    _ session: WorkspaceWireSession,
    transform: CanvasTransform
  ) -> WorkspaceWireSession {
    var next = session
    let pointer = session.pointerWorld
    let viewPoint = transform.viewPoint(for: pointer)
    let snapRadius: CGFloat = 24

    if case .tilePort = session.origin {
      for (id, view) in hubViews where !view.isHidden && view.mode == .expanded && !view.isClampedProxy {
        guard let local = view.vacantPortFrameInSuperview else { continue }
        let frame = hubOverlay.convert(local, to: installedIn)
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if hypot(viewPoint.x - center.x, viewPoint.y - center.y) <= snapRadius {
          next.candidate = .vacantPort(workspaceID: id)
          next.didSnap = true
          return next
        }
      }
    }

    var bestTile: (CanvasNodeID, PortEdge, UUID?, CGFloat)?
    for node in nodes where !node.frame.isEmpty {
      if case let .tilePort(sourceID, _) = session.origin, sourceID == node.id { continue }
      let viewRect = transform.viewRect(for: node.frame)
      let dx = max(viewRect.minX - viewPoint.x, 0, viewPoint.x - viewRect.maxX)
      let dy = max(viewRect.minY - viewPoint.y, 0, viewPoint.y - viewRect.maxY)
      let distance = hypot(dx, dy)
      guard distance <= snapRadius || viewRect.contains(viewPoint) else { continue }
      let anchor: CanvasPoint
      if case let .vacantPort(workspaceID) = session.origin,
        let workspaceAnchor = uniqueWorkspace(workspaceID)?.anchor
      {
        anchor = workspaceAnchor
      } else if case let .tilePort(_, workspaceID) = session.origin,
        let workspaceAnchor = uniqueWorkspace(workspaceID)?.anchor
      {
        anchor = workspaceAnchor
      } else {
        continue
      }
      let edge = WorkspaceHarnessGeometry.tilePortEdge(
        for: node.frame,
        anchor: anchor,
        previous: session.previousTileEdge
      )
      let score = viewRect.contains(viewPoint) ? -1 : distance
      if bestTile == nil || score < bestTile!.3 {
        bestTile = (node.id, edge, node.workspaceID, score)
      }
    }
    if let bestTile {
      next.candidate = .tile(
        nodeID: bestTile.0,
        edge: bestTile.1,
        currentWorkspaceID: bestTile.2
      )
      next.previousTileEdge = bestTile.1
      next.didSnap = true
      return next
    }

    switch session.origin {
    case let .tilePort(sourceID, _):
      if let node = nodes.first(where: { $0.id == sourceID }),
        transform.viewRect(for: node.frame).contains(viewPoint)
      {
        next.candidate = nil
        next.didSnap = false
        next.previousTileEdge = nil
        return next
      }
    case let .vacantPort(workspaceID):
      if let view = hubViews[workspaceID], !view.isHidden {
        let hubFrame = hubOverlay.convert(view.frame, to: installedIn)
        if hubFrame.contains(viewPoint) {
          next.candidate = nil
          next.didSnap = false
          next.previousTileEdge = nil
          return next
        }
      }
    }

    next.candidate = .blank
    next.didSnap = false
    next.previousTileEdge = nil
    return next
  }

  private func refreshWireChrome(
    viewPoint: CGPoint? = nil,
    transform: CanvasTransform? = nil
  ) {
    guard let session = wireSession, let host = installedIn else {
      wireChrome.clear()
      return
    }
    let transform = transform ?? CanvasTransform(
      viewport: currentViewport,
      viewSize: currentViewSize
    )
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let startView: CGPoint
    switch session.origin {
    case let .vacantPort(workspaceID):
      if let layout = worldScene.expandedLayouts[workspaceID] {
        startView = transform.viewPoint(for: layout.vacantPort.point)
      } else {
        startView = transform.viewPoint(for: session.startWorld)
      }
    case let .tilePort(nodeID, workspaceID):
      if let node = nodes.first(where: { $0.id == nodeID }),
        let edge = worldScene.portEdges[ConnectionID(workspaceID: workspaceID, nodeID: nodeID)]
      {
        startView = transform.viewPoint(for: edge.midpoint(in: node.frame))
      } else {
        startView = transform.viewPoint(for: session.startWorld)
      }
    }
    let endView: CGPoint
    var halo: CGPoint?
    var feedback: String?
    switch session.candidate {
    case let .tile(nodeID, edge, currentWorkspaceID):
      if let node = nodes.first(where: { $0.id == nodeID }) {
        endView = transform.viewPoint(for: edge.midpoint(in: node.frame))
        halo = endView
      } else {
        endView = viewPoint ?? transform.viewPoint(for: session.pointerWorld)
      }
      let targetName = {
        if case let .vacantPort(id) = session.origin {
          return uniqueWorkspace(id)?.name
        }
        return uniqueWorkspace(session.sourceWorkspaceID)?.name
      }() ?? "Workspace"
      if let currentWorkspaceID,
        let fromName = uniqueWorkspace(currentWorkspaceID)?.name,
        currentWorkspaceID != session.sourceWorkspaceID
      {
        feedback = "Move from \(fromName) to \(targetName)"
      } else {
        feedback = targetName
      }
    case let .vacantPort(workspaceID):
      if let layout = worldScene.expandedLayouts[workspaceID] {
        endView = transform.viewPoint(for: layout.vacantPort.point)
        halo = endView
      } else {
        endView = viewPoint ?? transform.viewPoint(for: session.pointerWorld)
      }
      let name = uniqueWorkspace(workspaceID)?.name.isEmpty == false
        ? uniqueWorkspace(workspaceID)!.name
        : "Untitled Workspace"
      feedback = name
    case .blank, nil:
      endView = viewPoint ?? transform.viewPoint(for: session.pointerWorld)
      feedback = nil
    }
    let accentRGBA = uniqueWorkspace(session.sourceWorkspaceID)?.accent.rgba
      ?? MosaicBrand.tint
    let accent = NSColor(
      srgbRed: accentRGBA.red,
      green: accentRGBA.green,
      blue: accentRGBA.blue,
      alpha: 1
    )
    wireChrome.previewLayer.frame = host.bounds
    wireChrome.snapHaloLayer.frame = host.bounds
    wireChrome.updatePreview(from: startView, to: endView, accent: accent, reduceMotion: reduceMotion)
    wireChrome.updateSnapHalo(at: session.didSnap ? halo : nil, accent: accent)
    wireChrome.updateFeedback(
      text: feedback,
      theme: theme,
      near: endView
    )
  }

  private func beginHubDrag(_ workspaceID: UUID, movesMembers: Bool) {
    guard hubDrag == nil,
      wireSession == nil,
      let workspace = uniqueWorkspace(workspaceID),
      let anchor = workspace.anchor,
      anchor.x.isFinite,
      anchor.y.isFinite
    else { return }
    dismissPreview()
    disarmHubCard()
    let memberFrames = Dictionary(
      uniqueKeysWithValues: nodes.compactMap { node -> (CanvasNodeID, CanvasRect)? in
        guard node.workspaceID == workspaceID, !node.frame.isEmpty else { return nil }
        return (node.id, node.frame)
      }
    )
    hubDrag = HubDrag(
      workspaceID: workspaceID,
      sourceAnchor: anchor,
      latestAnchor: anchor,
      movesMembers: movesMembers,
      sourceMemberFrames: memberFrames
    )
  }

  private func updateHubDrag(_ workspaceID: UUID, delta: CGPoint) {
    guard var drag = hubDrag, drag.workspaceID == workspaceID else { return }
    let zoom = max(currentViewport.zoom, Double.leastNonzeroMagnitude)
    let worldDelta = CanvasPoint(x: Double(delta.x) / zoom, y: Double(delta.y) / zoom)
    let anchor = CanvasPoint(
      x: drag.sourceAnchor.x + worldDelta.x,
      y: drag.sourceAnchor.y + worldDelta.y
    )
    guard anchor.x.isFinite, anchor.y.isFinite else { return }
    drag.latestAnchor = anchor
    hubDrag = drag
    setLocalAnchor(anchor, workspaceID: workspaceID)
    if drag.movesMembers {
      let updates = drag.sourceMemberFrames.map { id, frame in
        CanvasNodeFrameUpdate(id: id, frame: frame.offset(by: worldDelta))
      }
      for update in updates {
        if let index = nodes.firstIndex(where: { $0.id == update.id }) {
          nodes[index].frame = update.frame
        }
      }
      resolveCurrentGeometry()
      projectCurrentFrame()
      onTransientMemberFramesChanged?(updates)
    }
  }

  private func finishHubDrag(_ workspaceID: UUID) {
    guard let drag = hubDrag, drag.workspaceID == workspaceID else { return }
    hubDrag = nil
    guard drag.latestAnchor.x.isFinite,
      drag.latestAnchor.y.isFinite
    else { return }
    let delta = CanvasPoint(
      x: drag.latestAnchor.x - drag.sourceAnchor.x,
      y: drag.latestAnchor.y - drag.sourceAnchor.y
    )
    let memberUpdates: [CanvasNodeFrameUpdate]
    if drag.movesMembers {
      memberUpdates = drag.sourceMemberFrames.map { id, frame in
        CanvasNodeFrameUpdate(id: id, frame: frame.offset(by: delta))
      }
    } else {
      memberUpdates = []
    }
    guard drag.latestAnchor != drag.sourceAnchor || memberUpdates.contains(where: {
      drag.sourceMemberFrames[$0.id] != $0.frame
    }) else { return }
    onWorkspaceAnchorCommitted?(workspaceID, drag.latestAnchor, memberUpdates)
  }

  private func cancelHubDrag(_ workspaceID: UUID) {
    guard let drag = hubDrag, drag.workspaceID == workspaceID else { return }
    hubDrag = nil
    setLocalAnchor(drag.sourceAnchor, workspaceID: workspaceID)
    if drag.movesMembers {
      let restores = drag.sourceMemberFrames.map {
        CanvasNodeFrameUpdate(id: $0.key, frame: $0.value)
      }
      for update in restores {
        if let index = nodes.firstIndex(where: { $0.id == update.id }) {
          nodes[index].frame = update.frame
        }
      }
      resolveCurrentGeometry()
      projectCurrentFrame()
      onTransientMemberFramesChanged?(restores)
    }
  }

  private func setLocalAnchor(_ anchor: CanvasPoint, workspaceID: UUID) {
    guard let index = workspaceValues.firstIndex(where: { $0.id == workspaceID }) else { return }
    workspaceValues[index].anchor = anchor
    resolveCurrentGeometry()
    projectCurrentFrame()
  }

  private func uniqueWorkspace(_ id: UUID) -> CanvasWorkspace? {
    let matches = workspaceValues.filter { $0.id == id }
    guard matches.count == 1 else { return nil }
    return matches[0]
  }

  private func hover(_ workspaceID: UUID, nodeID: CanvasNodeID?) {
    guard let nodeID else {
      dismissPreview()
      return
    }
    schedulePreview(workspaceID: workspaceID, nodeID: nodeID)
  }

  private func schedulePreview(workspaceID: UUID, nodeID: CanvasNodeID) {
    dismissPreview()
    let identity = ConnectionID(workspaceID: workspaceID, nodeID: nodeID)
    previewIdentity = identity
    let timer = Timer(timeInterval: 0.25, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.previewIdentity == identity else { return }
        self.showPreview(identity)
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    previewTimer = timer
  }

  private func showPreview(_ identity: ConnectionID) {
    guard let node = nodes.first(where: { $0.id == identity.nodeID }) else {
      dismissPreview()
      return
    }
    let raw = previewTextProvider?(node.id)
      ?? [node.title, node.kind.rawValue.capitalized, node.content].joined(separator: "\n")
    let lines = raw.split(whereSeparator: { $0.isNewline })
      .map(String.init)
      .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
      .prefix(3)
    let boundedBytes = Array(lines.joined(separator: "\n").utf8.prefix(2_048))
    let text = String(decoding: boundedBytes, as: UTF8.self)
    guard !text.isEmpty else {
      dismissPreview()
      return
    }
    previewView.update(text: text, theme: theme)
    let anchor = previewAnchorFrame(identity) ?? .zero
    let size = CGSize(width: 240, height: min(84, max(44, CGFloat(lines.count) * 18 + 16)))
    var frame = CGRect(
      x: anchor.midX - size.width / 2,
      y: anchor.maxY + theme.spacingS,
      width: size.width,
      height: size.height
    )
    frame.origin.x = min(max(theme.spacingM, frame.minX), max(theme.spacingM, CGFloat(currentViewSize.width) - theme.spacingM - frame.width))
    if frame.maxY > CGFloat(currentViewSize.height) - theme.spacingM {
      frame.origin.y = max(theme.spacingM, anchor.minY - theme.spacingS - frame.height)
    }
    previewView.frame = frame
    previewView.isHidden = false
    hubOverlay.addSubview(previewView)
    isPreviewVisible = true
  }

  private func previewAnchorFrame(_ id: ConnectionID) -> CGRect? {
    if let signpost = signpostViews[id], !signpost.isHidden { return signpost.frame }
    return hubViews[id.workspaceID]?.memberControlFrame(in: hubOverlay, nodeID: id.nodeID)
  }

  private func dismissPreview() {
    previewTimer?.invalidate()
    previewTimer = nil
    previewIdentity = nil
    previewView.isHidden = true
    isPreviewVisible = false
  }

  private func resetTransientPresentation() {
    if let id = hubDrag?.workspaceID { cancelHubDrag(id) }
    navigationCursor = nil
    dismissPreview()
    pulseLayer?.removeFromSuperlayer()
    pulseLayer = nil
  }

  private func rectsNearlyEqual(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
    abs(lhs.minX - rhs.minX) < 0.01
      && abs(lhs.minY - rhs.minY) < 0.01
      && abs(lhs.width - rhs.width) < 0.01
      && abs(lhs.height - rhs.height) < 0.01
  }

  private func makeHubView(id: UUID) -> WorkspaceHubView {
    let view = WorkspaceHubView(frame: .zero)
    view.onSelect = { [weak self] id in self?.selectWorkspace(id) }
    view.onNavigationRequested = { [weak self] id in self?.requestWorkspaceNavigation(id) }
    view.onOverviewSelect = { [weak self] id in self?.selectOverviewWorkspace(id) }
    view.onFold = { [weak self] id in self?.requestFold(id) }
    view.onNavigate = { [weak self] id, nodeID in self?.navigate(id, to: nodeID) }
    view.onRevealToggle = { [weak self] id, nodeID in self?.toggleReveal(id, nodeID: nodeID) }
    view.onQuickAdd = { [weak self] id, kind, agent in
      self?.onQuickAdd?(id, kind, agent)
    }
    view.onMemberMenu = { [weak self] id, nodeID, event in
      self?.onMemberMenuRequested?(id, nodeID, event)
    }
    view.onHoverMember = { [weak self] id, nodeID in self?.hover(id, nodeID: nodeID) }
    view.onTraverse = { [weak self] id, backwards in self?.traverse(id, backwards: backwards) }
    view.onFocusExit = { [weak self] in self?.focusExit() }
    view.onDragBegan = { [weak self] id, movesMembers in
      self?.beginHubDrag(id, movesMembers: movesMembers)
    }
    view.onDragChanged = { [weak self] id, delta in self?.updateHubDrag(id, delta: delta) }
    view.onDragEnded = { [weak self] id in self?.finishHubDrag(id) }
    view.onDragCancelled = { [weak self] id in self?.cancelHubDrag(id) }
    view.onVacantPortBegan = { [weak self] id in
      guard let self else { return }
      let point = self.worldScene.expandedLayouts[id]?.vacantPort.point
        ?? self.uniqueWorkspace(id)?.anchor
        ?? .zero
      self.beginVacantPortWire(workspaceID: id, atWorld: point)
    }
    view.onVacantPortChanged = { [weak self] id, windowPoint in
      guard let self, let host = self.installedIn else { return }
      let local = host.convert(windowPoint, from: nil)
      let transform = CanvasTransform(viewport: self.currentViewport, viewSize: self.currentViewSize)
      let world = transform.worldPoint(for: local)
      self.updateWirePointer(atWorld: world, viewPoint: local, transform: transform)
      _ = id
    }
    view.onVacantPortEnded = { [weak self] id, windowPoint in
      guard let self, let host = self.installedIn else { return }
      let local = host.convert(windowPoint, from: nil)
      let transform = CanvasTransform(viewport: self.currentViewport, viewSize: self.currentViewSize)
      let world = transform.worldPoint(for: local)
      _ = self.finishWire(
        atWorld: world,
        viewPoint: local,
        transform: transform,
        event: NSApp.currentEvent
      )
      _ = id
    }
    view.onVacantPortCancelled = { [weak self] _ in
      _ = self?.cancelWireSession()
    }
    view.onCancelWire = { [weak self] in
      self?.cancelWireSession() ?? false
    }
    hubViews[id] = view
    hubOverlay.addSubview(view)
    return view
  }

  private func clearHubViews() {
    for view in hubViews.values { view.clear() }
    for view in signpostViews.values { view.isHidden = true }
    visibleSignpostCount = 0
    dismissPreview()
  }

  private func clearProjectedPresentation() {
#if DEBUG
    circlePreview.isHidden = true
    circleCommands = []
    circleCommandScale = 0
#endif
    visibility = Visibility()
    harnessLayer.isHidden = true
    footprintLayer.isHidden = true
    harnessLayer.clearCommands()
    footprintLayer.clearCommands()
    hubOverlay.isHidden = true
    clearHubViews()
    metrics.visibleHubCount = 0
    metrics.visibleWireCount = 0
    metrics.visiblePortCount = 0
  }

#if DEBUG
  private var circleNavigationAvailable: Bool {
    guard isEnabled, isCirclePreview, !circlePreview.isHidden,
      !currentOverviewing, !currentPresenting,
      let id = presentation.expandedWorkspaceID else { return false }
    return circlePreview.items.contains {
      $0.workspaceID == id && $0.circle.width >= 36 && $0.circle.intersects(circlePreview.bounds)
    }
  }

  @discardableResult
  func traverseCircleHub(backwards: Bool) -> Bool {
    guard circleNavigationAvailable, let id = presentation.expandedWorkspaceID,
      worldScene.expandedLayouts[id]?.memberIDs.isEmpty == false else { return false }
    traverse(id, backwards: backwards)
    return true
  }

  func beginCircleHubDrag(_ id: UUID, movesMembers: Bool) -> Bool {
    guard isEnabled, isCirclePreview, !circlePreview.isHidden,
      !currentOverviewing, !currentPresenting else { return false }
    beginHubDrag(id, movesMembers: movesMembers)
    return hubDrag?.workspaceID == id
  }

  func updateCircleHubDrag(_ id: UUID, delta: CGPoint) {
    updateHubDrag(id, delta: delta)
  }

  func finishCircleHubDrag(_ id: UUID) {
    finishHubDrag(id)
  }

  func circleHubHit(at point: CGPoint) -> UUID? {
    guard isEnabled, isCirclePreview, !circlePreview.isHidden,
      !currentOverviewing, circlePreview.bounds.contains(point) else { return nil }
    return circlePreview.items.last { item in
      let radius = max(12, item.circle.width / 2)
      return hypot(point.x - item.circle.midX, point.y - item.circle.midY) <= radius
    }?.workspaceID
  }

  func activateCircleHub(_ id: UUID, navigate: Bool) {
    guard isEnabled, isCirclePreview, !circlePreview.isHidden, !currentOverviewing,
      workspaceValues.contains(where: { $0.id == id }) else { return }
    if navigate { requestWorkspaceNavigation(id) }
    else { selectWorkspace(id) }
  }

  private func projectCirclePreview() {
    if pulseLayer != nil {
      pulseLayer?.removeFromSuperlayer()
      pulseLayer = nil
    }
    let started = CACurrentMediaTime()
    defer {
      circleProjectionMilliseconds.append((CACurrentMediaTime() - started) * 1000)
      if circleProjectionMilliseconds.count > 120 { circleProjectionMilliseconds.removeFirst() }
    }
    // Clear the old renderer once when entering preview, not on every camera tick.
    if circlePreview.isHidden { clearProjectedPresentation() }
    metrics.projectionPassCount += 1
    let titleHeight = Double(TileChrome.titleBarHeight(theme: theme))
    if circleRoutesDirty || circleRouteCache.titleHeight != titleHeight {
      circleRouteCache.update(workspaces: workspaceValues, nodes: nodes, titleHeight: titleHeight)
      circleRoutesDirty = false
    }
    let transform = CanvasTransform(viewport: currentViewport, viewSize: currentViewSize)
    let viewport = CGRect(x: 0, y: 0, width: currentViewSize.width, height: currentViewSize.height)
    let hidden = WorkspaceHubProjection.hiddenMemberIDs(workspaces: workspaceValues, nodes: nodes,
      revealedIDs: presentation.revealedMemberIDs)
    var items: [WorkspaceCirclePreviewView.Item] = []
    var commands: [WorkspaceHarnessWireCommand] = []
    let members = circleRouteCache.members
    let waiting = Set(attention?.allWaitingIDs() ?? [])
    for workspace in workspaceValues {
      guard let anchor = workspace.anchor else { continue }
      var circle = transform.viewRect(for: CanvasRect(x: anchor.x - 40, y: anchor.y - 40, width: 80, height: 80))
      let aggregated = circleAggregatedWorkspaceIDs.contains(workspace.id)
      if aggregated {
        let diameter = max(56, circle.width)
        circle = CGRect(x: circle.midX - diameter / 2, y: circle.midY - diameter / 2, width: diameter, height: diameter)
      }
      let workspaceMembers = members[workspace.id] ?? []
      let memberCounts = workspaceMembers.reduce(into: (waiting: 0, hidden: 0)) { counts, member in
        if waiting.contains(member.id) { counts.waiting += 1 }
        if hidden.contains(member.id) { counts.hidden += 1 }
      }
      let item = WorkspaceCirclePreviewView.Item(workspaceID: workspace.id, circle: circle, name: workspace.name,
          count: workspaceMembers.count,
          waitingCount: memberCounts.waiting,
          isSelected: presentation.expandedWorkspaceID == workspace.id,
          accent: workspace.accent,
          context: [workspace.summary.isEmpty ? workspace.directoryPath ?? "" : workspace.summary,
            workspace.shortcutDigit.map { "⌘⇧\($0)" } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · "),
          isFolded: workspace.isFolded,
          hiddenCount: memberCounts.hidden)
      if WorkspaceCirclePreviewView.drawingBounds(for: item, theme: theme).intersects(viewport) {
        items.append(item)
      }
      guard !currentOverviewing, !aggregated else { continue }
      for node in workspaceMembers where !hidden.contains(node.id) {
        let opacity = max(0.14, WorkspaceRelationLOD.opacity(tileHeight: node.frame.height, zoom: currentViewport.zoom,
          isImportant: currentSelection.contains(node.id) || currentFocusedNodeID == node.id
            || presentation.expandedWorkspaceID == workspace.id || waiting.contains(node.id),
          isOverviewing: currentOverviewing))
        guard opacity > 0 else { continue }
        let result = circleRouteCache.entries[ConnectionID(workspaceID: workspace.id, nodeID: node.id)]?.result
        guard case let .routed(route) = result,
          transform.viewRect(for: route.bounds).insetBy(dx: -2, dy: -2).intersects(viewport)
        else { continue }
        commands.append(contentsOf: route.segments.map {
          WorkspaceHarnessWireCommand(curve: transform.curve(for: $0),
            color: theme.colors.grayText.withAlphaComponent(opacity).cgColor, lineWidth: 1.5)
        })
      }
    }
    circlePreview.accessibilityAvailable = !currentOverviewing && !currentPresenting
    circlePreview.apply(items: items, theme: theme)
    circlePreview.isHidden = false
    harnessLayer.frame = viewport
    harnessLayer.isHidden = false
    let scale = installedIn?.window?.backingScaleFactor ?? 2
    if scale != circleCommandScale || commands.count != circleCommands.count
      || !zip(commands, circleCommands).allSatisfy({
        $0.curve == $1.curve && $0.color == $1.color && $0.lineWidth == $1.lineWidth
      }) {
      harnessLayer.setCommands(commands, scale: scale)
      circleCommands = commands
      circleCommandScale = scale
    }
    metrics.visibleHubCount = items.count
    metrics.visibleWireCount = commands.count
  }
#endif

  private func restyleHubs() {
    guard !currentViewSize.isEmpty else { return }
    projectCurrentFrame()
  }

  private func superInitOverlay() {
    hubOverlay.wantsLayer = false
    hubOverlay.autoresizingMask = [.width, .height]
  }
}

@MainActor
public final class WorkspaceHubOverlayView: NSView {
  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden else { return nil }
    for subview in subviews.reversed() where !subview.isHidden && subview.alphaValue > 0 {
      let reach = (subview as? WorkspaceHubView)?.portHitOverhang ?? 0
      guard subview.frame.insetBy(dx: -reach, dy: -reach).contains(point) else { continue }
      if let hit = subview.hitTest(point) { return hit }
    }
    return nil
  }
}

private struct GeometryFingerprint: Equatable {
  struct Workspace: Equatable {
    var id: UUID
    var anchor: CanvasPoint
    var members: [Node]
  }

  struct Node: Equatable {
    var id: CanvasNodeID
    var frame: CanvasRect
  }

  var workspaces: [Workspace]

  init(workspaces: [CanvasWorkspace], nodes: [CanvasNode]) {
    var seenWorkspaceIDs = Set<UUID>()
    self.workspaces = workspaces.compactMap { workspace in
      guard let anchor = workspace.anchor,
        anchor.x.isFinite,
        anchor.y.isFinite,
        seenWorkspaceIDs.insert(workspace.id).inserted
      else { return nil }

      var seenMemberIDs = Set<CanvasNodeID>()
      let members = nodes.compactMap { node -> Node? in
        guard node.workspaceID == workspace.id,
          node.frame.minX.isFinite,
          node.frame.minY.isFinite,
          node.frame.width.isFinite,
          node.frame.height.isFinite,
          !node.frame.isEmpty,
          seenMemberIDs.insert(node.id).inserted
        else { return nil }
        return Node(id: node.id, frame: node.frame)
      }
      .sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
      return Workspace(id: workspace.id, anchor: anchor, members: members)
    }
    .sorted { $0.id.uuidString < $1.id.uuidString }
  }
}

private extension CanvasTransform {
  func curve(for curve: CubicBezier) -> CubicBezier {
    let start = viewPoint(for: curve.start)
    let control1 = viewPoint(for: curve.control1)
    let control2 = viewPoint(for: curve.control2)
    let end = viewPoint(for: curve.end)
    return CubicBezier(
      start: CanvasPoint(x: start.x, y: start.y),
      control1: CanvasPoint(x: control1.x, y: control1.y),
      control2: CanvasPoint(x: control2.x, y: control2.y),
      end: CanvasPoint(x: end.x, y: end.y)
    )
  }
}

private extension CGRect {
  init(_ rect: CanvasRect) {
    self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
  }

  func alignedToBackingScale(_ scale: CGFloat) -> CGRect {
    let scale = max(1, scale)
    return CGRect(
      x: (origin.x * scale).rounded() / scale,
      y: (origin.y * scale).rounded() / scale,
      width: max(1 / scale, (width * scale).rounded() / scale),
      height: max(1 / scale, (height * scale).rounded() / scale)
    )
  }
}

private extension CanvasRect {
  init(_ rect: CGRect) {
    self.init(
      x: Double(rect.minX),
      y: Double(rect.minY),
      width: Double(rect.width),
      height: Double(rect.height)
    )
  }
}
