import AppKit
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import IOSurface
import MosaicCore
import ScreenCaptureKit

/// Owns the `SCStream` behind every window-stream tile, independently of the
/// views that show them.
///
/// It sits where `TerminalSessionStore` sits — above the canvas, so rebuilding
/// the canvas controller does not take the sessions with it — but it does not
/// share that store's lifetime rule. A shell holds state only Mosaic has, so it
/// must survive culling; a captured window holds none, so a stream nobody can
/// see is pure cost and is stopped. What survives instead is the *binding*
/// (persisted on the tile) and the last frame, which is what a frozen tile
/// shows.
///
/// The one interaction offered is `focusSource` — bringing the real app
/// forward. Injecting clicks back into the source is deliberately not here;
/// see `Documentation/Mosaic · Window Stream Investigation.md`.
@MainActor
public final class WindowStreamSessionStore {
  /// What a tile should say about itself.
  public enum Status: Equatable, Sendable {
    /// No window picked yet — the tile shows its "Choose window" button.
    case unbound
    /// Bound, and looking for the window or opening the stream.
    case connecting
    case streaming
    /// Bound and resolved, capture stopped: the tile is too small to be worth
    /// decoding, so it shows the last frame.
    case frozen
    /// Bound, but the concurrent-stream cap gave the slot to another tile.
    case paused
    /// Bound, and no live window matches — the app is closed, or the window is.
    case sourceMissing
    /// The stream opened and never delivered a frame.
    ///
    /// What produces this is a source window macOS is not drawing: a natively
    /// fullscreen app sits on its own Space, and an inactive Space is not
    /// composited, so there are no pixels to capture. ScreenCaptureKit reports
    /// no error for it — the stream is healthy and empty — so only a timeout
    /// tells the two apart.
    case noFrames
    /// Screen Recording is not granted (or was revoked).
    case denied
    case failed(String)
  }

  public struct Stats: Equatable, Sendable {
    public var framesPerSecond: Double
    public var width: Int
    public var height: Int
    /// Frames delivered since this tile's current stream opened. Monotonic
    /// while it runs, so polling it twice says whether the stream is actually
    /// alive — which a rate averaged over half a second cannot.
    public var frameCount: Int

    public init(
      framesPerSecond: Double = 0,
      width: Int = 0,
      height: Int = 0,
      frameCount: Int = 0
    ) {
      self.framesPerSecond = framesPerSecond
      self.width = width
      self.height = height
      self.frameCount = frameCount
    }
  }

  /// One frame, ready to be handed straight to `CALayer.contents`: an
  /// `IOSurface` while streaming (zero copy), a `CGImage` once it stops.
  public enum Frame {
    case live(IOSurfaceRef)
    case still(CGImage)
  }

  /// How a tile view listens to its session. One view per node, re-registered
  /// whenever the canvas rebuilds it.
  @MainActor
  public struct Observer {
    public var frameChanged: (Frame) -> Void
    public var stateChanged: (Status, Stats) -> Void

    public init(
      frameChanged: @escaping (Frame) -> Void,
      stateChanged: @escaping (Status, Stats) -> Void
    ) {
      self.frameChanged = frameChanged
      self.stateChanged = stateChanged
    }
  }

  /// How stale the shared window list may be before another tile asking to
  /// resolve triggers a fresh listing. Several tiles reconnecting at once after
  /// a relaunch must not mean several `SCShareableContent` round trips.
  static let listingCacheDuration: TimeInterval = 2
  /// How often the frozen still is refreshed while a stream runs. One image
  /// copy every few seconds, against never holding a capture buffer.
  static let stillRefreshInterval: TimeInterval = 1.5
  /// How long a tile whose source is missing waits before looking again. The
  /// tile re-renders constantly (every pan, every selection change) and must
  /// not turn that into a listing storm.
  static let missingSourceRetryInterval: TimeInterval = 8

  /// How long a freshly opened stream may stay empty before the tile says so.
  /// Long enough to cover a slow first frame on a busy machine, short enough
  /// that "connecting…" never reads as a hang.
  static let firstFrameTimeout: TimeInterval = 6

