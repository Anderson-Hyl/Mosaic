import AppKit
import MosaicComponents
import MosaicCore

@MainActor
enum WorkspacePortLampChrome {
  static let coreRadius: CGFloat = 3.5
  static let knockoutWidth: CGFloat = 2
  static let ringWidth: CGFloat = 1.5
  static let haloRadius: CGFloat = 7
  static let haloOpacity: CGFloat = 0.22
  static let focusRingRadius: CGFloat = 7
  static let focusRingWidth: CGFloat = 1.5
  static let armedCoreRadius: CGFloat = 4.5
  static let armedRingRadius: CGFloat = 8.5
  static let armedRingOpacity: CGFloat = 0.35
  static let collapsedRadius: CGFloat = 3
  static let collapsedOpacity: CGFloat = 0.6
  static let collapsedRingWidth: CGFloat = 1
  static let idleFillOpacity: CGFloat = 0.45
  static let idleRingOpacity: CGFloat = 0.6
  static let socketDiameter: CGFloat = 18
  static let socketRingWidth: CGFloat = 1
  static let socketDotDiameter: CGFloat = 6
  static let boxSide: CGFloat = 11
  static let digitOutboard: CGFloat = 14
  static let hitSide: CGFloat = 20

  struct Ink {
    var fill: NSColor
    var stroke: NSColor?
    var strokeWidth: CGFloat
  }

  static func ink(
    for lamp: WorkspacePortLampKind,
    theme: MosaicTheme,
    accent: MosaicRGBA
  ) -> Ink {
    let workspaceAccent = MosaicPalette.color(accent)
    switch lamp {
    case .running:
      return Ink(
        fill: workspaceAccent,
        stroke: theme.colors.canvasBackground,
        strokeWidth: knockoutWidth
      )
    case .waiting:
      return Ink(
        fill: theme.colors.waiting,
        stroke: theme.colors.canvasBackground,
        strokeWidth: knockoutWidth
      )
    case .idle:
      return Ink(
        fill: workspaceAccent.withAlphaComponent(idleFillOpacity),
        stroke: workspaceAccent.withAlphaComponent(idleRingOpacity),
        strokeWidth: ringWidth
      )
    case .lagging:
      return Ink(
        fill: theme.colors.panelBackground,
        stroke: workspaceAccent,
        strokeWidth: ringWidth
      )
    case .exited:
      return Ink(
        fill: theme.colors.panelBackground,
        stroke: MosaicPalette.color(MosaicPalette.slate500),
        strokeWidth: ringWidth
      )
    }
  }

  static func collapsedInk(
    for lamp: WorkspacePortLampKind,
    theme: MosaicTheme,
    accent: MosaicRGBA
  ) -> Ink {
    let base = ink(for: lamp, theme: theme, accent: accent)
    switch lamp {
    case .lagging, .exited:
      return Ink(fill: base.fill, stroke: base.stroke, strokeWidth: collapsedRingWidth)
    case .running, .waiting, .idle:
      return Ink(
        fill: base.fill.withAlphaComponent(collapsedOpacity),
        stroke: nil,
        strokeWidth: 0
      )
    }
  }

  static func paint(
    lamp: WorkspacePortLampKind,
    core: CAShapeLayer,
    halo: CAShapeLayer?,
    ring: CAShapeLayer?,
    at center: CGPoint,
    theme: MosaicTheme,
    accent: MosaicRGBA,
    hovered: Bool = false,
    armed: Bool = false,
    collapsed: Bool = false
  ) {
    let ink = collapsed
      ? collapsedInk(for: lamp, theme: theme, accent: accent)
      : ink(for: lamp, theme: theme, accent: accent)
    let workspaceAccent = MosaicPalette.color(accent)
    let radius = armed ? armedCoreRadius : (collapsed ? collapsedRadius : coreRadius)
    core.path = circlePath(at: center, radius: radius)
    core.fillColor = ink.fill.cgColor
    core.strokeColor = ink.stroke?.cgColor
    core.lineWidth = ink.strokeWidth

    if let halo {
      let showsHalo = lamp == .waiting && !collapsed
      halo.isHidden = !showsHalo
      halo.path = showsHalo ? circlePath(at: center, radius: haloRadius) : nil
      halo.fillColor = theme.colors.waiting.withAlphaComponent(haloOpacity).cgColor
      halo.strokeColor = nil
      halo.lineWidth = 0
    }

    if let ring {
      ring.fillColor = nil
      if armed {
        ring.isHidden = false
        ring.path = circlePath(at: center, radius: armedRingRadius)
        ring.strokeColor = workspaceAccent.withAlphaComponent(armedRingOpacity).cgColor
        ring.lineWidth = ringWidth
      } else if hovered {
        ring.isHidden = false
        ring.path = circlePath(at: center, radius: focusRingRadius)
        ring.strokeColor = workspaceAccent.cgColor
        ring.lineWidth = focusRingWidth
      } else {
        ring.isHidden = true
        ring.path = nil
      }
    }
  }

  static func paintSocket(
    ring: CAShapeLayer,
    dot: CAShapeLayer,
    at center: CGPoint,
    theme: MosaicTheme,
    accent: MosaicRGBA
  ) {
    let workspaceAccent = MosaicPalette.color(accent)
    ring.path = circlePath(
      at: center,
      radius: socketDiameter / 2 - socketRingWidth / 2
    )
    ring.fillColor = theme.colors.panelBackground.cgColor
    ring.strokeColor = workspaceAccent.cgColor
    ring.lineWidth = socketRingWidth
    dot.path = circlePath(at: center, radius: socketDotDiameter / 2)
    dot.fillColor = workspaceAccent.cgColor
    dot.strokeColor = nil
    dot.lineWidth = 0
  }

  static func circlePath(at center: CGPoint, radius: CGFloat) -> CGPath {
    CGPath(
      ellipseIn: CGRect(
        x: center.x - radius,
        y: center.y - radius,
        width: radius * 2,
        height: radius * 2
      ),
      transform: nil
    )
  }

  static func accessibilityValue(for lamp: WorkspacePortLampKind) -> String {
    switch lamp {
    case .waiting: "waiting"
    case .lagging: "directory lagging"
    case .exited: "exited"
    case .running: "running"
    case .idle: "idle"
    }
  }
}
