import AppKit
import MosaicComponents
import MosaicCore

/// Shared profile accessory; the tile's title and body remain independent.
@MainActor
final class TileProfileChrome {
  private let avatar = AgentAvatarView(frame: .zero)
  private var leading: NSLayoutConstraint?
  private var padding: CGFloat = 0

  func titleLeadingConstraint(title: NSTextField, in view: NSView, padding: CGFloat) -> NSLayoutConstraint {
    self.padding = padding
    avatar.translatesAutoresizingMaskIntoConstraints = false
    avatar.isHidden = true
    view.addSubview(avatar)
    NSLayoutConstraint.activate([
      avatar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: padding),
      avatar.centerYAnchor.constraint(equalTo: title.centerYAnchor),
      avatar.widthAnchor.constraint(equalToConstant: 22),
      avatar.heightAnchor.constraint(equalToConstant: 22),
    ])
    let constraint = title.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: padding)
    leading = constraint
    return constraint
  }

  func apply(node: CanvasNode, title: NSTextField, theme: MosaicTheme, hidden: Bool = false) {
    let profile = node.effectiveProfile
    avatar.profile = profile
    avatar.theme = theme
    avatar.isHidden = hidden || profile == nil
    leading?.constant = padding + (profile == nil ? 0 : 28)
    if let profile, profile.name != title.stringValue {
      title.stringValue = "\(profile.name) · \(title.stringValue)"
    }
    title.toolTip = profile?.name
  }
}