  private final class Session {
    var binding: WindowStreamBinding?
    var source: WindowStreamSource?
    var capture: WindowStreamCapture?
    var observer: Observer?
    /// The view currently drawing this session. Recorded so a *previous* view
    /// being released — which can happen after its replacement has already
    /// registered — cannot unregister the new one. Same hazard
    /// `TerminalNodeView.detachTerminal` guards against with its superview
    /// check.
    var observerOwner: ObjectIdentifier?
    var status: Status = .unbound
    var stats = Stats()
    /// Frames per second this tile's tier asks for; nil means "stop".
    var desiredFPS: Int?
    /// Monotonically increasing, so the newest tile wins a contested slot.
    var activationSequence: UInt64 = 0
    /// The frozen frame a stopped tile shows, refreshed on a timer while the
    /// stream runs.
    ///
    /// Deliberately a copy taken periodically rather than the last buffer held
    /// until it is needed: a retained `CVPixelBuffer` never returns to the
    /// capture pool, and a starved pool makes the stream stop delivering with
    /// no error anywhere.
    var lastImage: CGImage?
    var lastStillTime: TimeInterval = 0
    var isResolving = false
    var lastResolveAttempt: TimeInterval = 0
    /// Fires if the stream opens and stays empty. Cancelled by the first frame.
    var firstFrameWatchdog: Task<Void, Never>?
  }

  private var sessions: [CanvasNodeID: Session] = [:]
  private var focusedID: CanvasNodeID?
  private var activationCounter: UInt64 = 0
  private var cachedSources: [WindowStreamSource] = []
  private var cachedSourcesTime: TimeInterval = 0
  /// The `SCWindow`s the cached sources came from. Kept so the picker can ask
  /// for a still of one without listing everything again per card.
  private var cachedWindows: [CGWindowID: SCWindow] = [:]
  /// Last thing `SCShareableContent` said. Screen Recording being refused is
  /// the common case and is reported as such rather than as a generic failure.
  private var isScreenRecordingDenied = false

  private static let stillContext = CIContext(options: [.useSoftwareRenderer: false])

  public init() {}

  // MARK: - Permission

  /// Whether the last listing succeeded. `CGPreflightScreenCaptureAccess` alone
  /// is not trustworthy — the spike hit cases where it disagreed with what the
  /// API actually did — so an observed listing wins over it.
  public var isScreenRecordingGranted: Bool {
    if !cachedSources.isEmpty { return true }
    return !isScreenRecordingDenied && CGPreflightScreenCaptureAccess()
  }

  /// Asks macOS for Screen Recording, and opens Settings when it will not ask.
  ///
  /// Two calls rather than one because they do different things:
  /// `CGRequestScreenCaptureAccess` is what creates the TCC entry and shows the
  /// system prompt, but it returns immediately without prompting once the entry
  /// exists and says no — and an existing "no" can only be changed in Settings.
  ///
  /// - Returns: true when access is already granted.
  @discardableResult
  public func requestScreenRecordingAccess(openingSettingsIfRefused: Bool = true) -> Bool {
    let granted = CGRequestScreenCaptureAccess()
    if granted {
      isScreenRecordingDenied = false
      return true
    }
    if openingSettingsIfRefused {
      Self.openScreenRecordingSettings()
    }
    return false
  }

  /// Opens the Screen Recording pane. The grant usually only takes effect after
  /// a relaunch, which the caller's copy should say.
  public static func openScreenRecordingSettings() {
    let candidates = [
      "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
      "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
      "x-apple.systempreferences:com.apple.preference.security?Privacy",
    ]
    for candidate in candidates {
      if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
    }
  }

  // MARK: - Listing

