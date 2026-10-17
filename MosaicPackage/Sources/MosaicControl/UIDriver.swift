import AVFoundation
import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Drives the app the way a person does: real events through the real window.
///
/// Nothing here reaches into the store. A scripted tour has to exercise the
/// same path a hand does — the menu opens on camera, the drop highlights its
/// region, the caret moves — or the recording would be showing something the
/// product does not actually do.
@MainActor
public enum UIDriver {
  public enum Failure: Error, CustomStringConvertible {
    case noWindow
    case noCanvas
    case noMenu
    case noFocusedText
    case noTile
    case noControl(String)
    case noSheet
    case noSheetRow(String)
    case unreadableFiles([String])
    case captureFailed(String)

    public var description: String {
      switch self {
      case .noWindow: "no main window"
      case .noCanvas: "no canvas view in the window"
      case .noMenu: "no context menu is open"
      case .noFocusedText: "nothing is focused that accepts typing"
      case .noTile: "no tile matches"
      case let .noControl(id): "no on-screen control matches \(id)"
      case .noSheet: "no sheet is open"
      case let .noSheetRow(query): "no sheet row matches \(query)"
      case let .unreadableFiles(paths): "not droppable: \(paths.joined(separator: ", "))"
      case let .captureFailed(reason): "window capture failed: \(reason)"
      }
    }
  }

  /// When non-nil, every driver call targets this window. Tests pin their host
  /// so parallel suites cannot steal events; the live app leaves it nil.
  public static var pinnedWindow: NSWindow?

  /// The window a script should drive.
  ///
  /// Must host a canvas — context-menu panels become key while open and must
  /// never steal clicks or typing. Selection order: pinned → key (if host) →
  /// main (if host) → frontmost host. A looser "visible + has subviews" filter
  /// used to pick another suite's window or a menu panel.
  public static var window: NSWindow? {
    if let pinned = pinnedWindow, pinned.isVisible,
      findCanvas(in: pinned.contentView) != nil
    {
      return pinned
    }
    let hosts = NSApp.windows.filter {
      $0.isVisible && findCanvas(in: $0.contentView) != nil
    }
    if let key = NSApp.keyWindow, hosts.contains(where: { $0 === key }) {
      return key
    }
    if let main = NSApp.mainWindow, hosts.contains(where: { $0 === main }) {
      return main
    }
    return hosts.first
  }

  public static func canvas() throws -> InfiniteCanvasNSView {
    guard let window else { throw Failure.noWindow }
    guard let canvas = findCanvas(in: window.contentView) else { throw Failure.noCanvas }
    return canvas
  }

  private static func findCanvas(in view: NSView?) -> InfiniteCanvasNSView? {
    guard let view else { return nil }
    if let canvas = view as? InfiniteCanvasNSView { return canvas }
    for subview in view.subviews {
      if let canvas = findCanvas(in: subview) { return canvas }
    }
    return nil
  }

  // MARK: - Reading the canvas

