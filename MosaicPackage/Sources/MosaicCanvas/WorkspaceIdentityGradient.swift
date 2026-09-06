import AppKit
import MosaicComponents
import MosaicCore

@MainActor
enum WorkspaceIdentityGradient {
  static func make(accent: WorkspaceAccent, baseColors: [NSColor]) -> NSGradient? {
    guard baseColors.count == 2 else { return nil }
    let identity = MosaicPalette.color(accent.rgba)
    return NSGradient(starting: baseColors[0].blended(withFraction: 0.26, of: identity) ?? baseColors[0],
      ending: baseColors[1].blended(withFraction: 0.12, of: identity) ?? baseColors[1])
  }
}
