import AppKit
import MosaicCore
import os

private let menuLogger = Logger(
  subsystem: "com.stareraadaspace.mosaic",
  category: "ContextMenu"
)

// MARK: - Model

public struct MosaicContextMenuItem: Equatable, Identifiable, Sendable {
  public enum Accessory: Equatable, Sendable {
    case none
    case chevron
    case external
  }

  public var id: String
  public var title: String
  public var systemImage: String?
  /// Round color chip drawn in the icon column — for rows that *are* a color,
  /// like a workspace's title-strip picker. Wins over `systemImage`.
  public var swatch: MosaicRGBA?
  /// Artwork drawn in the icon column — for a row that *is* a thing with a
  /// face, like a tile's profile. Sits between `swatch` and `systemImage`, so a
  /// profile row never falls back to a generic glyph.
  public var artwork: NSImage?
  public var isEnabled: Bool
  public var accessory: Accessory
  /// Shown with a trailing checkmark, for menus that pick one of several.
  public var isChecked: Bool
  /// Destructive rows carry the danger color, matching `MosaicButton`'s
  /// `.destructive`: quiet until read, but unmistakably a removal.
  public var isDestructive: Bool
  public var accessibilityHelp: String?
  /// Non-empty means this row opens a nested menu instead of firing.
  public var submenu: [MosaicContextMenuEntry]

  public init(
    id: String,
    title: String,
    systemImage: String? = nil,
    swatch: MosaicRGBA? = nil,
    artwork: NSImage? = nil,
    isEnabled: Bool = true,
    accessory: Accessory = .none,
    isChecked: Bool = false,
    isDestructive: Bool = false,
    accessibilityHelp: String? = nil,
    submenu: [MosaicContextMenuEntry] = []
  ) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    self.swatch = swatch
    self.artwork = artwork
    self.isEnabled = isEnabled
    // A row that opens a submenu shows a chevron unless told otherwise.
    self.accessory = submenu.isEmpty ? accessory : (accessory == .none ? .chevron : accessory)
    self.isChecked = isChecked
    self.isDestructive = isDestructive
    self.accessibilityHelp = accessibilityHelp
    self.submenu = submenu
  }
}

public enum MosaicContextMenuEntry: Equatable, Identifiable, Sendable {
  case section(String)
  case item(MosaicContextMenuItem)
  case separator

  public var id: String {
    switch self {
    case let .section(title): "section:\(title)"
    case let .item(item): "item:\(item.id)"
    case .separator: "separator"
    }
  }

  public var item: MosaicContextMenuItem? {
    if case let .item(item) = self { return item }
    return nil
  }
}

// MARK: - Presentation

/// Floating menu styled after Telegram macOS / TGUIKit AppMenu:
/// opaque rounded panel, icon + label rows, thin separators, quiet hover.
@MainActor
public enum MosaicContextMenu {
  private static var active: MosaicContextMenuController?

  /// How long the pointer rests on a row before its submenu flies out.
  ///
  /// Opening instantly makes a submenu flicker into view every time the pointer
  /// crosses the row on its way somewhere else. Tests set this to zero.
  public static var submenuHoverDelay: TimeInterval = 0.18

  /// How long a submenu stays up after the pointer moves to a row that is not
  /// its parent, so travelling diagonally into it does not close it first.
  public static var submenuCloseDelay: TimeInterval = 0.22

  public static func present(
    entries: [MosaicContextMenuEntry],
    showsSearch: Bool = false,
    searchPlaceholder: String = "Filter…",
    highlightsFirstItem: Bool = false,
    theme: MosaicTheme = .standard,
    relativeTo view: NSView,
    event: NSEvent,
    onSelect: @escaping (String) -> Void,
    onDismiss: (() -> Void)? = nil
  ) {
    dismiss()

    guard let hostWindow = view.window else {
      menuLogger.error("present: anchor view has no window; menu not shown")
      return
    }
    menuLogger.notice("present: \(entries.count) entries")

    let controller = MosaicContextMenuController(
      entries: entries,
      showsSearch: showsSearch,
      searchPlaceholder: searchPlaceholder,
      highlightsFirstItem: highlightsFirstItem,
      theme: theme,
      hostWindow: hostWindow,
      onSelect: { id in
        onSelect(id)
        dismiss()
      },
      onDismiss: {
        active = nil
        onDismiss?()
      }
    )
    active = controller
    controller.show(relativeTo: view, event: event)
  }

  public static func dismiss() {
    active?.close()
    active = nil
  }

  /// Drives a row activation without synthesising a click, so navigation can be
  /// tested without depending on row geometry.
  public static func selectForTesting(_ id: String) {
    active?.handleSelection(id)
  }

  /// Drives a hover without synthesising pointer motion. The submenu still opens
  /// on the usual delay, so a test has to let the run loop turn.
  public static func hoverForTesting(_ id: String) {
    active?.handleHover(id)
  }

  /// Drives the Esc behaviour: close the deepest submenu, or the whole menu at
  /// the root.
  public static func goBackForTesting() {
    active?.goBackOrClose()
  }

  /// Panels currently on screen: 1 for the root alone, 2 with one flyout open.
  public static var openLevelCountForTesting: Int {
    active?.levelCount ?? 0
  }
}

// MARK: - Controller / Window

