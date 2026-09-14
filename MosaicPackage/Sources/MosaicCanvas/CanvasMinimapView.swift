import AppKit
import MosaicComponents
import MosaicCore

/// Bottom-right overview of the whole canvas: identity-colored Hub markers,
/// small tile marks, and the current viewport as an outline. Deliberately
/// impressionistic — it answers "where am I and what else is out there", not
/// "what does that note say".
@MainActor
public final class CanvasMinimapView: NSView {
  private var snapshot = CanvasSceneSnapshot()
  private var canvasViewSize = CanvasSize.zero
  private var theme = MosaicTheme.standard
  private var activeWorkspaceID: UUID?
  private var hubWorkspaces: [CanvasWorkspace] = []
  private var revealedMemberIDs: Set<CanvasNodeID> = []
  private var surfaceColors: [NSColor] = []
  private var gradients: [WorkspaceAccent: NSGradient] = [:]
  private var pressStart: CGPoint?
  private var isScrubbing = false
  private let dragSlop: CGFloat = 3

  var onJumpToWorld: ((CanvasPoint) -> Void)?
  var onScrubToWorld: ((CanvasPoint) -> Void)?
  var onScrubEnded: (() -> Void)?

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false
    applyChrome()
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
    setAccessibilityLabel("Canvas Overview")
    setAccessibilityHelp("Click a place on the map to move the camera there.")
    addTrackingArea(NSTrackingArea(rect: .zero,
      options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
      owner: self, userInfo: nil))
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }

  public func apply(
    snapshot: CanvasSceneSnapshot,
    canvasViewSize: CanvasSize,
    theme: MosaicTheme,
    activeWorkspaceID: UUID? = nil,
    hubWorkspaces: [CanvasWorkspace] = [],
    revealedMemberIDs: Set<CanvasNodeID> = []
  ) {
    self.snapshot = snapshot
    self.canvasViewSize = canvasViewSize
    self.theme = theme
    self.activeWorkspaceID = activeWorkspaceID
    self.hubWorkspaces = hubWorkspaces
    self.revealedMemberIDs = revealedMemberIDs
    applyChrome()
    needsDisplay = true
  }

  private func applyChrome() {
    if let layer {
      theme.paintShadow(theme.shadowSmall, on: layer)
    }
  }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func resetCursorRects() {
    addCursorRect(bounds.insetBy(dx: 8, dy: 8), cursor: .pointingHand)
  }

  /// The map is chrome over the canvas; its clicks must not fall through and
  /// pan the world behind it.
  public override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    pressStart = point
    isScrubbing = false
  }

  public override func mouseDragged(with event: NSEvent) {
    guard let start = pressStart, !snapshot.isOverviewing else { return }
    let point = convert(event.locationInWindow, from: nil)
    if !isScrubbing, hypot(point.x - start.x, point.y - start.y) <= dragSlop { return }
    isScrubbing = true
    if let world = navigationTarget(at: point, snapToProfiles: false) { onScrubToWorld?(world) }
  }

  public override func mouseUp(with event: NSEvent) {
    defer {
      pressStart = nil
      isScrubbing = false
    }
    guard !snapshot.isOverviewing else { return }
    let point = convert(event.locationInWindow, from: nil)
    if isScrubbing {
      if let world = navigationTarget(at: point, snapToProfiles: false) { onScrubToWorld?(world) }
      onScrubEnded?()
      return
    }
    if let world = navigationTarget(at: pressStart ?? point) {
      onJumpToWorld?(world)
    }
  }

  public override func rightMouseDown(with event: NSEvent) {}

  static func worldBounds(snapshot: CanvasSceneSnapshot, hubs: [CanvasWorkspace]) -> CanvasRect {
    var world = CanvasRect.zero
    for workspace in hubs {
      guard let anchor = workspace.anchor, anchor.x.isFinite, anchor.y.isFinite else { continue }
      world = world.union(CanvasRect(x: anchor.x - 40, y: anchor.y - 40, width: 80, height: 80))
    }
    for node in snapshot.nodes { world = world.union(node.frame) }
    return world.isEmpty ? world : world.expanded(by: 80)
  }

  static func worldPoint(at point: CGPoint, bounds: CGRect, world: CanvasRect) -> CanvasPoint? {
    guard !world.isEmpty, world.width > 0, world.height > 0 else { return nil }
    let content = bounds.insetBy(dx: 8, dy: 8)
    guard content.width >= 18, content.height >= 18 else { return nil }
    let scale = min(content.width / world.width, content.height / world.height)
    guard scale.isFinite, scale > 0 else { return nil }
    let origin = CGPoint(
      x: content.midX - world.width * scale / 2,
      y: content.midY - world.height * scale / 2
    )
    let clamped = CGPoint(
      x: min(max(point.x, content.minX), content.maxX),
      y: min(max(point.y, content.minY), content.maxY)
    )
    return CanvasPoint(
      x: world.minX + (clamped.x - origin.x) / scale,
      y: world.minY + (clamped.y - origin.y) / scale
    )
  }

  func navigationTarget(at point: CGPoint, snapToProfiles: Bool = true) -> CanvasPoint? {
    let world = Self.worldBounds(snapshot: snapshot, hubs: hubWorkspaces)
    guard !world.isEmpty else { return nil }
    let content = bounds.insetBy(dx: 8, dy: 8)
    let ordered = hubWorkspaces.filter { $0.id != activeWorkspaceID }
      + hubWorkspaces.filter { $0.id == activeWorkspaceID }
    var hub: CanvasPoint?
    for workspace in ordered {
      guard let anchor = workspace.anchor,
        let rect = Self.hubRect(anchor: anchor, world: world, content: content)
      else { continue }
      if hypot(point.x - rect.midX, point.y - rect.midY) <= rect.width / 2 {
        hub = anchor
      }
    }
    if let hub { return hub }
    if snapToProfiles, let node = profileNode(at: point) { return node.frame.center }
    return Self.worldPoint(at: point, bounds: bounds, world: world)
  }

  /// Small marks keep their color; only legible, separated marks get a face.
  /// Selection takes priority and the cap bounds drawing work in dense rooms.
  static func profilePortraits(nodes: [CanvasNode], selected: Set<CanvasNodeID>,
    visible: Set<CanvasNodeID>, world: CanvasRect, content: CGRect,
    hubRects: [CGRect]) -> [(node: CanvasNode, rect: CGRect)] {
    guard !world.isEmpty else { return [] }
    let scale = min(content.width / world.width, content.height / world.height)
    guard scale.isFinite, scale > 0 else { return [] }
    let candidates = nodes.filter { $0.effectiveProfile != nil && visible.contains($0.id) }
      .sorted {
        if selected.contains($0.id) != selected.contains($1.id) { return selected.contains($0.id) }
        return $0.id.rawValue.uuidString < $1.id.rawValue.uuidString
      }
    var result: [(node: CanvasNode, rect: CGRect)] = []
    var occupied = hubRects.map { $0.insetBy(dx: -2, dy: -2) }
    for node in candidates {
      guard node.frame.width * scale >= 24, node.frame.height * scale >= 24 else { continue }
      let center = CGPoint(x: content.midX + (node.frame.center.x - world.center.x) * scale,
        y: content.midY + (node.frame.center.y - world.center.y) * scale)
      let rect = CGRect(x: (center.x - 10).rounded(), y: (center.y - 10).rounded(), width: 20, height: 20)
      guard content.contains(rect), !occupied.contains(where: { $0.intersects(rect) }) else { continue }
      result.append((node, rect))
      occupied.append(rect.insetBy(dx: -2, dy: -2))
      if result.count == 12 { break }
    }
    return result
  }

  func profileNode(at point: CGPoint) -> CanvasNode? {
    let world = Self.worldBounds(snapshot: snapshot, hubs: hubWorkspaces)
    let content = bounds.insetBy(dx: 8, dy: 8)
    guard content.contains(point), !world.isEmpty else { return nil }
    let scale = min(content.width / world.width, content.height / world.height)
    guard scale.isFinite, scale > 0 else { return nil }
    // Hubs retain priority where their marker covers a member.
    if hubWorkspaces.contains(where: {
      guard let anchor = $0.anchor,
        let rect = Self.hubRect(anchor: anchor, world: world, content: content) else { return false }
      return rect.contains(point)
    }) { return nil }
    let visible = Self.visibleMemberIDs(nodes: snapshot.nodes, hubs: hubWorkspaces, revealed: revealedMemberIDs)
    return snapshot.nodes.reversed().first { node in
      guard node.effectiveProfile != nil, visible.contains(node.id) else { return false }
      let rect = CGRect(x: content.midX + (node.frame.minX - world.center.x) * scale,
        y: content.midY + (node.frame.minY - world.center.y) * scale,
        width: max(2, node.frame.width * scale), height: max(2, node.frame.height * scale))
      return rect.insetBy(dx: -2, dy: -2).contains(point)
    }
  }

  public override func mouseMoved(with event: NSEvent) {
    toolTip = profileNode(at: convert(event.locationInWindow, from: nil))?.profileTitle
  }

  public override func mouseExited(with event: NSEvent) { toolTip = nil }

  static func hubRect(anchor: CanvasPoint, world: CanvasRect, content: CGRect) -> CGRect? {
    guard !world.isEmpty, content.width >= 18, content.height >= 18,
      anchor.x.isFinite, anchor.y.isFinite else { return nil }
    let scale = min(content.width / world.width, content.height / world.height)
    guard scale.isFinite, scale > 0 else { return nil }
    let diameter = min(14, max(8, 80 * scale))
    let x = content.midX + (anchor.x - world.center.x) * scale
    let y = content.midY + (anchor.y - world.center.y) * scale
    let inset = diameter / 2 + 2
    return CGRect(x: min(max(x, content.minX + inset), content.maxX - inset) - diameter / 2,
      y: min(max(y, content.minY + inset), content.maxY - inset) - diameter / 2,
      width: diameter, height: diameter)
  }

  static func visibleMemberIDs(nodes: [CanvasNode], hubs: [CanvasWorkspace], revealed: Set<CanvasNodeID>) -> Set<CanvasNodeID> {
    let folded = Set(hubs.filter(\.isFolded).map(\.id))
    return Set(nodes.filter { node in
      node.workspaceID.map { !folded.contains($0) || revealed.contains(node.id) } ?? true
    }.map(\.id))
  }

  public override func draw(_ dirtyRect: NSRect) {
    let plate = NSBezierPath(
      roundedRect: bounds,
      xRadius: theme.cornerRadiusMedium,
      yRadius: theme.cornerRadiusMedium
    )
    theme.colors.panelBackground.setFill()
    plate.fill()
    theme.colors.subtleBorder.setStroke()
    plate.lineWidth = 1
    plate.stroke()

    // World extent: everything that exists, so the map never loses content
    // off its own edge. The viewport is drawn clamped rather than included —
    // panning into empty space must not shrink the content to a dot.
    let world = Self.worldBounds(snapshot: snapshot, hubs: hubWorkspaces)
    guard !world.isEmpty else { return }

    let inset: CGFloat = 8
    let content = bounds.insetBy(dx: inset, dy: inset)
    let scale = min(content.width / world.width, content.height / world.height)
    guard scale.isFinite, scale > 0 else { return }
    let origin = CGPoint(
      x: content.midX - world.width * scale / 2,
      y: content.midY - world.height * scale / 2
    )

    func mapped(_ rect: CanvasRect) -> CGRect {
      CGRect(
        x: origin.x + (rect.minX - world.minX) * scale,
        y: origin.y + (rect.minY - world.minY) * scale,
        width: max(2, rect.width * scale),
        height: max(2, rect.height * scale)
      )
    }

    let visible = Self.visibleMemberIDs(nodes: snapshot.nodes, hubs: hubWorkspaces, revealed: revealedMemberIDs)
    for node in snapshot.nodes where visible.contains(node.id) {
      let mark = NSBezierPath(roundedRect: mapped(node.frame), xRadius: 1.5, yRadius: 1.5)
      let identity = node.effectiveProfile.map { profile in
        profile.color.map { MosaicPalette.color($0.rgba) } ?? theme.colors.accent
      }
      if snapshot.selection.contains(node.id) {
        (identity ?? theme.colors.accent).withAlphaComponent(theme.alphaSelected).setFill()
        mark.fill()
        theme.colors.accent.setStroke()
        mark.lineWidth = MosaicSelectionChrome.selectedBorderWidth
        mark.stroke()
      } else if let identity {
        identity.withAlphaComponent(theme.alphaPressed).setFill()
        mark.fill()
        identity.setStroke()
        mark.lineWidth = 1
        mark.stroke()
      } else {
        theme.colors.grayText.withAlphaComponent(0.55).setFill()
        mark.fill()
      }
    }

    let colors = [MosaicPalette.resolved(theme.colors.background), MosaicPalette.resolved(theme.colors.canvasBackground)]
    if colors != surfaceColors {
      surfaceColors = colors
      gradients.removeAll(keepingCapacity: true)
    }
    let ordered = hubWorkspaces.filter { $0.id != activeWorkspaceID }
      + hubWorkspaces.filter { $0.id == activeWorkspaceID }
    for workspace in ordered {
      guard let anchor = workspace.anchor,
        let rect = Self.hubRect(anchor: anchor, world: world, content: content) else { continue }
      let accent = MosaicPalette.color(workspace.accent.rgba)
      if gradients[workspace.accent] == nil {
        gradients[workspace.accent] = WorkspaceIdentityGradient.make(accent: workspace.accent, baseColors: colors)
      }
      let circle = NSBezierPath(ovalIn: rect)
      gradients[workspace.accent]?.draw(in: circle, angle: 90)
      accent.setStroke()
      circle.lineWidth = 1.5
      circle.stroke()
      if workspace.id == activeWorkspaceID {
        let ring = NSBezierPath(ovalIn: rect.insetBy(dx: -2, dy: -2))
        ring.lineWidth = 1
        ring.stroke()
      }
    }

    // Where the camera is, clamped into the map when it wanders past the
    // content it is a map of.
    if !canvasViewSize.isEmpty {
      let visible = snapshot.viewport.visibleWorldRect(viewSize: canvasViewSize)
      var view = mapped(visible)
      let limit = bounds.insetBy(dx: 3, dy: 3)
      view.origin.x = min(max(view.minX, limit.minX), limit.maxX - min(view.width, limit.width))
      view.origin.y = min(max(view.minY, limit.minY), limit.maxY - min(view.height, limit.height))
      view.size.width = min(view.width, limit.width)
      view.size.height = min(view.height, limit.height)
      let path = NSBezierPath(roundedRect: view, xRadius: 2, yRadius: 2)
      theme.colors.text.withAlphaComponent(0.65).setStroke()
      path.lineWidth = 1
      path.stroke()
    }
    let hubRects = hubWorkspaces.compactMap { workspace -> CGRect? in
      guard let anchor = workspace.anchor else { return nil }
      return Self.hubRect(anchor: anchor, world: world, content: content)
    }
    for portrait in Self.profilePortraits(nodes: snapshot.nodes, selected: snapshot.selection,
      visible: visible, world: world, content: content, hubRects: hubRects) {
      guard let profile = portrait.node.effectiveProfile else { continue }
      theme.colors.panelBackground.setFill()
      NSBezierPath(roundedRect: portrait.rect, xRadius: theme.cornerRadiusSmall,
        yRadius: theme.cornerRadiusSmall).fill()
      AgentAvatarView.draw(profile: profile, theme: theme, in: portrait.rect.insetBy(dx: 2, dy: 2))
    }
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}
