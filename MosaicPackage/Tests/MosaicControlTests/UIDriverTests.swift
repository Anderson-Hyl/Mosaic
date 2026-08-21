import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicControl

/// The point of the control surface: a script drives the UI, not the data.
/// These tests assert the driver goes through the same paths a hand does.
@MainActor
@Suite(.serialized)
struct UIDriverTests {
  private func makeHost(pin: Bool = true) -> (NSWindow, CanvasWorkspaceNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 100, y: 100, width: 900, height: 700),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    if pin {
      UIDriver.pinnedWindow = window
    }
    return (window, workspace)
  }

  private func tearDownHost(_ window: NSWindow) {
    if UIDriver.pinnedWindow === window {
      UIDriver.pinnedWindow = nil
    }
    window.orderOut(nil)
  }

  private func writePNG(named name: String) throws -> URL {
    let image = NSImage(size: NSSize(width: 600, height: 400))
    image.lockFocus()
    NSColor.systemTeal.setFill()
    NSRect(x: 0, y: 0, width: 600, height: 400).fill()
    image.unlockFocus()
    let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("\(name)-\(UUID().uuidString).png")
    try data.write(to: url)
    return url
  }

  @Test func theDriverFindsTheCanvasInTheRealWindow() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    #expect(try UIDriver.canvas() === workspace.canvasView)
  }

  /// Parallel suites leave several canvas hosts in `NSApp.windows`. Pinning
  /// isolates this suite so typing and clicks cannot land in another host —
  /// the merge-time flake.
  @Test func theDriverFollowsThePinnedHostWhenSeveralExist() throws {
    let (other, _) = makeHost(pin: false)
    let (pinned, workspace) = makeHost(pin: true)
    defer {
      tearDownHost(pinned)
      other.orderOut(nil)
    }
    #expect(UIDriver.pinnedWindow === pinned)
    #expect(try UIDriver.canvas() === workspace.canvasView)
    #expect(UIDriver.window === pinned)
  }

  /// Without a pin, a host is chosen only if it contains a canvas — so a
  /// context-menu panel that becomes key is never the drive target.
  @Test func theDriverIgnoresWindowsThatHaveNoCanvas() throws {
    UIDriver.pinnedWindow = nil
    let (window, workspace) = makeHost(pin: false)
    defer { tearDownHost(window) }
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { _, event in
        MosaicContextMenu.present(
          entries: [.item(MosaicContextMenuItem(id: "note", title: "Note"))],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: { _ in }
        )
      }
    )
    // Pin for the click so the menu opens on this host, then clear the pin
    // and require auto-selection to still find the canvas (not the menu panel).
    UIDriver.pinnedWindow = window
    try UIDriver.click(x: 400, y: 300, right: true)
    UIDriver.pinnedWindow = nil
    #expect(UIDriver.openMenuLevels == 1)
    #expect(try UIDriver.canvas() === workspace.canvasView)
    #expect(UIDriver.window === window)
  }

  /// A right-click has to travel the responder chain and open the real panel —
  /// the same path that was once silently broken by an exception.
  @Test func aRightClickOpensTheRealCreateMenu() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      tearDownHost(window)
    }
    var opened = false
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { _, event in
        opened = true
        MosaicContextMenu.present(
          entries: [.item(MosaicContextMenuItem(id: "note", title: "Note"))],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: { _ in }
        )
      }
    )

    try UIDriver.click(x: 400, y: 300, right: true)

    #expect(opened, "the right click never reached the canvas")
    #expect(UIDriver.openMenuLevels == 1, "no menu panel is on screen")
  }

  @Test func selectingAMenuRowFiresIt() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      tearDownHost(window)
    }
    var selected: String?
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { _, event in
        MosaicContextMenu.present(
          entries: [.item(MosaicContextMenuItem(id: "mosaic.agent.claude", title: "Claude"))],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: { selected = $0 }
        )
      }
    )

    try UIDriver.click(x: 400, y: 300, right: true)
    try UIDriver.menuSelect("mosaic.agent.claude")

    #expect(selected == "mosaic.agent.claude")
  }

  /// The drop runs the canvas's own dragging destination, so what a script
  /// drops lands exactly where a Finder drag would.
  @Test func droppingAFileRunsTheCanvasDropPath() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    let url = try writePNG(named: "card")
    defer { try? FileManager.default.removeItem(at: url) }

    var dropped: [DroppedFile] = []
    var landedAt: CanvasPoint?
    workspace.canvasView.apply(
      snapshot: CanvasSceneSnapshot(nodes: [], viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      filesDropped: { files, point in
        dropped = files
        landedAt = point
      }
    )

    try UIDriver.dropFiles([url.path], x: 500, y: 240)

    #expect(dropped.count == 1)
    #expect(dropped.first?.kind == .image)
    #expect(landedAt != nil, "the drop never reached the canvas")
  }

  @Test func typingGoesThroughTheResponderChain() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
    workspace.addSubview(text)
    window.makeFirstResponder(text)

    try UIDriver.type("Hello", charactersPerSecond: 0)

    #expect(text.string == "Hello")
  }

  @Test func typingInsertsIntoAMosaicTextField() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    let field = MosaicTextField(frame: .zero)
    field.placeholder = "Untitled"
    field.setAccessibilityLabel("Room name")
    field.translatesAutoresizingMaskIntoConstraints = false
    workspace.addSubview(field)
    NSLayoutConstraint.activate([
      field.leadingAnchor.constraint(equalTo: workspace.leadingAnchor, constant: 40),
      field.topAnchor.constraint(equalTo: workspace.topAnchor, constant: 80),
      field.widthAnchor.constraint(equalToConstant: 240),
    ])
    window.layoutIfNeeded()
    window.makeFirstResponder(workspace.canvasView)

    try UIDriver.type("Rain Check", charactersPerSecond: 0)

    #expect(field.text == "Rain Check")
  }

  @Test func typingFindsALiveNoteWhenTheCanvasHoldsFirstResponder() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    let note = CanvasNode(
      kind: .note,
      title: "Meeting",
      frame: CanvasRect(x: -160, y: -80, width: 320, height: 180),
      content: "A meeting at 3."
    )
    workspace.apply(
      snapshot: CanvasSceneSnapshot(nodes: [note], focusedNodeID: note.id),
      forceViewport: true
    )
    window.layoutIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    window.makeFirstResponder(workspace.canvasView)

    try UIDriver.type("\nprep", charactersPerSecond: 0)

    var found: NSTextView?
    func walk(_ view: NSView) {
      if let text = view as? NSTextView { found = text }
      view.subviews.forEach(walk)
    }
    walk(workspace)
    #expect(found?.string.contains("prep") == true, "type must reach the live note editor")
  }

  @Test func editTilePutsTheCaretInAnUnfocusedNote() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    let note = CanvasNode(
      kind: .note,
      title: "Meeting",
      frame: CanvasRect(x: -160, y: -80, width: 320, height: 180),
      content: "A meeting at 3."
    )
    workspace.apply(
      snapshot: CanvasSceneSnapshot(nodes: [note]),
      forceViewport: true
    )
    window.layoutIfNeeded()
    window.makeFirstResponder(workspace.canvasView)

    try UIDriver.editTile(id: note.id.rawValue.uuidString, title: nil)
    try UIDriver.type("\nprep: demo numbers", charactersPerSecond: 0)

    var found: NSTextView?
    func walk(_ view: NSView) {
      if let text = view as? NSTextView { found = text }
      view.subviews.forEach(walk)
    }
    walk(workspace)
    #expect(found?.string.contains("prep: demo numbers") == true)
  }

  @Test func unknownCommandsAreRefused() {
    let request = Data(#"{"command":"nope"}"#.utf8)
    let reply = ControlCommand.run(request)
    let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any]
    #expect(object?["ok"] as? Bool == false)
    let error = object?["error"] as? String ?? ""
    #expect(error.contains("unknown command"))
  }

  @Test func pingListsTheChromeCommandsTheTourNeeds() {
    let request = Data(#"{"command":"ping"}"#.utf8)
    let reply = ControlCommand.run(request)
    let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any]
    let commands = Set(object?["commands"] as? [String] ?? [])
    #expect(object?["ok"] as? Bool == true)
    for name in [
      "control.click", "sheet.info", "sheet.row", "sidebar.row",
      "tile.chrome", "tile.edit", "app.hide", "app.activate",
    ] {
      #expect(commands.contains(name), "ping omitted \(name)")
    }
  }

  @Test func controlClickIsAKnownCommand() {
    let request = Data(#"{"command":"control.click","arguments":{"id":"x"}}"#.utf8)
    let reply = ControlCommand.run(request)
    let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any]
    let error = object?["error"] as? String ?? ""
    #expect(!error.contains("unknown command"))
  }

  private func runCommand(_ json: String) -> [String: Any] {
    let reply = ControlCommand.run(Data(json.utf8))
    return (try? JSONSerialization.jsonObject(with: reply) as? [String: Any]) ?? [:]
  }

  /// The tour script reads this list to refuse a stale Debug install, so a
  /// binary that predates the chord surfaces must be distinguishable.
  @Test func pingListsTheChordDriverCommands() {
    let object = runCommand(#"{"command":"ping"}"#)
    let commands = Set(object["commands"] as? [String] ?? [])
    for name in ["overview.peek", "overview.toggle", "focus.bounce", "toast.dismiss"] {
      #expect(commands.contains(name), "ping omitted \(name)")
    }
  }

  @Test func overviewPeekRunsTheInstalledDriverWithTheHoldSeconds() {
    var held: Double?
    ControlCommand.chordDriver = ControlCommand.ChordDriver(
      overviewPeek: { seconds in
        held = seconds
        return true
      },
      overviewToggle: { true },
      focusBounce: { true },
      dismissUndoToast: { true }
    )
    defer { ControlCommand.chordDriver = nil }
    let object = runCommand(#"{"command":"overview.peek","arguments":{"seconds":1.5}}"#)
    #expect(object["ok"] as? Bool == true)
    #expect(held == 1.5)
  }

  /// A script typo must not park the main thread: the hold is clamped.
  @Test func overviewPeekClampsAnAbsurdHold() {
    var held: Double?
    ControlCommand.chordDriver = ControlCommand.ChordDriver(
      overviewPeek: { seconds in
        held = seconds
        return true
      },
      overviewToggle: { true },
      focusBounce: { true },
      dismissUndoToast: { true }
    )
    defer { ControlCommand.chordDriver = nil }
    let object = runCommand(#"{"command":"overview.peek","arguments":{"seconds":3600}}"#)
    #expect(object["ok"] as? Bool == true)
    #expect(held == 10)
  }

  @Test func overviewToggleReportsTheResultingState() {
    var open = true
    ControlCommand.chordDriver = ControlCommand.ChordDriver(
      overviewPeek: { _ in true },
      overviewToggle: {
        open.toggle()
        return open
      },
      focusBounce: { true },
      dismissUndoToast: { true }
    )
    defer { ControlCommand.chordDriver = nil }
    let first = runCommand(#"{"command":"overview.toggle"}"#)
    #expect(first["ok"] as? Bool == true)
    #expect(first["open"] as? Bool == false)
    let second = runCommand(#"{"command":"overview.toggle"}"#)
    #expect(second["open"] as? Bool == true)
  }

  /// The driver saying "cannot" is a fact the script must see — not a crash,
  /// and not a silent success.
  @Test func chordCommandsReportWhenTheGestureIsUnavailable() {
    ControlCommand.chordDriver = ControlCommand.ChordDriver(
      overviewPeek: { _ in false },
      overviewToggle: { nil },
      focusBounce: { false },
      dismissUndoToast: { true }
    )
    defer { ControlCommand.chordDriver = nil }
    for command in ["overview.peek", "overview.toggle", "focus.bounce"] {
      let object = runCommand(#"{"command":"\#(command)"}"#)
      #expect(object["ok"] as? Bool == false, "\(command) claimed ok")
      let error = object["error"] as? String ?? ""
      #expect(error.contains("unavailable"), "\(command) error was: \(error)")
    }
  }

  /// A binary without the driver installed refuses the command by name —
  /// distinct from an unknown command, so the script's error is actionable.
  @Test func chordCommandsRefuseWhenNoDriverIsInstalled() {
    ControlCommand.chordDriver = nil
    for command in ["overview.peek", "overview.toggle", "focus.bounce"] {
      let object = runCommand(#"{"command":"\#(command)"}"#)
      #expect(object["ok"] as? Bool == false)
      let error = object["error"] as? String ?? ""
      #expect(error.contains("not installed"), "\(command) error was: \(error)")
      #expect(!error.contains("unknown command"))
    }
  }

  @Test func pingListsTheWindowShotCommand() {
    let object = runCommand(#"{"command":"ping"}"#)
    let commands = Set(object["commands"] as? [String] ?? [])
    #expect(commands.contains("window.shot"))
  }

  @Test func windowShotWritesADecodablePNGOfTheHostWindow() throws {
    let (window, _) = makeHost()
    defer { tearDownHost(window) }
    let path = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("mosaic-shot-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: path) }
    let size = try UIDriver.captureWindow(to: path.path)
    #expect(size.width > 0 && size.height > 0)
    let image = try #require(NSImage(contentsOf: path))
    #expect(image.size.width > 0)
  }

  @Test func focusBounceRunsTheInstalledDriver() {
    var bounced = false
    ControlCommand.chordDriver = ControlCommand.ChordDriver(
      overviewPeek: { _ in true },
      overviewToggle: { true },
      focusBounce: {
        bounced = true
        return true
      },
      dismissUndoToast: { true }
    )
    defer { ControlCommand.chordDriver = nil }
    let object = runCommand(#"{"command":"focus.bounce"}"#)
    #expect(object["ok"] as? Bool == true)
    #expect(bounced)
  }

  /// A tour strikes its own scenery on camera, and the "Deleted …" card that
  /// offers to undo it stands for six seconds over the next beat — take 3 has
  /// it across the whole turn. The script takes it down itself.
  @Test func toastDismissRunsTheInstalledDriver() {
    var asked = false
    ControlCommand.chordDriver = ControlCommand.ChordDriver(
      overviewPeek: { _ in true },
      overviewToggle: { true },
      focusBounce: { true },
      dismissUndoToast: {
        asked = true
        return true
      }
    )
    defer { ControlCommand.chordDriver = nil }
    let object = runCommand(#"{"command":"toast.dismiss"}"#)
    #expect(object["ok"] as? Bool == true)
    #expect(object["dismissed"] as? Bool == true)
    #expect(asked)
  }

  /// No card showing is the state the caller wanted, not a failure — the
  /// script calls this after every deletion without checking first.
  @Test func toastDismissReportsWhenThereWasNoCard() {
    ControlCommand.chordDriver = ControlCommand.ChordDriver(
      overviewPeek: { _ in true },
      overviewToggle: { true },
      focusBounce: { true },
      dismissUndoToast: { false }
    )
    defer { ControlCommand.chordDriver = nil }
    let object = runCommand(#"{"command":"toast.dismiss"}"#)
    #expect(object["ok"] as? Bool == true)
    #expect(object["dismissed"] as? Bool == false)
  }

  @Test func clickingTheRoomPillFiresRoomSettings() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    workspace.roomName = "Rain Check"
    workspace.layoutSubtreeIfNeeded()
    var opened = false
    workspace.onRoomSettings = { opened = true }

    let leak = NSTextField(
      wrappingLabelWithString: "We'll choose one in Room Settings."
    )
    leak.frame = NSRect(x: 40, y: 80, width: 360, height: 40)
    workspace.addSubview(leak)
    window.layoutIfNeeded()

    try UIDriver.clickControl(matching: "room")

    #expect(opened, "the room pill never received the click")
  }

  @Test func clickingTheAttentionPillJumpsToTheOldestWaiting() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    workspace.applyAttention(count: 2, titles: ["Agent", "Build"])
    workspace.layoutSubtreeIfNeeded()
    var jumped = false
    workspace.onJumpNextWaiting = { jumped = true }

    try UIDriver.clickControl(matching: "waiting")

    #expect(jumped, "the attention pill never received the click")
  }

  @Test func clickingTheSoundtrackPillOpensThePicker() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    workspace.applySoundtrackTransport(soundtrack: nil, artwork: nil, isPlaying: false)
    workspace.layoutSubtreeIfNeeded()
    var opened = false
    workspace.onSoundtrackPicker = { opened = true }

    try UIDriver.clickControl(matching: "soundtrack")

    #expect(opened, "the soundtrack pill never received the click")
  }

  @Test func clickingSaveOnAnOpenSheetRunsTheConfirmAction() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    var saved = false
    let sheet = DummySheet { saved = true }
    workspace.addSubview(sheet.view)
    sheet.view.frame = workspace.bounds
    window.layoutIfNeeded()

    let info = try UIDriver.sheetInfo()
    #expect(info["open"] as? Bool == true)

    try UIDriver.clickControl(matching: "save")
    #expect(saved)
  }

  @Test func sheetInfoAndClickReadCoverPicks() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    var selected = ""
    let sheet = DummyCoverSheet { selected = $0 }
    workspace.addSubview(sheet.view)
    sheet.view.frame = workspace.bounds
    window.layoutIfNeeded()
    sheet.view.layoutSubtreeIfNeeded()

    let info = try UIDriver.sheetInfo()
    #expect(info["row_count"] as? Int == 2)
    let rows = info["rows"] as? [String] ?? []
    #expect(rows.contains(where: { $0.contains("Voyages") }))
    #expect(rows.contains(where: { $0.contains("In Rainbows") }))

    try UIDriver.clickSheetRow(matching: "Voyages", index: nil)
    #expect(selected.contains("Voyages"), "click must land on the caption, not miss the card")
  }

  @Test func sidebarRowPrefersTheExactRoomNameOverALeftover() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    let outline = MosaicOutlineView(frame: .zero)
    outline.items = [
      MosaicOutlineItem(
        id: "old",
        title: "Mosaic - Rain Check Tour · leftover",
        kind: .group
      ),
      MosaicOutlineItem(id: "new", title: "Mosaic - Rain Check Tour", kind: .group),
    ]
    var selected: String?
    outline.onSelect = { selected = $0 }
    outline.translatesAutoresizingMaskIntoConstraints = false
    workspace.addSubview(outline)
    NSLayoutConstraint.activate([
      outline.leadingAnchor.constraint(equalTo: workspace.leadingAnchor),
      outline.topAnchor.constraint(equalTo: workspace.topAnchor),
      outline.widthAnchor.constraint(equalToConstant: 240),
      outline.heightAnchor.constraint(equalToConstant: 360),
    ])
    window.layoutIfNeeded()

    try UIDriver.clickSidebarRow(matching: "Mosaic - Rain Check Tour", exact: true)

    #expect(selected == "new", "the leftover row stole the New Room click")
  }

  @Test func clickingTileChromeMaximizeHitsTheTitleBarButton() throws {
    let window = NSWindow(
      contentRect: NSRect(x: 100, y: 100, width: 900, height: 700),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    UIDriver.pinnedWindow = window
    defer {
      UIDriver.pinnedWindow = nil
      window.orderOut(nil)
    }

    let node = CanvasNode(
      kind: .note,
      title: "Focused tests",
      frame: CanvasRect(x: -180, y: -120, width: 360, height: 240)
    )
    var toggled: CanvasNodeID?
    canvas.callbacks = CanvasSceneCallbacks(
      maximizeToggleRequested: { toggled = $0 }
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [node.id],
        focusedNodeID: node.id
      ),
      forceViewport: true
    )
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()

    try UIDriver.clickTileChrome(
      id: "maximize",
      title: "Focused tests",
      workspace: nil
    )

    #expect(toggled == node.id, "the maximize button never received the click")
  }

  /// The weather plate is tile content, not chrome: the driver must reach the
  /// real segment and the real bolt, and each click must write the same
  /// content string a hand's click writes.
  @Test func clickingTheRainPlateTurnsTheStormHeavyThenThunder() throws {
    let window = NSWindow(
      contentRect: NSRect(x: 100, y: 100, width: 900, height: 700),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    UIDriver.pinnedWindow = window
    defer {
      UIDriver.pinnedWindow = nil
      window.orderOut(nil)
    }

    var node = CanvasNode(
      kind: .drops,
      title: "Rain",
      frame: CanvasRect(x: -300, y: -200, width: 600, height: 400)
    )
    var written: [String] = []
    canvas.callbacks = CanvasSceneCallbacks(
      nodeContentChanged: { _, content in written.append(content) }
    )
    func show(_ node: CanvasNode) {
      canvas.apply(
        snapshot: CanvasSceneSnapshot(
          nodes: [node],
          viewport: CanvasViewport(center: .zero, zoom: 1)
        ),
        forceViewport: true
      )
      window.layoutIfNeeded()
      canvas.layoutSubtreeIfNeeded()
    }
    show(node)

    // The bolt does not exist on a medium tile — that is the product rule the
    // script has to respect, so the driver reports it rather than guessing.
    #expect(throws: UIDriver.Failure.self) {
      try UIDriver.clickRainControl(id: "thunder", title: "Rain")
    }

    try UIDriver.clickRainControl(id: "heavy", title: "Rain")
    #expect(written == ["heavy"], "the Heavy segment never reached the store")

    // The store echo re-renders the tile; only then is the bolt on screen.
    node.content = "heavy"
    show(node)
    try UIDriver.clickRainControl(id: "thunder", title: "Rain")
    #expect(
      written.last?.contains("\"thunderstorm\":true") == true,
      "the bolt never wrote a thunderstorm configuration"
    )
  }

  /// Files and Git rows are tables inside tile content. The driver clicks the
  /// row like a hand and, like the sidebar, force-selects when a synthesized
  /// click misses — the selection delegate is what loads previews and diffs.
  @Test func clickingATileRowSelectsInsideTheTileTable() throws {
    let window = NSWindow(
      contentRect: NSRect(x: 100, y: 100, width: 900, height: 700),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    UIDriver.pinnedWindow = window
    defer {
      UIDriver.pinnedWindow = nil
      window.orderOut(nil)
    }

    let node = CanvasNode(
      kind: .files,
      title: "Files",
      frame: CanvasRect(x: -300, y: -200, width: 600, height: 400)
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()

    guard let content = canvas.nodeContentView(tileTitle: "Files") else {
      Issue.record("the files tile has no content view")
      return
    }
    let outline = try #require(firstOutline(in: content))
    // A Files tile in a test has no real directory session; drive the same
    // table through a deterministic stand-in data source instead.
    let rows = StaticRows(titles: ["README.md", "Scripts", "Sources"])
    outline.dataSource = rows
    outline.delegate = rows
    outline.reloadData()
    window.layoutIfNeeded()

    try UIDriver.clickTileRow(tileTitle: "Files", matching: "Scripts", index: nil)
    #expect(outline.selectedRow == 1, "the Scripts row never became selected")

    try UIDriver.clickTileRow(tileTitle: "Files", matching: nil, index: 2)
    #expect(outline.selectedRow == 2, "the indexed row never became selected")
  }

  private func firstOutline(in root: NSView) -> NSOutlineView? {
    if let outline = root as? NSOutlineView { return outline }
    for child in root.subviews {
      if let found = firstOutline(in: child) { return found }
    }
    return nil
  }

  @Test func clickingAddRoomByAliasFiresTheIconButton() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    var tapped = false
    let button = MosaicGlyphButton(
      systemImage: "plus",
      accessibilityLabel: "Add room",
      size: .large,
      toolTip: "New Room"
    )
    button.onActivate = { tapped = true }
    button.translatesAutoresizingMaskIntoConstraints = false
    workspace.addSubview(button)
    NSLayoutConstraint.activate([
      button.leadingAnchor.constraint(equalTo: workspace.leadingAnchor, constant: 20),
      button.topAnchor.constraint(equalTo: workspace.topAnchor, constant: 20),
    ])
    window.layoutIfNeeded()

    try UIDriver.clickControl(matching: "add-room")

    #expect(tapped, "the Add room button never received the click")
  }
}

/// Deterministic rows for a tile table in tests: plain string leaves.
@MainActor
private final class StaticRows: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
  let titles: [String]

  init(titles: [String]) {
    self.titles = titles
  }

  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    item == nil ? titles.count : 0
  }

  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    titles[index]
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    false
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    viewFor tableColumn: NSTableColumn?,
    item: Any
  ) -> NSView? {
    let cell = NSTableCellView()
    let label = NSTextField(labelWithString: item as? String ?? "")
    label.translatesAutoresizingMaskIntoConstraints = false
    cell.addSubview(label)
    cell.textField = label
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
      label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
    ])
    return cell
  }
}