/// Borderless windows refuse key status by default, which would leave the menu
/// deaf to Esc/arrow keys and the optional search field. This subclass opts in.
@MainActor
private final class MosaicContextMenuPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

/// Flyouts deliberately refuse key status. The root panel owns the keyboard for
/// the whole chain, so clicking a submenu row cannot resign the root's key status
/// and dismiss everything on the way to firing.
@MainActor
private final class MosaicContextSubmenuPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// What a key press means to the menu, resolved by the controller rather than by
/// whichever panel happens to be on screen — only the root panel is key, so all
/// keyboard input arrives in one place and has to be routed to the open level.
private enum MenuKeyCommand {
  case up
  case down
  case activate
  /// Right arrow: into the highlighted row's submenu.
  case forward
  /// Left arrow or Esc: out of the deepest submenu, or close at the root.
  case back
}

@MainActor
private final class MosaicContextMenuController: NSObject, NSWindowDelegate {
  /// One panel on screen. The root, then one per open submenu, outermost last.
  private struct Level {
    let panel: NSPanel
    let view: MosaicContextMenuView
    let entries: [MosaicContextMenuEntry]
    /// Row in the *parent* level that opened this one; nil for the root.
    let parentItemID: String?
  }

  private var levels: [Level] = []
  private let theme: MosaicTheme
  private let onSelectItem: (String) -> Void
  private weak var hostWindow: NSWindow?
  private var localMonitor: Any?
  private var globalMonitor: Any?
  private var resignActiveObserver: (any NSObjectProtocol)?
  private let onDismiss: () -> Void
  private var didDismiss = false
  private let rootEntries: [MosaicContextMenuEntry]
  private let showsSearch: Bool
  private let searchPlaceholder: String
  private let highlightsFirstItem: Bool
  /// Ignore dismiss for the opening click cycle.
  private var acceptsDismissEvents = false
  /// Pending hover work, so a pointer crossing rows does not open or close
  /// anything it merely passed over.
  private var hoverOpenWork: DispatchWorkItem?
  private var hoverCloseWork: DispatchWorkItem?

  var levelCount: Int { levels.count }

  private var panel: NSPanel { levels[0].panel }
  private var deepest: Level { levels[levels.count - 1] }

  init(
    entries: [MosaicContextMenuEntry],
    showsSearch: Bool,
    searchPlaceholder: String,
    highlightsFirstItem: Bool = false,
    theme: MosaicTheme,
    hostWindow: NSWindow,
    onSelect: @escaping (String) -> Void,
    onDismiss: @escaping () -> Void
  ) {
    self.hostWindow = hostWindow
    self.onDismiss = onDismiss
    self.theme = theme
    self.onSelectItem = onSelect
    self.rootEntries = entries
    self.showsSearch = showsSearch
    self.searchPlaceholder = searchPlaceholder
    self.highlightsFirstItem = highlightsFirstItem
    super.init()

    levels = [makeLevel(entries: entries, isRoot: true, parentItemID: nil)]
    if highlightsFirstItem {
      levels[0].view.moveHighlight(delta: 1)
    }
  }

  /// Builds a panel and its content view for one level of the chain.
  private func makeLevel(
    entries: [MosaicContextMenuEntry],
    isRoot: Bool,
    parentItemID: String?
  ) -> Level {
    let index = isRoot ? 0 : levels.count
    let view = MosaicContextMenuView(
      entries: entries,
      showsSearch: isRoot && showsSearch,
      searchPlaceholder: searchPlaceholder,
      theme: theme,
      onSelect: { [weak self] id in self?.handleSelection(id) },
      onHoverItem: { [weak self] id in self?.handleHover(id, atLevel: index) },
      onPointerEntered: { [weak self] in self?.cancelPendingHoverClose() },
      onKeyCommand: { [weak self] command in self?.handleKey(command) }
    )

    let size = view.preferredSize
    let panel: NSPanel =
      isRoot
      ? MosaicContextMenuPanel(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
      )
      : MosaicContextSubmenuPanel(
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
    panel.contentView = view
    panel.setContentSize(size)
    panel.isReleasedWhenClosed = false
    if isRoot {
      panel.delegate = self
    }

    return Level(panel: panel, view: view, entries: entries, parentItemID: parentItemID)
  }

  func show(relativeTo view: NSView, event: NSEvent) {
    guard let hostWindow else { return }
    let content = levels[0].view
    let panel = levels[0].panel

    let size = content.preferredSize
    panel.setContentSize(size)

    // Convert click to screen coordinates (bottom-left origin).
    var origin = hostWindow.convertPoint(toScreen: event.locationInWindow)
    origin.y -= size.height
    // Open slightly offset so the cursor sits just outside the top-left edge.
    origin.x += 1
    origin.y -= 1

    if let screen = hostWindow.screen ?? NSScreen.main {
      let visible = screen.visibleFrame
      origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
      origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
    }

    panel.setFrame(NSRect(origin: origin, size: size), display: true)

    // Keep the menu tied to the host window so it stays above the canvas.
    if panel.parent == nil {
      hostWindow.addChildWindow(panel, ordered: .above)
    }
    panel.makeKeyAndOrderFront(nil)
    content.becomeActive()

    menuLogger.notice(
      """
      show: frame=\(String(describing: self.panel.frame)) \
      visible=\(self.panel.isVisible) key=\(self.panel.isKeyWindow)
      """
    )

    // The menu should not outlive app activation.
    resignActiveObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.willResignActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.close()
      }
    }

