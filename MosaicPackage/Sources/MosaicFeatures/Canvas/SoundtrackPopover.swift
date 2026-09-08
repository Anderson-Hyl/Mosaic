import AppKit
import MosaicCanvas
import MosaicComponents

/// Presentation only: playback state and actions remain owned by the root's
/// existing app-wide music session.
@MainActor
final class SoundtrackPopover {
  let transport = SoundtrackTransportView(frame: .zero)
  private let content = NSView(frame: .zero)
  private let changeButton = MosaicButton(
    title: "Change Soundtrack…", systemImage: "music.note.list", style: .plain
  )
  private let separator = NSBox()
  private let shortcutLabel = NSTextField(labelWithString: "⌘U")
  private var popover: NSPopover?
  private var didInstallContent = false
  var onChangeSoundtrack: (() -> Void)?
  var isShown: Bool { popover?.isShown == true }

  init() {
    transport.usePopoverPresentation()
    changeButton.translatesAutoresizingMaskIntoConstraints = false
    changeButton.setContentHuggingPriority(.required, for: .vertical)
    changeButton.setContentCompressionResistancePriority(.required, for: .vertical)
    changeButton.onActivate = { [weak self] in self?.changeSoundtrack() }
    changeButton.toolTip = "Choose a soundtrack (⌘U)"
    separator.boxType = .separator
    separator.translatesAutoresizingMaskIntoConstraints = false
    shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
    shortcutLabel.setContentHuggingPriority(.required, for: .horizontal)
    shortcutLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
    shortcutLabel.setAccessibilityElement(false)
    apply(theme: .standard)
  }

  func apply(theme: MosaicTheme) {
    changeButton.theme = theme
    shortcutLabel.font = theme.fontCaption
    shortcutLabel.textColor = theme.colors.grayText
  }

  private func changeSoundtrack() {
    close()
    onChangeSoundtrack?()
  }

  func show(relativeTo item: NSToolbarItem) {
    ensureContent()
    let popover: NSPopover
    if let existing = self.popover {
      popover = existing
    } else {
      popover = NSPopover()
      popover.behavior = .transient
      let controller = NSViewController()
      controller.view = content
      popover.contentViewController = controller
      self.popover = popover
    }
    updateContentSize()
    popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    popover.show(relativeTo: item)
  }

  func close() {
    guard let popover, popover.isShown else { return }
    popover.performClose(nil)
  }

  private func ensureContent() {
    guard !didInstallContent else { return }
    didInstallContent = true
    transport.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(transport)
    content.addSubview(changeButton)
    content.addSubview(separator)
    content.addSubview(shortcutLabel)
    let inset = MosaicTheme.standard.spacingM
    NSLayoutConstraint.activate([
      transport.topAnchor.constraint(equalTo: content.topAnchor),
      transport.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      transport.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      separator.topAnchor.constraint(equalTo: transport.bottomAnchor),
      separator.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: inset),
      separator.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -inset),
      separator.heightAnchor.constraint(equalToConstant: 1),
      changeButton.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: MosaicTheme.standard.spacingXS),
      changeButton.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      changeButton.trailingAnchor.constraint(lessThanOrEqualTo: shortcutLabel.leadingAnchor, constant: -inset),
      changeButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -MosaicTheme.standard.spacingS),
      shortcutLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -inset),
      shortcutLabel.centerYAnchor.constraint(equalTo: changeButton.centerYAnchor),
    ])
  }

  private func updateContentSize() {
    let size = contentSize()
    popover?.contentViewController?.preferredContentSize = size
    popover?.contentSize = size
  }

  private func contentSize() -> NSSize {
    NSSize(
      width: transport.intrinsicContentSize.width,
      height: transport.intrinsicContentSize.height
        + changeButton.intrinsicContentSize.height
        + MosaicTheme.standard.spacingM
        + 1
    )
  }

  var changeButtonForTesting: MosaicButton { changeButton }

  func layoutContentForTesting() -> NSView {
    ensureContent()
    let size = contentSize()
    content.frame = NSRect(origin: .zero, size: size)
    content.layoutSubtreeIfNeeded()
    return content
  }
}
