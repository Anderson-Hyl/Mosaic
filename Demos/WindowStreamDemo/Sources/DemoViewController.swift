import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Minimal UI: toolbar + one "tile" that shows a live window stream.
@MainActor
final class DemoViewController: NSViewController {
  private let session = WindowCaptureSession()
  private let preview = StreamPreviewView()
  private let statusLabel = NSTextField(labelWithString: "Idle")
  private let permissionLabel = NSTextField(labelWithString: "")
  private let windowPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
  private let refreshButton = NSButton(title: "Refresh", target: nil, action: nil)
  private let startButton = NSButton(title: "Start", target: nil, action: nil)
  private let stopButton = NSButton(title: "Stop", target: nil, action: nil)
  private let systemPickerButton = NSButton(title: "System Picker…", target: nil, action: nil)
  private let focusSourceButton = NSButton(title: "Focus Source", target: nil, action: nil)
  private let clickThroughButton = NSButton(checkboxWithTitle: "Click through", target: nil, action: nil)
  private let requestPermissionButton = NSButton(
    title: "Request Screen Recording…",
    target: nil,
    action: nil
  )
  private let accessibilityButton = NSButton(
    title: "Request Accessibility…",
    target: nil,
    action: nil
  )
  private let openSettingsButton = NSButton(
    title: "Open Settings",
    target: nil,
    action: nil
  )

  private var windows: [SCWindow] = []
  private var selectedWindow: SCWindow?
  /// Live target for click mapping (from the window we started streaming).
  private var sourceWindowID: CGWindowID?
  private var sourcePID: pid_t?
  private var pickerObserver: PickerObserver?

  override func loadView() {
    view = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    buildChrome()
    wireActions()
    wireSession()
    refreshPermissionLabel()
    Task { await reloadWindows() }
  }

  func teardown() {
    pickerObserver = nil
    SCContentSharingPicker.shared.isActive = false
    Task { await session.stop() }
  }

  // MARK: - Layout

  private func buildChrome() {
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

    let toolbar = NSStackView(views: [
      labeled("Window", windowPopUp),
      refreshButton,
      startButton,
      stopButton,
      systemPickerButton,
      focusSourceButton,
      clickThroughButton,
    ])
    toolbar.orientation = .horizontal
    toolbar.alignment = .centerY
    toolbar.spacing = 8
    toolbar.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
    toolbar.wantsLayer = true
    toolbar.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

    permissionLabel.font = .systemFont(ofSize: 11, weight: .medium)
    permissionLabel.textColor = .secondaryLabelColor
    permissionLabel.lineBreakMode = .byTruncatingTail

    let permissionBar = NSStackView(views: [
      permissionLabel,
      requestPermissionButton,
      accessibilityButton,
      openSettingsButton,
    ])
    permissionBar.orientation = .horizontal
    permissionBar.alignment = .centerY
    permissionBar.spacing = 8
    permissionBar.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
    permissionLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

    let tile = NSView()
    tile.wantsLayer = true
    tile.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
    tile.layer?.cornerRadius = 12
    tile.layer?.borderWidth = 1
    tile.layer?.borderColor = NSColor.separatorColor.cgColor

    let tileTitle = NSTextField(labelWithString: "Window stream tile")
    tileTitle.font = .systemFont(ofSize: 13, weight: .semibold)
    tileTitle.textColor = .labelColor

    statusLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.lineBreakMode = .byTruncatingTail

    for sub in [tileTitle, statusLabel, preview] {
      sub.translatesAutoresizingMaskIntoConstraints = false
      tile.addSubview(sub)
    }
    toolbar.translatesAutoresizingMaskIntoConstraints = false
    permissionBar.translatesAutoresizingMaskIntoConstraints = false
    tile.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(toolbar)
    view.addSubview(permissionBar)
    view.addSubview(tile)

    windowPopUp.setContentHuggingPriority(.defaultLow, for: .horizontal)
    windowPopUp.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    NSLayoutConstraint.activate([
      toolbar.topAnchor.constraint(equalTo: view.topAnchor),
      toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      toolbar.heightAnchor.constraint(equalToConstant: 44),

      permissionBar.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
      permissionBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      permissionBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      permissionBar.heightAnchor.constraint(equalToConstant: 32),

      tile.topAnchor.constraint(equalTo: permissionBar.bottomAnchor, constant: 12),
      tile.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      tile.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      tile.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),

      tileTitle.topAnchor.constraint(equalTo: tile.topAnchor, constant: 12),
      tileTitle.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 12),

      statusLabel.centerYAnchor.constraint(equalTo: tileTitle.centerYAnchor),
      statusLabel.leadingAnchor.constraint(equalTo: tileTitle.trailingAnchor, constant: 12),
      statusLabel.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -12),

