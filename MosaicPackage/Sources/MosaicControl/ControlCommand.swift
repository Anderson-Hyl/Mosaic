import AppKit
import Foundation
import MosaicCanvas
import MosaicCore

/// The scripted surface. Every command is an interaction, not a mutation:
/// `tile.create` opens the real menu and picks a row, `file.drop` runs the
/// canvas's own drop handlers, `type` puts characters through the responder
/// chain. What a script does is what a hand could have done.
@MainActor
public enum ControlCommand {
  /// Every command `run` accepts. `ping` returns this list so a script can
  /// refuse a stale Debug install before it tries a gesture the binary
  /// does not have.
  public static let names: [String] = [
    "ping",
    "app.hide",
    "app.activate",
    "canvas.info",
    "window.size",
    "window.shot",
    "window.record",
    "window.record.stop",
    "canvas.tiles",
    "tile.text",
    "tile.loopText",
    "hit.test",
    "loop.arm",
    "loop.advance",
    "loop.retry",
    "loop.issue",
    "loop.defer",
    "loop.repair",
    "loop.recheck",
    "loop.cancelRepair",
    "loop.dependencies",
    "loop.resetDependencies",
    "loop.demo",
    "loop.list",
    "loop.permission",
    "loop.sessions",
    "loop.context",
    "loop.command",
    "loop.operation",
    "loop.select",
    "wait.text",
    "camera.to",
    "camera.info",
    "overview.peek",
    "overview.toggle",
    "focus.bounce",
    "toast.dismiss",
    "workspace.shortcut",
    "inspector.show",
    "hover",
    "click",
    "control.click",
    "sheet.info",
    "sheet.row",
    "sidebar.row",
    "tile.chrome",
    "tile.rain",
    "tile.row",
    "tile.edit",
    "drag",
    "scroll",
    "menu.open",
    "menu.hover",
    "menu.select",
    "menu.back",
    "tile.create",
    "file.drop",
    "type",
    "key",
    "wait",
  ]

  /// The ⌥O / ⌥Tab chords live on an NSEvent local monitor, which
  /// `window.sendEvent` never reaches — a synthesized key dies before the
  /// monitor sees it. The app installs these handlers at startup so a script
  /// can drive the same gates the chords use; a nil driver means this binary
  /// cannot perform them, and the command says so instead of pretending.
  public struct ChordDriver {
    /// ⌥O hold-peek: enter the room overview, hold `seconds`, restore the
    /// origin viewport. Returns false when the overview is unavailable.
    public var overviewPeek: (_ seconds: Double) -> Bool
    /// ⌥O tap: lock the overview open, or restore out of it. Nil when the
    /// overview is unavailable; otherwise whether it is open afterwards.
    public var overviewToggle: () -> Bool?
    /// ⌥Tab tap: swap the top two of the focus MRU and glide to the result.
    /// Returns false when there are not two tiles to swap between.
    public var focusBounce: () -> Bool
    /// Take down the "Deleted …" undo card early. Not a chord — it rides this
    /// channel because it needs the same direct line to the root VC. A tour
    /// deletes its own scenery on camera, and the card that offers to undo it
    /// stands for six seconds over whatever the beat was about. Returns false
    /// when no card is showing.
    public var dismissUndoToast: () -> Bool
    /// ⌘⇧digit: select the workspace bound to that digit, the way the key
    /// does. False when no single workspace owns it or the canvas is busy.
    public var workspaceShortcut: (_ digit: Int) -> Bool
    /// Show or hide the native Inspector (⌥⌘I). Nil when it cannot be toggled;
    /// otherwise whether it is presented afterwards.
    public var setInspectorPresented: (_ presented: Bool) -> Bool?

    public init(
      overviewPeek: @escaping (_ seconds: Double) -> Bool,
      overviewToggle: @escaping () -> Bool?,
      focusBounce: @escaping () -> Bool,
      dismissUndoToast: @escaping () -> Bool,
      workspaceShortcut: @escaping (_ digit: Int) -> Bool = { _ in false },
      setInspectorPresented: @escaping (_ presented: Bool) -> Bool? = { _ in nil }
    ) {
      self.overviewPeek = overviewPeek
      self.overviewToggle = overviewToggle
      self.focusBounce = focusBounce
      self.dismissUndoToast = dismissUndoToast
      self.workspaceShortcut = workspaceShortcut
      self.setInspectorPresented = setInspectorPresented
    }
  }

