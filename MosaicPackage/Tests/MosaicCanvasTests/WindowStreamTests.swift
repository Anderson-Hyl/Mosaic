import Foundation
import MosaicCore
import Testing

@testable import MosaicCanvas

/// The rules behind window-stream tiles: what a tile remembers about its
/// source, how the picker's list behaves, and how hard the canvas is allowed to
/// work at showing other apps' windows.
///
/// ScreenCaptureKit itself is not exercised here — the spike already proved it
/// (`Documentation/Mosaic · Window Stream Investigation.md`), and it needs a
/// signed app with Screen Recording granted. What is testable is the policy,
/// and that is where the decisions live.
@Suite
struct WindowStreamBindingTests {
  @Test
  func aBindingSurvivesTheTripThroughTileContent() throws {
    let binding = WindowStreamBinding(
      bundleIdentifier: "com.apple.dt.Xcode",
      applicationName: "Xcode",
      windowTitle: "Mosaic.xcodeproj"
    )
    let restored = try #require(WindowStreamBinding(content: binding.contentValue))
    #expect(restored == binding)
  }

  @Test
  func theEncodingIsStableSoAnUnchangedTileNeverLooksEdited() {
    let binding = WindowStreamBinding(
      bundleIdentifier: "com.apple.Safari",
      applicationName: "Safari",
      windowTitle: "Docs"
    )
    #expect(binding.contentValue == binding.contentValue)
    #expect(WindowStreamBinding(content: binding.contentValue)?.contentValue == binding.contentValue)
  }

  @Test(arguments: [
    "",
    "   ",
    "not json at all",
    #"{"applicationName":"Xcode","windowTitle":"x"}"#,
    #"{"bundleIdentifier":"","applicationName":"x","windowTitle":"y"}"#,
  ])
  func contentThatNamesNoAppIsNotABinding(content: String) {
    #expect(
      WindowStreamBinding(content: content) == nil,
      "an unbound tile must read as unbound, never as a half-filled binding"
    )
  }

  @Test
  func displayNameFallsBackToTheAppWhenTheWindowHasNoTitle() {
    let binding = WindowStreamBinding(
      bundleIdentifier: "com.apple.Terminal",
      applicationName: "Terminal",
      windowTitle: ""
    )
    #expect(binding.displayName == "Terminal")
  }
}

@Suite
struct WindowStreamCatalogTests {
  private let sources = [
    WindowStreamSource(
      id: 1,
      bundleIdentifier: "com.apple.dt.Xcode",
      applicationName: "Xcode",
      windowTitle: "Mosaic.xcodeproj",
      width: 1600,
      height: 1000
    ),
    WindowStreamSource(
      id: 2,
      bundleIdentifier: "com.apple.dt.Xcode",
      applicationName: "Xcode",
      windowTitle: "Simulator log",
      width: 800,
      height: 600
    ),
    WindowStreamSource(
      id: 3,
      bundleIdentifier: "com.apple.Safari",
      applicationName: "Safari",
      windowTitle: "Café menu",
      width: 1200,
      height: 800
    ),
  ]

  @Test
  func anEmptyQueryKeepsEverything() {
    #expect(WindowStreamCatalog.filter(sources, query: "   ").count == sources.count)
  }

  @Test
  func filteringMatchesTheAppOrTheTitle() {
    #expect(WindowStreamCatalog.filter(sources, query: "xcode").map(\.id) == [1, 2])
    #expect(WindowStreamCatalog.filter(sources, query: "simulator").map(\.id) == [2])
  }