  /// Every window Mosaic could capture, excluding its own.
  ///
  /// Throws when Screen Recording is refused — which is the only way to know
  /// for certain that it is.
  public func availableSources(forceRefresh: Bool = false) async throws -> [WindowStreamSource] {
    let now = CACurrentMediaTime()
    if !forceRefresh, !cachedSources.isEmpty, now - cachedSourcesTime < Self.listingCacheDuration {
      return cachedSources
    }
    do {
      let content = try await Self.shareableWindows()
      let sources = Self.sources(from: content)
      cachedSources = sources
      cachedWindows = Dictionary(
        content.map { ($0.windowID, $0) },
        uniquingKeysWith: { first, _ in first }
      )
      cachedSourcesTime = CACurrentMediaTime()
      isScreenRecordingDenied = false
      return sources
    } catch {
      isScreenRecordingDenied = true
      cachedSources = []
      cachedWindows = [:]
      throw error
    }
  }

  /// A still of one window, for the picker's cards.
  ///
  /// Deliberately a screenshot rather than a short-lived stream: opening a
  /// stream per candidate window would mean a dozen decoders running while the
  /// user reads a list.
  public func thumbnail(for source: WindowStreamSource, maxWidth: Int = 480) async -> CGImage? {
    guard let window = cachedWindows[source.id] else { return nil }
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let configuration = SCStreamConfiguration()
    let aspect = source.aspectRatio
    let width = min(maxWidth, max(2, Int(filter.contentRect.width)))
    configuration.width = max(2, width)
    configuration.height = max(2, Int(Double(width) / max(0.1, aspect)))
    configuration.showsCursor = false
    return try? await SCScreenshotManager.captureImage(
      contentFilter: filter,
      configuration: configuration
    )
  }

  /// Every window ScreenCaptureKit will talk about.
  ///
  /// `onScreenWindowsOnly: false` on purpose. The on-screen list is scoped to
  /// the *current* Space, and a fullscreen window is on a Space of its own — so
  /// asking for on-screen windows silently hides exactly the windows most worth
  /// watching. The filtering below is what keeps the list usable instead.
  static func shareableWindows() async throws -> [SCWindow] {
    try await SCShareableContent.excludingDesktopWindows(
      false,
      onScreenWindowsOnly: false
    ).windows
  }

  /// Whether a window belongs in the picker.
  ///
  /// Split out from `sources(from:)` because `SCWindow` cannot be constructed
  /// in a test, and this is the part with the judgement in it.
  ///
  /// Note what is *not* here: an `isOnScreen` requirement. That is what used to
  /// hide fullscreen windows, which sit on a Space of their own and read as
  /// off-screen from anywhere else.
  nonisolated static func isPickable(
    title: String,
    applicationName: String,
    isOnScreen: Bool,
    windowLayer: Int,
    size: CGSize
  ) -> Bool {
    // Menu-bar extras, popovers and overlays all live above the normal layer.
    guard windowLayer == 0 else { return false }
    // Too small to watch, and usually not a window at all.
    guard size.width >= 80, size.height >= 80 else { return false }
    guard !(title.isEmpty && applicationName.isEmpty) else { return false }
    // With off-screen windows included, a title is what separates a window
    // somebody might want from the invisible scaffolding every app keeps
    // around — autofill panels, service agents, the login window. An on-screen
    // window is exempt: the user can see it, so it is real.
    return !title.isEmpty || isOnScreen
  }

  /// Turns ScreenCaptureKit's windows into plain sources, dropping our own and
  /// anything `isPickable` rejects.
  static func sources(from windows: [SCWindow]) -> [WindowStreamSource] {
    let ownPID = ProcessInfo.processInfo.processIdentifier
    return windows.compactMap { window -> WindowStreamSource? in
      guard let app = window.owningApplication, app.processID != ownPID else { return nil }
      let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let name = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
      guard isPickable(
        title: title,
        applicationName: name,
        isOnScreen: window.isOnScreen,
        windowLayer: window.windowLayer,
        size: window.frame.size
      ) else { return nil }
      return WindowStreamSource(
        id: window.windowID,
        bundleIdentifier: app.bundleIdentifier,
        applicationName: name,
        windowTitle: title,
        width: window.frame.width,
        height: window.frame.height,
        processIdentifier: app.processID
      )
    }
    .sorted {
      $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
    }
  }