  public static var chordDriver: ChordDriver?

  /// The Task loop's decisions are the canvas's own buttons: start the step,
  /// accept what it shows, redo it with a note. A script needs the same
  /// decisions without hunting for the tile they are drawn on.
  ///
  /// These are the *user's* actions. They are installed by the app on this
  /// debug-only socket and are deliberately absent from the MCP surface a
  /// model can call: a model may publish a plan, never approve its own work.
  public struct LoopDriver {
    public var setArmed: (_ tileID: UUID, _ enabled: Bool) throws -> Bool
    /// Returns the reason the decision did not apply, or nil when it did.
    public var advance: (_ taskID: UUID) -> String?
    /// The human "reading" a plan version, so the adopted one can be approved.
    public var select: (_ taskID: UUID, _ revision: Int) -> String?
    public var retry: (_ taskID: UUID, _ feedback: String) -> String?
    public var reportIssue: (_ taskID: UUID, _ stepID: UUID, _ text: String) -> String?
    public var deferIssue: (_ taskID: UUID, _ issueID: UUID) -> String?
    public var startRepair: (_ taskID: UUID, _ issueID: UUID) -> String?
    public var startRecheck: (_ taskID: UUID, _ stepID: UUID) -> String?
    public var cancelRepair: (_ taskID: UUID) -> String?
    public var setDependencies:
      (_ taskID: UUID, _ stepID: UUID, _ dependsOn: [UUID], _ rationale: String) -> String?
    public var resetDependencies: (_ taskID: UUID, _ stepID: UUID) -> String?
    public var setKey:
      (_ taskID: UUID, _ stepID: UUID, _ isKey: Bool, _ rationale: String) -> String?
    public var history: (_ taskID: UUID) -> [[String: Any]]
    public var seedDemo: (_ role: LoopTileBinding.Role) -> String?
    public var tasks: () -> [[String: Any]]
    public var sessions: () -> [[String: Any]]
    public var decisionError: () -> String
    public var rendered: (_ taskID: UUID) -> [String: Any]
    public var answerPermission: (_ tileID: UUID, _ allowed: Bool) -> Bool
    /// Read and act on the Task Loop service without depending on a tile's
    /// rendered state. Commands carry the context version the caller read.
    public var context: (_ taskID: UUID) -> [String: Any]
    public var submitCommand: (_ arguments: [String: Any]) -> [String: Any]
    public var operation: (_ operationID: UUID) -> [String: Any]