@MainActor
private final class DummyCoverSheet: MosaicSheetViewController {
  private let onPick: (String) -> Void

  init(onPick: @escaping (String) -> Void) {
    self.onPick = onPick
    super.init(
      title: "Room",
      subtitle: "Soundtrack picks",
      systemImage: "square.grid.2x2",
      width: 400,
      theme: .standard
    )
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) {},
      confirm: .init(title: "Save", style: .primary) {}
    )
    let titles = ["Voyages  ·  Thrupence", "In Rainbows  ·  Radiohead"]
    for (index, title) in titles.enumerated() {
      let card = DummyCoverPick(title: title)
      card.onSelect = onPick
      card.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(card)
      NSLayoutConstraint.activate([
        card.leadingAnchor.constraint(
          equalTo: contentView.leadingAnchor,
          constant: CGFloat(index) * 130
        ),
        card.topAnchor.constraint(equalTo: contentView.topAnchor),
        card.widthAnchor.constraint(equalToConstant: 120),
        card.heightAnchor.constraint(equalToConstant: 160),
        card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      ])
    }
  }
}

@MainActor
private final class DummyCoverPick: NSView {
  var title: String
  var onSelect: ((String) -> Void)?

  init(title: String) {
    self.title = title
    super.init(frame: NSRect(x: 0, y: 0, width: 120, height: 160))
    setAccessibilityElement(true)
    setAccessibilityIdentifier(MosaicSheetViewController.pickAccessibilityIdentifier)
    setAccessibilityLabel(title)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {}

  override func mouseUp(with event: NSEvent) {
    onSelect?(title)
  }
}

@MainActor
private final class DummySheet: MosaicSheetViewController {
  private let onSave: () -> Void

  init(onSave: @escaping () -> Void) {
    self.onSave = onSave
    super.init(
      title: "Room",
      subtitle: "Test sheet",
      systemImage: "square.grid.2x2",
      width: 360,
      theme: .standard
    )
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) {},
      confirm: .init(title: "Save", style: .primary, handler: onSave)
    )
  }
}