    // Defer dismiss monitors so the opening right-click cannot instantly close us.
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
      // Clicks anywhere in the chain stay; anything else dismisses.
      if !self.owns(event.window) {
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

  private func owns(_ window: NSWindow?) -> Bool {
    guard let window else { return false }
    return levels.contains { $0.panel === window }
  }

  /// The level a row belongs to, searching outermost first so a duplicated id in
  /// a parent menu cannot shadow the submenu the pointer is actually in.
  private func levelIndex(containing id: String) -> Int? {
    levels.indices.reversed().first { index in
      levels[index].entries.contains { $0.item?.id == id }
    }
  }

  private func item(_ id: String, atLevel index: Int) -> MosaicContextMenuItem? {
    levels[index].entries.compactMap(\.item).first { $0.id == id }
  }

  // MARK: - Levels

  /// A row with a submenu opens it; anything else fires and dismisses.
  fileprivate func handleSelection(_ id: String) {
    guard let index = levelIndex(containing: id), let item = item(id, atLevel: index) else {
      onSelectItem(id)
      return
    }
    if !item.submenu.isEmpty {
      // Clicking the parent row opens the flyout immediately — waiting out the
      // hover delay after a deliberate click would feel broken.
      openSubmenu(for: item, atLevel: index)
      return
    }
    onSelectItem(id)
  }

  /// Opens `item`'s flyout beside its row, replacing anything deeper.
  private func openSubmenu(for item: MosaicContextMenuItem, atLevel index: Int) {
    cancelPendingHover()
    guard index < levels.count else { return }
    // Already showing: nothing to do, and rebuilding would drop the highlight.
    if levels.count > index + 1, levels[index + 1].parentItemID == item.id {
      return
    }
    closeLevels(deeperThan: index)

    let parent = levels[index]
    guard let rowFrame = parent.view.screenFrame(ofRow: item.id) else { return }

    let level = makeLevel(entries: item.submenu, isRoot: false, parentItemID: item.id)
    let size = level.view.preferredSize
    level.panel.setContentSize(size)
    level.panel.setFrame(
      NSRect(origin: flyoutOrigin(besideRow: rowFrame, of: parent.panel, size: size), size: size),
      display: true
    )
    // Child of the root panel, so the whole chain travels and orders together.
    if level.panel.parent == nil {
      panel.addChildWindow(level.panel, ordered: .above)
    }
    level.panel.orderFront(nil)
    levels.append(level)
    parent.view.setSubmenuOpen(true, forRow: item.id)
  }

  /// To the right of the parent, top-aligned with the row, flipping to the left
  /// when there is no room. The panels overlap by a hair so the pointer can cross
  /// between them without falling through a gap and closing the flyout.
  private func flyoutOrigin(besideRow row: NSRect, of parent: NSPanel, size: NSSize) -> NSPoint {
    var origin = NSPoint(
      x: parent.frame.maxX - MenuMetrics.flyoutOverlap,
      y: row.maxY - size.height + MenuMetrics.plateInsetV
    )
    guard let screen = parent.screen ?? NSScreen.main else { return origin }
    let visible = screen.visibleFrame
    if origin.x + size.width > visible.maxX - 8 {
      origin.x = parent.frame.minX - size.width + MenuMetrics.flyoutOverlap
    }
    origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
    origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
    return origin
  }

  private func closeLevels(deeperThan index: Int) {
    while levels.count > index + 1 {
      let level = levels.removeLast()
      if let parentID = level.parentItemID, levels.count > index {
        levels[levels.count - 1].view.setSubmenuOpen(false, forRow: parentID)
      }
      if level.panel.parent != nil {
        level.panel.parent?.removeChildWindow(level.panel)
      }
      level.panel.orderOut(nil)
    }
  }

  // MARK: - Hover

  /// Testing entry point: hover a row without knowing which level it is in.
  fileprivate func handleHover(_ id: String) {
    guard let index = levelIndex(containing: id) else { return }
    handleHover(id, atLevel: index)
  }

  fileprivate func handleHover(_ id: String, atLevel index: Int) {
    cancelPendingHover()
    guard index < levels.count else { return }

    if let item = item(id, atLevel: index), !item.submenu.isEmpty {
      // Already open for this row: leave it, or hovering it again would flicker.
      if levels.count > index + 1, levels[index + 1].parentItemID == item.id { return }
      let work = DispatchWorkItem { [weak self] in
        self?.openSubmenu(for: item, atLevel: index)
      }
      hoverOpenWork = work
      schedule(work, after: MosaicContextMenu.submenuHoverDelay)
      return
    }

    // An ordinary row: whatever is deeper is no longer what the pointer is in,
    // but give it a moment in case the pointer is on its way there.
    guard levels.count > index + 1 else { return }
    let work = DispatchWorkItem { [weak self] in
      self?.closeLevels(deeperThan: index)
    }
    hoverCloseWork = work
    schedule(work, after: MosaicContextMenu.submenuCloseDelay)
  }

  /// Zero delay runs inline so a test does not have to turn the run loop.
  private func schedule(_ work: DispatchWorkItem, after delay: TimeInterval) {
    if delay <= 0 {
      work.perform()
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
  }

  fileprivate func cancelPendingHoverClose() {
    hoverCloseWork?.cancel()
    hoverCloseWork = nil
  }

  private func cancelPendingHover() {
    hoverOpenWork?.cancel()
    hoverOpenWork = nil
    cancelPendingHoverClose()
  }

  // MARK: - Keyboard

  /// Esc / Left closes the deepest flyout, and only closes the menu at the root.
  fileprivate func goBackOrClose() {
    cancelPendingHover()
    guard levels.count > 1 else {
      close()
      return
    }
    closeLevels(deeperThan: levels.count - 2)
    levels[levels.count - 1].view.becomeActive()
  }

  private func handleKey(_ command: MenuKeyCommand) {
    let active = deepest
    switch command {
    case .down:
      active.view.moveHighlight(delta: 1)
    case .up:
      active.view.moveHighlight(delta: -1)
    case .activate:
      guard let id = active.view.highlightedItemID else { return }
      handleSelection(id)
    case .forward:
      guard let id = active.view.highlightedItemID,
        let item = item(id, atLevel: levels.count - 1),
        !item.submenu.isEmpty
      else { return }
      openSubmenu(for: item, atLevel: levels.count - 1)
      // Land on the first row so the keyboard keeps working without a hover.
      deepest.view.moveHighlight(delta: 1)
    case .back:
      goBackOrClose()
    }
  }

  func close() {
    guard !didDismiss else { return }
    didDismiss = true
    acceptsDismissEvents = false
    cancelPendingHover()
    // Flyouts first: they are child windows of the root, which is about to go.
    closeLevels(deeperThan: 0)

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

    let wasKey = panel.isKeyWindow
    if let hostWindow, panel.parent === hostWindow {
      hostWindow.removeChildWindow(panel)
    }
    panel.orderOut(nil)
    if wasKey {
      hostWindow?.makeKey()
    }
    onDismiss()
  }

  func windowDidResignKey(_ notification: Notification) {
    // Focus moved elsewhere (host window click, another window): menu goes away.
    // Only the root panel is a delegate *and* key-capable, so a flyout coming or
    // going never reaches here — that is what keeps clicking a submenu row from
    // dismissing the chain before it fires.
    guard acceptsDismissEvents else { return }
    close()
  }
}

// MARK: - Metrics

/// Measured off the Telegram macOS message context menu (2x screenshot, values
/// converted to points). Retune the menu from here rather than inline.
@MainActor
private enum MenuMetrics {
  static var cornerRadius: CGFloat { MosaicTheme.standard.cornerRadiusMedium }
  static let rowHeight: CGFloat = 28
  static var rowCornerRadius: CGFloat { MosaicTheme.standard.cornerRadiusSmall }
  static let plateInsetH: CGFloat = 6
  static let plateInsetV: CGFloat = 4
  static let rowLeading: CGFloat = 10
  static let rowTrailing: CGFloat = 10
  static let iconSize: CGFloat = 18
  static let iconPointSize: CGFloat = 13
  /// Round color chip for swatch rows, sized to sit in the icon column.
  static let swatchSize: CGFloat = 15
  static let iconToTitle: CGFloat = 10
  static let accessorySize: CGFloat = 12
  static let titleToAccessory: CGFloat = 8
  /// Separator band is 4pt tall with a hairline centred in it.
  static let separatorBandHeight: CGFloat = 4
  static let separatorInset: CGFloat = 9
  static let minWidth: CGFloat = 168
  static let maxWidth: CGFloat = 320
  /// A flyout overlaps its parent by this much, so the pointer crossing between
  /// the two panels never passes over a gap that would close the submenu.
  static let flyoutOverlap: CGFloat = 4
  static let maxListHeight: CGFloat = 400
  static let searchHeight: CGFloat = 28

  static var titleFont: NSFont {
    .systemFont(ofSize: MosaicTheme.standard.fontSizeHeadline, weight: .regular)
  }
  static var sectionFont: NSFont { .systemFont(ofSize: 11, weight: .medium) }
}

// MARK: - Surface tokens (Telegram dark/light adaptive)

/// Resolved eagerly against a concrete appearance rather than via a dynamic
/// provider: the menu view is coloured through CALayer `cgColor`, which does not
/// re-resolve on its own. `applyColors()` rebuilds this on appearance changes.
///
/// Values come straight off `MosaicPalette` — the ramp was designed from this
/// menu's plate, so the two stay in step by construction.
@MainActor
private struct MenuSurface {
  let isDark: Bool

  init(appearance: NSAppearance) {
    isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
  }

  private func step(dark: UInt32, light: UInt32) -> NSColor {
    MosaicPalette.color(isDark ? dark : light)
  }

  /// Flat and fully opaque — Telegram menus are solid plates, not glassy HUDs.
  var panelFill: NSColor { step(dark: MosaicPalette.slate800, light: MosaicPalette.white) }
  var separator: NSColor { step(dark: MosaicPalette.slate700, light: MosaicPalette.slate100) }
  var title: NSColor { step(dark: MosaicPalette.slate50, light: MosaicPalette.slate950) }
  /// Destructive rows, same reds `MosaicButton.destructive` content uses.
  var danger: NSColor { step(dark: MosaicPalette.dangerDark, light: MosaicPalette.dangerLight) }
  /// Icons read at the same weight as their label, not as dimmed glyphs.
  var icon: NSColor { title }
  var accessory: NSColor { title.withAlphaComponent(0.55) }
  var disabled: NSColor { title.withAlphaComponent(0.35) }
  var section: NSColor { title.withAlphaComponent(0.5) }

  var rowHover: NSColor {
    isDark
      ? NSColor.white.withAlphaComponent(MosaicTheme.standard.alphaHover)
      : NSColor.black.withAlphaComponent(MosaicTheme.standard.alphaSubtle)
  }

  var rowActive: NSColor {
    isDark
      ? NSColor.white.withAlphaComponent(MosaicTheme.standard.alphaPressed)
      : NSColor.black.withAlphaComponent(MosaicTheme.standard.alphaHover)
  }

  var searchFill: NSColor { rowHover }
}

// MARK: - Content View

@MainActor
private final class MosaicContextMenuView: NSView {
  private let theme: MosaicTheme
  private var surface: MenuSurface
  private let allEntries: [MosaicContextMenuEntry]
  var onSelect: (String) -> Void
  /// The pointer settled on a row. The controller decides whether that opens a
  /// flyout, closes one, or means nothing.
  var onHoverItem: (String) -> Void
  /// The pointer entered this panel at all, which cancels a pending close of it.
  var onPointerEntered: () -> Void
  /// Keyboard input. Only the root panel is key, so it is routed rather than
  /// handled here — the deepest open level is the one that should react.
  var onKeyCommand: (MenuKeyCommand) -> Void
  private let showsSearch: Bool

  private let fillView = NSView(frame: .zero)
  private let searchField = NSTextField(string: "")
  private let searchContainer = NSView(frame: .zero)
  private let scrollView = NSScrollView(frame: .zero)
  private let listStack = NSStackView()

  private var rowViews: [String: MosaicContextMenuRowView] = [:]
  private var separatorLines: [NSView] = []
  private var sectionLabels: [NSTextField] = []
  private var filteredItemIDs: [String] = []
  private var highlightedID: String?

  /// Sized to the widest label so short create menus don't float in dead space.
  private let menuWidth: CGFloat

  /// Widest label plus the fixed icon column, clamped to the Telegram range.
  private static func fittingWidth(entries: [MosaicContextMenuEntry]) -> CGFloat {
    let attributes: [NSAttributedString.Key: Any] = [.font: MenuMetrics.titleFont]
    var widest: CGFloat = 0
    for item in entries.compactMap(\.item) {
      var width = (item.title as NSString).size(withAttributes: attributes).width
      // The row always reserves the accessory column — a hidden accessory view
      // keeps its constraints — so the width must always account for it, or
      // accessory-less labels lay out into space that was never granted.
      width += MenuMetrics.titleToAccessory + MenuMetrics.accessorySize
      widest = max(widest, width.rounded(.up))
    }
    let chrome =
      MenuMetrics.plateInsetH * 2 + MenuMetrics.rowLeading + MenuMetrics.iconSize
      + MenuMetrics.iconToTitle + MenuMetrics.rowTrailing
    return min(max(widest + chrome, MenuMetrics.minWidth), MenuMetrics.maxWidth)
  }

  var preferredSize: NSSize {
    layoutSubtreeIfNeeded()
    let listHeight = min(
      MenuMetrics.maxListHeight,
      max(listStack.fittingSize.height, MenuMetrics.rowHeight)
    )
    var height = MenuMetrics.plateInsetV * 2 + listHeight
    if showsSearch {
      height += MenuMetrics.searchHeight + 4
    }
    return NSSize(width: menuWidth, height: max(40, height.rounded(.up)))
  }

  init(
    entries: [MosaicContextMenuEntry],
    showsSearch: Bool,
    searchPlaceholder: String,
    theme: MosaicTheme,
    onSelect: @escaping (String) -> Void,
    onHoverItem: @escaping (String) -> Void = { _ in },
    onPointerEntered: @escaping () -> Void = {},
    onKeyCommand: @escaping (MenuKeyCommand) -> Void = { _ in }
  ) {
    self.allEntries = entries
    self.showsSearch = showsSearch
    self.theme = theme
    self.surface = MenuSurface(appearance: NSApp?.effectiveAppearance ?? .currentDrawing())
    self.onSelect = onSelect
    self.onHoverItem = onHoverItem
    self.onPointerEntered = onPointerEntered
    self.onKeyCommand = onKeyCommand
    self.menuWidth = Self.fittingWidth(entries: entries)
    super.init(frame: NSRect(x: 0, y: 0, width: menuWidth, height: 200))
    wantsLayer = true

    // Opaque rounded plate (Telegram): no border stroke, depth comes from the
    // shadow alone.
    fillView.wantsLayer = true
    fillView.layer?.cornerRadius = MenuMetrics.cornerRadius
    fillView.layer?.masksToBounds = true
    fillView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(fillView)

    wantsLayer = true
    shadow = NSShadow()
    shadow?.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow?.shadowBlurRadius = 22
    shadow?.shadowOffset = NSSize(width: 0, height: -4)

    searchField.placeholderString = searchPlaceholder
    searchField.font = MenuMetrics.titleFont
    searchField.isBordered = false
    searchField.isBezeled = false
    searchField.focusRingType = .none
    searchField.backgroundColor = .clear
    searchField.drawsBackground = false
    searchField.delegate = self
    searchField.translatesAutoresizingMaskIntoConstraints = false

    searchContainer.wantsLayer = true
    searchContainer.layer?.cornerRadius = MenuMetrics.rowCornerRadius
    searchContainer.translatesAutoresizingMaskIntoConstraints = false
    searchContainer.isHidden = !showsSearch
    searchContainer.addSubview(searchField)

    listStack.orientation = .vertical
    listStack.alignment = .leading
    listStack.spacing = 0
    listStack.translatesAutoresizingMaskIntoConstraints = false

    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.scrollerStyle = .overlay
    scrollView.borderType = .noBorder
    scrollView.documentView = listStack
    scrollView.translatesAutoresizingMaskIntoConstraints = false

    let root = NSStackView()
    root.orientation = .vertical
    root.alignment = .leading
    root.spacing = 4
    root.translatesAutoresizingMaskIntoConstraints = false
    if showsSearch {
      root.addArrangedSubview(searchContainer)
    }
    root.addArrangedSubview(scrollView)
    fillView.addSubview(root)

    // Panel-wide tracking: entering a flyout has to cancel the pending close
    // that hovering off its parent row scheduled, or a diagonal move into the
    // submenu would shut it on the way.
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    var constraints: [NSLayoutConstraint] = [
      fillView.leadingAnchor.constraint(equalTo: leadingAnchor),
      fillView.trailingAnchor.constraint(equalTo: trailingAnchor),
      fillView.topAnchor.constraint(equalTo: topAnchor),
      fillView.bottomAnchor.constraint(equalTo: bottomAnchor),

      root.leadingAnchor.constraint(equalTo: fillView.leadingAnchor, constant: MenuMetrics.plateInsetH),
      root.trailingAnchor.constraint(equalTo: fillView.trailingAnchor, constant: -MenuMetrics.plateInsetH),
      root.topAnchor.constraint(equalTo: fillView.topAnchor, constant: MenuMetrics.plateInsetV),
      root.bottomAnchor.constraint(equalTo: fillView.bottomAnchor, constant: -MenuMetrics.plateInsetV),

      scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      scrollView.heightAnchor.constraint(lessThanOrEqualToConstant: MenuMetrics.maxListHeight),

      listStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor),
    ]
    // The search bar only joins the hierarchy when enabled; constraining it to
    // `root` while unparented throws NSGenericException mid-event and the menu
    // silently never appears.
    if showsSearch {
      constraints += [
        searchContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
        searchContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        searchContainer.heightAnchor.constraint(equalToConstant: MenuMetrics.searchHeight),

        searchField.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor, constant: 8),
        searchField.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor, constant: -8),
        searchField.centerYAnchor.constraint(equalTo: searchContainer.centerYAnchor),
      ]
    }
    NSLayoutConstraint.activate(constraints)

