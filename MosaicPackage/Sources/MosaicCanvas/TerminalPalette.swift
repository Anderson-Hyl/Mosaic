import AppKit
import MosaicComponents
import SwiftTerm

/// The terminal colours of a tile, wherever its terminal is shown: on the
/// canvas or in its own window.
@MainActor
public enum TerminalPalette {
  /// Resolve inside `view`'s appearance: SwiftTerm converts straight to sRGB,
  /// so a dynamic colour has to be resolved against the view that shows it.
  public static func apply(_ theme: MosaicTheme, to terminal: LocalProcessTerminalView, resolvedIn view: NSView) {
    view.withEffectiveAppearance {
      let background = theme.colors.background
      terminal.nativeBackgroundColor = background
      terminal.nativeForegroundColor = theme.colors.text
      terminal.caretColor = theme.colors.accent

      // `nativeBackgroundColor`'s setter only repaints the emulator palette —
      // the view's own layer keeps the colour it was built with (black), and
      // that shows through anywhere the character grid doesn't reach: the
      // remainder past a whole number of rows/columns reads as a black border.
      terminal.layer?.backgroundColor = background.cgColor
    }
  }
}
