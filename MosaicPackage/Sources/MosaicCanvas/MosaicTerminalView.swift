import SwiftTerm

/// Local PTY view that surfaces BEL and keystrokes to Mosaic.
///
/// `LocalProcessTerminalView` owns `terminalDelegate` and does not forward
/// `bell` to `processDelegate` — SwiftTerm 1.16's default is `NSSound.beep()`.
/// Subclassing is the documented seam (do not replace `terminalDelegate`).
final class MosaicTerminalView: LocalProcessTerminalView {
  var onBell: (() -> Void)?
  var onUserInput: (() -> Void)?
  var onOutput: (() -> Void)?
  var onProcessTerminated: ((Int32?) -> Void)?

  /// `LocalProcessTerminalView` never declares `bell`, so the protocol
  /// witness is the extension default (`NSSound.beep()`). A subclass method
  /// on `TerminalViewDelegate` would not replace that witness. This `open`
  /// method on `MacTerminalView` is real class dispatch.
  override func bell(source: Terminal) {
    onBell?()
  }

  override func dataReceived(slice: ArraySlice<UInt8>) {
    if !slice.isEmpty {
      onOutput?()
    }
    super.dataReceived(slice: slice)
  }

  override func send(source: TerminalView, data: ArraySlice<UInt8>) {
    if !data.isEmpty {
      onUserInput?()
    }
    super.send(source: source, data: data)
  }

  /// The view-level delegate is weak and goes away when the tile is culled.
  /// Attention still has to hear about exit, so this is the store's seam.
  override func processTerminated(_ source: LocalProcess, exitCode: Int32?) {
    onProcessTerminated?(exitCode)
    super.processTerminated(source, exitCode: exitCode)
  }
}
