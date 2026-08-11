import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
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
    case unreadableFiles([String])

    public var description: String {
      switch self {
      case .noWindow: "no main window"
      case .noCanvas: "no canvas view in the window"
      case .noMenu: "no context menu is open"
      case .noFocusedText: "nothing is focused that accepts typing"
      case let .unreadableFiles(paths): "not droppable: \(paths.joined(separator: ", "))"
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
    guard let window, let responder = window.firstResponder as? NSView else {
      throw Failure.noFocusedText
    }
    let interval = charactersPerSecond > 0 ? 1 / charactersPerSecond : 0
    for character in text {
      let string = String(character)
      if let event = keyEvent(for: string, in: window) {
        window.sendEvent(event)
      } else if let text = responder as? NSTextView {
        text.insertText(string, replacementRange: text.selectedRange())
      }
      if interval > 0 {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: interval))
      }
    }
  }

  public static func key(_ name: String, modifiers: NSEvent.ModifierFlags = []) throws {
    guard let window else { throw Failure.noWindow }
    let characters: String
    switch name.lowercased() {
    case "escape", "esc": characters = "\u{1B}"
    case "return", "enter": characters = "\r"
    case "tab": characters = "\t"
    case "delete", "backspace": characters = "\u{8}"
    default: characters = name
    }
    guard let event = keyEvent(for: characters, in: window, modifiers: modifiers) else { return }
    window.sendEvent(event)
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

  // MARK: - Geometry

  /// Canvas coordinates, top-left origin — the same space a screenshot is read
  /// in, so a script can be written against what the recording shows.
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
    modifiers: NSEvent.ModifierFlags = []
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
      keyCode: 0
    )
  }
}

/// The minimum an `NSDraggingInfo` needs to be for a view's drop handlers.
/// `@preconcurrency`: the protocol is not annotated, but every call here is
/// made from the main actor, on the same event path AppKit uses.
private final class DraggingInfo: NSObject, @preconcurrency @unchecked Sendable, NSDraggingInfo {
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