    rebuildList(filter: "")
    applyColors()
  }

  /// CALayer colours are resolved snapshots, so re-resolve them whenever the
  /// effective appearance changes (light ⇄ dark) or the view enters a window.
  private func applyColors() {
    surface = MenuSurface(appearance: effectiveAppearance)
    fillView.layer?.backgroundColor = surface.panelFill.cgColor
    searchContainer.layer?.backgroundColor = surface.searchFill.cgColor
    searchField.textColor = surface.title
    for line in separatorLines {
      line.layer?.backgroundColor = surface.separator.cgColor
    }
    for label in sectionLabels {
      label.textColor = surface.section
    }
    for row in rowViews.values {
      row.apply(surface: surface)
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyColors()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func becomeActive() {
    if showsSearch {
      window?.makeFirstResponder(searchField)
    } else {
      window?.makeFirstResponder(self)
    }
  }

  private func rebuildList(filter: String) {
    listStack.arrangedSubviews.forEach {
      listStack.removeArrangedSubview($0)
      $0.removeFromSuperview()
    }
    rowViews.removeAll()
    separatorLines.removeAll()
    sectionLabels.removeAll()
    filteredItemIDs = []

    let query = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    var pendingSection: String?
    let rowWidth = menuWidth - MenuMetrics.plateInsetH * 2

    for entry in allEntries {
      switch entry {
      case let .section(title):
        if query.isEmpty {
          listStack.addArrangedSubview(makeSectionHeader(title, width: rowWidth))
          pendingSection = nil
        } else {
          pendingSection = title
        }
      case .separator:
        if query.isEmpty {
          listStack.addArrangedSubview(makeSeparator(width: rowWidth))
        }
      case let .item(item):
        if !query.isEmpty, !item.title.lowercased().contains(query) {
          continue
        }
        if let section = pendingSection {
          listStack.addArrangedSubview(makeSectionHeader(section, width: rowWidth))
          pendingSection = nil
        }

        let row = MosaicContextMenuRowView(item: item, surface: surface)
        row.onActivate = { [weak self] id in
          self?.onSelect(id)
        }
        row.onHover = { [weak self] id in
          self?.setHighlighted(id)
          self?.onHoverItem(id)
        }
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: rowWidth).isActive = true
        listStack.addArrangedSubview(row)
        rowViews[item.id] = row
        if item.isEnabled {
          filteredItemIDs.append(item.id)
        }
      }
    }

    if highlightedID == nil || !filteredItemIDs.contains(where: { $0 == highlightedID }) {
      setHighlighted(nil)
    } else {
      setHighlighted(highlightedID)
    }

    invalidateIntrinsicContentSize()
    window?.setContentSize(preferredSize)
  }

  private func makeSectionHeader(_ title: String, width: CGFloat) -> NSView {
    let label = NSTextField(labelWithString: title)
    label.font = MenuMetrics.sectionFont
    label.textColor = surface.section
    label.translatesAutoresizingMaskIntoConstraints = false
    sectionLabels.append(label)

    let container = NSView(frame: .zero)
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(
        equalTo: container.leadingAnchor,
        constant: MenuMetrics.rowLeading
      ),
      label.trailingAnchor.constraint(
        equalTo: container.trailingAnchor,
        constant: -MenuMetrics.rowTrailing
      ),
      label.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
      label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
      container.widthAnchor.constraint(equalToConstant: width),
    ])
    return container
  }

  /// Hairline inset to the icon column, centred in a short band — Telegram
  /// separates groups with air, not with a full-bleed rule.
  private func makeSeparator(width: CGFloat) -> NSView {
    let line = NSView(frame: .zero)
    line.wantsLayer = true
    line.layer?.backgroundColor = surface.separator.cgColor
    line.translatesAutoresizingMaskIntoConstraints = false
    separatorLines.append(line)

    let container = NSView(frame: .zero)
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(line)
    NSLayoutConstraint.activate([
      line.leadingAnchor.constraint(
        equalTo: container.leadingAnchor,
        constant: MenuMetrics.separatorInset
      ),
      line.trailingAnchor.constraint(
        equalTo: container.trailingAnchor,
        constant: -MenuMetrics.separatorInset
      ),
      line.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      line.heightAnchor.constraint(equalToConstant: 1),
      container.heightAnchor.constraint(equalToConstant: MenuMetrics.separatorBandHeight),
      container.widthAnchor.constraint(equalToConstant: width),
    ])
    return container
  }

  private func setHighlighted(_ id: String?) {
    highlightedID = id
    for (rowID, row) in rowViews {
      row.setHighlighted(rowID == id)
    }
  }

  /// The row the keyboard is on, so the controller can act on it.
  var highlightedItemID: String? {
    guard let highlightedID,
      allEntries.compactMap(\.item).first(where: { $0.id == highlightedID })?.isEnabled == true
    else { return nil }
    return highlightedID
  }

  func moveHighlight(delta: Int) {
    guard !filteredItemIDs.isEmpty else { return }
    let current = highlightedID.flatMap { filteredItemIDs.firstIndex(of: $0) } ?? -1
    let next = (current + delta + filteredItemIDs.count) % filteredItemIDs.count
    setHighlighted(filteredItemIDs[next])
  }

  /// Where a row sits on screen, so a flyout can be aligned with it.
  func screenFrame(ofRow id: String) -> NSRect? {
    guard let row = rowViews[id], let window = row.window else { return nil }
    return window.convertToScreen(row.convert(row.bounds, to: nil))
  }

  /// A parent row keeps the highlight while its flyout is up, so the chain reads
  /// as one path rather than the parent going quiet once the pointer leaves it.
  func setSubmenuOpen(_ open: Bool, forRow id: String) {
    rowViews[id]?.setSubmenuOpen(open)
    if open {
      setHighlighted(id)
    }
  }

  private func command(for keyCode: UInt16) -> MenuKeyCommand? {
    switch keyCode {
    case 125: .down
    case 126: .up
    case 124: .forward
    case 123, 53: .back
    case 36, 76: .activate
    default: nil
    }
  }

  override func keyDown(with event: NSEvent) {
    guard let command = command(for: event.keyCode) else {
      super.keyDown(with: event)
      return
    }
    onKeyCommand(command)
  }

  override func mouseEntered(with event: NSEvent) {
    onPointerEntered()
  }

  override var acceptsFirstResponder: Bool { true }

  /// Menus take the first click even when their window isn't key yet;
  /// otherwise the opening click order swallows the user's row click.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension MosaicContextMenuView: NSTextFieldDelegate {
  func controlTextDidChange(_ obj: Notification) {
    rebuildList(filter: searchField.stringValue)
  }

  func control(
    _ control: NSControl,
    textView: NSTextView,
    doCommandBy commandSelector: Selector
  ) -> Bool {
    if commandSelector == #selector(moveDown(_:)) {
      onKeyCommand(.down)
      return true
    }
    if commandSelector == #selector(moveUp(_:)) {
      onKeyCommand(.up)
      return true
    }
    if commandSelector == #selector(moveRight(_:)) {
      onKeyCommand(.forward)
      return true
    }
    if commandSelector == #selector(insertNewline(_:)) {
      onKeyCommand(.activate)
      return true
    }
    if commandSelector == #selector(cancelOperation(_:)) {
      onKeyCommand(.back)
      return true
    }
    return false
  }
}

