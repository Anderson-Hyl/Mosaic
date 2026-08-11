import AppKit

/// Key sequences Mosaic injects into terminal tiles when the host emulator
/// would otherwise collapse them into the wrong bytes.
///
/// SwiftTerm always maps Return — with or without Shift — to plain CR (`\r`).
/// Agent CLIs (Claude Code, Grok, Codex, …) treat that as submit. Terminals
/// that support the Kitty keyboard protocol instead send CSI-u for modified
/// Enter (`ESC [ 13 ; 2 u` for Shift+Enter), which those apps read as newline.
enum TerminalKeyEncoding {
  /// Return (main keyboard).
  static let returnKeyCode: UInt16 = 36
  /// Keypad Enter.
  static let keypadEnterKeyCode: UInt16 = 76

  /// Kitty CSI-u encoding of Shift+Enter.
  static let shiftEnter = "\u{1b}[13;2u"

  /// Whether this key-down should be rewritten as a disambiguated Shift+Enter
  /// instead of being left for SwiftTerm (which would emit plain CR).
  static func shouldRewriteAsShiftEnter(
    keyCode: UInt16,
    modifierFlags: NSEvent.ModifierFlags
  ) -> Bool {
    guard keyCode == returnKeyCode || keyCode == keypadEnterKeyCode else {
      return false
    }
    let flags = modifierFlags.intersection(.deviceIndependentFlagsMask)
    guard flags.contains(.shift) else { return false }
    // Cmd/Ctrl chords are not "newline in the prompt" — leave them alone.
    if flags.contains(.command) || flags.contains(.control) { return false }
    return true
  }
}