  public static func editTile(id: String?, title: String?) throws {
    let canvas = try canvas()
    guard let window = canvas.window else { throw Failure.noWindow }
    let snapshot = canvas.currentSnapshot
    let node: CanvasNode
    if let id {
      guard let uuid = UUID(uuidString: id),
        let found = snapshot.nodes.first(where: { $0.id.rawValue == uuid })
      else { throw Failure.noTile }
      node = found
    } else {
      guard let found = try tile(matching: title) else { throw Failure.noTile }
      node = found
    }
    if snapshot.focusedNodeID != nil, snapshot.focusedNodeID != node.id {
      canvas.endEditing()
    }
    canvas.beginEditing(node.id)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.08))
    guard let editor = firstEditableTextView(in: window.contentView) else {
      throw Failure.noFocusedText
    }
    window.makeFirstResponder(editor)
  }

  /// The tile a text query means: the one whose title contains `title`, latest
  /// first, or the focused tile when no query is given. Latest wins because a
  /// script asks about the tile it just made.
  public static func tile(matching title: String?) throws -> CanvasNode? {
    let snapshot = try canvas().currentSnapshot
    guard let title, !title.isEmpty else {
      return snapshot.nodes.first { $0.id == snapshot.focusedNodeID }
    }
    return snapshot.nodes.last {
      $0.title.range(of: title, options: .caseInsensitive) != nil
    }
  }

  public static func terminalText(of node: CanvasNode) throws -> String? {
    try canvas().terminalText(for: node.id)
  }

  // MARK: - Pointer

  /// Clicks a named chrome or sheet control by sending real mouse events at
  /// its centre. `id` is a short alias (`room`, `save`, `search`, `songs`)
  /// or a case-insensitive label (`Room Settings`, `Save`).
  public static func clickControl(matching id: String) throws {
    let (view, window) = try locateControl(matching: id)
    clickView(view, in: window)
  }

  /// Finds the control now, then clicks on the next main-queue turn so the
  /// control socket can reply before the click opens Room Settings and
  /// MusicKit work lands on the same run-loop turn as `acceptOne`.
  public static func scheduleClickControl(matching id: String) throws {
    let (view, window) = try locateControl(matching: id)
    DispatchQueue.main.async {
      clickView(view, in: window)
    }
  }

  private static func locateControl(matching id: String) throws -> (NSView, NSWindow) {
    guard let window else { throw Failure.noWindow }
    guard let view = findControl(matching: id, in: window.contentView) else {
      throw Failure.noControl(id)
    }
    return (view, window)
  }

  /// What the open sheet is showing, so a script can wait for rows to load
  /// instead of guessing. An empty `open` is a fact, not a failure.
  public static func sheetInfo() throws -> [String: Any] {
    guard let window else { throw Failure.noWindow }
    guard let sheet = findSheet(in: window.contentView) else {
      return ["ok": true, "open": false, "title": "", "status": "", "row_count": 0, "rows": []]
    }
    let picks = sheetPicks(in: sheet.view)
    return [
      "ok": true,
      "open": true,
      "title": sheetTitle(from: sheet),
      "status": sheetStatus(from: sheet),
      "row_count": picks.count,
      "rows": picks.map(\.title),
    ]
  }

  /// Clicks a soundtrack pick. Prefer the title, not the cover — a cover
  /// click is the hover-play target.
  public static func clickSheetRow(matching match: String?, index: Int?) throws {
    guard let window else { throw Failure.noWindow }
    guard let sheet = findSheet(in: window.contentView) else { throw Failure.noSheet }
    let picks = sheetPicks(in: sheet.view)
    let row: Int
    if let match, !match.isEmpty {
      let needle = match.lowercased()
      guard let found = picks.firstIndex(where: { $0.title.lowercased().contains(needle) }) else {
        throw Failure.noSheetRow(match)
      }
      row = found
    } else if let index {
      guard picks.indices.contains(index) else {
        throw Failure.noSheetRow("index \(index)")
      }
      row = index
    } else if !picks.isEmpty {
      row = 0
    } else {
      throw Failure.noSheetRow("any")
    }
    let pick = picks[row]
    pick.view.scrollToVisible(pick.view.bounds)
    let local = draftClickPoint(in: pick.view)
    let point = pick.view.convert(local, to: nil)
    send(.init(down: .leftMouseDown), at: point, in: window, [])
    send(.init(down: .leftMouseUp), at: point, in: window, [])
  }

  /// Clicks a sidebar outline row. Prefer an exact title so a leftover
  /// `Name · leftover` row cannot steal a click meant for `Name`.
  public static func clickSidebarRow(matching match: String, exact: Bool = false) throws {
    let (outline, row, window) = try locateSidebarRow(matching: match, exact: exact)
    let rect = outline.rect(ofRow: row)
    let point = outline.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
    send(.init(down: .leftMouseDown), at: point, in: window, [])
    send(.init(down: .leftMouseUp), at: point, in: window, [])
    // Synthesized clicks sometimes miss NSOutlineView selection. Force the
    // row if the pointer event did not change it.
    if outline.selectedRow != row {
      outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }
  }

  /// Locate now, click on the next main-queue turn so the socket can reply
  /// before a cross-room persist occupies the main thread.
  public static func scheduleClickSidebarRow(matching match: String, exact: Bool = false) throws {
    let (outline, row, window) = try locateSidebarRow(matching: match, exact: exact)
    DispatchQueue.main.async {
      let rect = outline.rect(ofRow: row)
      let point = outline.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
      send(.init(down: .leftMouseDown), at: point, in: window, [])
      send(.init(down: .leftMouseUp), at: point, in: window, [])
      if outline.selectedRow != row {
        outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
      }
    }
  }

  private static func locateSidebarRow(
    matching match: String,
    exact: Bool
  ) throws -> (NSOutlineView, Int, NSWindow) {
    guard let window else { throw Failure.noWindow }
    guard let outline = firstOutline(in: window.contentView) else {
      throw Failure.noControl("sidebar row")
    }
    let needle = normalizedTitle(match)
    var exactRow: Int?
    var partialRow: Int?
    var leftoverRow: Int?
    for row in 0..<outline.numberOfRows {
      let title = normalizedTitle(outlineRowTitle(in: outline, row: row))
      if title == needle {
        exactRow = exactRow ?? row
      } else if title.contains(needle), title.contains("leftover") {
        leftoverRow = leftoverRow ?? row
      } else if title.contains(needle) {
        partialRow = partialRow ?? row
      }
    }
    let row = exact ? exactRow : (exactRow ?? partialRow ?? leftoverRow)
    guard let row else { throw Failure.noControl(match) }
    return (outline, row, window)
  }

  private static func normalizedTitle(_ raw: String) -> String {
    raw.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  private static func outlineRowTitle(in outline: NSOutlineView, row: Int) -> String {
    let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true)
    if let text = (cell as? NSTableCellView)?.textField?.stringValue,
      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      return text
    }
    var found = ""
    func walk(_ view: NSView?) {
      guard let view, found.isEmpty else { return }
      if let label = view as? NSTextField {
        let text = label.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { found = text }
      }
      view.subviews.forEach(walk)
    }
    walk(cell)
    return found
  }

  /// Clicks a tile title-bar control or the fullscreen header's Exit / Restore.
  public static func clickTileChrome(
    id: String,
    title: String?,
    workspace: String?
  ) throws {
    let canvas = try canvas()
    guard canvas.window != nil else { throw Failure.noWindow }
    if workspace != nil, id.lowercased() == "maximize" || id.lowercased() == "workspace" {
      throw Failure.noControl("workspace maximize")
    }
    let labels = chromeLabels(for: id)
    guard let view = canvas.chromeButton(matching: labels, tileTitle: title) else {
      throw Failure.noControl(id)
    }
    canvas.clickChrome(view)
  }

  /// Finds the control now, then clicks on the next main-queue turn so the
  /// socket can reply before a maximize window is created on this turn.
  public static func scheduleClickTileChrome(
    id: String,
    title: String?,
    workspace: String?
  ) throws {
    let canvas = try canvas()
    guard canvas.window != nil else { throw Failure.noWindow }
    if workspace != nil, id.lowercased() == "maximize" || id.lowercased() == "workspace" {
      throw Failure.noControl("workspace maximize")
    }
    let labels = chromeLabels(for: id)
    guard let view = canvas.chromeButton(matching: labels, tileTitle: title) else {
      throw Failure.noControl(id)
    }
    DispatchQueue.main.async {
      canvas.clickChrome(view)
    }
  }

  private static func chromeLabels(for id: String) -> [String] {
    switch id.lowercased() {
    case "maximize": ["maximize"]
    case "restore": ["restore"]
    case "exit", "exit-fullscreen": ["exit full screen", "restore"]
    case "close": ["close"]
    default: [id.lowercased()]
    }
  }

  /// Clicks a rain tile's weather plate — an intensity segment or the storm
  /// toggle — through the same scaled-host delivery tile chrome uses.
  public static func clickRainControl(id: String, title: String?) throws {
    let canvas = try canvas()
    guard let view = canvas.rainPlateControl(matching: id, tileTitle: title) else {
      throw Failure.noControl("rain \(id)")
    }
    canvas.clickChrome(view)
  }

  /// Located now, clicked on the next main-queue turn so the socket can reply
  /// before the weather write occupies the main thread.
  public static func scheduleClickRainControl(id: String, title: String?) throws {
    let canvas = try canvas()
    guard let view = canvas.rainPlateControl(matching: id, tileTitle: title) else {
      throw Failure.noControl("rain \(id)")
    }
    DispatchQueue.main.async {
      canvas.clickChrome(view)
    }
  }

  /// Clicks a row of the first table or outline inside a tile's content — a
  /// Files entry, a Git commit. The pointer event goes through the window so
  /// scrolling and selection behave; like the sidebar, selection is forced
  /// afterwards if a synthesized click misses the row.
  public static func clickTileRow(
    tileTitle: String?,
    matching match: String?,
    index: Int?
  ) throws {
    let canvas = try canvas()
    guard let window = canvas.window else { throw Failure.noWindow }
    guard let content = canvas.nodeContentView(tileTitle: tileTitle) else {
      throw Failure.noControl("tile \(tileTitle ?? "focused")")
    }
    guard let table = firstRowTable(in: content) else {
      throw Failure.noSheetRow(match ?? "any")
    }
    let titles = (0..<table.numberOfRows).map { rowText(in: table, row: $0) }
    let row: Int
    if let match, !match.isEmpty {
      let needle = match.lowercased()
      guard let found = titles.firstIndex(where: { $0.lowercased().contains(needle) }) else {
        throw Failure.noSheetRow(match)
      }
      row = found
    } else if let index {
      guard (0..<table.numberOfRows).contains(index) else {
        throw Failure.noSheetRow("index \(index)")
      }
      row = index
    } else if table.numberOfRows > 0 {
      row = 0
    } else {
      throw Failure.noSheetRow("any")
    }
    table.scrollRowToVisible(row)
    let rect = table.rect(ofRow: row)
    let point = table.convert(NSPoint(x: rect.minX + 40, y: rect.midY), to: nil)
    send(.init(down: .leftMouseDown), at: point, in: window, [])
    send(.init(down: .leftMouseUp), at: point, in: window, [])
    if table.selectedRow != row {
      table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }
  }

  private static func firstRowTable(in root: NSView) -> NSTableView? {
    if let table = root as? NSTableView { return table }
    for child in root.subviews {
      if let found = firstRowTable(in: child) { return found }
    }
    return nil
  }

  private static func rowText(in table: NSTableView, row: Int) -> String {
    guard let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) else { return "" }
    if let text = (cell as? NSTableCellView)?.textField?.stringValue, !text.isEmpty {
      return text
    }
    var found: [String] = []
    func walk(_ view: NSView) {
      if let label = view as? NSTextField {
        let text = label.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { found.append(text) }
      }
      view.subviews.forEach(walk)
    }
    walk(cell)
    return found.joined(separator: " ")
  }

  public static func click(
    x: Double,
    y: Double,
    right: Bool = false,
    modifiers: NSEvent.ModifierFlags = []
  ) throws {
    let canvas = try canvas()
    guard let window = canvas.window else { throw Failure.noWindow }
    let point = windowPoint(x: x, y: y, in: canvas)
    send(.init(down: right ? .rightMouseDown : .leftMouseDown), at: point, in: window, modifiers)
    send(.init(down: right ? .rightMouseUp : .leftMouseUp), at: point, in: window, modifiers)
  }

  /// Move the pointer without pressing: hub handles and hover summaries.
  /// Returns the hovered workspace hub, if the pointer landed on one.
  @discardableResult
  public static func hover(x: Double, y: Double) throws -> UUID? {
    let canvas = try canvas()
    guard let window = canvas.window else { throw Failure.noWindow }
    send(.init(down: .mouseMoved), at: windowPoint(x: x, y: y, in: canvas), in: window, [])
    return canvas.synthesizePointerHover(at: CGPoint(x: x, y: y))
  }

  /// Press, move in steps, release — a real drag, so the canvas sees the
  /// intermediate positions and can highlight what the drop would land in.
  public static func drag(
    from: (x: Double, y: Double),
    to: (x: Double, y: Double),
    steps: Int = 12,
    modifiers: NSEvent.ModifierFlags = []
  ) throws {
    let canvas = try canvas()
    guard let window = canvas.window else { throw Failure.noWindow }
    let start = windowPoint(x: from.x, y: from.y, in: canvas)
    let end = windowPoint(x: to.x, y: to.y, in: canvas)

    send(.init(down: .leftMouseDown), at: start, in: window, modifiers)
    for step in 1...max(1, steps) {
      let progress = Double(step) / Double(max(1, steps))
      let point = NSPoint(
        x: start.x + (end.x - start.x) * progress,
        y: start.y + (end.y - start.y) * progress
      )
      send(.init(down: .leftMouseDragged), at: point, in: window, modifiers)
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.012))
    }
    send(.init(down: .leftMouseUp), at: end, in: window, modifiers)
  }

  public static func scroll(x: Double, y: Double, deltaY: Double, modifiers: NSEvent.ModifierFlags = []) throws {
    let canvas = try canvas()
    guard let window = canvas.window else { throw Failure.noWindow }
    let point = windowPoint(x: x, y: y, in: canvas)
    guard let event = CGEvent(
      scrollWheelEvent2Source: nil,
      units: .pixel,
      wheelCount: 1,
      wheel1: Int32(deltaY),
      wheel2: 0,
      wheel3: 0
    ) else { return }
    event.location = screenPoint(point, in: window)
    event.flags = CGEventFlags(rawValue: UInt64(modifiers.rawValue))
    guard let scroll = NSEvent(cgEvent: event) else { return }
    window.sendEvent(scroll)
  }

  // MARK: - Menu

  public static func menuHover(_ id: String) throws {
    guard MosaicContextMenu.openLevelCountForTesting > 0 else { throw Failure.noMenu }
    MosaicContextMenu.hoverForTesting(id)
  }

  public static func menuSelect(_ id: String) throws {
    guard MosaicContextMenu.openLevelCountForTesting > 0 else { throw Failure.noMenu }
    MosaicContextMenu.selectForTesting(id)
  }

  public static func menuBack() throws {
    guard MosaicContextMenu.openLevelCountForTesting > 0 else { throw Failure.noMenu }
    MosaicContextMenu.goBackForTesting()
  }

  public static var openMenuLevels: Int { MosaicContextMenu.openLevelCountForTesting }

  // MARK: - Typing

  /// Types into whatever holds the keyboard, one character at a time, at a
  /// human rate — the caret and the debounced save behave exactly as they do
  /// under a real keyboard.
  public static func type(_ text: String, charactersPerSecond: Double = 14) throws {
    guard let window else { throw Failure.noWindow }
    try focusTypingSurface(in: window)
    let responder = window.firstResponder
    guard responder is MosaicTextField || responder is NSTextView || responder is NSTextField else {
      throw Failure.noFocusedText
    }
    let interval = charactersPerSecond > 0 ? 1 / charactersPerSecond : 0
    for character in text {
      insertTypedCharacter(String(character), in: window)
      if interval > 0 {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: interval))
      }
    }
  }

  private static func focusTypingSurface(in window: NSWindow) throws {
    if let mosaic = window.firstResponder as? MosaicTextField {
      mosaic.focus()
      return
    }
    if window.firstResponder is NSTextView || window.firstResponder is NSTextField {
      return
    }
    if let editor = firstEditableTextView(in: window.contentView) {
      window.makeFirstResponder(editor)
      return
    }
    for id in ["name", "search", "directory"] {
      if let mosaic = findControl(matching: id, in: window.contentView) as? MosaicTextField {
        mosaic.focus()
        return
      }
    }
    throw Failure.noFocusedText
  }

  private static func firstEditableTextView(in view: NSView?) -> NSTextView? {
    guard let view else { return nil }
    if let text = view as? NSTextView, text.isEditable, !text.isHidden {
      return text
    }
    for child in view.subviews {
      if let found = firstEditableTextView(in: child) { return found }
    }
    return nil
  }

  private static func insertTypedCharacter(_ string: String, in window: NSWindow) {
    if let mosaic = window.firstResponder as? MosaicTextField {
      mosaic.insertCharacters(string)
      return
    }
    if let field = window.firstResponder as? NSTextField {
      if let event = keyEvent(for: string, in: window) {
        window.sendEvent(event)
      }
      if field.currentEditor() == nil {
        field.stringValue += string
      }
      return
    }
    if let text = window.firstResponder as? NSTextView {
      let before = text.string
      let selected = text.selectedRange()
      if let event = keyEvent(for: string, in: window) {
        window.sendEvent(event)
      }
      if text.string == before {
        text.insertText(string, replacementRange: selected)
      }
      return
    }
    if let mosaic = findControl(matching: "name", in: window.contentView) as? MosaicTextField
      ?? findControl(matching: "search", in: window.contentView) as? MosaicTextField
    {
      mosaic.insertCharacters(string)
    }
  }

  public static func key(_ name: String, modifiers: NSEvent.ModifierFlags = []) throws {
    guard let window else { throw Failure.noWindow }
    let characters: String
    let keyCode: UInt16
    switch name.lowercased() {
    case "escape", "esc":
      characters = "\u{1B}"
      keyCode = 53
    case "return", "enter":
      characters = "\r"
      keyCode = 36
    case "tab":
      characters = "\t"
      keyCode = 48
    case "delete", "backspace":
      characters = "\u{8}"
      keyCode = 51
    default:
      characters = name
      keyCode = 0
    }
    guard let event = keyEvent(
      for: characters,
      in: window,
      modifiers: modifiers,
      keyCode: keyCode
    ) else { return }
    window.sendEvent(event)
  }

  // MARK: - Capturing the window

  /// Writes the drive window's on-screen pixels to a PNG at `path`.
  ///
  /// Composited pixels via ScreenCaptureKit, so SwiftTerm terminals and
  /// Metal layers come out exactly as displayed — the first take's stills
  /// showed black panels and vertically mirrored glyphs because
  /// `cacheDisplay` re-renders terminal views outside their flipped drawing
  /// context. cacheDisplay stays as the fallback for windows the server is
  /// not compositing (offscreen test hosts) or when capture is not
  /// permitted; a flat still is the signal to grant Screen Recording to the
  /// Debug app on the recording machine.
  @discardableResult
  public static func captureWindow(to path: String) throws -> (width: Int, height: Int) {
    guard let window else { throw Failure.noWindow }
    if let composited = compositedImage(of: window) {
      let rep = NSBitmapImageRep(cgImage: composited)
      guard let data = rep.representation(using: .png, properties: [:]) else {
        throw Failure.captureFailed("could not encode the capture as PNG")
      }
      try writeCapture(data, to: path)
      return (composited.width, composited.height)
    }
    guard let view = window.contentView else {
      throw Failure.captureFailed("the window has no content view")
    }
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
      throw Failure.captureFailed("could not allocate a bitmap for the window")
    }
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else {
      throw Failure.captureFailed("could not encode the capture as PNG")
    }
    try writeCapture(data, to: path)
    return (rep.pixelsWide, rep.pixelsHigh)
  }

  /// One frame of our own window from the window server. Runs the async
  /// ScreenCaptureKit calls off the main actor and spins the run loop the
  /// way the other driver waits do; nil (enumeration refused, window not
  /// composited, timeout) sends the caller to the cacheDisplay fallback.
  private static func compositedImage(of window: NSWindow) -> CGImage? {
    final class Box: @unchecked Sendable {
      var image: CGImage?
      var done = false
    }
    let box = Box()
    let windowID = CGWindowID(window.windowNumber)
    Task.detached {
      defer { box.done = true }
      guard
        let content = try? await SCShareableContent.excludingDesktopWindows(
          false,
          onScreenWindowsOnly: true
        ),
        let target = content.windows.first(where: { $0.windowID == windowID })
      else { return }
      let filter = SCContentFilter(desktopIndependentWindow: target)
      let configuration = SCStreamConfiguration()
      let scale = CGFloat(filter.pointPixelScale)
      configuration.width = Int(filter.contentRect.width * scale)
      configuration.height = Int(filter.contentRect.height * scale)
      configuration.showsCursor = false
      box.image = try? await SCScreenshotManager.captureImage(
        contentFilter: filter,
        configuration: configuration
      )
    }
    let deadline = Date(timeIntervalSinceNow: 3.0)
    while !box.done, Date() < deadline {
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
    }
    return box.image
  }

  // MARK: - Recording the window

  /// A take filmed by the app itself: ScreenCaptureKit frames of the drive
  /// window written straight to an H.264 movie, so nobody has to reach for
  /// the screen recorder and `tour-cut` has nothing to trim. Frames arrive
  /// only when the window changes; the stop re-appends the last frame at
  /// the stop time so a still ending keeps its length.
  private final class WindowRecorder: NSObject, SCStreamOutput, @unchecked Sendable {
    let path: String
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    var stream: SCStream?
    private let queue = DispatchQueue(label: "mosaic.tour.recorder")
    private var sessionStarted = false
    private var lastBuffer: CMSampleBuffer?
    private(set) var frames = 0

    init(path: String, width: Int, height: Int) throws {
      self.path = path
      let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
      try? FileManager.default.removeItem(at: url)
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
      input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: 16_000_000,
          AVVideoExpectedSourceFrameRateKey: 60,
          AVVideoMaxKeyFrameIntervalKey: 60,
        ],
      ])
      input.expectsMediaDataInRealTime = true
      guard writer.canAdd(input) else { throw Failure.captureFailed("cannot add a video track") }
      writer.add(input)
      super.init()
    }

    func attach(_ stream: SCStream) throws {
      self.stream = stream
      try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
      guard type == .screen, sampleBuffer.isValid,
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
        let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue
      else { return }
      append(sampleBuffer)
    }

    private func append(_ sampleBuffer: CMSampleBuffer) {
      let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
      if !sessionStarted {
        guard writer.startWriting() else { return }
        writer.startSession(atSourceTime: time)
        sessionStarted = true
      }
      guard writer.status == .writing, input.isReadyForMoreMediaData else { return }
      if input.append(sampleBuffer) {
        frames += 1
        lastBuffer = sampleBuffer
      }
    }

    /// Finish the movie; the reply carries how many frames the take drew.
    func finish() -> Int {
      let done = DispatchSemaphore(value: 0)
      queue.async {
        if let last = self.lastBuffer, self.sessionStarted {
          var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid)
          var copy: CMSampleBuffer?
          if CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: last, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleBufferOut: &copy) == noErr, let copy {
            self.append(copy)
          }
        }
        if self.sessionStarted {
          self.input.markAsFinished()
          self.writer.finishWriting { done.signal() }
        } else {
          self.writer.cancelWriting()
          done.signal()
        }
      }
      _ = done.wait(timeout: .now() + 10)
      return frames
    }
  }

  private static var recorder: WindowRecorder?

  public static func startRecording(to path: String) throws -> [String: Any] {
    guard recorder == nil else { throw Failure.captureFailed("a recording is already running") }
    guard let window else { throw Failure.noWindow }
    final class Box: @unchecked Sendable {
      var recorder: WindowRecorder?
      var error: String?
      var done = false
    }
    let box = Box()
    let windowID = CGWindowID(window.windowNumber)
    Task.detached {
      defer { box.done = true }
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let target = content.windows.first(where: { $0.windowID == windowID }) else {
          box.error = "the window is not on screen for ScreenCaptureKit"
          return
        }
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let scale = CGFloat(filter.pointPixelScale)
        let width = Int(filter.contentRect.width * scale) / 2 * 2
        let height = Int(filter.contentRect.height * scale) / 2 * 2
        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.queueDepth = 6
        let recorder = try WindowRecorder(path: path, width: width, height: height)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        try recorder.attach(stream)
        try await stream.startCapture()
        box.recorder = recorder
      } catch {
        box.error = String(describing: error)
      }
    }
    let deadline = Date(timeIntervalSinceNow: 8.0)
    while !box.done, Date() < deadline {
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
    }
    guard let started = box.recorder else {
      throw Failure.captureFailed(box.error ?? "ScreenCaptureKit did not start in time")
    }
    recorder = started
    return ["ok": true, "path": path, "width": started.input.outputSettings?[AVVideoWidthKey] as Any,
      "height": started.input.outputSettings?[AVVideoHeightKey] as Any,
      "startedAt": Date().timeIntervalSince1970]
  }

  public static func stopRecording() throws -> [String: Any] {
    guard let running = recorder else { throw Failure.captureFailed("no recording is running") }
    recorder = nil
    final class Box: @unchecked Sendable { var done = false }
    let box = Box()
    if let stream = running.stream {
      Task.detached {
        defer { box.done = true }
        try? await stream.stopCapture()
      }
      let deadline = Date(timeIntervalSinceNow: 5.0)
      while !box.done, Date() < deadline {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
      }
    }
    let frames = running.finish()
    return ["ok": true, "path": running.path, "frames": frames, "stoppedAt": Date().timeIntervalSince1970]
  }

  private static func writeCapture(_ data: Data, to path: String) throws {
    let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try data.write(to: url)
    } catch {
      throw Failure.captureFailed(String(describing: error))
    }
  }

  // MARK: - Dropping files

  /// Runs the canvas's real dragging destination: entered → updated → perform,
  /// so the region highlight and the drop placement are the shipping ones.
  public static func dropFiles(_ paths: [String], x: Double, y: Double) throws {
    let canvas = try canvas()
    let urls = paths.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    let missing = urls.filter { !FileManager.default.fileExists(atPath: $0.path) }.map(\.path)
    guard missing.isEmpty else { throw Failure.unreadableFiles(missing) }

    let pasteboard = NSPasteboard(name: NSPasteboard.Name("mosaic.control.\(UUID().uuidString)"))
    pasteboard.clearContents()
    pasteboard.writeObjects(urls as [NSURL])
    guard CanvasFileDrop.canRead(pasteboard) else { throw Failure.unreadableFiles(paths) }

    let info = DraggingInfo(pasteboard: pasteboard, location: windowPoint(x: x, y: y, in: canvas))
    _ = canvas.draggingEntered(info)
    _ = canvas.draggingUpdated(info)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
    _ = canvas.performDragOperation(info)
  }

  // MARK: - Finding chrome and sheet controls

  private static let controlAliases: [String: [String]] = [
    "room": ["room settings"],
    "soundtrack": ["soundtrack", "choose a soundtrack"],
    "waiting": ["waiting"],
    "save": ["save"],
    "done": ["done"],
    "cancel": ["cancel"],
    "search": ["search apple music", "search"],
    "songs": ["songs"],
    "albums": ["albums"],
    "mix": ["mix"],
    "add-room": ["add room", "new room"],
    "sidebar": ["toggle sidebar", "show or hide the sidebar"],
    "create": ["create"],
    "name": ["room name", "untitled"],
    "directory": ["room directory"],
    "canvas": ["canvas controls"],
    "dots": ["dots"],
    "collapse-canvas": ["collapse canvas controls"],
  ]

  private static func clickView(_ view: NSView, in window: NSWindow) {
    if let field = view as? MosaicTextField {
      field.focus()
    }
    // An AppKit button tracks the mouse in a nested loop until a real
    // mouse-up arrives through the event queue; a synthesized pair never
    // gets there. Press it the way a key equivalent would.
    if let button = view as? NSButton, !(view is MosaicButton), !(view is MosaicGlyphButton) {
      button.performClick(nil)
      return
    }
    let local = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
    let point = view.convert(local, to: nil)
    send(.init(down: .leftMouseDown), at: point, in: window, [])
    send(.init(down: .leftMouseUp), at: point, in: window, [])
  }

  private static func findControl(matching raw: String, in root: NSView?) -> NSView? {
    guard let root else { return nil }
    let query = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let needles = controlAliases[query] ?? [query]
    var matches: [(score: Int, view: NSView)] = []
    visit(root) { view in
      guard view.window != nil, !view.isHiddenOrHasHiddenAncestor else { return }
      let labels = controlLabels(of: view)
      guard labels.contains(where: { label in
        needles.contains(where: { label.contains($0) })
      }) else { return }
      matches.append((controlScore(view), preferredClickTarget(view)))
    }
    return matches.max(by: { $0.score < $1.score })?.view
  }

  private static func preferredClickTarget(_ view: NSView) -> NSView {
    var current: NSView? = view
    while let seen = current {
      if seen is MosaicButton { return seen }
      if seen is MosaicGlyphButton { return seen }
      if seen.accessibilityRole() == .button { return seen }
      if seen is MosaicTextField { return seen }
      current = seen.superview
    }
    return view
  }

  private static func controlScore(_ view: NSView) -> Int {
    var score = 0
    if view is MosaicButton { score += 8 }
    if view is MosaicGlyphButton { score += 8 }
    if view is MosaicTextField { score += 6 }
    if view.accessibilityRole() == .button { score += 5 }
    if view.isAccessibilityElement() { score += 2 }
    return score
  }

  private static func controlLabels(of view: NSView) -> [String] {
    var labels: [String] = []
    if let label = view.accessibilityLabel()?.lowercased(), !label.isEmpty {
      labels.append(label)
    }
    if let button = view as? MosaicButton {
      let title = button.title.lowercased()
      if !title.isEmpty { labels.append(title) }
    }
    if let field = view as? MosaicTextField {
      let placeholder = field.placeholder.lowercased()
      if !placeholder.isEmpty { labels.append(placeholder) }
    }
    if let text = view as? NSTextField {
      if let placeholder = text.placeholderString?.lowercased(), !placeholder.isEmpty {
        labels.append(placeholder)
      }
      // Static labels (tile body copy, section titles) are not click targets.
      if text.isEditable {
        let value = text.stringValue.lowercased()
        if !value.isEmpty { labels.append(value) }
      }
    }
    return labels
  }

  private static func visit(_ view: NSView, _ body: (NSView) -> Void) {
    body(view)
    // Tile contents (Rain Metal, NSTextView, web) are not chrome. Walking
    // them matches narration that happens to say "Room Settings" and can
    // stall the control socket on accessibility queries.
    if view is InfiniteCanvasNSView { return }
    for child in view.subviews {
      visit(child, body)
    }
  }

  private static func findSheet(in root: NSView?) -> MosaicSheetViewController? {
    guard let root else { return nil }
    var found: MosaicSheetViewController?
    visit(root) { view in
      if found == nil, let sheet = view.nextResponder as? MosaicSheetViewController {
        found = sheet
      }
    }
    return found
  }

  private static func firstTable(in root: NSView?) -> NSTableView? {
    guard let root else { return nil }
    var found: NSTableView?
    visit(root) { view in
      if found == nil, let table = view as? NSTableView, !(table is NSOutlineView) {
        found = table
      }
    }
    return found
  }

  private struct SheetPick {
    var title: String
    var view: NSView
  }

  private static func sheetPicks(in root: NSView) -> [SheetPick] {
    var labeled: [SheetPick] = []
    visit(root) { view in
      guard view.accessibilityIdentifier() == MosaicSheetViewController.pickAccessibilityIdentifier
      else { return }
      guard !view.isHidden else { return }
      let title = (view.accessibilityLabel() ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      labeled.append(SheetPick(title: title, view: view))
    }
    if !labeled.isEmpty {
      return labeled.sorted { readingOrder($0.view, precedes: $1.view) }
    }
    guard let table = firstTable(in: root) else { return [] }
    return (0..<table.numberOfRows).map { row in
      let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true)
      let title = (cell as? NSTableCellView)?.textField?.stringValue ?? ""
      return SheetPick(title: title, view: cell ?? table)
    }
  }

  private static func readingOrder(_ a: NSView, precedes b: NSView) -> Bool {
    let fa = a.convert(a.bounds, to: nil)
    let fb = b.convert(b.bounds, to: nil)
    if abs(fa.midY - fb.midY) > 12 {
      return fa.midY > fb.midY
    }
    return fa.minX < fb.minX
  }

  private static func draftClickPoint(in view: NSView) -> NSPoint {
    let bounds = view.bounds
    if bounds.width > bounds.height * 1.3 {
      return NSPoint(x: min(bounds.maxX - 24, bounds.minX + 72), y: bounds.midY)
    }
    return NSPoint(x: bounds.midX, y: bounds.minY + 10)
  }

  private static func firstOutline(in root: NSView?) -> NSOutlineView? {
    guard let root else { return nil }
    var found: NSOutlineView?
    visit(root) { view in
      if found == nil, let outline = view as? NSOutlineView {
        found = outline
      }
    }
    return found
  }

  private static func sheetTitle(from sheet: MosaicSheetViewController) -> String {
    var title = ""
    visit(sheet.view) { view in
      guard title.isEmpty, let label = view as? NSTextField, label.font?.pointSize ?? 0 >= 18
      else { return }
      let text = label.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      if !text.isEmpty { title = text }
    }
    return title
  }

  private static func sheetStatus(from sheet: MosaicSheetViewController) -> String {
    // The settings status line is a wrapping 12pt field under the search box.
    var status = ""
    visit(sheet.view) { view in
      guard let label = view as? NSTextField else { return }
      guard label.maximumNumberOfLines == 3 || label.cell?.wraps == true else { return }
      let text = label.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      if text.count > status.count { status = text }
    }
    return status
  }

  // MARK: - Geometry

  /// Canvas coordinates, top-left origin — the same space a screenshot is read
  /// in, so a script can be written against what the recording shows.
  /// Who owns a point, named from the top of the hit chain down.
  ///
  /// A script that cannot act on something can first ask which view would
  /// receive the click. A point that belongs to the canvas is not a point on
  /// the tile the eye reads there.
  public static func hitReport(x: Double, y: Double) throws -> [String: Any] {
    let canvas = try canvas()
    guard let window = canvas.window else { throw Failure.noWindow }
    let point = windowPoint(x: x, y: y, in: canvas)
    var chain: [String] = []
    var view = window.contentView?.hitTest(point)
    while let current = view {
      chain.append(NSStringFromClass(Swift.type(of: current)))
      view = current.superview
    }
    return ["ok": true, "x": x, "y": y, "chain": chain]
  }

  private static func windowPoint(x: Double, y: Double, in canvas: NSView) -> NSPoint {
    let local = NSPoint(x: x, y: canvas.isFlipped ? y : canvas.bounds.height - y)
    return canvas.convert(local, to: nil)
  }

  private static func screenPoint(_ windowPoint: NSPoint, in window: NSWindow) -> CGPoint {
    let screen = window.convertPoint(toScreen: windowPoint)
    let height = NSScreen.screens.first?.frame.height ?? 0
    return CGPoint(x: screen.x, y: height - screen.y)
  }

  private struct EventKind {
    var down: NSEvent.EventType
    init(down: NSEvent.EventType) { self.down = down }
  }

  private static func send(
    _ kind: EventKind,
    at point: NSPoint,
    in window: NSWindow,
    _ modifiers: NSEvent.ModifierFlags
  ) {
    guard let event = NSEvent.mouseEvent(
      with: kind.down,
      location: point,
      modifierFlags: modifiers,
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: kind.down == .leftMouseUp || kind.down == .rightMouseUp ? 0 : 1
    ) else { return }
    window.sendEvent(event)
  }

  private static func keyEvent(
    for characters: String,
    in window: NSWindow,
    modifiers: NSEvent.ModifierFlags = [],
    keyCode: UInt16 = 0
  ) -> NSEvent? {
    NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: modifiers,
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      characters: characters,
      charactersIgnoringModifiers: characters,
      isARepeat: false,
      keyCode: keyCode
    )
  }
}

