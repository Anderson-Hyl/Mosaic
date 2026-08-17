import AppKit

/// One selected-ness spelling: hover 12% → pressed 18% → selected 2px + 24%
/// wash → focused = selected + outer halo. Drop target is 18% + dashed 2px.
public struct MosaicSelectionChrome: Equatable, Sendable {
  public var washAlpha: CGFloat
  public var borderWidth: CGFloat
  public var isDashed: Bool
  public var showsHalo: Bool
  public var usesAccentStroke: Bool

  public static let selectedBorderWidth: CGFloat = 2
  public static let idleBorderWidth: CGFloat = 1
  public static let haloSpread: CGFloat = 3
  public static let haloLayerName = "mosaic.selectionHalo"

  public init(
    washAlpha: CGFloat,
    borderWidth: CGFloat,
    isDashed: Bool,
    showsHalo: Bool,
    usesAccentStroke: Bool
  ) {
    self.washAlpha = washAlpha
    self.borderWidth = borderWidth
    self.isDashed = isDashed
    self.showsHalo = showsHalo
    self.usesAccentStroke = usesAccentStroke
  }
}

@MainActor
public extension MosaicTheme {
  func selectionChrome(
    isSelected: Bool = false,
    isFocused: Bool = false,
    isHovered: Bool = false,
    isPressed: Bool = false,
    isDropTarget: Bool = false
  ) -> MosaicSelectionChrome {
    if isDropTarget {
      return MosaicSelectionChrome(
        washAlpha: alphaPressed,
        borderWidth: MosaicSelectionChrome.selectedBorderWidth,
        isDashed: true,
        showsHalo: false,
        usesAccentStroke: true
      )
    }
    if isSelected || isFocused {
      return MosaicSelectionChrome(
        washAlpha: alphaSelected,
        borderWidth: MosaicSelectionChrome.selectedBorderWidth,
        isDashed: false,
        showsHalo: isFocused,
        usesAccentStroke: true
      )
    }
    if isPressed {
      return MosaicSelectionChrome(
        washAlpha: alphaPressed,
        borderWidth: MosaicSelectionChrome.idleBorderWidth,
        isDashed: false,
        showsHalo: false,
        usesAccentStroke: false
      )
    }
    if isHovered {
      return MosaicSelectionChrome(
        washAlpha: alphaHover,
        borderWidth: MosaicSelectionChrome.idleBorderWidth,
        isDashed: false,
        showsHalo: false,
        usesAccentStroke: false
      )
    }
    return MosaicSelectionChrome(
      washAlpha: 0,
      borderWidth: MosaicSelectionChrome.idleBorderWidth,
      isDashed: false,
      showsHalo: false,
      usesAccentStroke: false
    )
  }

  func selectionFill(plate: NSColor, washAlpha: CGFloat, accent: NSColor? = nil) -> NSColor {
    guard washAlpha > 0 else { return plate }
    let tint: NSColor
    if let accent {
      tint = accent
    } else {
      tint = colors.accent
    }
    if plate.alphaComponent < 0.01 {
      return tint.withAlphaComponent(washAlpha)
    }
    return plate.blended(withFraction: washAlpha, of: tint) ?? plate
  }

  func paintSelection(
    on layer: CALayer,
    isSelected: Bool = false,
    isFocused: Bool = false,
    isHovered: Bool = false,
    isPressed: Bool = false,
    isDropTarget: Bool = false,
    plate: NSColor,
    idleBorder: NSColor,
    idleBorderWidth: CGFloat = MosaicSelectionChrome.idleBorderWidth,
    washAlpha: CGFloat? = nil,
    accent: NSColor? = nil
  ) {
    let chrome = selectionChrome(
      isSelected: isSelected,
      isFocused: isFocused,
      isHovered: isHovered,
      isPressed: isPressed,
      isDropTarget: isDropTarget
    )
    let stroke: NSColor
    if let accent {
      stroke = accent
    } else {
      stroke = colors.accent
    }
    let wash = washAlpha ?? chrome.washAlpha
    layer.backgroundColor = selectionFill(
      plate: plate,
      washAlpha: wash,
      accent: stroke
    ).cgColor
    let borderWidth = chrome.usesAccentStroke ? chrome.borderWidth : idleBorderWidth
    layer.borderWidth = borderWidth
    layer.borderColor = chrome.usesAccentStroke ? stroke.cgColor : idleBorder.cgColor
  }

  func paintFocusHalo(
    on layer: CALayer,
    showsHalo: Bool,
    cornerRadius: CGFloat,
    accent: NSColor? = nil
  ) {
    let existing = layer.sublayers?.first {
      $0.name == MosaicSelectionChrome.haloLayerName
    }
    guard showsHalo else {
      existing?.removeFromSuperlayer()
      return
    }
    let spread = MosaicSelectionChrome.haloSpread
    let halo = existing ?? CALayer()
    halo.name = MosaicSelectionChrome.haloLayerName
    halo.frame = layer.bounds.insetBy(dx: -spread, dy: -spread)
    halo.cornerRadius = cornerRadius + spread
    halo.borderWidth = spread
    let haloColor: NSColor
    if let accent {
      haloColor = accent
    } else {
      haloColor = colors.accentMuted
    }
    halo.borderColor = haloColor.cgColor
    halo.backgroundColor = nil
    halo.zPosition = -1
    if existing == nil {
      layer.insertSublayer(halo, at: 0)
    }
  }
}
