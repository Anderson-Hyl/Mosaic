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
        setHubDropTarget(nil)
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
  private var hoveredControl: HoverControl?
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
  private(set) var hubDropTargetID: UUID?

  func setHubDropTarget(_ id: UUID?) {
    guard hubDropTargetID != id else { return }
    hubDropTargetID = id
    needsDisplay = true
  }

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

  enum HoverAction: Equatable, CaseIterable {
    case fit, edit, fold, arrange
  }

  enum HoverControl: Equatable {
    case connection
    case action(HoverAction)
  }

  /// All visible controls share one ordered ring. Adding an action changes
  /// the count, not a table of coordinates; the connection port stays at 3 o'clock.
  static func hoverControls(for item: Item) -> [(control: HoverControl, frame: CGRect)] {
    guard item.circle.width >= 56 else { return [] }
    let actions = HoverAction.allCases.filter {
      item.count > 0 || ![.fold, .arrange].contains($0)
    }
    let controls: [HoverControl] = [.connection] + actions.map { .action($0) }
    let frames = radialControlFrames(count: controls.count, in: item.circle)
    return zip(controls, frames).map { (control: $0.0, frame: $0.1) }
  }

  static func radialControlFrames(count: Int, in circle: CGRect) -> [CGRect] {
    guard count > 0 else { return [] }
    let diameter = MosaicTheme.standard.controlHeight
    let gap = MosaicTheme.standard.spacingXS
    // Keep larger rings from colliding at the smallest interactive zoom.
    let minimumRadius = count > 1 ? (diameter + gap) / (2 * sin(.pi / CGFloat(count))) : 0
    let radius = max(circle.width / 2, minimumRadius)
    return (0..<count).map { index in
      let angle = -2 * CGFloat.pi * CGFloat(index) / CGFloat(count)
      return CGRect(
        x: circle.midX + cos(angle) * radius - diameter / 2,
        y: circle.midY + sin(angle) * radius - diameter / 2,
        width: diameter, height: diameter
      )
    }
  }

  static func connectionHandle(for item: Item) -> CGRect? {
    hoverControls(for: item).first { $0.control == .connection }?.frame
  }

  static func hoverActions(for item: Item) -> [(action: HoverAction, frame: CGRect)] {
    hoverControls(for: item).compactMap {
      guard case .action(let action) = $0.control else { return nil }
      return (action: action, frame: $0.frame)
    }
  }

  static func radialButton(for item: Item) -> CGRect? {
    hoverActions(for: item).first { $0.action == .arrange }?.frame
  }

  static func hoverActionTooltip(for action: HoverAction, item: Item) -> String {
    switch action {
    case .fit: "Fit Workspace"
    case .fold: item.isFolded ? "Unfold Workspace" : "Fold Workspace"
    case .edit: "Edit Name and Summary"
    case .arrange: "Arrange Workspace"
    }
  }

  func hoverActionHit(at point: CGPoint) -> (UUID, HoverAction)? {
    guard accessibilityAvailable, !isHiddenOrHasHiddenAncestor, connectionPreview == nil else { return nil }
    for item in items.reversed() {
      guard item.workspaceID == hoveredWorkspaceID else { continue }
      if let action = Self.hoverActions(for: item).last(where: {
        hypot(point.x - $0.frame.midX, point.y - $0.frame.midY) <= $0.frame.width / 2
      }) {
        return (item.workspaceID, action.action)
      }
    }
    return nil
  }

  func radialButtonHit(at point: CGPoint) -> UUID? {
    guard let hit = hoverActionHit(at: point), hit.1 == .arrange else { return nil }
    return hit.0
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
    accessibilityAvailable && item.circle.width >= 56
      && !Self.hoverSummary(for: item, theme: theme).isEmpty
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
              || Self.hoverActions(for: $0).contains { $0.frame.contains(point) })))
      }?.workspaceID
    }
    let control = point.flatMap { point in
      items.first(where: { $0.workspaceID == id }).flatMap { item in
        Self.hoverControls(for: item).first {
          hypot(point.x - $0.frame.midX, point.y - $0.frame.midY) <= $0.frame.width / 2
        }?.control
      }
    }
    let previous = hoveredWorkspaceID
    if hoveredWorkspaceID != id || hoveredControl != control || revealedContextWorkspaceID != nil {
      hoveredControl = control
      hoveredWorkspaceID = id
      revealedContextWorkspaceID = nil
      needsDisplay = true
      if previous != id { onHoverChanged?(id) }
    }
    toolTip = point.flatMap { point in
      guard let hit = hoverActionHit(at: point),
        let item = items.first(where: { $0.workspaceID == hit.0 }) else { return nil }
      return Self.hoverActionTooltip(for: hit.1, item: item)
    }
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
        guard let item = context.item, let owner = context.owner else { return nil }
        return [
          WorkspaceCirclePreviewView.hoverSummary(for: item, theme: owner.theme),
          "Select workspace. Use Fit Workspace to navigate; Tab and Shift-Tab browse members after selection.",
        ]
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
  private var surfaceColors: [NSColor] = []
  private var surfaceGradients: [WorkspaceAccent: NSGradient] = [:]
  private var hoverSymbolInk: NSColor?
  private var hoverSymbols: [String: NSImage] = [:]

  enum NameTier: Equatable, Sendable {
    case headline
    case compact
    case none
  }

  struct NameLines: Equatable {
    var lines: [String]
    var isTruncated: Bool
  }

  struct CaptionText: Equatable {
    var tiles: String?
    var waiting: String?
  }

  struct ContentLayout: Equatable {
    var tier: NameTier
    var name: CGRect
    var caption: CGRect
  }

  static func nameTier(for circle: CGRect) -> NameTier {
    switch circle.width {
    case 64...: .headline
    case 36..<64: .compact
    default: .none
    }
  }

  static func nameFont(for tier: NameTier, theme: MosaicTheme) -> NSFont? {
    switch tier {
    case .headline: theme.fontHeadline
    case .compact: theme.fontCaptionSemibold
    case .none: nil
    }
  }

  static func lineHeight(for font: NSFont) -> CGFloat {
    ceil(font.ascender - font.descender + font.leading)
  }

  static func nameFrame(in circle: CGRect, lineHeight: CGFloat) -> CGRect {
    let radius = Double(circle.width / 2)
    let usable = max(0, radius * radius - Double(lineHeight * lineHeight))
    let width = 2 * floor(sqrt(usable))
    guard width > 0, lineHeight > 0 else { return .zero }
    let height = 2 * lineHeight
    return CGRect(
      x: circle.midX - width / 2, y: circle.midY - height / 2,
      width: width, height: height)
  }

  static func displayName(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "Untitled Workspace" : trimmed
  }

  static func measure(_ string: String, font: NSFont) -> CGFloat {
    (string as NSString).size(withAttributes: [.font: font]).width
  }

  static func nameLines(_ text: String, width: CGFloat, font: NSFont) -> NameLines {
    nameLines(text, width: width, measure: { measure($0, font: font) })
  }

  static func nameLines(_ text: String, width: CGFloat, measure: (String) -> CGFloat) -> NameLines {
    let pieces = namePieces(text)
    guard !pieces.isEmpty else { return NameLines(lines: [], isTruncated: false) }
    var remaining = pieces[...]
    var lines: [String] = []
    var truncated = false
    for lineNumber in 0..<2 {
      let last = lineNumber == 1
      var line = ""
      if last {
        line = joined(remaining)
        truncated = truncated || measure(line) > width
        remaining = []
      } else {
        while let piece = remaining.first {
          let candidate = joined(line, piece)
          if measure(candidate) <= width {
            line = candidate
            remaining = remaining.dropFirst()
            continue
          }
          if line.isEmpty {
            line = piece.text
            remaining = remaining.dropFirst()
            truncated = measure(line) > width
          }
          break
        }
      }
      if !line.isEmpty { lines.append(line) }
      if remaining.isEmpty { break }
    }
    if !remaining.isEmpty { truncated = true }
    return NameLines(lines: lines, isTruncated: truncated)
  }

  static func captionText(for item: Item) -> CaptionText {
    guard nameTier(for: item.circle) != .none else { return CaptionText(tiles: nil, waiting: nil) }
    let tiles = item.isFolded && item.count > 0
      ? (item.count == 1 ? "1 tile" : "\(item.count) tiles")
      : nil
    let waiting = item.waitingCount > 0 ? "\(item.waitingCount) waiting" : nil
    return CaptionText(tiles: tiles, waiting: waiting)
  }

  static func hoverSummary(for item: Item, theme: MosaicTheme) -> String {
    var parts: [String] = []
    let name = displayName(item.name)
    if let font = nameFont(for: nameTier(for: item.circle), theme: theme) {
      let frame = nameFrame(in: item.circle, lineHeight: lineHeight(for: font))
      if nameLines(name, width: frame.width, font: font).isTruncated {
        parts.append(name)
      }
    }
    if !item.detailText.isEmpty { parts.append(item.detailText) }
    return parts.joined(separator: " · ")
  }

  static func contentLayout(in circle: CGRect, theme: MosaicTheme) -> ContentLayout {
    let tier = nameTier(for: circle)
    guard let font = nameFont(for: tier, theme: theme) else {
      return ContentLayout(tier: .none, name: .zero, caption: .zero)
    }
    return ContentLayout(
      tier: tier,
      name: nameFrame(in: circle, lineHeight: lineHeight(for: font)),
      caption: CGRect(
        x: circle.midX - 100, y: circle.maxY + theme.spacingS,
        width: 200, height: lineHeight(for: theme.fontCaption)))
  }

  static func captionFrame(for item: Item, theme: MosaicTheme) -> CGRect {
    var frame = contentLayout(in: item.circle, theme: theme).caption
    guard frame != .zero else { return frame }
    if let bottom = hoverControls(for: item).map({ $0.frame.maxY }).max() {
      // Reserve space even at rest so captions do not jump when controls appear.
      frame.origin.y = max(frame.minY, bottom + theme.spacingXS)
    }
    return frame
  }

  private enum NamePiece {
    case word(String)
    case glyph(String)
    var text: String {
      switch self {
      case .word(let text), .glyph(let text): text
      }
    }
    var isWord: Bool {
      if case .word = self { true } else { false }
    }
  }

  private static func isCJK(_ character: Character) -> Bool {
    character.unicodeScalars.contains { scalar in
      switch scalar.value {
      case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF,
        0x3040...0x30FF, 0xAC00...0xD7AF: true
      default: false
      }
    }
  }

  private static func namePieces(_ text: String) -> [NamePiece] {
    text.split(whereSeparator: \.isWhitespace).flatMap { token -> [NamePiece] in
      let token = String(token)
      if token.contains(where: isCJK) { return token.map { .glyph(String($0)) } }
      return [.word(token)]
    }
  }

  private static func joined(_ line: String, _ piece: NamePiece) -> String {
    if line.isEmpty { return piece.text }
    return piece.isWord ? line + " " + piece.text : line + piece.text
  }

  private static func joined(_ pieces: ArraySlice<NamePiece>) -> String {
    pieces.reduce(into: "") { $0 = joined($0, $1) }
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
    let caption = captionText(for: item)
    if caption.tiles != nil || caption.waiting != nil {
      result = result.union(captionFrame(for: item, theme: theme))
    }
    if !hoverSummary(for: item, theme: theme).isEmpty {
      let context: CGRect?
      if let viewport { context = contextFrame(for: item, theme: theme, within: viewport) }
      else { context = contextFrame(for: item, theme: theme) }
      if let context { result = result.union(context) }
    }
    for control in hoverControls(for: item) {
      result = result.union(control.frame.insetBy(dx: -1, dy: -1))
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
    let captionFrame = captionFrame(for: item, theme: theme)
    let caption = captionText(for: item)
    let y: CGFloat
    if caption.tiles != nil || caption.waiting != nil {
      y = captionFrame.maxY + theme.spacingXS
    } else if captionFrame != .zero {
      y = captionFrame.minY
    } else {
      y = item.circle.maxY + theme.spacingS
    }
    let controlsBottom = hoverControls(for: item).map { $0.frame.maxY }.max() ?? item.circle.maxY
    return CGRect(x: item.circle.midX - 120, y: max(y, controlsBottom + theme.spacingXS),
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
    for control in hoverControls(for: item) {
      top = min(top, control.frame.minY)
    }
    let above = CGRect(x: x, y: top - margin - preferred.height, width: width, height: preferred.height)
    return available.contains(above) ? above : nil
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    hoverSymbolInk = nil
    hoverSymbols.removeAll(keepingCapacity: true)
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
    if let id = hubDropTargetID, !items.contains(where: { $0.workspaceID == id }) {
      hubDropTargetID = nil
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
      if hubDropTargetID == item.workspaceID {
        let ring = NSBezierPath(ovalIn: item.circle.insetBy(
          dx: -MosaicSelectionChrome.haloSpread, dy: -MosaicSelectionChrome.haloSpread))
        ring.lineWidth = MosaicSelectionChrome.selectedBorderWidth * 2
        ring.setLineDash([6, 4], count: 2, phase: 0)
        MosaicPalette.color(item.accent.rgba).setStroke()
        ring.stroke()
      }
      if hoveredWorkspaceID == item.workspaceID, connectionPreview == nil, hubDropTargetID == nil {
        for action in Self.hoverActions(for: item) {
          drawHoverAction(action.action, in: action.frame, item: item)
        }
      }
      if (hoveredWorkspaceID == item.workspaceID || connectionPreview?.workspaceID == item.workspaceID),
        hubDropTargetID == nil,
        let handle = Self.connectionHandle(for: item) {
        drawControlPlate(in: handle, active: hoveredControl == .connection, item: item)
        let plus = NSBezierPath()
        plus.move(to: CGPoint(x: handle.midX - 5, y: handle.midY))
        plus.line(to: CGPoint(x: handle.midX + 5, y: handle.midY))
        plus.move(to: CGPoint(x: handle.midX, y: handle.midY - 5))
        plus.line(to: CGPoint(x: handle.midX, y: handle.midY + 5))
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
      if let font = Self.nameFont(for: layout.tier, theme: theme) {
        let name = Self.displayName(item.name)
        let lines = Self.nameLines(name, width: layout.name.width, font: font)
        let nameHeight = Self.lineHeight(for: font)
        let used = CGFloat(lines.lines.count) * nameHeight
        var y = layout.name.midY - used / 2
        let attributes: [NSAttributedString.Key: Any] = [
          .font: font, .foregroundColor: theme.colors.text, .paragraphStyle: centered,
        ]
        for line in lines.lines {
          (line as NSString).draw(
            in: CGRect(x: layout.name.minX, y: y, width: layout.name.width, height: nameHeight),
            withAttributes: attributes)
          y += nameHeight
        }
      }
      if let caption = Self.captionAttributedString(for: item, theme: theme, paragraphStyle: centered) {
        caption.draw(in: Self.captionFrame(for: item, theme: theme))
      }
      if isContextVisible(for: item), let frame = Self.contextFrame(for: item, theme: theme, within: bounds) {
        (Self.hoverSummary(for: item, theme: theme) as NSString).draw(in: frame,
          withAttributes: [.font: theme.fontRegular, .foregroundColor: theme.colors.grayText,
            .paragraphStyle: centered])
      }
    }
  }

  private func hoverSymbol(named name: String) -> NSImage? {
    let ink = MosaicPalette.resolved(theme.colors.text)
    if hoverSymbolInk != ink {
      hoverSymbolInk = ink
      hoverSymbols.removeAll(keepingCapacity: true)
    }
    if let cached = hoverSymbols[name] { return cached }
    let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
      .flatMap {
        $0.withSymbolConfiguration(
          NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            .applying(.init(paletteColors: [ink])))
      }
    hoverSymbols[name] = image
    return image
  }

  private func drawControlPlate(in frame: CGRect, active: Bool, item: Item) {
    let outline = NSBezierPath(ovalIn: frame)
    theme.colors.background.setFill()
    outline.fill()
    if active {
      theme.colors.hoverFill.setFill()
      outline.fill()
    }
    (active ? MosaicPalette.color(item.accent.rgba) : theme.colors.border).setStroke()
    outline.lineWidth = active ? 2 : 1
    outline.stroke()
  }

  private func drawHoverAction(_ action: HoverAction, in button: CGRect, item: Item) {
    drawControlPlate(in: button, active: hoveredControl == .action(action), item: item)
    switch action {
    case .arrange:
      let spokes = NSBezierPath()
      for offset in [CGPoint(x: -6, y: 0), CGPoint(x: 6, y: 0), CGPoint(x: 0, y: -6), CGPoint(x: 0, y: 6)] {
        spokes.move(to: CGPoint(x: button.midX, y: button.midY))
        spokes.line(to: CGPoint(x: button.midX + offset.x, y: button.midY + offset.y))
        spokes.appendOval(in: CGRect(x: button.midX + offset.x - 1, y: button.midY + offset.y - 1, width: 2, height: 2))
      }
      theme.colors.text.setStroke()
      spokes.lineWidth = 1
      spokes.stroke()
    case .fit, .fold, .edit:
      let name: String
      switch action {
      case .fit: name = "rectangle.center.inset.filled"
      case .fold: name = item.isFolded ? "rectangle.expand.vertical" : "rectangle.compress.vertical"
      default: name = "pencil"
      }
      hoverSymbol(named: name)?.draw(
        in: button.insetBy(dx: 7, dy: 7), from: .zero, operation: .sourceOver,
        fraction: 1, respectFlipped: true, hints: nil)
    }
  }

  static func captionAttributedString(
    for item: Item, theme: MosaicTheme, paragraphStyle: NSParagraphStyle
  ) -> NSAttributedString? {
    let caption = captionText(for: item)
    guard caption.tiles != nil || caption.waiting != nil else { return nil }
    let result = NSMutableAttributedString()
    if let tiles = caption.tiles {
      result.append(NSAttributedString(string: tiles, attributes: [
        .font: theme.fontCaption, .foregroundColor: theme.colors.grayText, .paragraphStyle: paragraphStyle,
      ]))
    }
    if let waiting = caption.waiting {
      if result.length > 0 {
        result.append(NSAttributedString(string: " · ", attributes: [
          .font: theme.fontCaption, .foregroundColor: theme.colors.grayText, .paragraphStyle: paragraphStyle,
        ]))
      }
      result.append(NSAttributedString(string: waiting, attributes: [
        .font: theme.fontCaption, .foregroundColor: theme.colors.waiting, .paragraphStyle: paragraphStyle,
      ]))
    }
    return result
  }
}