  // MARK: - Tile lifecycle

  public func status(for id: CanvasNodeID) -> Status {
    sessions[id]?.status ?? .unbound
  }

  public func stats(for id: CanvasNodeID) -> Stats {
    sessions[id]?.stats ?? Stats()
  }

  public func binding(for id: CanvasNodeID) -> WindowStreamBinding? {
    sessions[id]?.binding
  }

  /// Registers the tile view that draws this session, and immediately replays
  /// whatever there is to show — a rebuilt tile must not go blank waiting for
  /// the next frame.
  ///
  /// - Parameter owner: the view. Passing a nil observer only unregisters when
  ///   `owner` is still the registered one.
  public func observe(_ id: CanvasNodeID, from owner: AnyObject, with observer: Observer?) {
    guard let observer else {
      guard let session = sessions[id],
        session.observerOwner == ObjectIdentifier(owner)
      else { return }
      session.observer = nil
      session.observerOwner = nil
      return
    }
    let session = session(for: id)
    session.observer = observer
    session.observerOwner = ObjectIdentifier(owner)
    if let image = session.lastImage {
      // Whatever it last looked like, so a rebuilt tile is not blank while it
      // waits for the next frame.
      observer.frameChanged(.still(image))
    }
    observer.stateChanged(session.status, session.stats)
  }

  /// A visible tile declaring what it wants. Called on every render, so it does
  /// nothing unless something actually changed.
  ///
  /// - Parameter binding: what the tile is bound to, read from its content.
  ///   Nil leaves the tile unbound and stops anything running for it.
  public func activate(
    _ id: CanvasNodeID,
    binding: WindowStreamBinding?,
    tier: NodeRenderTier,
    isFocused: Bool
  ) {
    let session = session(for: id)
    let desiredFPS = binding == nil ? nil : WindowStreamPolicy.framesPerSecond(for: tier)

    if session.binding != binding {
      // Re-bound (or unbound) from underneath: whatever was resolved belonged
      // to the old binding.
      session.binding = binding
      session.source = nil
      session.lastImage = nil
      session.lastStillTime = 0
      session.lastResolveAttempt = 0
      stopCapture(session)
      session.status = binding == nil ? .unbound : .connecting
    }

    if isFocused {
      focusedID = id
    } else if focusedID == id {
      focusedID = nil
    }

    if session.desiredFPS == nil, desiredFPS != nil {
      // Coming back into view counts as use: a tile the user just panned to
      // should win a slot over one that has been parked off screen.
      activationCounter += 1
      session.activationSequence = activationCounter
    }
    session.desiredFPS = desiredFPS

    if desiredFPS != nil, session.source == nil, let binding {
      resolveIfDue(session, id: id, binding: binding)
    }
    reconcile()
  }

  /// The tile left the screen — culled, recycled onto another node, or its room
  /// was switched away from.
  ///
  /// Ignored when `owner` is no longer the view drawing this session: a
  /// replacement tile may already have taken over, and stopping its stream
  /// because its predecessor is being released would blink it for nothing.
  public func deactivate(_ id: CanvasNodeID, from owner: AnyObject) {
    guard let session = sessions[id] else { return }
    if let observerOwner = session.observerOwner,
      observerOwner != ObjectIdentifier(owner)
    {
      return
    }
    session.desiredFPS = nil
    session.observer = nil
    session.observerOwner = nil
    if focusedID == id { focusedID = nil }
    reconcile()
  }

  /// The tile was deleted. Unlike a terminal there is nothing to terminate in
  /// another process — only our own decode to shut down.
  public func close(_ id: CanvasNodeID) {
    guard let session = sessions.removeValue(forKey: id) else { return }
    session.observer = nil
    session.observerOwner = nil
    session.desiredFPS = nil
    if focusedID == id { focusedID = nil }
    stopCapture(session)
  }

  public func closeSessions(for ids: some Sequence<CanvasNodeID>) {
    for id in ids { close(id) }
  }

  public func closeAll() {
    closeSessions(for: Array(sessions.keys))
  }

