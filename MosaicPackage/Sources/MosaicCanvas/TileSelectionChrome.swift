import AppKit
import MosaicComponents
import MosaicCore

@MainActor
enum TileSelectionChrome {
  static func apply(
    to layer: CALayer?,
    theme: MosaicTheme,
    tier: NodeRenderTier,
    isSelected: Bool,
    plate: NSColor? = nil,
    idleBorder: NSColor? = nil
  ) {
    guard let layer else { return }
    let idle: NSColor
    if let idleBorder {
      idle = idleBorder
    } else if tier == .thumbnail {
      idle = theme.colors.subtleBorder
    } else {
      idle = theme.colors.border
    }
    let fill = plate ?? theme.colors.background
    let engaged = isSelected || tier == .live
    let wash = engaged && MosaicPalette.isDark() ? theme.alphaHover : 0
    theme.paintSelection(
      on: layer,
      isSelected: isSelected,
      isFocused: tier == .live,
      plate: fill,
      idleBorder: idle,
      washAlpha: wash
    )
  }
}