    public init(
      setArmed: @escaping (_ tileID: UUID, _ enabled: Bool) throws -> Bool,
      advance: @escaping (_ taskID: UUID) -> String?,
      select: @escaping (_ taskID: UUID, _ revision: Int) -> String?,
      retry: @escaping (_ taskID: UUID, _ feedback: String) -> String?,
      reportIssue: @escaping (_ taskID: UUID, _ stepID: UUID, _ text: String) -> String?,
      deferIssue: @escaping (_ taskID: UUID, _ issueID: UUID) -> String?,
      startRepair: @escaping (_ taskID: UUID, _ issueID: UUID) -> String?,
      startRecheck: @escaping (_ taskID: UUID, _ stepID: UUID) -> String?,
      cancelRepair: @escaping (_ taskID: UUID) -> String?,
      setDependencies: @escaping (
        _ taskID: UUID, _ stepID: UUID, _ dependsOn: [UUID], _ rationale: String
      ) -> String?,
      resetDependencies: @escaping (_ taskID: UUID, _ stepID: UUID) -> String?,
      setKey: @escaping (
        _ taskID: UUID, _ stepID: UUID, _ isKey: Bool, _ rationale: String
      ) -> String?,
      history: @escaping (_ taskID: UUID) -> [[String: Any]],
      seedDemo: @escaping (_ role: LoopTileBinding.Role) -> String?,
      tasks: @escaping () -> [[String: Any]],
      sessions: @escaping () -> [[String: Any]],
      decisionError: @escaping () -> String,
      rendered: @escaping (_ taskID: UUID) -> [String: Any],
      answerPermission: @escaping (_ tileID: UUID, _ allowed: Bool) -> Bool,
      context: @escaping (_ taskID: UUID) -> [String: Any] = { _ in
        ["ok": false, "error": "Task Loop context commands are unavailable in this build."]
      },
      submitCommand: @escaping (_ arguments: [String: Any]) -> [String: Any] = { _ in
        ["ok": false, "error": "Task Loop service commands are unavailable in this build."]
      },
      operation: @escaping (_ operationID: UUID) -> [String: Any] = { _ in
        ["ok": false, "error": "Task Loop operation queries are unavailable in this build."]
      }
    ) {
      self.setArmed = setArmed
      self.advance = advance
      self.select = select
      self.retry = retry
      self.reportIssue = reportIssue
      self.deferIssue = deferIssue
      self.startRepair = startRepair
      self.startRecheck = startRecheck
      self.cancelRepair = cancelRepair
      self.setDependencies = setDependencies
      self.resetDependencies = resetDependencies
      self.setKey = setKey
      self.history = history
      self.seedDemo = seedDemo
      self.tasks = tasks
      self.sessions = sessions
      self.decisionError = decisionError
      self.rendered = rendered
      self.answerPermission = answerPermission
      self.context = context
      self.submitCommand = submitCommand
      self.operation = operation
    }
  }

  public static var loopDriver: LoopDriver?

  public static func run(_ request: Data) -> Data {
    guard
      let object = try? JSONSerialization.jsonObject(with: request) as? [String: Any],
      let name = object["command"] as? String
    else {
      return reply(["ok": false, "error": "malformed request"])
    }
    let arguments = object["arguments"] as? [String: Any] ?? [:]
    do {
      return reply(try perform(name, arguments))
    } catch {
      return reply(["ok": false, "error": String(describing: error)])
    }
  }