  /// Binds a tile to the window the user just picked and starts at once — the
  /// picker's own "and now show it" step.
  public func bind(_ id: CanvasNodeID, to source: WindowStreamSource) {
    let session = session(for: id)
    stopCapture(session)
    session.binding = source.binding
    session.source = source
    session.lastImage = nil
    session.lastStillTime = 0
    session.lastResolveAttempt = CACurrentMediaTime()
    session.status = .connecting
    // Picking is using: this tile takes a slot ahead of whatever is parked.
    activationCounter += 1
    session.activationSequence = activationCounter
    if session.desiredFPS == nil {
      session.desiredFPS = WindowStreamPolicy.framesPerSecond(for: .live)
    }
    publishState(session)
    reconcile()
  }

  /// Drops the binding so the tile goes back to offering the picker.
  public func unbind(_ id: CanvasNodeID) {
    guard let session = sessions[id] else { return }
    stopCapture(session)
    session.binding = nil
    session.source = nil
    session.lastImage = nil
    session.lastStillTime = 0
    session.status = .unbound
    session.stats = Stats()
    publishState(session)
  }

  /// Looks for the bound window again right now, ignoring the retry interval —
  /// the tile's "Retry" button, and what to call after the user starts the app.
  public func retry(_ id: CanvasNodeID) {
    guard let session = sessions[id], let binding = session.binding else { return }
    session.lastResolveAttempt = 0
    session.source = nil
    session.status = .connecting
    publishState(session)
    if session.desiredFPS == nil {
      session.desiredFPS = WindowStreamPolicy.framesPerSecond(for: .live)
    }
    resolveIfDue(session, id: id, binding: binding, force: true)
  }

  /// Brings the source app to the front. The whole of this tile's interaction
  /// with the app it shows.
  @discardableResult
  public func focusSource(for id: CanvasNodeID) -> Bool {
    guard let pid = sessions[id]?.source?.processIdentifier, pid != 0,
      let app = NSRunningApplication(processIdentifier: pid)
    else { return false }
    return app.activate(options: [.activateAllWindows])
  }

  // MARK: - Resolution

  private func session(for id: CanvasNodeID) -> Session {
    if let existing = sessions[id] { return existing }
    let session = Session()
    sessions[id] = session
    return session
  }

  private func resolveIfDue(
    _ session: Session,
    id: CanvasNodeID,
    binding: WindowStreamBinding,
    force: Bool = false
  ) {
    guard !session.isResolving else { return }
    let now = CACurrentMediaTime()
    guard force || now - session.lastResolveAttempt >= Self.missingSourceRetryInterval else {
      return
    }
    session.isResolving = true
    session.lastResolveAttempt = now
    Task { [weak self] in
      guard let self else { return }
      var sources: [WindowStreamSource] = []
      var denied = false
      do {
        sources = try await self.availableSources(forceRefresh: force)
      } catch {
        denied = true
      }
      guard let session = self.sessions[id], session.binding == binding else { return }
      session.isResolving = false
      if denied {
        session.status = .denied
        self.publishState(session)
        return
      }
      guard let source = WindowStreamCatalog.resolve(binding, among: sources) else {
        session.status = .sourceMissing
        self.publishState(session)
        return
      }
      session.source = source
      session.status = .connecting
      self.publishState(session)
      self.reconcile()
    }
  }

  // MARK: - Reconciliation

  /// Decides which sessions capture, and at what rate. The single place a
  /// stream is started or stopped, so the concurrent-stream cap cannot be
  /// bypassed by some other path.
  private func reconcile() {
    let wanted =
      sessions
      .filter { $0.value.desiredFPS != nil && $0.value.source != nil }
      .sorted { $0.value.activationSequence < $1.value.activationSequence }
      .map(\.key)
    let admitted = WindowStreamPolicy.admitted(wanted: wanted, focused: focusedID)

    for (id, session) in sessions {
      guard let fps = session.desiredFPS, let source = session.source else {
        // Not wanted at all: stop, and keep whatever it last showed.
        if session.capture != nil {
          stopCapture(session)
          if session.binding != nil, session.status == .streaming {
            session.status = .frozen
            publishState(session)
          }
        }
        continue
      }

      guard admitted.contains(id) else {
        if session.capture != nil { stopCapture(session) }
        if session.status != .paused {
          session.status = .paused
          publishState(session)
        }
        continue
      }

      if let capture = session.capture {
        capture.setFramesPerSecond(fps)
      } else {
        startCapture(session, id: id, source: source, framesPerSecond: fps)
      }
    }
  }

