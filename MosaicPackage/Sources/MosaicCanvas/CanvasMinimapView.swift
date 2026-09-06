import AppKit
import MosaicComponents
import MosaicCore

/// Bottom-right overview of the whole canvas: identity-colored Hub markers
/// (or legacy workspace blocks), small tile marks, and the current viewport
/// as an outline. Deliberately impressionistic — it answers "where am I and
/// what else is out there", not "what does that note say".
@MainActor
public final class CanvasMinimapView: NSView {
  private var snapshot = CanvasSceneSnapshot()
  private var canvasViewSize = CanvasSize.zero
  private var theme = MosaicTheme.standard
  private var activeWorkspaceID: UUID?
  private var hubWorkspaces: [CanvasWorkspace]?
  private var revealedMemberIDs: Set<CanvasNodeID> = []
  private var surfaceColors: [NSColor] = []
  private var gradients: [WorkspaceAccent: NSGradient] = [:]

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false
    applyChrome()
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
    setAccessibilityLabel("Canvas Overview")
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
    hubWorkspaces: [CanvasWorkspace]? = nil,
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

  /// The map is chrome over the canvas; its clicks must not fall through and
  /// pan the world behind it.
  public override func mouseDown(with event: NSEvent) {}

  public override func rightMouseDown(with event: NSEvent) {}

  static func worldBounds(snapshot: CanvasSceneSnapshot, hubs: [CanvasWorkspace]?) -> CanvasRect {
    var world = CanvasRect.zero
    if let hubs {
      for workspace in hubs {
        guard let anchor = workspace.anchor, anchor.x.isFinite, anchor.y.isFinite else { continue }
        world = world.union(CanvasRect(x: anchor.x - 40, y: anchor.y - 40, width: 80, height: 80))
      }
    } else {
      for region in snapshot.workspaces where !region.frame.isEmpty { world = world.union(region.frame) }
    }
    for node in snapshot.nodes { world = world.union(node.frame) }
    return world.isEmpty ? world : world.expanded(by: 80)
  }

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

  static func visibleMemberIDs(nodes: [CanvasNode], hubs: [CanvasWorkspace]?, revealed: Set<CanvasNodeID>) -> Set<CanvasNodeID> {
    let folded = Set((hubs ?? []).filter(\.isFolded).map(\.id))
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

    for region in snapshot.workspaces where hubWorkspaces == nil && !region.frame.isEmpty {
      let rgba = region.accent.rgba
      let accent = NSColor(
        srgbRed: rgba.red, green: rgba.green, blue: rgba.blue, alpha: 1
      )
      let selected = region.id == activeWorkspaceID
      let chrome = theme.selectionChrome(isSelected: selected)
      let rect = mapped(region.frame)
      let path = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
      accent.withAlphaComponent(selected ? chrome.washAlpha : theme.alphaSubtle).setFill()
      path.fill()
      // Selection speaks the system accent here as on the canvas; the
      // workspace's own colour stays in the wash and the chip mark.
      if selected {
        theme.colors.accent.setStroke()
      } else {
        accent.withAlphaComponent(theme.alphaStroke).setStroke()
      }
      path.lineWidth = chrome.borderWidth
      path.stroke()
      // The canvas header's name chip at map scale: a small solid mark in
      // the top-left corner, not the old full-width band sliver.
      if rect.width >= 10, rect.height >= 8 {
        let chip = NSBezierPath(
          roundedRect: CGRect(
            x: rect.minX + 2,
            y: rect.minY + 2,
            width: min(10, rect.width * 0.4),
            height: 3
          ),
          xRadius: 1.5,
          yRadius: 1.5
        )
        accent.setFill()
        chip.fill()
      }
    }

    let visible = Self.visibleMemberIDs(nodes: snapshot.nodes, hubs: hubWorkspaces, revealed: revealedMemberIDs)
    for node in snapshot.nodes where visible.contains(node.id) {
      let mark = NSBezierPath(roundedRect: mapped(node.frame), xRadius: 1.5, yRadius: 1.5)
      if snapshot.selection.contains(node.id) {
        theme.colors.accent.withAlphaComponent(theme.alphaSelected).setFill()
        mark.fill()
        theme.colors.accent.setStroke()
        mark.lineWidth = MosaicSelectionChrome.selectedBorderWidth
        mark.stroke()
      } else {
        theme.colors.grayText.withAlphaComponent(0.55).setFill()
        mark.fill()
      }
    }

    if let hubs = hubWorkspaces {
      let colors = [MosaicPalette.resolved(theme.colors.background), MosaicPalette.resolved(theme.colors.canvasBackground)]
      if colors != surfaceColors {
        surfaceColors = colors
        gradients.removeAll(keepingCapacity: true)
      }
      let ordered = hubs.filter { $0.id != activeWorkspaceID } + hubs.filter { $0.id == activeWorkspaceID }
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
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}
