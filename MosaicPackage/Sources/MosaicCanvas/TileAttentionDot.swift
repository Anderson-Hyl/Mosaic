import AppKit
import MosaicComponents
import MosaicCore

/// 8pt status mark on process-tile chrome. Visible at every render tier —
/// unlike the gear / maximize / ⌘ badge, this has to survive thumbnail zoom.
///
/// Halo is a 3pt wash around the core, not a radar pulse. World units stay
/// 8pt: inverse-zoom here would swim the title bar (see TileChromeZoomTests).
@MainActor
public final class TileAttentionDot: NSView {
  public static let side: CGFloat = 8
  static let haloSpread: CGFloat = 3

  private(set) var status: TileAttentionStatus = .quiet
  private var theme: MosaicTheme = .standard
  private let haloLayer = CALayer()

  public override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = false
    haloLayer.name = "mosaic.attention.halo"
    layer?.insertSublayer(haloLayer, at: 0)
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var intrinsicContentSize: NSSize {
    NSSize(width: Self.side, height: Self.side)
  }

  public func apply(status: TileAttentionStatus, theme: MosaicTheme) {
    self.status = status
    self.theme = theme
    setAccessibilityLabel(status.accessibilityLabel)
    paint()
  }

  public override func layout() {
    super.layout()
    paint()
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    paint()
  }

  private func paint() {
    withEffectiveAppearance {
      guard let layer else { return }
      let color = Self.color(for: status, theme: theme)
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.2)
      CATransaction.setAnimationTimingFunction(.init(name: .easeOut))
      layer.backgroundColor = color.cgColor
      layer.cornerRadius = Self.side / 2
      let showsHalo = status == .waiting || status == .running
      haloLayer.isHidden = !showsHalo
      if showsHalo {
        let spread = Self.haloSpread
        haloLayer.frame = bounds.insetBy(dx: -spread, dy: -spread)
        haloLayer.cornerRadius = (Self.side + spread * 2) / 2
        haloLayer.backgroundColor = color.withAlphaComponent(0.15).cgColor
      }
      CATransaction.commit()
    }
    breathe(status == .waiting || status == .running)
  }

  private func breathe(_ on: Bool) {
    let key = "mosaic.attention.breathe"
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    guard on, !reduceMotion else {
      layer?.removeAnimation(forKey: key)
      layer?.opacity = 1
      return
    }
    guard layer?.animation(forKey: key) == nil else { return }
    let pulse = CABasicAnimation(keyPath: "opacity")
    pulse.fromValue = 1
    pulse.toValue = 0.40
    pulse.duration = 1.7
    pulse.autoreverses = true
    pulse.repeatCount = .infinity
    pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    layer?.add(pulse, forKey: key)
  }

  static func color(for status: TileAttentionStatus, theme: MosaicTheme) -> NSColor {
    switch status {
    case .quiet:
      MosaicPalette.color(MosaicPalette.slate500)
    case .running:
      theme.colors.accent
    case .waiting:
      theme.colors.waiting
    case .succeeded:
      theme.colors.succeeded
    case .failed:
      theme.colors.danger
    }
  }
}

extension TileAttentionStatus {
  fileprivate var accessibilityLabel: String {
    switch self {
    case .quiet: "Quiet"
    case .running: "Running"
    case .waiting: "Waiting"
    case .succeeded: "Succeeded"
    case .failed: "Failed"
    }
  }
}