  private func startCapture(
    _ session: Session,
    id: CanvasNodeID,
    source: WindowStreamSource,
    framesPerSecond: Int
  ) {
    let capture = WindowStreamCapture(windowID: source.id, framesPerSecond: framesPerSecond)
    session.capture = capture
    session.status = .connecting
    publishState(session)

    capture.onFrame = { [weak self] buffer in
      self?.receive(buffer, for: id)
    }
    capture.onFailure = { [weak self] message, isPermission in
      guard let self, let session = self.sessions[id], session.capture === capture else { return }
      self.stopCapture(session)
      if isPermission {
        self.isScreenRecordingDenied = true
        self.cachedSources = []
        session.status = .denied
      } else {
        // The window went away mid-stream far more often than anything else
        // goes wrong, so re-resolution is the useful next step.
        session.source = nil
        session.lastResolveAttempt = 0
        session.status = message.isEmpty ? .sourceMissing : .failed(message)
      }
      self.publishState(session)
    }
    capture.start()
    armFirstFrameWatchdog(session, id: id, capture: capture)
  }

  /// A stream that opens and never delivers is indistinguishable from one that
  /// is merely slow, until enough time has passed. This is the only thing that
  /// ends `connecting` when the window is real, the permission is granted, and
  /// macOS is simply not drawing it.
  private func armFirstFrameWatchdog(
    _ session: Session,
    id: CanvasNodeID,
    capture: WindowStreamCapture
  ) {
    session.firstFrameWatchdog?.cancel()
    session.firstFrameWatchdog = Task { [weak self] in
      try? await Task.sleep(for: .seconds(Self.firstFrameTimeout))
      guard !Task.isCancelled, let self else { return }
      guard let session = self.sessions[id], session.capture === capture else { return }
      guard session.stats.frameCount == 0, session.status == .connecting else { return }
      session.status = .noFrames
      self.publishState(session)
    }
  }

  private func stopCapture(_ session: Session) {
    session.firstFrameWatchdog?.cancel()
    session.firstFrameWatchdog = nil
    guard let capture = session.capture else { return }
    session.capture = nil
    capture.onFrame = nil
    capture.onFailure = nil
    capture.stop()
    // Freeze on the way out so a stopped tile still shows its window rather
    // than an empty plate. Up to `stillRefreshInterval` old, which nobody can
    // tell on a tile too small to read.
    if let image = session.lastImage {
      session.observer?.frameChanged(.still(image))
    }
    session.stats = Stats()
  }

  private func receive(_ buffer: CVPixelBuffer, for id: CanvasNodeID) {
    guard let session = sessions[id] else { return }
    session.firstFrameWatchdog?.cancel()
    session.firstFrameWatchdog = nil
    // Refresh the frozen still now and then, so stopping has something recent
    // to leave on screen without anybody holding a capture buffer hostage.
    let now = CACurrentMediaTime()
    if now - session.lastStillTime >= Self.stillRefreshInterval {
      session.lastStillTime = now
      if let image = Self.makeImage(from: buffer) {
        session.lastImage = image
      }
    }
    session.stats = Stats(
      framesPerSecond: session.capture?.measuredFramesPerSecond ?? 0,
      width: CVPixelBufferGetWidth(buffer),
      height: CVPixelBufferGetHeight(buffer),
      frameCount: session.stats.frameCount + 1
    )
    if session.status != .streaming {
      session.status = .streaming
    }
    if let surface = Self.surface(of: buffer) {
      session.observer?.frameChanged(.live(surface))
    }
    session.observer?.stateChanged(session.status, session.stats)
  }