  @Test
  func filteringIgnoresAccents() {
    #expect(
      WindowStreamCatalog.filter(sources, query: "cafe").map(\.id) == [3],
      "typing without the accent has to find the window that has one"
    )
  }

  @Test
  func groupingIsByAppAndAlphabetical() {
    let groups = WindowStreamCatalog.grouped(sources)
    #expect(groups.map(\.applicationName) == ["Safari", "Xcode"])
    #expect(
      groups.last?.windows.map(\.id) == [1, 2],
      "windows keep the order they were listed in, so the picker is stable"
    )
  }

  @Test
  func windowsWithoutABundleIdAreGroupedByName() {
    let helpers = [
      WindowStreamSource(id: 9, bundleIdentifier: "", applicationName: "Helper", windowTitle: "A"),
      WindowStreamSource(id: 10, bundleIdentifier: "", applicationName: "Other", windowTitle: "B"),
    ]
    let groups = WindowStreamCatalog.grouped(helpers)
    #expect(
      groups.count == 2,
      "two nameless owners must not collapse into one group"
    )
  }

  @Test
  func resolvingPrefersTheExactWindowItWasBoundTo() throws {
    let binding = WindowStreamBinding(
      bundleIdentifier: "com.apple.dt.Xcode",
      applicationName: "Xcode",
      windowTitle: "Simulator log"
    )
    let resolved = try #require(WindowStreamCatalog.resolve(binding, among: sources))
    #expect(resolved.id == 2)
  }

  @Test
  func aRenamedTitleStillResolvesWhenTheAppHasOnlyOneWindow() throws {
    let binding = WindowStreamBinding(
      bundleIdentifier: "com.apple.Safari",
      applicationName: "Safari",
      windowTitle: "Something else entirely"
    )
    let resolved = try #require(WindowStreamCatalog.resolve(binding, among: sources))
    #expect(resolved.id == 3)
  }

  @Test
  func anAmbiguousAppResolvesToNothingRatherThanToAGuess() {
    let binding = WindowStreamBinding(
      bundleIdentifier: "com.apple.dt.Xcode",
      applicationName: "Xcode",
      windowTitle: "A window that closed"
    )
    #expect(
      WindowStreamCatalog.resolve(binding, among: sources) == nil,
      "showing an arbitrary window of the right app would be worse than saying nothing"
    )
  }

  @Test
  func aClosedAppResolvesToNothing() {
    let binding = WindowStreamBinding(
      bundleIdentifier: "com.example.NotRunning",
      applicationName: "Nope",
      windowTitle: ""
    )
    #expect(WindowStreamCatalog.resolve(binding, among: sources) == nil)
  }
}

@Suite
struct WindowStreamPolicyTests {
  @Test
  func aTileTooSmallToReadStopsCapturingEntirely() {
    #expect(WindowStreamPolicy.framesPerSecond(for: .thumbnail) == nil)
  }

  @Test
  func aVisibleTileCapturesSlowlyAndAFocusedOneFully() throws {
    let preview = try #require(WindowStreamPolicy.framesPerSecond(for: .preview))
    let live = try #require(WindowStreamPolicy.framesPerSecond(for: .live))
    #expect(
      preview >= 12,
      "a tile you are watching rather than clicking has to read as live, not as a slideshow"
    )
    #expect(live > preview, "focus is what buys full frame rate")
  }

  @Test
  func everybodyStreamsWhileUnderTheCap() {
    let ids = (0..<3).map { _ in CanvasNodeID() }
    #expect(WindowStreamPolicy.admitted(wanted: ids, focused: nil, limit: 4) == Set(ids))
  }

  @Test
  func overTheCapTheNewestArrivalsWin() {
    let ids = (0..<5).map { _ in CanvasNodeID() }
    let admitted = WindowStreamPolicy.admitted(wanted: ids, focused: nil, limit: 2)
    #expect(admitted == Set(ids.suffix(2)))
  }

  @Test
  func theFocusedTileAlwaysKeepsItsSlot() {
    let ids = (0..<5).map { _ in CanvasNodeID() }
    let oldest = ids[0]
    let admitted = WindowStreamPolicy.admitted(wanted: ids, focused: oldest, limit: 2)
    #expect(admitted.contains(oldest), "the tile being used must never be the one paused")
    #expect(admitted.count == 2)
  }

  @Test
  func aFocusedTileThatIsNotAskingDoesNotTakeASlot() {
    let ids = (0..<5).map { _ in CanvasNodeID() }
    let stranger = CanvasNodeID()
    let admitted = WindowStreamPolicy.admitted(wanted: ids, focused: stranger, limit: 2)
    #expect(!admitted.contains(stranger))
    #expect(admitted.count == 2)
  }
}

