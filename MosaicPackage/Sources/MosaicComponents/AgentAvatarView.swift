import AppKit
import MosaicCore

/// One offline robot recipe shared by the picker and tile chrome.
@MainActor
public final class AgentAvatarView: NSView {
  public var profile: AgentProfile? {
    didSet {
      setAccessibilityLabel(profile.map { "\($0.name) robot avatar" })
      needsDisplay = true
    }
  }
  public var theme: MosaicTheme = .standard { didSet { needsDisplay = true } }

  public override init(frame: NSRect) {
    super.init(frame: frame)
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  public override var isFlipped: Bool { true }

  public override func draw(_ dirtyRect: NSRect) {
    guard let profile else { return }
    Self.draw(profile: profile, theme: theme, in: bounds)
  }

  /// The same pixel recipe can be painted on a small map without creating views.
  public static func draw(profile: AgentProfile, theme: MosaicTheme, in bounds: NSRect) {
    LayeredRobotAvatar.draw(profile: profile, theme: theme, in: bounds)
  }
}