  private func publishState(_ session: Session) {
    session.observer?.stateChanged(session.status, session.stats)
  }

  // MARK: - Frames

  private static func surface(of buffer: CVPixelBuffer) -> IOSurfaceRef? {
    CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue()
  }

  /// One conversion, on stop — never per frame. Live frames go to the layer as
  /// `IOSurface`s and are never copied.
  private static func makeImage(from buffer: CVPixelBuffer) -> CGImage? {
    let image = CIImage(cvPixelBuffer: buffer)
    return stillContext.createCGImage(image, from: image.extent)
  }
}

// MARK: - Capture

/// One window's `SCStream`, reduced to start / stop / change rate.
///
/// Kept separate from the store so the store stays about policy — who streams,
/// at what rate — and this stays about ScreenCaptureKit.
@MainActor
private final class WindowStreamCapture {
  var onFrame: ((CVPixelBuffer) -> Void)?
  /// `isPermission` distinguishes "Screen Recording is off" from "the window
  /// went away", which the tile words very differently.
  var onFailure: ((_ message: String, _ isPermission: Bool) -> Void)?

  /// How many frames ScreenCaptureKit may hold for us.
  ///
  /// Not the 3 this started with: the layer holds the surface it is displaying
  /// for as long as it displays it, so a shallow pool leaves the stream with
  /// nothing to write into and it stalls — silently, with no delegate error.
  static let queueDepth = 6

  private let windowID: CGWindowID
  private var framesPerSecond: Int
  private var stream: SCStream?
  private var output: CaptureOutput?
  /// Pixel size the stream was opened at, so a rate change can rebuild a
  /// complete configuration instead of guessing at the rest of it.
  private var captureSize = CGSize(width: 1280, height: 800)
  private var isStopped = false
  private let sampleQueue = DispatchQueue(
    label: "com.stareraadaspace.mosaic.window-stream",
    qos: .userInitiated
  )

  private var frameCount = 0
  private var rateWindowStart = CACurrentMediaTime()
  private(set) var measuredFramesPerSecond: Double = 0

  init(windowID: CGWindowID, framesPerSecond: Int) {
    self.windowID = windowID
    self.framesPerSecond = framesPerSecond
  }

  func start() {
    Task { [weak self] in
      guard let self else { return }
      do {
        let windows = try await WindowStreamSessionStore.shareableWindows()
        guard !self.isStopped else { return }
        guard let window = windows.first(where: { $0.windowID == self.windowID }) else {
          self.onFailure?("", false)
          return
        }
        try await self.startStream(for: window)
      } catch {
        guard !self.isStopped else { return }
        self.onFailure?(error.localizedDescription, Self.isPermissionError(error))
      }
    }
  }

