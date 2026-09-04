import AppKit
import MosaicComponents
import MosaicCore

@MainActor
enum WorkspacePortLampChrome {
  static let coreSide: CGFloat = 8
  static let haloSpread: CGFloat = 3

  static func paint(
    lamp: WorkspacePortLampKind,
    into layer: CALayer,
    haloLayer: CALayer?,
    theme: MosaicTheme,
    accent: MosaicRGBA
  ) {
    let accentColor = NSColor(
      srgbRed: accent.red,
      green: accent.green,
      blue: accent.blue,
      alpha: 1
    )
    let quiet = MosaicPalette.color(MosaicPalette.slate500)
    let side = coreSide
    layer.cornerRadius = side / 2
    layer.borderWidth = 0
    layer.borderColor = nil
    layer.opacity = 1
    haloLayer?.isHidden = true

    switch lamp {
    case .waiting:
      let color = theme.colors.waiting
      layer.backgroundColor = color.cgColor
      if let haloLayer {
        haloLayer.isHidden = false
        let spread = haloSpread
        haloLayer.frame = layer.bounds.insetBy(dx: -spread, dy: -spread)
        haloLayer.cornerRadius = (side + spread * 2) / 2
        haloLayer.backgroundColor = color.withAlphaComponent(0.15).cgColor
      }
    case .lagging:
      layer.backgroundColor = NSColor.clear.cgColor
      layer.borderWidth = 1.5
      layer.borderColor = accentColor.cgColor
    case .exited:
      layer.backgroundColor = NSColor.clear.cgColor
      layer.borderWidth = 1.5
      layer.borderColor = quiet.cgColor
    case .running:
      layer.backgroundColor = theme.colors.accent.cgColor
    case .idle:
      layer.backgroundColor = quiet.withAlphaComponent(0.45).cgColor
    }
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
