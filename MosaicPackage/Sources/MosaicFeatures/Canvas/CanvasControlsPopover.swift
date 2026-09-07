import AppKit
import MosaicCanvas

/// A native transient host, not another settings model or floating-card skin.
@MainActor
final class CanvasControlsPopover {
  let controls = CanvasChromeView(frame: .zero)
  private var popover: NSPopover?
  var isShown: Bool { popover?.isShown == true }
  var preferredContentSize: NSSize { controls.intrinsicContentSize }

  init() {
    controls.usePopoverPresentation()
    controls.onPreferredSizeChange = { [weak self] in self?.updateSize() }
  }

  func show(relativeTo item: NSToolbarItem) {
    // Native presentation resources belong to the first explicit invocation,
    // not every background root/room load or content-only test.
    let popover: NSPopover
    if let existing = self.popover {
      popover = existing
    } else {
      popover = NSPopover()
      let controller = NSViewController()
      controller.view = controls
      popover.contentViewController = controller
      popover.behavior = .transient
      self.popover = popover
    }
    updateSize()
    popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    // AppKit anchors correctly even when the item lives in toolbar overflow.
    popover.show(relativeTo: item)
  }

  func close() {
    guard let popover, popover.isShown else { return }
    popover.performClose(nil)
  }

  private func updateSize() {
    guard let popover else { return }
    controls.layoutSubtreeIfNeeded()
    // The host's current frame can keep fittingSize at its previous expanded
    // height. Ask the control's content-driven intrinsic size when shrinking.
    let size = preferredContentSize
    popover.contentViewController?.preferredContentSize = size
    popover.contentSize = size
  }
}
