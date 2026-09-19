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

  /// A rounded swatch of the identity color, ringed while selected. Kept off the tooltip
  /// and title so the caller owns both.
  public func refreshSwatch() {
    let fill = MosaicPalette.color(accent.rgba)
    let ringed = state == .on
    image = NSImage(size: NSSize(width: Self.side, height: Self.side), flipped: false) { rect in
      let innerRect = rect.insetBy(dx: 2, dy: 2)
      let path = NSBezierPath(roundedRect: innerRect, xRadius: 7, yRadius: 7)
      fill.setFill()
      path.fill()
      if ringed {
        NSColor.white.setStroke()
        let innerRing = NSBezierPath(roundedRect: innerRect.insetBy(dx: 1.5, dy: 1.5), xRadius: 5.5, yRadius: 5.5)
        innerRing.lineWidth = 1.5
        innerRing.stroke()

        fill.setStroke()
        let outerRing = NSBezierPath(roundedRect: innerRect, xRadius: 7, yRadius: 7)
        outerRing.lineWidth = 2
        outerRing.stroke()
      } else {
        NSColor.black.withAlphaComponent(0.2).setStroke()
        let border = NSBezierPath(roundedRect: innerRect, xRadius: 7, yRadius: 7)
        border.lineWidth = 1
        border.stroke()
      }
      return true
    }
  }
}