/// Which of macOS's windows the picker is willing to offer.
@Suite
struct WindowPickabilityTests {
  private func pickable(
    title: String = "Some Window",
    app: String = "Some App",
    isOnScreen: Bool = true,
    layer: Int = 0,
    size: CGSize = CGSize(width: 800, height: 600)
  ) -> Bool {
    WindowStreamSessionStore.isPickable(
      title: title,
      applicationName: app,
      isOnScreen: isOnScreen,
      windowLayer: layer,
      size: size
    )
  }

  /// The one that sent us here: a fullscreen window sits on its own Space and
  /// reads as off-screen, which is exactly how it used to go missing.
  @Test
  func aFullscreenWindowOnAnotherSpaceIsStillOfferable() {
    #expect(pickable(title: "Xcode — Mosaic", isOnScreen: false))
  }

  @Test
  func theInvisibleScaffoldingAppsKeepAroundIsNot() {
    #expect(!pickable(title: "", app: "AutoFill (Safari)", isOnScreen: false))
    #expect(!pickable(title: "", app: "CoreServicesUIAgent", isOnScreen: false))
  }

  @Test
  func anUntitledWindowTheUserCanActuallySeeStillCounts() {
    #expect(
      pickable(title: "", isOnScreen: true),
      "it is on screen, so it is a real window whatever it calls itself"
    )
  }

  @Test
  func menuBarExtrasAndPopoversAreNotWindowsToWatch() {
    #expect(!pickable(layer: 25))
  }

  @Test
  func somethingTooSmallToWatchIsNotOffered() {
    #expect(!pickable(size: CGSize(width: 40, height: 400)))
    #expect(!pickable(size: CGSize(width: 400, height: 40)))
  }

  @Test
  func aWindowWithNeitherTitleNorAppNameIsNobody() {
    #expect(!pickable(title: "", app: "", isOnScreen: true))
  }
}

@MainActor
@Suite
struct WindowStreamTilePresentationTests {
  private let binding = WindowStreamBinding(
    bundleIdentifier: "com.apple.dt.Xcode",
    applicationName: "Xcode",
    windowTitle: "Mosaic.xcodeproj"
  )