  private static func perform(
    _ name: String,
    _ arguments: [String: Any]
  ) throws -> [String: Any] {
    func double(_ key: String, _ fallback: Double? = nil) throws -> Double {
      if let value = arguments[key] as? Double { return value }
      if let value = arguments[key] as? Int { return Double(value) }
      if let fallback { return fallback }
      throw Failure.missing(key)
    }
    func string(_ key: String, _ fallback: String? = nil) throws -> String {
      if let value = arguments[key] as? String { return value }
      if let fallback { return fallback }
      throw Failure.missing(key)
    }
    func uuid(_ key: String) throws -> UUID {
      guard let value = UUID(uuidString: try string(key)) else { throw Failure.badUUID(key) }
      return value
    }
    /// Where to act, in the canvas view. `worldX`/`worldY` say it in world
    /// coordinates instead: a composition is a layout of the canvas, and it
    /// should not have to be restated every time the camera moves.
    func point(_ xKey: String = "x", _ yKey: String = "y") throws -> (x: Double, y: Double) {
      let worldX = "world" + xKey.prefix(1).uppercased() + xKey.dropFirst()
      let worldY = "world" + yKey.prefix(1).uppercased() + yKey.dropFirst()
      guard arguments[worldX] != nil || arguments[worldY] != nil else {
        return (try double(xKey), try double(yKey))
      }
      let view = try UIDriver.canvas().viewPoint(
        forWorld: CanvasPoint(x: try double(worldX, 0), y: try double(worldY, 0))
      )
      return (view.x, view.y)
    }

    switch name {
    case "ping":
      return ["ok": true, "app": "Mosaic", "commands": Self.names]

    // Hide / unhide have to be commands, not Cmd-H: a synthesized key can
    // miss the menu, and App Nap after hide would leave the next gesture
    // sitting on the socket until the client times out.
    case "app.hide":
      NSApp.hide(nil)
      return ["ok": true]

    case "app.activate":
      NSApp.unhide(nil)
      NSApp.activate()
      if let window = UIDriver.window {
        window.makeKeyAndOrderFront(nil)
      } else {
        NSApp.windows.first { $0.isVisible || $0.isMiniaturized }?
          .makeKeyAndOrderFront(nil)
      }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
      return ["ok": true]

    case "canvas.info":
      let canvas = try UIDriver.canvas()
      return [
        "ok": true,
        "width": canvas.bounds.width,
        "height": canvas.bounds.height,
        "menuLevels": UIDriver.openMenuLevels,
      ]

    // A take is composed against a frame, so the frame has to be a known size
    // and the same one every time. Clamped to the screen it is on, and centred
    // there, so the same script gives the same picture on a different machine.
    case "window.size":
      guard let window = UIDriver.window else { throw UIDriver.Failure.noWindow }
      let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
      let width = min(try double("width", visible.width), visible.width)
      let height = min(try double("height", visible.height), visible.height)
      window.setFrame(
        NSRect(
          x: visible.midX - width / 2,
          y: visible.midY - height / 2,
          width: width,
          height: height
        ),
        display: true,
        animate: false
      )
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
      let sized = try UIDriver.canvas()
      return [
        "ok": true,
        "width": sized.bounds.width,
        "height": sized.bounds.height,
        "screenWidth": visible.width,
        "screenHeight": visible.height,
      ]

    // A still of the drive window's own pixels, for per-beat acceptance and
    // benchmark evidence. App-rendered only; no screen-recording permission.
    case "window.shot":
      let path = try string("path")
      let size = try UIDriver.captureWindow(to: path)
      return ["ok": true, "path": path, "width": size.width, "height": size.height]

    // The app films its own window (ScreenCaptureKit → H.264), so a take
    // needs no operator at the screen recorder and no trim afterwards.
    case "window.record":
      return try UIDriver.startRecording(to: try string("path"))

    case "window.record.stop":
      return try UIDriver.stopRecording()

    // What actually landed, in world coordinates — the only way a script can
    // check its own composition instead of trusting the numbers it sent.
    case "canvas.tiles":
      let snapshot = try UIDriver.canvas().currentSnapshot
      return [
        "ok": true,
        "tiles": snapshot.nodes.map { node in
          [
            "id": node.id.rawValue.uuidString,
            "kind": node.kind.rawValue,
            "title": node.title,
            "x": node.frame.midX,
            "y": node.frame.midY,
            "width": node.frame.width,
            "height": node.frame.height,
            "focused": node.id == snapshot.focusedNodeID,
          ] as [String: Any]
        },
      ]

    case "tile.text":
      guard let node = try UIDriver.tile(matching: arguments["title"] as? String) else {
        throw Failure.noTile
      }
      return [
        "ok": true,
        "title": node.title,
        "text": try UIDriver.terminalText(of: node) ?? "",
      ]

    // Waiting on what the shell printed rather than on a guessed sleep.
    //
    // Several needles can be waited on at once, and the reply says which one
    // arrived. Waiting for one thing at a time forces a choice between a short
    // timeout that misses a slow agent and a long one that stalls the take
    // whenever the thing never comes — "the trust prompt, or else the shell
    // prompt" has neither problem.
    //
    // A timeout is not an error: a take should carry on and show whatever the
    // tile actually did, so the caller reads `found`.
    case "wait.text":
      var needles = arguments["texts"] as? [String] ?? []
      if needles.isEmpty { needles = [try string("text")] }
      let deadline = Date(timeIntervalSinceNow: try double("seconds", 30))
      let title = arguments["title"] as? String
      while Date() < deadline {
        if let node = try UIDriver.tile(matching: title),
          let text = try UIDriver.terminalText(of: node),
          let matched = needles.first(where: {
            text.range(of: $0, options: .caseInsensitive) != nil
          })
        {
          return ["ok": true, "found": true, "matched": matched]
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
      }
      return ["ok": true, "found": false, "matched": ""]

    // The camera is how the canvas is looked at, never what it holds: a glide
    // between steps is the same move a pan-and-zoom gesture makes.
    case "camera.to":
      let canvas = try UIDriver.canvas()
      let current = canvas.cameraViewport
      let target = CanvasViewport(
        center: CanvasPoint(
          x: try double("x", current.center.x),
          y: try double("y", current.center.y)
        ),
        zoom: try double("zoom", current.zoom)
      )
      let seconds = try double("seconds", 0.9)
      canvas.moveCamera(to: target, duration: seconds)
      RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds + 0.1))
      return ["ok": true, "zoom": canvas.cameraViewport.zoom]

    case "camera.info":
      let viewport = try UIDriver.canvas().cameraViewport
      return [
        "ok": true,
        "x": viewport.center.x,
        "y": viewport.center.y,
        "zoom": viewport.zoom,
      ]

    // The chord surfaces go through the installed driver — same handler,
    // same gates as the physical chord. The hold happens inside the driver,
    // so the reply means "peeked and restored", not "asked to".
    case "overview.peek":
      guard let driver = Self.chordDriver else { throw Failure.noChordDriver }
      let seconds = min(10, max(0, try double("seconds", 2)))
      guard driver.overviewPeek(seconds) else {
        throw Failure.chordUnavailable("overview")
      }
      return ["ok": true, "seconds": seconds]

    case "overview.toggle":
      guard let driver = Self.chordDriver else { throw Failure.noChordDriver }
      guard let open = driver.overviewToggle() else {
        throw Failure.chordUnavailable("overview")
      }
      return ["ok": true, "open": open]

    case "toast.dismiss":
      guard let driver = Self.chordDriver else { throw Failure.noChordDriver }
      // No card showing is the state the caller wanted, not a failure.
      return ["ok": true, "dismissed": driver.dismissUndoToast()]

    case "focus.bounce":
      guard let driver = Self.chordDriver else { throw Failure.noChordDriver }
      guard driver.focusBounce() else {
        throw Failure.chordUnavailable("focus bounce")
      }
      return ["ok": true]

    case "workspace.shortcut":
      guard let driver = Self.chordDriver else { throw Failure.noChordDriver }
      let digit = Int(try double("digit"))
      guard driver.workspaceShortcut(digit) else {
        throw Failure.chordUnavailable("workspace shortcut \(digit)")
      }
      return ["ok": true, "digit": digit]

    case "inspector.show":
      guard let driver = Self.chordDriver else { throw Failure.noChordDriver }
      let presented = arguments["presented"] as? Bool ?? true
      guard let shown = driver.setInspectorPresented(presented) else {
        throw Failure.chordUnavailable("inspector")
      }
      return ["ok": true, "presented": shown]

    case "hover":
      let at = try point()
      let hub = try UIDriver.hover(x: at.x, y: at.y)
      var reply: [String: Any] = ["ok": true, "workspace": hub?.uuidString as Any]
      if hub == nil {
        reply["debug"] = try UIDriver.canvas().pointerHoverDiagnostics(at: CGPoint(x: at.x, y: at.y))
      }
      return reply

    case "click":
      let at = try point()
      try UIDriver.click(
        x: at.x,
        y: at.y,
        right: arguments["right"] as? Bool ?? false,
        modifiers: flags(arguments["modifiers"] as? String)
      )
      return ["ok": true]

    case "control.click":
      try UIDriver.scheduleClickControl(matching: try string("id"))
      return ["ok": true]

    case "sheet.info":
      return try UIDriver.sheetInfo()

    case "sheet.row":
      let index = arguments["index"] as? Int
      let match = arguments["match"] as? String
      try UIDriver.clickSheetRow(matching: match, index: index)
      return ["ok": true]

    case "sidebar.row":
      try UIDriver.scheduleClickSidebarRow(
        matching: try string("match"),
        exact: arguments["exact"] as? Bool ?? false
      )
      return ["ok": true]

    case "tile.chrome":
      try UIDriver.scheduleClickTileChrome(
        id: try string("id"),
        title: arguments["title"] as? String,
        workspace: arguments["workspace"] as? String
      )
      return ["ok": true]

    case "tile.rain":
      try UIDriver.scheduleClickRainControl(
        id: try string("id"),
        title: arguments["title"] as? String
      )
      return ["ok": true]

    case "tile.row":
      try UIDriver.clickTileRow(
        tileTitle: arguments["title"] as? String,
        matching: arguments["match"] as? String,
        index: arguments["index"] as? Int
      )
      return ["ok": true]

    case "tile.edit":
      try UIDriver.editTile(
        id: arguments["id"] as? String,
        title: arguments["title"] as? String
      )
      return ["ok": true]

    case "drag":
      try UIDriver.drag(
        from: try point("fromX", "fromY"),
        to: try point("toX", "toY"),
        steps: arguments["steps"] as? Int ?? 12,
        modifiers: flags(arguments["modifiers"] as? String)
      )
      return ["ok": true]

    case "scroll":
      let at = try point()
      try UIDriver.scroll(
        x: at.x,
        y: at.y,
        deltaY: try double("deltaY"),
        modifiers: flags(arguments["modifiers"] as? String)
      )
      return ["ok": true]

    case "menu.open":
      let at = try point()
      try UIDriver.click(x: at.x, y: at.y, right: true)
      return ["ok": true, "levels": UIDriver.openMenuLevels]

    case "menu.hover":
      try UIDriver.menuHover(try string("id"))
      return ["ok": true, "levels": UIDriver.openMenuLevels]

    case "menu.select":
      try UIDriver.menuSelect(try string("id"))
      return ["ok": true]

    case "menu.back":
      try UIDriver.menuBack()
      return ["ok": true, "levels": UIDriver.openMenuLevels]

    // Opens the create menu where the tile should go, then picks its row —
    // the same two gestures a person makes.
    case "tile.create":
      let at = try point()
      try UIDriver.click(x: at.x, y: at.y, right: true)
      RunLoop.current.run(until: Date(timeIntervalSinceNow: try double("dwell", 0.45)))
      if let agent = arguments["agent"] as? String {
        if arguments["viaSubmenu"] as? Bool ?? false {
          try UIDriver.menuHover("mosaic.agent")
          RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
        }
        try UIDriver.menuSelect("mosaic.agent.\(agent)")
      } else {
        try UIDriver.menuSelect(try string("kind"))
      }
      return ["ok": true]

    case "file.drop":
      var paths = arguments["paths"] as? [String] ?? []
      if paths.isEmpty { paths = [try string("path")] }
      let at = try point()
      try UIDriver.dropFiles(paths, x: at.x, y: at.y)
      return ["ok": true, "count": paths.count]

    case "type":
      try UIDriver.type(
        try string("text"),
        charactersPerSecond: try double("charactersPerSecond", 14)
      )
      return ["ok": true]

    case "key":
      try UIDriver.key(try string("name"), modifiers: flags(arguments["modifiers"] as? String))
      return ["ok": true]

    case "hit.test":
      let at = try point()
      return try UIDriver.hitReport(x: at.x, y: at.y)

    case "loop.arm":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let tile = try uuid("tile")
      let enabled = arguments["on"] as? Bool ?? true
      return ["ok": true, "armed": try driver.setArmed(tile, enabled)]

    case "loop.advance":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      guard let reason = driver.advance(try uuid("task")) else {
        return ["ok": true, "scheduled": true]
      }
      return ["ok": true, "scheduled": false, "error": reason]

    case "loop.select":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      guard let revision = arguments["revision"] as? Int else {
        throw Failure.missing("revision")
      }
      let reason = driver.select(try uuid("task"), revision)
      return ["ok": true, "applied": reason == nil, "error": reason ?? ""]

    case "loop.retry":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      guard let reason = driver.retry(try uuid("task"), try string("feedback")) else {
        return ["ok": true, "scheduled": true]
      }
      return ["ok": true, "scheduled": false, "error": reason]

    case "loop.issue":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let reason = driver.reportIssue(try uuid("task"), try uuid("step"), try string("text"))
      return ["ok": true, "applied": reason == nil, "error": reason ?? ""]

    case "loop.defer":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let reason = driver.deferIssue(try uuid("task"), try uuid("issue"))
      return ["ok": true, "applied": reason == nil, "error": reason ?? ""]

    case "loop.repair":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let reason = driver.startRepair(try uuid("task"), try uuid("issue"))
      return ["ok": true, "scheduled": reason == nil, "error": reason ?? ""]

    case "loop.recheck":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let reason = driver.startRecheck(try uuid("task"), try uuid("step"))
      return ["ok": true, "scheduled": reason == nil, "error": reason ?? ""]

    case "loop.cancelRepair":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let reason = driver.cancelRepair(try uuid("task"))
      return ["ok": true, "applied": reason == nil, "error": reason ?? ""]

    case "loop.dependencies":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let raw = arguments["depends_on"] as? [Any] ?? []
      let dependsOn = raw.compactMap { value in
        (value as? String).flatMap(UUID.init(uuidString:))
      }
      guard dependsOn.count == raw.count else { throw Failure.badUUID("depends_on") }
      let reason = driver.setDependencies(
        try uuid("task"), try uuid("step"), dependsOn, try string("rationale")
      )
      return ["ok": true, "applied": reason == nil, "error": reason ?? ""]

    case "loop.resetDependencies":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let reason = driver.resetDependencies(try uuid("task"), try uuid("step"))
      return ["ok": true, "applied": reason == nil, "error": reason ?? ""]

    case "loop.key":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let reason = driver.setKey(
        try uuid("task"), try uuid("step"), arguments["is_key"] as? Bool ?? true,
        try string("rationale", "")
      )
      return ["ok": true, "applied": reason == nil, "error": reason ?? ""]

    case "loop.history":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      return ["ok": true, "events": driver.history(try uuid("task"))]

    case "loop.demo":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let role: LoopTileBinding.Role = switch (arguments["role"] as? String ?? "doc").lowercased() {
      case "code": .code
      case "verification": .verification
      default: .doc
      }
      let reason = driver.seedDemo(role)
      return ["ok": true, "seeded": reason == nil, "role": role.rawValue, "error": reason ?? ""]

    case "loop.list":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      return ["ok": true, "tasks": driver.tasks()]

    case "loop.sessions":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      return ["ok": true, "sessions": driver.sessions(), "lastError": driver.decisionError()]

    case "loop.context":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      return driver.context(try uuid("task"))

    case "loop.command":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      _ = try string("action")
      return driver.submitCommand(arguments)

    case "loop.operation":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      return driver.operation(try uuid("operation"))

    case "loop.permission":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      let allowed = arguments["allow"] as? Bool ?? false
      return ["ok": true, "answered": driver.answerPermission(try uuid("tile"), allowed)]

    case "tile.loopText":
      guard let driver = Self.loopDriver else { throw Failure.noLoopDriver }
      return try driver.rendered(uuid("task"))

    case "wait":
      RunLoop.current.run(until: Date(timeIntervalSinceNow: try double("seconds", 0.5)))
      return ["ok": true]

    default:
      throw Failure.unknown(name)
    }
  }

  private static func flags(_ text: String?) -> NSEvent.ModifierFlags {
    guard let text else { return [] }
    var flags: NSEvent.ModifierFlags = []
    for part in text.split(separator: "+") {
      switch part.lowercased() {
      case "cmd", "command": flags.insert(.command)
      case "shift": flags.insert(.shift)
      case "opt", "option", "alt": flags.insert(.option)
      case "ctrl", "control": flags.insert(.control)
      default: break
      }
    }
    return flags
  }

  private static func reply(_ payload: [String: Any]) -> Data {
    (try? JSONSerialization.data(withJSONObject: payload))
      ?? Data(#"{"ok":false,"error":"unencodable reply"}"#.utf8)
  }

  enum Failure: Error, CustomStringConvertible {
    case missing(String)
    case unknown(String)
    case noTile
    case noChordDriver
    case chordUnavailable(String)
    case noLoopDriver
    case badUUID(String)

    var description: String {
      switch self {
      case let .missing(key): "missing argument: \(key)"
      case let .unknown(name): "unknown command: \(name)"
      case .noTile: "no tile matches"
      case .noChordDriver: "chord driver not installed in this build"
      case .noLoopDriver: "this build does not drive the Task loop"
      case let .badUUID(key): "\(key) is not a UUID"
      case let .chordUnavailable(name): "\(name) is unavailable right now"
      }
    }
  }
}
