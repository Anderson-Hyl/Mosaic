import AppKit

/// The window a click is aimed at before it is the window with focus.
///
/// AppKit withholds the mouse-down that activates an inactive app, and asks
/// the view under the cursor about it only once the window is key. Mosaic is
/// usually the app beside something else — a browser, an editor, a chat — so
/// the first click on a tile would arrive with the *second* one, or never.
/// Mosaic's own gesture path already promises the opposite ("no dead first
/// click when the window isn't key", see `InfiniteCanvasNSView`).
///
/// Keying the window before AppKit asks that question delivers the click the
/// way a key window would. The controls under the cursor still answer
/// `acceptsFirstMouse` for themselves — see `FirstMouseControls`.
final class MosaicWindow: NSWindow {
  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown || event.type == .rightMouseDown {
      if !isKeyWindow {
        makeKeyAndOrderFront(nil)
        NSApp.activate()
      }
    }
    super.sendEvent(event)
  }
}