/// The minimum an `NSDraggingInfo` needs to be for a view's drop handlers.
/// `@preconcurrency`: the protocol is not annotated, but every call here is
/// made from the main actor, on the same event path AppKit uses.
private final class DraggingInfo: NSObject, @unchecked Sendable, NSDraggingInfo {
  private let board: NSPasteboard
  private let point: NSPoint

  init(pasteboard: NSPasteboard, location: NSPoint) {
    self.board = pasteboard
    self.point = location
  }

  var draggingDestinationWindow: NSWindow? { MainActor.assumeIsolated { UIDriver.window } }
  var draggingSourceOperationMask: NSDragOperation { [.copy] }
  var draggingLocation: NSPoint { point }
  var draggedImageLocation: NSPoint { point }
  var draggedImage: NSImage? { nil }
  var draggingPasteboard: NSPasteboard { board }
  var draggingSource: Any? { nil }
  var draggingSequenceNumber: Int { 1 }
  var animatesToDestination: Bool {
    get { false }
    set {}
  }
  var numberOfValidItemsForDrop: Int {
    get { 1 }
    set {}
  }
  var draggingFormation: NSDraggingFormation {
    get { .default }
    set {}
  }
  var springLoadingHighlight: NSSpringLoadingHighlight { .none }

  func slideDraggedImage(to screenPoint: NSPoint) {}
  func enumerateDraggingItems(
    options: NSDraggingItemEnumerationOptions,
    for view: NSView?,
    classes classArray: [AnyClass],
    searchOptions: [NSPasteboard.ReadingOptionKey: Any],
    using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
  ) {}
  func resetSpringLoading() {}
}
