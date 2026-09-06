import AppKit
import MosaicCanvas

/// Presentation only: playback state and actions remain owned by the root's
/// existing app-wide music session.
@MainActor
final class SoundtrackPopover {
  let transport = SoundtrackTransportView(frame: .zero)
  private let changeButton = NSButton(title: "Change Soundtrack…", target: nil, action: nil)
  private var popover: NSPopover?
  var onChangeSoundtrack: (() -> Void)?
  var isShown: Bool { popover?.isShown == true }

  init() {
    transport.usePopoverPresentation()
    changeButton.bezelStyle = .rounded
    changeButton.target = self
    changeButton.action = #selector(changeSoundtrack)
  }

  @objc private func changeSoundtrack() {
    close()
    onChangeSoundtrack?()
  }

  func show(relativeTo item: NSToolbarItem) {
    let popover: NSPopover
    if let existing = self.popover {
      popover = existing
    } else {
      popover = NSPopover()
      popover.behavior = .transient
      let controller = NSViewController()
      let stack = NSStackView(views: [transport, changeButton])
      stack.orientation = .vertical
      stack.alignment = .trailing
      stack.spacing = 8
      stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 12, right: 12)
      controller.view = stack
      popover.contentViewController = controller
      self.popover = popover
    }
    popover.contentSize = NSSize(width: transport.intrinsicContentSize.width + 12,
      height: transport.intrinsicContentSize.height + changeButton.intrinsicContentSize.height + 20)
    popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    popover.show(relativeTo: item)
  }

  func close() {
    guard let popover, popover.isShown else { return }
    popover.performClose(nil)
  }
}
