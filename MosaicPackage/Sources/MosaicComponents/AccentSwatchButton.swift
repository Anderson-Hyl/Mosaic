import AppKit
import MosaicCore

/// The one identity-color swatch, shared by the workspace inspector and the
/// agent profile picker so the two surfaces cannot drift apart. Selection rides
/// on `state`, matching the inspector's existing contract.
@MainActor
open class AccentSwatchButton: NSButton {
  /// Swatch geometry, shared so both call sites lay out an identical strip.
  public static let side: CGFloat = 32
  public static let pitch: CGFloat = 40

  public var accent: WorkspaceAccent = .standard {
    didSet {
      setAccessibilityLabel(accent.title)
      refreshSwatch()
    }
  }

  public override var state: NSControl.StateValue {
    didSet {
      setAccessibilityValue(state == .on ? "Selected" : "Not selected")
      refreshSwatch()
    }
  }

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    isBordered = false
    title = ""
    imagePosition = .imageOnly
    refreshSwatch()
  }

  @available(*, unavailable)
  required public init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// A dot of the identity color, ringed while selected. Kept off the tooltip
  /// and title so the caller owns both.
  public func refreshSwatch() {
    let fill = MosaicPalette.color(accent.rgba)
    let ringed = state == .on
    image = NSImage(size: NSSize(width: Self.side, height: Self.side), flipped: false) { rect in
      fill.setFill()
      NSBezierPath(ovalIn: rect.insetBy(dx: 6, dy: 6)).fill()
      if ringed {
        NSColor.labelColor.setStroke()
        let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2))
        ring.lineWidth = 2
        ring.stroke()
      }
      return true
    }
  }
}