  private func startStream(for window: SCWindow) async throws {
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let scale = CGFloat(filter.pointPixelScale)
    // Even dimensions: the video pipeline rejects odd ones for some formats,
    // and the demo hit exactly that.
    var width = max(2, Int(filter.contentRect.width * scale))
    var height = max(2, Int(filter.contentRect.height * scale))
    width -= width % 2
    height -= height % 2
    captureSize = CGSize(width: max(2, width), height: max(2, height))

    let output = CaptureOutput(capture: self)
    let stream = SCStream(filter: filter, configuration: makeConfiguration(), delegate: output)
    try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: sampleQueue)
    try await stream.startCapture()
    guard !isStopped else {
      try? await stream.stopCapture()
      return
    }
    self.output = output
    self.stream = stream
    frameCount = 0
    rateWindowStart = CACurrentMediaTime()
  }

  /// A complete, freshly built configuration.
  ///
  /// Deliberately built from scratch every time rather than kept around and
  /// mutated: `SCStream` holds the configuration it was given, and editing that
  /// same object underneath it and handing it back left the stream alive
  /// according to its delegate but delivering nothing.
  private func makeConfiguration() -> SCStreamConfiguration {
    let configuration = SCStreamConfiguration()
    configuration.width = Int(captureSize.width)
    configuration.height = Int(captureSize.height)
    configuration.minimumFrameInterval = CMTime(
      value: 1,
      timescale: CMTimeScale(max(1, framesPerSecond))
    )
    configuration.queueDepth = Self.queueDepth
    configuration.pixelFormat = kCVPixelFormatType_32BGRA
    configuration.showsCursor = false
    configuration.capturesAudio = false
    return configuration
  }

  /// Changes the capture rate without restarting the stream — a tier change is
  /// a common event and tearing the stream down for it would blink the tile.
  func setFramesPerSecond(_ fps: Int) {
    guard fps != framesPerSecond else { return }
    framesPerSecond = fps
    guard let stream else { return }
    let configuration = makeConfiguration()
    Task { [weak self] in
      guard let self, self.stream === stream, !self.isStopped else { return }
      // A refused rate change is not worth tearing the tile down over: the
      // stream keeps running at whatever rate it already had, which is a
      // wrong-cost bug, not a broken tile. `Stats.frameCount` is what catches
      // a stream that actually stopped.
      try? await stream.updateConfiguration(configuration)
    }
  }

  func stop() {
    isStopped = true
    let stream = self.stream
    self.stream = nil
    self.output = nil
    guard let stream else { return }
    Task { try? await stream.stopCapture() }
  }

  /// Arrives on the capture queue, so it only records the frame and hops.
  nonisolated fileprivate func handle(sampleBuffer: CMSampleBuffer) {
    guard CMSampleBufferIsValid(sampleBuffer),
      let attachments = CMSampleBufferGetSampleAttachmentsArray(
        sampleBuffer,
        createIfNecessary: false
      ) as? [[SCStreamFrameInfo: Any]],
      let rawStatus = attachments.first?[.status] as? Int,
      SCFrameStatus(rawValue: rawStatus) == .complete,
      let pixelBuffer = sampleBuffer.imageBuffer
    else { return }
    let box = PixelBufferBox(pixelBuffer)
    Task { @MainActor [weak self] in
      self?.deliver(box.buffer)
    }
  }

  nonisolated fileprivate func handle(streamError: any Error) {
    let message = streamError.localizedDescription
    let isPermission = Self.isPermissionError(streamError)
    Task { @MainActor [weak self] in
      guard let self, !self.isStopped else { return }
      self.onFailure?(message, isPermission)
    }
  }

  private func deliver(_ buffer: CVPixelBuffer) {
    guard !isStopped else { return }
    frameCount += 1
    let now = CACurrentMediaTime()
    let elapsed = now - rateWindowStart
    if elapsed >= 0.5 {
      measuredFramesPerSecond = Double(frameCount) / elapsed
      frameCount = 0
      rateWindowStart = now
    }
    onFrame?(buffer)
  }

  /// TCC refusals come back as `SCStreamError.userDeclined`, which the tile has
  /// to word as a permission problem rather than a broken window.
  nonisolated private static func isPermissionError(_ error: any Error) -> Bool {
    let nsError = error as NSError
    guard nsError.domain == SCStreamError.errorDomain else { return false }
    return nsError.code == SCStreamError.Code.userDeclined.rawValue
  }
}

/// Carries a pixel buffer across the hop from the capture queue to the main
/// actor. `CVPixelBuffer` is a CoreFoundation type with no `Sendable`
/// conformance; the buffer is only read on the far side.
private final class PixelBufferBox: @unchecked Sendable {
  let buffer: CVPixelBuffer
  init(_ buffer: CVPixelBuffer) { self.buffer = buffer }
}

private final class CaptureOutput: NSObject, SCStreamOutput, SCStreamDelegate {
  private weak var capture: WindowStreamCapture?

  init(capture: WindowStreamCapture) {
    self.capture = capture
  }

  func stream(
    _ stream: SCStream,
    didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
    of type: SCStreamOutputType
  ) {
    guard type == .screen else { return }
    capture?.handle(sampleBuffer: sampleBuffer)
  }

  func stream(_ stream: SCStream, didStopWithError error: any Error) {
    capture?.handle(streamError: error)
  }
}
