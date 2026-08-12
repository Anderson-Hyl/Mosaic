import AppKit

/// One plate in a card stack: a titled panel surface around caller-built
/// content.
@MainActor
public struct MosaicCard {
  public var title: String
  public var content: NSView

  public init(title: String, content: NSView) {
    self.title = title
    self.content = content
  }
}

/// Campus-style stacked settings cards, floating beside the click that asked
/// for them.
///
/// The same anchored-panel mechanics as `MosaicContextMenu` — borderless key
/// panel, child of the host window, dismissed by any click outside it, Esc,
/// or app deactivation — but hosting arbitrary card content instead of menu
/// rows, so a card can hold a text field and buttons.
@MainActor
public enum MosaicCardStack {
  private static var active: CardStackController?

  public static func present(
    cards: [MosaicCard],
    width: CGFloat = 320,
    theme: MosaicTheme = .standard,
    relativeTo view: NSView,
    event: NSEvent,
    onDismiss: (() -> Void)? = nil
  ) {
    dismiss()
    guard let hostWindow = view.window else { return }
    let controller = CardStackController(
      cards: cards,
      width: width,
      theme: theme,
      hostWindow: hostWindow,
      onDismiss: {
        active = nil
        onDismiss?()
      }
    )
    active = controller
    controller.show(event: event)
  }

  public static func dismiss() {
    active?.close()
    active = nil
  }

  public static var isPresentedForTesting: Bool {
    active != nil
  }
}

/// Borderless windows refuse key status by default; the cards hold text
/// fields, so this panel opts in.
@MainActor
private final class CardStackPanel: NSPanel {
  var onCancel: (() -> Void)?

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  override func cancelOperation(_ sender: Any?) {
    onCancel?()
  }
}

@MainActor
private final class CardStackController {
  private let panel: CardStackPanel
  private weak var hostWindow: NSWindow?
  private let onDismiss: () -> Void
  private var didDismiss = false
  private var acceptsDismissEvents = false
  private var localMonitor: Any?
  private var globalMonitor: Any?
  private var resignActiveObserver: (any NSObjectProtocol)?

  init(
    cards: [MosaicCard],
    width: CGFloat,
    theme: MosaicTheme,
    hostWindow: NSWindow,
    onDismiss: @escaping () -> Void
  ) {
    self.hostWindow = hostWindow
    self.onDismiss = onDismiss

    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    for card in cards {
      let plate = CardPlate(title: card.title, content: card.content, theme: theme)
      stack.addArrangedSubview(plate)
      plate.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    let container = NSView()
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      stack.topAnchor.constraint(equalTo: container.topAnchor),
      stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])

    let size = container.fittingSize
    panel = CardStackPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isFloatingPanel = true
    panel.level = .popUpMenu
    panel.animationBehavior = .none
    panel.becomesKeyOnlyIfNeeded = false
    panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
    panel.isReleasedWhenClosed = false
    panel.contentView = container
    panel.setContentSize(size)
    panel.onCancel = { [weak self] in self?.close() }
  }

  func show(event: NSEvent) {
    guard let hostWindow else { return }
    let size = panel.frame.size
    var origin = hostWindow.convertPoint(toScreen: event.locationInWindow)
    origin.y -= size.height
    origin.x += 1
    origin.y -= 1
    if let screen = hostWindow.screen ?? NSScreen.main {
      let visible = screen.visibleFrame
      origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
      origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
    }
    panel.setFrameOrigin(origin)

    if panel.parent == nil {
      hostWindow.addChildWindow(panel, ordered: .above)
    }
    panel.makeKeyAndOrderFront(nil)

    resignActiveObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.willResignActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.close()
      }
    }

    // Defer dismiss monitors so the opening click cannot instantly close us.
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.didDismiss else { return }
      self.acceptsDismissEvents = true
      self.installDismissMonitors()
    }
  }

  private func installDismissMonitors() {
    localMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown]
    ) { [weak self] event in
      guard let self, self.acceptsDismissEvents else { return event }
      if event.window !== self.panel {
        self.close()
      }
      return event
    }
    globalMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown]
    ) { [weak self] _ in
      guard let self, self.acceptsDismissEvents else { return }
      self.close()
    }
  }

  func close() {
    guard !didDismiss else { return }
    didDismiss = true
    if let localMonitor {
      NSEvent.removeMonitor(localMonitor)
      self.localMonitor = nil
    }
    if let globalMonitor {
      NSEvent.removeMonitor(globalMonitor)
      self.globalMonitor = nil
    }
    if let resignActiveObserver {
      NotificationCenter.default.removeObserver(resignActiveObserver)
      self.resignActiveObserver = nil
    }
    panel.parent?.removeChildWindow(panel)
    panel.orderOut(nil)
    onDismiss()
  }
}

/// The card surface: panel plate, rounded, title above the caller's content.
@MainActor
private final class CardPlate: NSView {
  private let titleLabel: NSTextField
  private let theme: MosaicTheme

  init(title: String, content: NSView, theme: MosaicTheme) {
    self.titleLabel = NSTextField(labelWithString: title)
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusMedium
    translatesAutoresizingMaskIntoConstraints = false

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    content.translatesAutoresizingMaskIntoConstraints = false
    addSubview(content)

    let inset = theme.spacingM
    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
      titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -inset),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: inset),

      content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
      content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
      content.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: theme.spacingS),
      content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset),
    ])
    applyColors()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func applyColors() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.panelBackground.cgColor
      layer?.borderWidth = 1
      layer?.borderColor = theme.colors.subtleBorder.cgColor
    }
    titleLabel.textColor = theme.colors.text
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}