  @Test
  func anUnboundTileOffersThePicker() throws {
    let placeholder = try #require(
      WindowStreamNodeView.placeholder(status: .unbound, binding: nil, hasFrame: false)
    )
    #expect(placeholder.actionTitle == "Pick a window")
    #expect(placeholder.action == .pickWindow)
  }

  @Test
  func aRefusedPermissionOffersThePermissionRatherThanARetry() throws {
    let placeholder = try #require(
      WindowStreamNodeView.placeholder(status: .denied, binding: binding, hasFrame: false)
    )
    #expect(
      placeholder.action == .allowScreenRecording,
      "retrying cannot fix a permission; the button has to lead to the grant"
    )
    #expect(placeholder.message.contains("Screen Recording"))
  }

  /// Every offer the tile makes has to be reachable — a button with a label and
  /// no action behind it, or an action with nothing to press, is a dead end.
  @Test(arguments: [
    WindowStreamSessionStore.Status.unbound,
    .denied,
    .sourceMissing,
    .failed("boom"),
    .connecting,
    .streaming,
  ])
  func everyOfferedButtonDoesSomething(status: WindowStreamSessionStore.Status) {
    guard
      let placeholder = WindowStreamNodeView.placeholder(
        status: status,
        binding: binding,
        hasFrame: false
      )
    else { return }
    #expect((placeholder.actionTitle == nil) == (placeholder.action == nil))
    if placeholder.actionTitle != nil {
      #expect(placeholder.actionSymbol != nil, "a bare label reads as a state, not a button")
    }
  }

  @Test
  func aMissingSourceNamesTheAppTheUserHasToOpen() throws {
    let placeholder = try #require(
      WindowStreamNodeView.placeholder(status: .sourceMissing, binding: binding, hasFrame: false)
    )
    #expect(placeholder.message.contains("Xcode"))
    #expect(placeholder.actionTitle == "Retry")
  }

  @Test
  func aTileWithAPictureSaysNothingOverIt() {
    #expect(
      WindowStreamNodeView.placeholder(status: .streaming, binding: binding, hasFrame: true) == nil
    )
    #expect(
      WindowStreamNodeView.placeholder(status: .frozen, binding: binding, hasFrame: true) == nil,
      "a stopped tile keeps its last frame; covering it with copy would be a regression"
    )
    #expect(
      WindowStreamNodeView.placeholder(status: .paused, binding: binding, hasFrame: true) == nil
    )
  }

  @Test
  func theStatusLineSaysWhyAStoppedTileIsStopped() {
    let paused = WindowStreamNodeView.statusLine(
      status: .paused,
      stats: .init(),
      binding: binding
    )
    #expect(paused.contains("too many"))

    let frozen = WindowStreamNodeView.statusLine(
      status: .frozen,
      stats: .init(),
      binding: binding
    )
    #expect(frozen.contains("paused"))
  }

  @Test
  func aStreamingTileReportsItsRateAndSize() {
    let line = WindowStreamNodeView.statusLine(
      status: .streaming,
      stats: .init(framesPerSecond: 29.6, width: 1600, height: 1000),
      binding: binding
    )
    #expect(line.contains("30 fps"))
    #expect(line.contains("1600×1000"))
    #expect(line.contains("Xcode"))
  }

  @Test
  func anUnboundTileHasNoStatusLineToShow() {
    #expect(
      WindowStreamNodeView.statusLine(status: .unbound, stats: .init(), binding: nil).isEmpty
    )
  }

  @Test
  func aTileWithNoBindingStreamsNothing() {
    let store = WindowStreamSessionStore()
    let id = CanvasNodeID()
    store.activate(id, binding: nil, tier: .live, isFocused: true)
    #expect(store.status(for: id) == .unbound)
    #expect(store.binding(for: id) == nil)
  }

  @Test
  func closingATileForgetsIt() {
    let store = WindowStreamSessionStore()
    let id = CanvasNodeID()
    store.activate(id, binding: nil, tier: .preview, isFocused: false)
    store.close(id)
    #expect(store.status(for: id) == .unbound)
  }

  /// Culling destroys a tile view and builds another for the same node. If the
  /// old one is released *after* its replacement registers, its teardown must
  /// not take the replacement's session with it.
  @Test
  func aReleasedViewCannotUnregisterTheOneThatReplacedIt() {
    let store = WindowStreamSessionStore()
    let id = CanvasNodeID()
    let old = NSObject()
    let replacement = NSObject()
    var replacementUpdates = 0

    store.observe(id, from: old, with: .init(frameChanged: { _ in }, stateChanged: { _, _ in }))
    store.observe(
      id,
      from: replacement,
      with: .init(frameChanged: { _ in }, stateChanged: { _, _ in replacementUpdates += 1 })
    )
    replacementUpdates = 0

    // The old view's deinit, arriving late.
    store.deactivate(id, from: old)
    store.observe(id, from: old, with: nil)

    store.unbind(id)
    #expect(
      replacementUpdates > 0,
      "the replacement is still the view drawing this tile and must keep hearing about it"
    )
  }

  @Test
  func theViewThatIsActuallyDrawingCanStillUnregister() {
    let store = WindowStreamSessionStore()
    let id = CanvasNodeID()
    let view = NSObject()
    var updates = 0

    store.observe(id, from: view, with: .init(frameChanged: { _ in }, stateChanged: { _, _ in updates += 1 }))
    store.observe(id, from: view, with: nil)
    updates = 0

    store.unbind(id)
    #expect(updates == 0, "a tile that let go must stop being told about its session")
  }
}
