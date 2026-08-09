import AppKit
import ApplicationServices
import CoreGraphics

/// Posts synthetic mouse/keyboard events at global screen locations.
///
/// ScreenCaptureKit is one-way (pixels in). Interaction is a separate path:
/// map a point on the tile → global CG point on the real window → `CGEvent`.
/// Requires **Accessibility** (or Input Monitoring on some OS builds).
enum InputForwarder {
  /// Prompt once if needed. Returns whether we are trusted now.
  @discardableResult
  static func ensureAccessibility(prompt: Bool) -> Bool {
    if AXIsProcessTrusted() { return true }
    if prompt {
      // String key avoids Swift 6 shared-mutable-state diagnostics on the
      // global CFString constant.
      let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
      return AXIsProcessTrustedWithOptions(options)
    }
    return false
  }

  static var isTrusted: Bool { AXIsProcessTrusted() }

  /// Left-click at a Quartz global point (origin top-left of primary display).
  static func leftClick(at quartzPoint: CGPoint) {
    guard let down = CGEvent(
      mouseEventSource: nil,
      mouseType: .leftMouseDown,
      mouseCursorPosition: quartzPoint,
      mouseButton: .left
    ),
      let up = CGEvent(
        mouseEventSource: nil,
        mouseType: .leftMouseUp,
        mouseCursorPosition: quartzPoint,
        mouseButton: .left
      )
    else { return }

    down.post(tap: .cghidEventTap)
    // Tiny gap so apps that debounce down/up still see both.
    usleep(12_000)
    up.post(tap: .cghidEventTap)
  }

  /// Move the cursor (optional visual feedback) then click.
  static func leftClick(at quartzPoint: CGPoint, moveCursor: Bool) {
    if moveCursor {
      CGWarpMouseCursorPosition(quartzPoint)
      CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
    }
    leftClick(at: quartzPoint)
  }

  /// Type a single character via CGEvent (best-effort; layout-dependent).
  static func type(character: UniChar) {
    var chars = [character]
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)
    else { return }
    down.keyboardSetUnicodeString(stringLength: 1, unicodeString: &chars)
    up.keyboardSetUnicodeString(stringLength: 1, unicodeString: &chars)
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
  }
}

// MARK: - Live window geometry

/// Resolves the on-screen bounds of a captured window for hit mapping.
/// Prefer live `CGWindowList` bounds over the stale `SCWindow.frame` from
/// when the stream started (the user may have moved/resized the source).
enum SourceWindowGeometry {
  /// Quartz global rect (origin top-left of main display), points.
  static func quartzBounds(windowID: CGWindowID) -> CGRect? {
    guard
      let infoList = CGWindowListCopyWindowInfo(
        [.optionIncludingWindow],
        windowID
      ) as? [[String: Any]],
      let info = infoList.first,
      let boundsDict = info[kCGWindowBounds as String] as? NSDictionary
    else { return nil }

    var rect = CGRect.zero
    guard CGRectMakeWithDictionaryRepresentation(boundsDict, &rect) else {
      return nil
    }
    return rect
  }

  static func activate(pid: pid_t) {
    NSRunningApplication(processIdentifier: pid)?.activate()
  }
}
