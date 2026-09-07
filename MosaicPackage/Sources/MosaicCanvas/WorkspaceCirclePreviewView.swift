import AppKit
import MosaicComponents
import MosaicCore

/// Batched drawing; the canvas owns circle selection so tiles retain hit priority.
@MainActor
final class WorkspaceCirclePreviewView: NSView {
  struct Item: Equatable {
    var workspaceID: UUID
    var circle: CGRect
    var name: String
    var count: Int
    var waitingCount: Int = 0
    var isSelected = false
    var accent: WorkspaceAccent = .standard
    var context = ""
    var isFolded = false
    var hiddenCount = 0

    var visibilityText: String {
      guard isFolded else { return "" }
      let hidden = min(max(0, hiddenCount), max(0, count))
      let shown = max(0, count - hidden)
      return shown > 0 ? "Folded · \(shown) shown · \(hidden) hidden" : "Folded · \(hidden) hidden"
    }

    var detailText: String {
      [visibilityText, context].filter { !$0.isEmpty }.joined(separator: " · ")
    }
  }
  var items: [Item] = []
  var theme = MosaicTheme.standard
  var accessibilityAvailable = true {
    didSet {
      if !accessibilityAvailable {
        cancelConnectionPreview()
        updateHover(at: nil)
        revealedContextWorkspaceID = nil
        needsDisplay = true
      }
    }
  }
  var onAccessibilityActivate: ((UUID, Bool) -> Void)?
  var onHoverChanged: ((UUID?) -> Void)?
  private var accessibleHubs: [UUID: CircleAccessibilityElement] = [:]
  private(set) var hoveredWorkspaceID: UUID?
  private(set) var revealedContextWorkspaceID: UUID?
  /// A free tile under the wire: releasing there connects it instead of creating.
  struct ConnectionCandidate: Equatable {
    var nodeID: CanvasNodeID
    var frame: CGRect
    var segments: [CubicBezier] = []
  }
  struct ConnectionPreview: Equatable {
    var workspaceID: UUID
    var pointer: CGPoint
    var candidate: ConnectionCandidate?
  }
  private(set) var connectionPreview: ConnectionPreview?

  static func candidateOutline(for candidate: ConnectionCandidate) -> CGRect {
    candidate.frame.insetBy(dx: -MosaicSelectionChrome.haloSpread, dy: -MosaicSelectionChrome.haloSpread)
  }

  /// Where the wire ends: the outline edge on the way from the handle to the tile center.
  static func wireEnd(from origin: CGPoint, to candidate: ConnectionCandidate) -> CGPoint {
    let outline = candidateOutline(for: candidate)
    let center = CGPoint(x: outline.midX, y: outline.midY)
    let dx = center.x - origin.x, dy = center.y - origin.y
    guard dx != 0 || dy != 0, !outline.contains(origin) else { return center }
    var scale = CGFloat.greatestFiniteMagnitude
    if dx != 0 { scale = min(scale, (outline.width / 2) / abs(dx)) }
    if dy != 0 { scale = min(scale, (outline.height / 2) / abs(dy)) }
    return CGPoint(x: center.x - dx * scale, y: center.y - dy * scale)
  }

  static func connectionHandle(for item: Item) -> CGRect? {
    guard item.circle.width >= 56 else { return nil }
    return CGRect(x: item.circle.maxX - 14, y: item.circle.midY - 8, width: 16, height: 16)
  }

  static func radialButton(for item: Item) -> CGRect? {
    guard item.count > 0, item.circle.width >= 56 else { return nil }
    return CGRect(x: item.circle.minX - 2, y: item.circle.midY - 8, width: 16, height: 16)
  }

  func radialButtonHit(at point: CGPoint) -> UUID? {
    guard accessibilityAvailable, !isHiddenOrHasHiddenAncestor, connectionPreview == nil else { return nil }
    return items.last { item in
      guard item.workspaceID == hoveredWorkspaceID,
        let button = Self.radialButton(for: item) else { return false }
      return hypot(point.x - button.midX, point.y - button.midY) <= button.width / 2
    }?.workspaceID
  }

  func connectionHandleHit(at point: CGPoint) -> UUID? {
    guard accessibilityAvailable, !isHiddenOrHasHiddenAncestor else { return nil }
    return items.last { item in
      guard item.workspaceID == hoveredWorkspaceID,
        let handle = Self.connectionHandle(for: item) else { return false }
      return hypot(point.x - handle.midX, point.y - handle.midY) <= handle.width / 2
    }?.workspaceID
  }

