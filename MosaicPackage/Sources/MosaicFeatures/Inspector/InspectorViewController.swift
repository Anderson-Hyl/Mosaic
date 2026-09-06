import AppKit
import MosaicComponents
import MosaicCore

/// Content for the system Inspector. No editing, navigation, Git queries, or
/// process inference lives here; attention is supplied by the existing runtime.
@MainActor
final class InspectorViewController: NSViewController {
  private(set) var subject: InspectorSubject = .empty
  private var statusText = ""
  private var theme: MosaicTheme = .standard
  private let titleLabel = NSTextField(labelWithString: "Inspector")
  private let messageLabel = NSTextField(wrappingLabelWithString: "")
  private let nameLabel = NSTextField(wrappingLabelWithString: "")
  private let summaryLabel = NSTextField(wrappingLabelWithString: "")
  private let directoryLabel = NSTextField(wrappingLabelWithString: "")
  private let membersLabel = NSTextField(wrappingLabelWithString: "")
  private let attentionLabel = NSTextField(wrappingLabelWithString: "")
  private let details = InspectorDocumentStack()
  private var propertyRows: [(value: NSTextField, caption: NSTextField, row: NSStackView)] = []

  override func loadView() {
    view = NSView(frame: NSRect(x: 0, y: 0, width: 270, height: 600))
    view.setAccessibilityIdentifier("mosaic-inspector")
    titleLabel.font = theme.fontHeadline
    let header = NSStackView(views: [titleLabel, NSView()])
    header.orientation = .horizontal
    header.spacing = theme.spacingS
    header.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(header)

    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    details.orientation = .vertical
    details.alignment = .leading
    details.spacing = theme.spacingM
    details.translatesAutoresizingMaskIntoConstraints = false
    scroll.documentView = details
    for (label, identifier, captionText) in [
      (messageLabel, "message", ""), (nameLabel, "name", "Name"), (summaryLabel, "summary", "About"),
      (directoryLabel, "directory", "Directory"), (membersLabel, "members", "Members"),
      (attentionLabel, "attention", "Activity"),
    ] {
      label.setAccessibilityIdentifier("mosaic-inspector-\(identifier)")
      label.maximumNumberOfLines = 0
      label.isSelectable = true
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      if captionText.isEmpty {
        details.addArrangedSubview(label)
        label.widthAnchor.constraint(equalTo: details.widthAnchor).isActive = true
      } else {
        let caption = NSTextField(labelWithString: captionText)
        caption.alignment = .right
        let row = NSStackView(views: [caption, label])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = theme.spacingS
        details.addArrangedSubview(row)
        NSLayoutConstraint.activate([
          caption.widthAnchor.constraint(equalToConstant: 64),
          row.widthAnchor.constraint(equalTo: details.widthAnchor),
        ])
        propertyRows.append((label, caption, row))
      }
    }
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: theme.spacingM),
      header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: theme.spacingL),
      header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -theme.spacingL),
      scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: theme.spacingL),
      scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: theme.spacingL),
      scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -theme.spacingL),
      scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -theme.spacingL),
      details.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
      details.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
      details.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
    ])
    render()
  }

  func apply(subject: InspectorSubject, statusText: String, theme: MosaicTheme) {
    guard self.subject != subject || self.statusText != statusText || self.theme != theme else { return }
    self.subject = subject
    self.statusText = statusText
    self.theme = theme
    if isViewLoaded { render() }
  }

  static func attentionText(
    for subject: InspectorSubject,
    status: (CanvasNodeID) -> TileAttentionStatus
  ) -> String {
    guard case let .workspace(workspace) = subject, !workspace.processMemberIDs.isEmpty else {
      return ""
    }
    let counts = Dictionary(grouping: workspace.processMemberIDs, by: status).mapValues(\.count)
    let statuses: [TileAttentionStatus] = [.waiting, .running, .failed, .succeeded, .quiet]
    return statuses.compactMap { value in
      guard let count = counts[value], count > 0 else { return nil }
      return "\(count) \(value.rawValue)"
    }.joined(separator: " · ")
  }

  private func render() {
    titleLabel.font = theme.fontHeadline
    titleLabel.textColor = theme.colors.text
    for label in [messageLabel, nameLabel, summaryLabel, directoryLabel, membersLabel, attentionLabel] {
      label.font = theme.fontRegular
      label.textColor = label === messageLabel ? theme.colors.grayText : theme.colors.text
    }
    for property in propertyRows {
      property.caption.font = theme.fontRegular
      property.caption.textColor = theme.colors.grayText
    }
    var message = "", name = "", summary = "", directory = "", members = "", attention = ""
    titleLabel.stringValue = "Inspector"
    directoryLabel.toolTip = nil
    switch subject {
    case .empty:
      message = "Select a workspace to inspect its details."
    case .unsupportedSelection:
      message = "Tile details are not available in the Inspector yet. Select a workspace."
    case let .workspace(workspace):
      let value = workspace.value
      titleLabel.stringValue = "Workspace"
      name = value.name.isEmpty ? "Untitled Workspace" : value.name
      summary = value.summary
      directory = value.directoryPath ?? ""
      directoryLabel.toolTip = value.directoryPath
      members = "\(workspace.memberCount) \(workspace.memberCount == 1 ? "tile" : "tiles") · \(value.isFolded ? "Folded" : "Unfolded")"
      attention = statusText
    }
    for (label, text) in [
      (messageLabel, message), (nameLabel, name), (summaryLabel, summary),
      (directoryLabel, directory), (membersLabel, members), (attentionLabel, attention),
    ] {
      // Runtime attention updates must not reset selection in an unchanged path.
      if label.stringValue != text { label.stringValue = text }
      label.isHidden = text.isEmpty
    }
    for property in propertyRows { property.row.isHidden = property.value.isHidden }
  }
}

/// A short document must start at the top of the scroll viewport, not rest on
/// its lower edge. This also keeps long descriptions in normal reading order.
private final class InspectorDocumentStack: NSStackView {
  override var isFlipped: Bool { true }
}