      preview.topAnchor.constraint(equalTo: tileTitle.bottomAnchor, constant: 10),
      preview.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 12),
      preview.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -12),
      preview.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -12),
    ])

    stopButton.isEnabled = false
    focusSourceButton.isEnabled = false
    clickThroughButton.state = .off
    preview.clickThroughEnabled = false
  }

  private func labeled(_ title: String, _ control: NSView) -> NSView {
    let label = NSTextField(labelWithString: title)
    label.font = .systemFont(ofSize: 11, weight: .medium)
    label.textColor = .secondaryLabelColor
    let stack = NSStackView(views: [label, control])
    stack.orientation = .horizontal
    stack.spacing = 6
    stack.alignment = .centerY
    control.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
    return stack
  }

  // MARK: - Wiring

  private func wireActions() {
    refreshButton.target = self
    refreshButton.action = #selector(refreshClicked)
    startButton.target = self
    startButton.action = #selector(startClicked)
    stopButton.target = self
    stopButton.action = #selector(stopClicked)
    systemPickerButton.target = self
    systemPickerButton.action = #selector(systemPickerClicked)
    focusSourceButton.target = self
    focusSourceButton.action = #selector(focusSourceClicked)
    clickThroughButton.target = self
    clickThroughButton.action = #selector(clickThroughToggled)
    requestPermissionButton.target = self
    requestPermissionButton.action = #selector(requestPermissionClicked)
    accessibilityButton.target = self
    accessibilityButton.action = #selector(accessibilityClicked)
    openSettingsButton.target = self
    openSettingsButton.action = #selector(openSettingsClicked)
    windowPopUp.target = self
    windowPopUp.action = #selector(windowSelectionChanged)
  }

  private func wireSession() {
    session.onFrame = { [weak self] buffer in
      self?.preview.display(pixelBuffer: buffer)
    }
    session.onStatsChanged = { [weak self] stats in
      self?.renderStats(stats)
    }
    session.onError = { [weak self] message in
      self?.preview.showPlaceholder("Error: \(message)")
      self?.statusLabel.stringValue = "error — \(message)"
      self?.updateButtons()
      self?.refreshPermissionLabel()
    }
    preview.onContentClick = { [weak self] normalized in
      self?.handleContentClick(normalized: normalized)
    }
  }

  // MARK: - Permission

  /// `CGPreflight` alone is not trustworthy for ad-hoc / rebuilt apps — it can
  /// stay false while Settings looks enabled, or the reverse. We treat a
  /// successful `SCShareableContent` fetch as the real grant signal.
  private var lastShareableProbeOK = false
  private var lastShareableError: String?

  private func refreshPermissionLabel() {
    let preflight = CGPreflightScreenCaptureAccess()
    let ax = InputForwarder.isTrusted
    let captureOK = lastShareableProbeOK || preflight
    if captureOK {
      permissionLabel.stringValue =
        "Capture: ok · Accessibility: \(ax ? "ok" : "needed for click-through")"
      permissionLabel.textColor = ax ? .systemGreen : .systemOrange
      requestPermissionButton.isEnabled = !preflight && !lastShareableProbeOK
    } else {
      let detail = lastShareableError.map { " — \($0)" } ?? ""
      permissionLabel.stringValue =
        "Screen Recording: denied/unknown\(detail)"
      permissionLabel.textColor = .systemOrange
      requestPermissionButton.isEnabled = true
    }
    accessibilityButton.isEnabled = !ax
  }

  @objc private func accessibilityClicked() {
    let trusted = InputForwarder.ensureAccessibility(prompt: true)
    refreshPermissionLabel()
    if !trusted {
      // Opens the Accessibility pane so the user can enable this app.
      if let url = URL(
        string:
          "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
      ) {
        NSWorkspace.shared.open(url)
      }
      statusLabel.stringValue =
        "enable Accessibility for “Window Stream Demo”, then toggle Click through"
    }
  }

  @objc private func clickThroughToggled() {
    let on = clickThroughButton.state == .on
    if on, !InputForwarder.ensureAccessibility(prompt: true) {
      clickThroughButton.state = .off
      preview.clickThroughEnabled = false
      statusLabel.stringValue =
        "Click through needs Accessibility — use Request Accessibility…"
      refreshPermissionLabel()
      return
    }
    preview.clickThroughEnabled = on
    statusLabel.stringValue =
      on
      ? "Click through ON — click the tile to click the real window"
      : "Click through off"
  }

  /// Map a normalized content click onto the live source window and inject.
  private func handleContentClick(normalized: CGPoint) {
    guard let windowID = sourceWindowID else {
      statusLabel.stringValue = "no source window id — start from the list, not system picker"
      return
    }
    guard InputForwarder.isTrusted else {
      statusLabel.stringValue = "Accessibility not granted — click-through disabled"
      clickThroughButton.state = .off
      preview.clickThroughEnabled = false
      return
    }
    guard let bounds = SourceWindowGeometry.quartzBounds(windowID: windowID),
      bounds.width > 1, bounds.height > 1
    else {
      statusLabel.stringValue = "could not read source window bounds (moved off-screen?)"
      return
    }

    // Optional: raise the source so it is not buried under our demo.
    if let pid = sourcePID {
      SourceWindowGeometry.activate(pid: pid)
    }

    // Quartz bounds are top-left origin — same as our normalized content space.
    let global = CGPoint(
      x: bounds.minX + normalized.x * bounds.width,
      y: bounds.minY + normalized.y * bounds.height
    )
    InputForwarder.leftClick(at: global, moveCursor: false)

    statusLabel.stringValue = String(
      format: "click → (%.0f, %.0f) on source  [norm %.2f, %.2f]",
      global.x, global.y, normalized.x, normalized.y
    )
  }

  @objc private func requestPermissionClicked() {
    // Creates / refreshes the TCC entry so the app shows up in System Settings.
    let granted = CGRequestScreenCaptureAccess()
    if granted {
      lastShareableProbeOK = true
      lastShareableError = nil
      refreshPermissionLabel()
      Task { await reloadWindows() }
      return
    }

    refreshPermissionLabel()
    preview.showPlaceholder(
      """
      macOS still reports Screen Recording as denied for this binary.

      System Settings showing a toggle ON is not enough if TCC is Denied
      for the current code signature (common with ad-hoc rebuilds).

      Do this in order:
      1. Quit this app (⌘Q)
      2. Terminal:
           tccutil reset ScreenCapture com.stareraadaspace.mosaic.wsdemo
      3. ./run
      4. Click “Request Screen Recording…” and allow the dialog
         — or enable “Window Stream Demo” in Settings
      5. Quit and ./run once more

      Bundle id: com.stareraadaspace.mosaic.wsdemo
      (signed with the same DEVELOPMENT_TEAM as Mosaic)
      """
    )
    openSettingsClicked()
  }

  @objc private func openSettingsClicked() {
    // Sequoia+ deep link for Screen Recording. Falls back to the Privacy root.
    let urls = [
      "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
      "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
      "x-apple.systempreferences:com.apple.preference.security?Privacy",
    ]
    for string in urls {
      if let url = URL(string: string), NSWorkspace.shared.open(url) {
        return
      }
    }
  }

  // MARK: - Actions

  @objc private func refreshClicked() {
    refreshPermissionLabel()
    Task { await reloadWindows() }
  }

  @objc private func startClicked() {
    guard let window = selectedWindow else {
      preview.showPlaceholder("Select a window first")
      return
    }
    sourceWindowID = window.windowID
    sourcePID = window.owningApplication?.processID
    Task {
      await session.start(window: window)
      updateButtons()
    }
  }

  @objc private func stopClicked() {
    Task {
      await session.stop()
      sourceWindowID = nil
      sourcePID = nil
      preview.showPlaceholder("Stopped — pick a window to start streaming")
      updateButtons()
    }
  }

  @objc private func windowSelectionChanged() {
    let index = windowPopUp.indexOfSelectedItem
    guard windows.indices.contains(index) else {
      selectedWindow = nil
      return
    }
    selectedWindow = windows[index]
  }

  @objc private func systemPickerClicked() {
    let observer = PickerObserver(
      onFilter: { [weak self] filter in
        let box = ContentFilterBox(filter)
        Task { @MainActor in
          // System picker does not hand back an SCWindow id — click-through
          // needs a windowID from the popup list path.
          self?.sourceWindowID = nil
          self?.sourcePID = nil
          await self?.session.start(
            filter: box.filter,
            title: "System picker selection"
          )
          self?.statusLabel.stringValue =
            "streaming (system picker) — pick from list + Start for click-through"
          self?.updateButtons()
        }
      },
      onFail: { [weak self] message in
        Task { @MainActor in
          self?.preview.showPlaceholder("Picker failed: \(message)")
          self?.statusLabel.stringValue = "picker error — \(message)"
        }
      }
    )
    pickerObserver = observer

    let picker = SCContentSharingPicker.shared
    picker.add(observer)
    picker.isActive = true

    var configuration = SCContentSharingPickerConfiguration()
    configuration.allowedPickerModes = .singleWindow
    configuration.allowsChangingSelectedContent = true
    picker.defaultConfiguration = configuration
    picker.present()
  }

  @objc private func focusSourceClicked() {
    guard let window = selectedWindow,
      let app = window.owningApplication
    else { return }
    NSRunningApplication(processIdentifier: app.processID)?.activate()
  }

  // MARK: - Window list

  private func reloadWindows() async {
    statusLabel.stringValue = "listing windows…"
    do {
      windows = try await WindowCaptureSession.availableWindows()
      lastShareableProbeOK = true
      lastShareableError = nil
      windowPopUp.removeAllItems()
      for window in windows {
        windowPopUp.addItem(withTitle: WindowCaptureSession.displayName(for: window))
      }
      if let selected = selectedWindow,
        let index = windows.firstIndex(where: { $0.windowID == selected.windowID })
      {
        windowPopUp.selectItem(at: index)
        selectedWindow = windows[index]
      } else if let first = windows.first {
        windowPopUp.selectItem(at: 0)
        selectedWindow = first
      } else {
        selectedWindow = nil
        preview.showPlaceholder("No windows found. Open another app, then Refresh.")
      }
      statusLabel.stringValue = "\(windows.count) windows — pick one and Start"
    } catch {
      lastShareableProbeOK = false
      lastShareableError = error.localizedDescription
      windows = []
      selectedWindow = nil
      windowPopUp.removeAllItems()
      let message = error.localizedDescription
      statusLabel.stringValue = "permission? \(message)"
      preview.showPlaceholder(
        """
        Could not list windows — ScreenCaptureKit says TCC is denied.

        Error: \(message)

        Settings toggle can look “on” while the API still returns Denied
        for this signed binary. Reset and re-grant:

          tccutil reset ScreenCapture com.stareraadaspace.mosaic.wsdemo
          ./run

        Then Request → enable → quit → relaunch.
        """
      )
    }
    refreshPermissionLabel()
    updateButtons()
  }

  private func renderStats(_ stats: WindowCaptureSession.Stats) {
    let fps = String(format: "%.1f", stats.fps)
    let size = stats.frameWidth > 0 ? "\(stats.frameWidth)×\(stats.frameHeight)" : "—"
    let app = stats.appName.isEmpty ? "—" : stats.appName
    let title = stats.windowTitle.isEmpty ? "" : " · \(stats.windowTitle)"
    statusLabel.stringValue = "\(stats.status) · \(fps) fps · \(size) · \(app)\(title)"
  }

  private func updateButtons() {
    let running = session.isRunning
    startButton.isEnabled = !running && selectedWindow != nil
    stopButton.isEnabled = running
    focusSourceButton.isEnabled = selectedWindow != nil || sourcePID != nil
    windowPopUp.isEnabled = !running
    // Click-through only makes sense with a concrete window id.
    clickThroughButton.isEnabled = running && sourceWindowID != nil
    if !running {
      clickThroughButton.state = .off
      preview.clickThroughEnabled = false
    }
  }
}

private final class ContentFilterBox: @unchecked Sendable {
  let filter: SCContentFilter
  init(_ filter: SCContentFilter) { self.filter = filter }
}

private final class PickerObserver: NSObject, SCContentSharingPickerObserver {
  private let onFilter: @Sendable (SCContentFilter) -> Void
  private let onFail: @Sendable (String) -> Void

  init(
    onFilter: @escaping @Sendable (SCContentFilter) -> Void,
    onFail: @escaping @Sendable (String) -> Void
  ) {
    self.onFilter = onFilter
    self.onFail = onFail
  }

  func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {}

  func contentSharingPicker(
    _ picker: SCContentSharingPicker,
    didUpdateWith filter: SCContentFilter,
    for stream: SCStream?
  ) {
    onFilter(filter)
  }

  func contentSharingPickerStartDidFailWithError(_ error: any Error) {
    onFail(error.localizedDescription)
  }
}