  func beginConnectionPreview(at point: CGPoint) -> Bool {
    guard let id = connectionHandleHit(at: point) else { return false }
    connectionPreview = ConnectionPreview(workspaceID: id, pointer: point)
    needsDisplay = true
    return true
  }

  func updateConnectionPreview(at point: CGPoint, candidate: ConnectionCandidate? = nil) {
    guard connectionPreview != nil else { return }
    connectionPreview?.pointer = point
    connectionPreview?.candidate = candidate
    needsDisplay = true
  }

  func cancelConnectionPreview() {
    connectionPreview = nil
    needsDisplay = true
  }

  private func canShowContext(for item: Item) -> Bool {
    accessibilityAvailable && item.circle.width >= 56 && !item.detailText.isEmpty
      && Self.contextFrame(for: item, theme: theme, within: bounds) != nil
  }

  func isContextVisible(for item: Item) -> Bool {
    canShowContext(for: item)
      && (hoveredWorkspaceID == item.workspaceID || revealedContextWorkspaceID == item.workspaceID)
  }

  private func setAccessibleContext(_ id: UUID, revealed: Bool) -> Bool {
    guard let item = accessibleItem(id), canShowContext(for: item) else { return false }
    if revealed {
      hoveredWorkspaceID = nil
      revealedContextWorkspaceID = id
    } else {
      if revealedContextWorkspaceID == id { revealedContextWorkspaceID = nil }
      if hoveredWorkspaceID == id { hoveredWorkspaceID = nil }
    }
    needsDisplay = true
    return true
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: .zero,
      options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
      owner: self, userInfo: nil))
  }

  override func mouseMoved(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    var hit = superview?.hitTest(convert(point, to: superview?.superview))
    while let candidate = hit, candidate !== superview {
      if candidate is CanvasNodeHostView || candidate is NSControl {
        updateHover(at: nil)
        return
      }
      hit = candidate.superview
    }
    updateHover(at: point)
  }

  override func mouseExited(with event: NSEvent) { updateHover(at: nil) }
  override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

  func updateHover(at point: CGPoint?) {
    let id = point.flatMap { point in
      guard accessibilityAvailable, !isHiddenOrHasHiddenAncestor, bounds.contains(point) else { return UUID?.none }
      return items.last {
        $0.circle.width >= 56
          && (hypot(point.x - $0.circle.midX, point.y - $0.circle.midY) <= $0.circle.width / 2
            || ($0.workspaceID == hoveredWorkspaceID && (Self.connectionHandle(for: $0)?.contains(point) == true
              || Self.radialButton(for: $0)?.contains(point) == true)))
      }?.workspaceID
    }
    toolTip = point.flatMap { radialButtonHit(at: $0) != nil ? "Arrange Workspace" : nil }
    guard hoveredWorkspaceID != id || revealedContextWorkspaceID != nil else { return }
    let previous = hoveredWorkspaceID
    hoveredWorkspaceID = id
    revealedContextWorkspaceID = nil
    needsDisplay = true
    if previous != id { onHoverChanged?(id) }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("Workspaces")
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidMoveToSuperview() {
    super.viewDidMoveToSuperview()
    if superview == nil { updateHover(at: nil); cancelConnectionPreview() }
  }

  override func setFrameSize(_ newSize: NSSize) {
    if frame.size != newSize { updateHover(at: nil); cancelConnectionPreview() }
    super.setFrameSize(newSize)
  }

  private func accessibleItem(_ id: UUID) -> Item? {
    guard accessibilityAvailable, !isHiddenOrHasHiddenAncestor, superview != nil else { return nil }
    return items.first { $0.workspaceID == id && $0.circle.intersects(bounds) }
  }

  override func accessibilityChildren() -> [Any]? {
    guard accessibilityAvailable, !isHiddenOrHasHiddenAncestor, superview != nil else { return [] }
    let visible = items.filter { $0.circle.intersects(bounds) }
    let ids = Set(visible.map(\.workspaceID))
    accessibleHubs = accessibleHubs.filter { ids.contains($0.key) }
    return visible.map { item in
      if let element = accessibleHubs[item.workspaceID] { return element }
      let element = CircleAccessibilityElement(owner: self, id: item.workspaceID)
      accessibleHubs[item.workspaceID] = element
      return element
    }
  }

  @MainActor
  private final class CircleAccessibilityContext {
    weak var owner: WorkspaceCirclePreviewView?
    let id: UUID
    init(owner: WorkspaceCirclePreviewView, id: UUID) {
      self.owner = owner
      self.id = id
    }
    var item: Item? { owner?.accessibleItem(id) }
    func setContext(revealed: Bool) -> Bool { owner?.setAccessibleContext(id, revealed: revealed) ?? false }
    func activate(navigate: Bool) -> Bool {
      guard let owner, item != nil, let action = owner.onAccessibilityActivate else { return false }
      action(id, navigate)
      return true
    }
  }

  @MainActor
  private final class CircleAccessibilityElement: NSAccessibilityElement {
    nonisolated let context: CircleAccessibilityContext

    init(owner: WorkspaceCirclePreviewView, id: UUID) {
      context = CircleAccessibilityContext(owner: owner, id: id)
      super.init()
      setAccessibilityRole(.button)
      setAccessibilityParent(owner)
      setAccessibilityIdentifier("mosaic.circleHub.\(id.uuidString)")
      setAccessibilityHelp("Select workspace. Use Fit Workspace to navigate; Tab and Shift-Tab browse members after selection.")
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
      guard Thread.isMainThread else { return nil }
      let state: (available: Bool, reveal: Bool?) = MainActor.assumeIsolated { [context] in
        guard let item = context.item else { return (false, nil) }
        let reveal = context.owner?.canShowContext(for: item) == true
          ? context.owner?.isContextVisible(for: item) != true : nil
        return (true, reveal)
      }
      guard state.available else { return [] }
      var actions = [NSAccessibilityCustomAction(name: "Fit Workspace", handler: { [context] in
        guard Thread.isMainThread else { return false }
        return MainActor.assumeIsolated { context.activate(navigate: true) }
      })]
      if let reveal = state.reveal {
        actions.append(NSAccessibilityCustomAction(name: reveal ? "Show Context" : "Hide Context", handler: { [context] in
          guard Thread.isMainThread else { return false }
          return MainActor.assumeIsolated { context.setContext(revealed: reveal) }
        }))
      }
      return actions
    }

    override func accessibilityLabel() -> String? {
      guard Thread.isMainThread else { return nil }
      return MainActor.assumeIsolated { [context] in
        guard let item = context.item else { return nil }
        return ["\(item.name), \(item.count) tiles, \(item.waitingCount) waiting", item.visibilityText]
          .filter { !$0.isEmpty }.joined(separator: ". ")
      }
    }

    override func accessibilityValue() -> Any? {
      guard Thread.isMainThread else { return nil }
      let value: String? = MainActor.assumeIsolated { [context] in
        context.item?.isSelected == true ? "Selected" : nil
      }
      return value
    }

    override func accessibilityHelp() -> String? {
      guard Thread.isMainThread else { return nil }
      return MainActor.assumeIsolated { [context] in
        guard let item = context.item else { return nil }
        return [item.detailText, "Select workspace. Use Fit Workspace to navigate; Tab and Shift-Tab browse members after selection."]
          .filter { !$0.isEmpty }.joined(separator: ". ")
      }
    }

    override func accessibilityFrameInParentSpace() -> NSRect {
      guard Thread.isMainThread else { return .zero }
      return MainActor.assumeIsolated { [context] in context.item?.circle ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
      guard Thread.isMainThread else { return false }
      return MainActor.assumeIsolated { [context] in context.activate(navigate: false) }
    }
  }
  private let symbol = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
  private var symbolInk: NSColor?
  private var coloredSymbol: NSImage?
  private var surfaceColors: [NSColor] = []
  private var surfaceGradients: [WorkspaceAccent: NSGradient] = [:]

  struct ContentLayout: Equatable {
    var symbol: CGRect?
    var count: CGRect
    var name: CGRect
  }

  static func contentLayout(in circle: CGRect, theme: MosaicTheme) -> ContentLayout {
    let countHeight = theme.fontSizeHeadline + theme.spacingXS
    let showsSymbol = circle.width >= 56
    let symbolSize: CGFloat = 20
    let groupHeight = countHeight + (showsSymbol ? symbolSize + theme.spacingXS : 0)
    let top = circle.midY - groupHeight / 2
    return ContentLayout(
      symbol: showsSymbol ? CGRect(x: circle.midX - symbolSize / 2, y: top,
        width: symbolSize, height: symbolSize) : nil,
      count: CGRect(x: circle.minX, y: top + groupHeight - countHeight,
        width: circle.width, height: countHeight),
      name: CGRect(x: circle.midX - 100, y: circle.maxY + theme.spacingS,
        width: 200, height: theme.fontSizeHeadline + theme.spacingXS)
    )
  }

  static func drawingBounds(for item: Item, theme: MosaicTheme, viewport: CGRect? = nil) -> CGRect {
    var result = item.circle.insetBy(dx: -MosaicSelectionChrome.haloSpread - 1,
      dy: -MosaicSelectionChrome.haloSpread - 1)
    guard item.circle.width >= 36 else { return result }
    if let waiting = waitingArcFrame(for: item, theme: theme) {
      result = result.union(waiting.insetBy(dx: -2, dy: -2))
    }
    if let backplate = foldedBackplate(for: item, theme: theme) {
      result = result.union(backplate.insetBy(dx: -1, dy: -1))
    }
    let name = contentLayout(in: item.circle, theme: theme).name
    result = result.union(name)
    if item.waitingCount > 0 {
      result = result.union(CGRect(x: name.minX, y: name.maxY + theme.spacingXS,
        width: name.width, height: 20))
    }
    if !item.detailText.isEmpty {
      let context: CGRect?
      if let viewport { context = contextFrame(for: item, theme: theme, within: viewport) }
      else { context = contextFrame(for: item, theme: theme) }
      if let context { result = result.union(context) }
    }
    return result
  }

  static func foldedBackplate(for item: Item, theme: MosaicTheme) -> CGRect? {
    foldedBackplates(for: item, theme: theme).reduce(nil as CGRect?) { result, rect in
      result.map { $0.union(rect) } ?? rect
    }
  }

  static func foldedBackplates(for item: Item, theme: MosaicTheme) -> [CGRect] {
    guard item.isFolded, item.circle.width >= 36 else { return [] }
    return [2.0, 1.0].map { level in
      item.circle.insetBy(dx: theme.spacingXS * level, dy: theme.spacingXS * level)
        .offsetBy(dx: 0, dy: -theme.spacingS * level)
    }
  }

  static func waitingArcFrame(for item: Item, theme: MosaicTheme) -> CGRect? {
    guard item.waitingCount > 0, item.circle.width >= 36 else { return nil }
    let spread = MosaicSelectionChrome.haloSpread + theme.spacingXS
    return item.circle.insetBy(dx: -spread, dy: -spread)
  }

  static func waitingArc(for item: Item, theme: MosaicTheme) -> NSBezierPath? {
    guard let frame = waitingArcFrame(for: item, theme: theme) else { return nil }
    let arc = NSBezierPath()
    arc.lineWidth = 2
    arc.lineCapStyle = .round
    arc.appendArc(withCenter: CGPoint(x: frame.midX, y: frame.midY), radius: frame.width / 2,
      startAngle: 285, endAngle: 345, clockwise: false)
    return arc
  }

  static func contextFrame(for item: Item, theme: MosaicTheme) -> CGRect {
    let name = contentLayout(in: item.circle, theme: theme).name
    return CGRect(x: item.circle.midX - 120,
      y: name.maxY + theme.spacingXS + (item.waitingCount > 0 ? 20 + theme.spacingXS : 0),
      width: 240, height: theme.fontSizeBody + theme.spacingXS)
  }

  static func contextFrame(for item: Item, theme: MosaicTheme, within viewport: CGRect) -> CGRect? {
    let preferred = contextFrame(for: item, theme: theme)
    let margin = theme.spacingS
    guard [viewport.minX, viewport.minY, viewport.maxX, viewport.maxY].allSatisfy(\.isFinite),
      viewport.width > margin * 2, viewport.height >= preferred.height + margin * 2 else { return nil }
    let available = viewport.insetBy(dx: margin, dy: margin)
    let width = min(preferred.width, available.width)
    let x = max(available.minX, min(item.circle.midX - width / 2, available.maxX - width))
    let below = CGRect(x: x, y: preferred.minY, width: width, height: preferred.height)
    if available.contains(below) { return below }
    var top = min(item.circle.minY, foldedBackplate(for: item, theme: theme)?.minY ?? item.circle.minY)
    if let waiting = waitingArcFrame(for: item, theme: theme) {
      top = min(top, waiting.minY - 2)
    }
    let above = CGRect(x: x, y: top - margin - preferred.height, width: width, height: preferred.height)
    return available.contains(above) ? above : nil
  }

  // NSImage.draw does not inherit the text foreground like an NSImageView does.
  // Resolve the dynamic ink per appearance, but reuse the symbol across camera ticks.
  func identitySymbol() -> NSImage? {
    let ink = MosaicPalette.resolved(theme.colors.text)
    if symbolInk != ink || coloredSymbol == nil {
      symbolInk = ink
      coloredSymbol = symbol?.withSymbolConfiguration(.init(paletteColors: [ink]))
    }
    return coloredSymbol
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    symbolInk = nil
    needsDisplay = true
  }
  private let centered: NSMutableParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = .byTruncatingTail
    return style
  }()
  func apply(items: [Item], theme: MosaicTheme) {
    guard self.items != items || self.theme != theme else { return }
    if let id = connectionPreview?.workspaceID,
      self.items.first(where: { $0.workspaceID == id })?.circle
        != items.first(where: { $0.workspaceID == id })?.circle {
      cancelConnectionPreview()
    }
    // Camera motion/drag invalidates hover; ordinary status/name changes do not.
    if let id = hoveredWorkspaceID,
      self.items.first(where: { $0.workspaceID == id })?.circle
        != items.first(where: { $0.workspaceID == id })?.circle {
      hoveredWorkspaceID = nil
    }
    if let id = revealedContextWorkspaceID,
      self.items.first(where: { $0.workspaceID == id })?.circle
        != items.first(where: { $0.workspaceID == id })?.circle {
      revealedContextWorkspaceID = nil
    }
    self.items = items
    self.theme = theme
    needsDisplay = true
  }
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func draw(_ dirtyRect: NSRect) {
    if let preview = connectionPreview,
      let item = items.first(where: { $0.workspaceID == preview.workspaceID }),
      let handle = Self.connectionHandle(for: item) {
      let origin = CGPoint(x: handle.midX, y: handle.midY)
      let accent = MosaicPalette.color(item.accent.rgba)
      let line = NSBezierPath()
      if let segments = preview.candidate?.segments, let first = segments.first {
        line.move(to: CGPoint(x: first.start.x, y: first.start.y))
        for segment in segments {
          line.curve(
            to: CGPoint(x: segment.end.x, y: segment.end.y),
            controlPoint1: CGPoint(x: segment.control1.x, y: segment.control1.y),
            controlPoint2: CGPoint(x: segment.control2.x, y: segment.control2.y))
        }
      } else {
        line.move(to: origin)
        line.line(to: preview.candidate.map { Self.wireEnd(from: origin, to: $0) } ?? preview.pointer)
      }
      line.lineWidth = 2
      line.lineCapStyle = .round
      line.lineJoinStyle = .round
      line.setLineDash([6, 4], count: 2, phase: 0)
      accent.setStroke()
      line.stroke()
      if let candidate = preview.candidate {
        // Pending connect: the tile gets the workspace's identity outline. The
        // view sits below tiles, so only the part outside the frame shows.
        let radius = theme.cornerRadiusMedium + MosaicSelectionChrome.haloSpread
        let outline = NSBezierPath(roundedRect: Self.candidateOutline(for: candidate),
          xRadius: radius, yRadius: radius)
        outline.lineWidth = MosaicSelectionChrome.selectedBorderWidth * 2
        accent.setStroke()
        outline.stroke()
      }
    }
    let colors = [MosaicPalette.resolved(theme.colors.background),
      MosaicPalette.resolved(theme.colors.canvasBackground)]
    if surfaceColors != colors {
      surfaceColors = colors
      surfaceGradients.removeAll(keepingCapacity: true)
    }
    let identity = identitySymbol()
    for item in items where Self.drawingBounds(for: item, theme: theme, viewport: bounds).intersects(dirtyRect) {
      let path = NSBezierPath(ovalIn: item.circle)
      for rect in Self.foldedBackplates(for: item, theme: theme) {
        let backplate = NSBezierPath(roundedRect: rect, xRadius: theme.cornerRadiusSmall, yRadius: theme.cornerRadiusSmall)
        theme.colors.background.setFill()
        backplate.fill()
        theme.colors.grayText.setStroke()
        backplate.lineWidth = 1
        backplate.stroke()
      }
      if item.isSelected {
        let halo = NSBezierPath(ovalIn: item.circle.insetBy(
          dx: -MosaicSelectionChrome.haloSpread, dy: -MosaicSelectionChrome.haloSpread))
        MosaicPalette.color(item.accent.rgba).withAlphaComponent(0.18).setFill()
        halo.fill()
        MosaicPalette.color(item.accent.rgba).setStroke()
        halo.lineWidth = 2
        halo.stroke()
      }
      // Opaque two-stop surface, no backdrop sampling, blur or per-hub layers.
      if surfaceGradients[item.accent] == nil {
        surfaceGradients[item.accent] = WorkspaceIdentityGradient.make(accent: item.accent, baseColors: colors)
      }
      surfaceGradients[item.accent]?.draw(in: path, angle: 90)
      MosaicPalette.color(item.accent.rgba).setStroke()
      path.lineWidth = item.isSelected ? 2 : 1
      path.stroke()
      if hoveredWorkspaceID == item.workspaceID, connectionPreview == nil,
        let button = Self.radialButton(for: item) {
        let outline = NSBezierPath(ovalIn: button)
        theme.colors.background.setFill()
        outline.fill()
        MosaicPalette.color(item.accent.rgba).setStroke()
        outline.lineWidth = 2
        outline.stroke()
        let spokes = NSBezierPath()
        for offset in [CGPoint(x: -4, y: 0), CGPoint(x: 4, y: 0), CGPoint(x: 0, y: -4), CGPoint(x: 0, y: 4)] {
          spokes.move(to: CGPoint(x: button.midX, y: button.midY))
          spokes.line(to: CGPoint(x: button.midX + offset.x, y: button.midY + offset.y))
          spokes.appendOval(in: CGRect(x: button.midX + offset.x - 1, y: button.midY + offset.y - 1, width: 2, height: 2))
        }
        theme.colors.text.setStroke()
        spokes.lineWidth = 1
        spokes.stroke()
      }
      if (hoveredWorkspaceID == item.workspaceID || connectionPreview?.workspaceID == item.workspaceID),
        let handle = Self.connectionHandle(for: item) {
        let port = NSBezierPath(ovalIn: handle)
        theme.colors.background.setFill()
        port.fill()
        MosaicPalette.color(item.accent.rgba).setStroke()
        port.lineWidth = 2
        port.stroke()
        let plus = NSBezierPath()
        plus.move(to: CGPoint(x: handle.midX - 3, y: handle.midY))
        plus.line(to: CGPoint(x: handle.midX + 3, y: handle.midY))
        plus.move(to: CGPoint(x: handle.midX, y: handle.midY - 3))
        plus.line(to: CGPoint(x: handle.midX, y: handle.midY + 3))
        theme.colors.text.setStroke()
        plus.lineWidth = 1
        plus.stroke()
      }
      if let waiting = Self.waitingArc(for: item, theme: theme) {
        theme.colors.waiting.setStroke()
        waiting.stroke()
      }
      guard item.circle.width >= 36 else { continue }
      let layout = Self.contentLayout(in: item.circle, theme: theme)
      if let rect = layout.symbol, let identity {
        let scale = min(rect.width / identity.size.width, rect.height / identity.size.height)
        let size = CGSize(width: identity.size.width * scale, height: identity.size.height * scale)
        identity.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
          width: size.width, height: size.height), from: .zero, operation: .sourceOver,
          fraction: 1, respectFlipped: true, hints: nil)
      }
      let attributes: [NSAttributedString.Key: Any] = [
        .font: theme.fontHeadline,
        .foregroundColor: theme.colors.text, .paragraphStyle: centered,
      ]
      ("\(item.count)" as NSString).draw(in: layout.count, withAttributes: attributes)
      (item.name as NSString).draw(in: layout.name, withAttributes: attributes)
      if item.waitingCount > 0 {
        ("\(item.waitingCount) waiting" as NSString).draw(in: CGRect(x: item.circle.midX - 100,
          y: layout.name.maxY + theme.spacingXS, width: 200, height: 20), withAttributes: [
            .font: theme.fontCaption, .foregroundColor: theme.colors.waiting, .paragraphStyle: centered,
          ])
      }
      if isContextVisible(for: item), let frame = Self.contextFrame(for: item, theme: theme, within: bounds) {
        (item.detailText as NSString).draw(in: frame,
          withAttributes: [.font: theme.fontRegular, .foregroundColor: theme.colors.grayText,
            .paragraphStyle: centered])
      }
    }
  }
}
