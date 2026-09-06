#if DEBUG
import AppKit
import MosaicComponents
import MosaicCore

/// Batched drawing; the canvas owns circle selection so tiles retain hit priority.
@MainActor
final class WorkspaceCirclePreviewView: NSView {
  struct Item: Equatable {
    var workspaceID: UUID
    var circle: CGRect
    var name: String
    var count: Int
    var waitingCount: Int = 0
    var isSelected = false
  }
  var items: [Item] = []
  var theme = MosaicTheme.standard
  var accessibilityAvailable = true
  var onAccessibilityActivate: ((UUID, Bool) -> Void)?
  private var accessibleHubs: [UUID: CircleAccessibilityElement] = [:]

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("Workspaces")
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func accessibleItem(_ id: UUID) -> Item? {
    guard accessibilityAvailable, !isHiddenOrHasHiddenAncestor, superview != nil else { return nil }
    return items.first { $0.workspaceID == id && $0.circle.intersects(bounds) }
  }

  override func accessibilityChildren() -> [Any]? {
    guard accessibilityAvailable, !isHiddenOrHasHiddenAncestor, superview != nil else { return [] }
    let visible = items.filter { $0.circle.intersects(bounds) }
    let ids = Set(visible.map(\.workspaceID))
    accessibleHubs = accessibleHubs.filter { ids.contains($0.key) }
    return visible.map { item in
      if let element = accessibleHubs[item.workspaceID] { return element }
      let element = CircleAccessibilityElement(owner: self, id: item.workspaceID)
      accessibleHubs[item.workspaceID] = element
      return element
    }
  }

  @MainActor
  private final class CircleAccessibilityContext {
    weak var owner: WorkspaceCirclePreviewView?
    let id: UUID
    init(owner: WorkspaceCirclePreviewView, id: UUID) {
      self.owner = owner
      self.id = id
    }
    var item: Item? { owner?.accessibleItem(id) }
    func activate(navigate: Bool) -> Bool {
      guard let owner, item != nil, let action = owner.onAccessibilityActivate else { return false }
      action(id, navigate)
      return true
    }
  }

  @MainActor
  private final class CircleAccessibilityElement: NSAccessibilityElement {
    nonisolated let context: CircleAccessibilityContext

    init(owner: WorkspaceCirclePreviewView, id: UUID) {
      context = CircleAccessibilityContext(owner: owner, id: id)
      super.init()
      setAccessibilityRole(.button)
      setAccessibilityParent(owner)
      setAccessibilityIdentifier("mosaic.circleHub.\(id.uuidString)")
      setAccessibilityHelp("Select workspace. Use Fit Workspace to navigate; Tab and Shift-Tab browse members after selection.")
      setAccessibilityCustomActions([
        NSAccessibilityCustomAction(name: "Fit Workspace", handler: { [context] in
          context.activate(navigate: true)
        })
      ])
    }

    override func accessibilityLabel() -> String? {
      guard Thread.isMainThread else { return nil }
      return MainActor.assumeIsolated { [context] in
        guard let item = context.item else { return nil }
        return "\(item.name), \(item.count) tiles, \(item.waitingCount) waiting"
      }
    }

    override func accessibilityValue() -> Any? {
      guard Thread.isMainThread else { return nil }
      let value: String? = MainActor.assumeIsolated { [context] in
        context.item?.isSelected == true ? "Selected" : nil
      }
      return value
    }

    override func accessibilityFrameInParentSpace() -> NSRect {
      guard Thread.isMainThread else { return .zero }
      return MainActor.assumeIsolated { [context] in context.item?.circle ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
      guard Thread.isMainThread else { return false }
      return MainActor.assumeIsolated { [context] in context.activate(navigate: false) }
    }
  }
  private let symbol = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
  private var symbolInk: NSColor?
  private var coloredSymbol: NSImage?

  // NSImage.draw does not inherit the text foreground like an NSImageView does.
  // Resolve the dynamic ink per appearance, but reuse the symbol across camera ticks.
  func identitySymbol() -> NSImage? {
    let ink = MosaicPalette.resolved(theme.colors.text)
    if symbolInk != ink || coloredSymbol == nil {
      symbolInk = ink
      coloredSymbol = symbol?.withSymbolConfiguration(.init(paletteColors: [ink]))
    }
    return coloredSymbol
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    symbolInk = nil
    needsDisplay = true
  }
  private let centered: NSMutableParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = .byTruncatingTail
    return style
  }()
  func apply(items: [Item], theme: MosaicTheme) {
    guard self.items != items || self.theme != theme else { return }
    self.items = items
    self.theme = theme
    needsDisplay = true
  }
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func draw(_ dirtyRect: NSRect) {
    for item in items {
      let path = NSBezierPath(ovalIn: item.circle)
      theme.colors.panelBackground.setFill()
      path.fill()
      (item.isSelected ? theme.colors.accent : theme.colors.grayText.withAlphaComponent(0.5)).setStroke()
      path.lineWidth = item.isSelected ? 2 : 1
      path.stroke()
      guard item.circle.width >= 36 else { continue }
      identitySymbol()?.draw(in: CGRect(x: item.circle.midX - 10, y: item.circle.midY - 20, width: 20, height: 20))
      let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .foregroundColor: theme.colors.text, .paragraphStyle: centered,
      ]
      ("\(item.count)" as NSString).draw(in: CGRect(x: item.circle.minX, y: item.circle.midY + 2,
        width: item.circle.width, height: 18), withAttributes: attributes)
      (item.name as NSString).draw(in: CGRect(x: item.circle.midX - 100, y: item.circle.maxY + 6,
        width: 200, height: 20), withAttributes: attributes)
      if item.waitingCount > 0 {
        ("\(item.waitingCount) waiting" as NSString).draw(in: CGRect(x: item.circle.midX - 100,
          y: item.circle.maxY + 24, width: 200, height: 20), withAttributes: attributes)
      }
    }
  }
}
#endif
