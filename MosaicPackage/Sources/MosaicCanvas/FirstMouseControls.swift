import AppKit
import SwiftUI

/// Controls that take the click which activates Mosaic's window.
///
/// AppKit withholds the mouse-down that activates an inactive app unless the
/// view under the cursor answers `acceptsFirstMouse`. Mosaic's own controls
/// answer yes — `MosaicButton`, the canvas, sticky notes — because a first
/// click that only activates reads as a dead control. SwiftUI hosts and plain
/// AppKit controls answer no by default, so a tile built from them (the loop's
/// decision buttons, a managed agent tile's composer) took two clicks.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FirstMouseButton: NSButton {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FirstMouseSwitch: NSSwitch {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