// MARK: - Row

@MainActor
private final class MosaicContextMenuRowView: NSView {
  let item: MosaicContextMenuItem
  var onActivate: ((String) -> Void)?
  var onHover: ((String) -> Void)?

  private var surface: MenuSurface
  private let iconView = NSImageView(frame: .zero)
  private let swatchView = NSView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let accessoryView = NSImageView(frame: .zero)
  private var isHighlighted = false
  private var isHovered = false
  /// This row's flyout is on screen, so it stays lit even once the pointer has
  /// moved off it and into the submenu.
  private var isSubmenuOpen = false

  init(item: MosaicContextMenuItem, surface: MenuSurface) {
    self.item = item
    self.surface = surface
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = MenuMetrics.rowCornerRadius
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityIdentifier(item.id)
    setAccessibilityLabel(item.title)
    setAccessibilityEnabled(item.isEnabled)
    setAccessibilityHelp(item.accessibilityHelp)

    if let swatch = item.swatch {
      // A color row shows the color itself, not a glyph. Absolute — the
      // swatch is the same color it will paint, in either appearance.
      swatchView.wantsLayer = true
      swatchView.layer?.backgroundColor =
        NSColor(
          srgbRed: swatch.red,
          green: swatch.green,
          blue: swatch.blue,
          alpha: swatch.alpha
        ).cgColor
      swatchView.layer?.cornerRadius = MenuMetrics.swatchSize / 2
    } else if let artwork = item.artwork {
      // A row that is a thing with a face shows the face, not a stand-in glyph.
      iconView.image = artwork
      iconView.symbolConfiguration = nil
    } else if let systemImage = item.systemImage {
      iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: item.title)
      iconView.symbolConfiguration = .init(
        pointSize: MenuMetrics.iconPointSize,
        weight: .regular
      )
    }
    swatchView.isHidden = item.swatch == nil
    swatchView.translatesAutoresizingMaskIntoConstraints = false
    iconView.imageScaling = .scaleProportionallyDown
    iconView.translatesAutoresizingMaskIntoConstraints = false

