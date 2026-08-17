import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class CanvasWorkspaceNSView: NSView {
  public let canvasView = InfiniteCanvasNSView(frame: .zero)
  public let chromeView = CanvasChromeView(frame: .zero)
  /// Bottom-right overview of the whole canvas.
  public let minimapView = CanvasMinimapView(frame: .zero)
  /// Top-right: the room this canvas belongs to, and its settings.
  private let roomButton = CanvasRoomButton(frame: .zero)
  /// Left of the room pill: now-playing for the app soundtrack.
  public let soundtrackTransport = SoundtrackTransportView(frame: .zero)
  /// Top-left, before the chrome pill: collapses or reveals the sidebar. The
  /// sidebar lives outside this view, so the action only travels up.
  let sidebarButton = CanvasIconButton(
    systemImage: "sidebar.leading",
    accessibilityLabel: "Toggle Sidebar",
    toolTip: "Show or hide the sidebar"
  )

  public var onRoomSettings: (() -> Void)? {
    didSet { roomButton.onActivate = onRoomSettings }
  }

  public var onSoundtrackPicker: (() -> Void)? {
    didSet { soundtrackTransport.onOpenPicker = onSoundtrackPicker }
  }

  public var onSoundtrackToggle: (() -> Void)? {
    didSet { soundtrackTransport.onTogglePlayback = onSoundtrackToggle }
  }

  public var onToggleSidebar: (() -> Void)? {
    didSet { sidebarButton.onActivate = onToggleSidebar }
  }

  /// When true the canvas sidebar control cannot collapse the column (pin is
  /// active). Glyph and enablement update so the pin state is visible.
  public var isSidebarPinned: Bool = false {
    didSet {
      guard isSidebarPinned != oldValue else { return }
      sidebarButton.isEnabled = !isSidebarPinned
      sidebarButton.setSystemImage(
        isSidebarPinned ? "pin.fill" : "sidebar.leading",
        accessibilityLabel: isSidebarPinned ? "Sidebar pinned" : "Toggle Sidebar",
        toolTip: isSidebarPinned
          ? "Sidebar is pinned — unpin from the sidebar header"
          : "Show or hide the sidebar"
      )
    }
  }

  /// Shown on the room button. Pushed down from the app layer — the canvas
  /// only knows tiles and regions, not which room it is.
  public var roomName: String? {
    didSet { roomButton.title = roomName ?? "Room" }
  }

  public var theme: MosaicTheme = .standard {
    didSet { applyTheme() }
  }

  private var isPresentingMaximize = false
  private var transportSoundtrack: RoomSoundtrack?
  private var transportArtwork: NSImage?
  private var transportIsPlaying = false

  /// Injected from above the canvas so sessions survive this view being rebuilt.
  public var terminalSessions: TerminalSessionStore {
    canvasView.terminalSessions
  }

  /// Injected from above for the same reason: a window-stream tile's binding
  /// and last frame must outlive a canvas rebuild.
  public var windowStreams: WindowStreamSessionStore {
    canvasView.windowStreams
  }

  /// Injected from above so a web tile's page outlives a canvas rebuild.
  public var webSessions: WebSessionStore {
    canvasView.webSessions
  }

  /// Injected from above so a files tile's expansion outlives a canvas rebuild.
  public var filesSessions: FilesSessionStore {
    canvasView.filesSessions
  }

  public convenience init(
    frame frameRect: NSRect,
    terminalSessions: TerminalSessionStore,
    windowStreams: WindowStreamSessionStore = WindowStreamSessionStore(),
    webSessions: WebSessionStore = WebSessionStore(),
    filesSessions: FilesSessionStore = FilesSessionStore()
  ) {
    self.init(frame: frameRect)
    canvasView.contentFactory = DefaultCanvasNodeContentFactory(
      theme: theme,
      terminalSessions: terminalSessions,
      windowStreams: windowStreams,
      webSessions: webSessions,
      filesSessions: filesSessions
    )
  }

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    canvasView.translatesAutoresizingMaskIntoConstraints = false
    chromeView.translatesAutoresizingMaskIntoConstraints = false
    minimapView.translatesAutoresizingMaskIntoConstraints = false
    roomButton.translatesAutoresizingMaskIntoConstraints = false
    soundtrackTransport.translatesAutoresizingMaskIntoConstraints = false
    sidebarButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(canvasView)
    addSubview(chromeView)
    addSubview(minimapView)
    addSubview(roomButton)
    addSubview(soundtrackTransport)
    addSubview(sidebarButton)

    NSLayoutConstraint.activate([
      canvasView.leadingAnchor.constraint(equalTo: leadingAnchor),
      canvasView.trailingAnchor.constraint(equalTo: trailingAnchor),
      canvasView.topAnchor.constraint(equalTo: topAnchor),
      canvasView.bottomAnchor.constraint(equalTo: bottomAnchor),

      sidebarButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      sidebarButton.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      chromeView.leadingAnchor.constraint(equalTo: sidebarButton.trailingAnchor, constant: 8),
      chromeView.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      roomButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      roomButton.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      soundtrackTransport.trailingAnchor.constraint(
        equalTo: roomButton.leadingAnchor,
        constant: -8
      ),
      soundtrackTransport.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      minimapView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      minimapView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
      minimapView.widthAnchor.constraint(equalToConstant: 190),
      minimapView.heightAnchor.constraint(equalToConstant: 132),
    ])

    // The canvas floor click gives the chrome's space back to the canvas.
    canvasView.onCanvasFloorClick = { [weak self] in
      self?.chromeView.setExpanded(false)
    }
    // Mid-gesture frames (pans, zooms) never reach the store; the minimap
    // follows the canvas directly.
    canvasView.onSceneUpdated = { [weak self] snapshot in
      guard let self else { return }
      self.minimapView.apply(
        snapshot: snapshot,
        canvasViewSize: CanvasSize(
          width: self.canvasView.bounds.width,
          height: self.canvasView.bounds.height
        ),
        theme: self.theme,
        activeWorkspaceID: self.canvasView.activeWorkspaceID
      )
    }

    applyTheme()
  }

  private func applyTheme() {
    canvasView.theme = theme
    chromeView.apply(theme: theme)
    roomButton.apply(theme: theme)
    soundtrackTransport.apply(theme: theme)
    sidebarButton.apply(theme: theme)
  }

  public func applySoundtrackTransport(
    soundtrack: RoomSoundtrack?,
    artwork: NSImage?,
    isPlaying: Bool
  ) {
    transportSoundtrack = soundtrack
    transportArtwork = artwork
    transportIsPlaying = isPlaying
    renderSoundtrackTransport()
  }

  public func apply(snapshot: CanvasSceneSnapshot, forceViewport: Bool = false) {
    canvasView.apply(snapshot: snapshot, forceViewport: forceViewport)
    isPresentingMaximize = snapshot.isPresentingMaximize
    // The floating canvas chrome has no place over a fullscreen workspace —
    // and the fullscreen return thumbnail lives where the minimap does.
    chromeView.isHidden = snapshot.isPresentingMaximize
    minimapView.isHidden = snapshot.isPresentingMaximize
    roomButton.isHidden = snapshot.isPresentingMaximize
    sidebarButton.isHidden = snapshot.isPresentingMaximize
    renderSoundtrackTransport()
    chromeView.update(
      backgroundStyle: snapshot.backgroundStyle,
      zoom: snapshot.viewport.zoom,
      nodeCount: snapshot.nodes.count,
      selectionCount: snapshot.selection.count
    )
  }

  private func renderSoundtrackTransport() {
    if isPresentingMaximize {
      soundtrackTransport.isHidden = true
      return
    }
    soundtrackTransport.isHidden = false
    soundtrackTransport.apply(
      soundtrack: transportSoundtrack,
      artwork: transportArtwork,
      isPlaying: transportIsPlaying,
      theme: theme
    )
  }
}

/// A single-glyph square pill floating on the canvas, built like the room
/// pill: panel plate, shadow, content that brightens when engaged.
@MainActor
final class CanvasIconButton: NSView {
  var onActivate: (() -> Void)?
  var isEnabled: Bool = true {
    didSet {
      guard isEnabled != oldValue else { return }
      refresh()
    }
  }

  private let iconView = NSImageView(frame: .zero)
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false
  private var symbolName: String
  private var accessibilityName: String

  init(systemImage: String, accessibilityLabel: String, toolTip: String) {
    self.symbolName = systemImage
    self.accessibilityName = accessibilityLabel
    super.init(frame: .zero)
    wantsLayer = true

    iconView.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)
    applySymbol()

    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: 28),
      heightAnchor.constraint(equalToConstant: 28),
      iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(accessibilityLabel)
    self.toolTip = toolTip
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func setSystemImage(_ systemImage: String, accessibilityLabel: String, toolTip: String) {
    symbolName = systemImage
    accessibilityName = accessibilityLabel
    setAccessibilityLabel(accessibilityLabel)
    self.toolTip = toolTip
    applySymbol()
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func applySymbol() {
    iconView.image = NSImage(
      systemSymbolName: symbolName,
      accessibilityDescription: accessibilityName
    )
  }

  private func refresh() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.panelBackground.cgColor
      layer?.cornerRadius = theme.cornerRadiusLarge
      layer?.shadowColor = NSColor.black.cgColor
      layer?.shadowOpacity = isEnabled ? 0.22 : 0.1
      layer?.shadowRadius = 10
      layer?.shadowOffset = CGSize(width: 0, height: -2)
    }
    let engaged = isEnabled && (isHovered || isPressed)
    let tint = engaged ? theme.colors.text : theme.colors.grayText
    iconView.contentTintColor = isEnabled ? tint : tint.withAlphaComponent(0.45)
    alphaValue = isEnabled ? 1 : 0.7
    setAccessibilityEnabled(isEnabled)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, frame.contains(point) else { return nil }
    return self
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    // Absorbed: a press on the pill must not fall through to the canvas.
    guard isEnabled else { return }
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard isEnabled, wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onActivate?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Top-right room pill: the room's name and the way to its settings sheet.
@MainActor
private final class CanvasRoomButton: NSView {
  var onActivate: (() -> Void)?
  var title: String = "Room" {
    didSet { titleLabel.stringValue = title }
  }

  private let iconView = NSImageView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "Room")
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    iconView.image = NSImage(
      systemSymbolName: "gearshape",
      accessibilityDescription: "Room Settings"
    )
    iconView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)

    titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 220),

      iconView.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 7),
      iconView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),

      heightAnchor.constraint(equalToConstant: 28),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel("Room Settings")
    toolTip = "Room settings"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.panelBackground.cgColor
      layer?.cornerRadius = theme.cornerRadiusLarge
      layer?.shadowColor = NSColor.black.cgColor
      layer?.shadowOpacity = 0.22
      layer?.shadowRadius = 10
      layer?.shadowOffset = CGSize(width: 0, height: -2)
    }
    let engaged = isHovered || isPressed
    titleLabel.textColor = engaged ? theme.colors.text : theme.colors.grayText
    iconView.contentTintColor = engaged ? theme.colors.text : theme.colors.grayText
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, frame.contains(point) else { return nil }
    return self
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    // Absorbed: a press on the pill must not fall through to the canvas.
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onActivate?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