    titleLabel.stringValue = item.title
    titleLabel.font = MenuMetrics.titleFont
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    switch item.accessory {
    case .none:
      if item.isChecked {
        accessoryView.image = NSImage(
          systemSymbolName: "checkmark",
          accessibilityDescription: "Selected"
        )
        accessoryView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
      } else {
        accessoryView.isHidden = true
      }
    case .chevron:
      accessoryView.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
      accessoryView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    case .external:
      accessoryView.image = NSImage(
        systemSymbolName: "arrow.up.right",
        accessibilityDescription: nil
      )
      accessoryView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    }
    accessoryView.translatesAutoresizingMaskIntoConstraints = false

    addSubview(iconView)
    addSubview(swatchView)
    addSubview(titleLabel)
    addSubview(accessoryView)

    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: MenuMetrics.rowHeight),

      iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MenuMetrics.rowLeading),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: MenuMetrics.iconSize),
      iconView.heightAnchor.constraint(equalToConstant: MenuMetrics.iconSize),

      // In the icon column, centered where the glyph would be.
      swatchView.centerXAnchor.constraint(equalTo: iconView.centerXAnchor),
      swatchView.centerYAnchor.constraint(equalTo: centerYAnchor),
      swatchView.widthAnchor.constraint(equalToConstant: MenuMetrics.swatchSize),
      swatchView.heightAnchor.constraint(equalToConstant: MenuMetrics.swatchSize),

      titleLabel.leadingAnchor.constraint(
        equalTo: iconView.trailingAnchor,
        constant: MenuMetrics.iconToTitle
      ),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: accessoryView.leadingAnchor,
        constant: -MenuMetrics.titleToAccessory
      ),

      accessoryView.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -MenuMetrics.rowTrailing
      ),
      accessoryView.centerYAnchor.constraint(equalTo: centerYAnchor),
      accessoryView.widthAnchor.constraint(equalToConstant: MenuMetrics.accessorySize),
      accessoryView.heightAnchor.constraint(equalToConstant: MenuMetrics.accessorySize),
    ])

    // `.activeAlways`, not `.activeInKeyWindow`: flyout panels deliberately never
    // become key, and hover is how a submenu is opened in the first place.
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    apply(surface: surface)
  }

  func apply(surface: MenuSurface) {
    self.surface = surface
    let content = item.isDestructive ? surface.danger : surface.title
    iconView.contentTintColor = item.isEnabled ? content : surface.disabled
    titleLabel.textColor = item.isEnabled ? content : surface.disabled
    accessoryView.contentTintColor = surface.accessory
    // A hairline ring keeps light swatches from dissolving into a light plate.
    swatchView.layer?.borderWidth = 1
    swatchView.layer?.borderColor = surface.title.withAlphaComponent(0.18).cgColor
    refreshBackground()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func setHighlighted(_ highlighted: Bool) {
    isHighlighted = highlighted
    refreshBackground()
  }

  func setSubmenuOpen(_ open: Bool) {
    isSubmenuOpen = open
    refreshBackground()
  }

  private func refreshBackground() {
    if isHighlighted || isSubmenuOpen || isHovered {
      let active = isHighlighted || isSubmenuOpen
      layer?.backgroundColor = (active ? surface.rowActive : surface.rowHover).cgColor
    } else {
      layer?.backgroundColor = NSColor.clear.cgColor
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseEntered(with event: NSEvent) {
    guard item.isEnabled else { return }
    isHovered = true
    onHover?(item.id)
    refreshBackground()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    if !isHighlighted {
      refreshBackground()
    }
  }

  override func mouseDown(with event: NSEvent) {
    guard item.isEnabled else { return }
    // Highlight on press for immediate feedback.
    isHovered = true
    refreshBackground()
  }

  override func mouseUp(with event: NSEvent) {
    guard item.isEnabled else { return }
    let location = convert(event.locationInWindow, from: nil)
    if bounds.contains(location) {
      onActivate?(item.id)
    }
  }
}
