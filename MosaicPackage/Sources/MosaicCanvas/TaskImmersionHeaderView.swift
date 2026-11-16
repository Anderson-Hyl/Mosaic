import AppKit
import MosaicComponents
import MosaicCore

@MainActor
final class TaskImmersionHeaderView: NSView {
  static let height: CGFloat = 88

  var onExit: (() -> Void)?
  var onSurfaceRequested: ((CanvasNodeID?) -> Void)?
  var onJump: (() -> Void)?

  private let backButton = MosaicButton(
    title: "Back to Canvas", systemImage: "arrow.left", style: .plain
  )
  private let titleLabel = NSTextField(labelWithString: "")
  private let sessionLabel = NSTextField(labelWithString: "Same session")
  private let jumpButton = MosaicButton(title: "Jump", systemImage: "arrow.up.right", style: .plain)
  private let sessionButton = MosaicButton(title: "Session", style: .secondary)
  private let reviewButton = MosaicButton(title: "Review ready", style: .plain)
  private let receiptLabel = NSTextField(labelWithString: "")
  private let separator = NSView()
  private var immersion: TaskImmersion?
  private var reviews: [CanvasNode] = []
  private var sessionUnconfirmed = false
  private var theme = MosaicTheme.standard
  private var receiptAfterReview: NSLayoutConstraint?
  private var receiptAfterSession: NSLayoutConstraint?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    separator.wantsLayer = true
    for label in [titleLabel, sessionLabel, receiptLabel] {
      label.lineBreakMode = .byTruncatingTail
      label.maximumNumberOfLines = 1
    }
    for view in [backButton, titleLabel, sessionLabel, jumpButton, sessionButton, reviewButton, receiptLabel, separator] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    for button in [backButton, jumpButton, sessionButton, reviewButton] {
      button.setContentHuggingPriority(.required, for: .horizontal)
      button.setContentCompressionResistancePriority(.required, for: .horizontal)
    }
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    receiptLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    receiptAfterReview = receiptLabel.leadingAnchor.constraint(
      equalTo: reviewButton.trailingAnchor, constant: theme.spacingS
    )
    receiptAfterSession = receiptLabel.leadingAnchor.constraint(
      equalTo: sessionButton.trailingAnchor, constant: theme.spacingS
    )
    NSLayoutConstraint.activate([
      backButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: theme.spacingL),
      backButton.topAnchor.constraint(equalTo: topAnchor, constant: 10),
      jumpButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -theme.spacingL),
      jumpButton.topAnchor.constraint(equalTo: backButton.topAnchor),
      sessionLabel.trailingAnchor.constraint(equalTo: jumpButton.leadingAnchor, constant: -theme.spacingS),
      sessionLabel.centerYAnchor.constraint(equalTo: backButton.centerYAnchor),
      titleLabel.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: theme.spacingS),
      titleLabel.trailingAnchor.constraint(equalTo: sessionLabel.leadingAnchor, constant: -theme.spacingS),
      titleLabel.centerYAnchor.constraint(equalTo: backButton.centerYAnchor),
      titleLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 0),
      sessionButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: theme.spacingL),
      sessionButton.topAnchor.constraint(equalTo: topAnchor, constant: 50),
      reviewButton.leadingAnchor.constraint(equalTo: sessionButton.trailingAnchor, constant: theme.spacingS),
      reviewButton.centerYAnchor.constraint(equalTo: sessionButton.centerYAnchor),
      reviewButton.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -180),
      receiptAfterSession!,
      receiptLabel.centerYAnchor.constraint(equalTo: sessionButton.centerYAnchor),
      receiptLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -188),
      receiptLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 0),
      separator.leadingAnchor.constraint(equalTo: leadingAnchor),
      separator.trailingAnchor.constraint(equalTo: trailingAnchor),
      separator.bottomAnchor.constraint(equalTo: bottomAnchor),
      separator.heightAnchor.constraint(equalToConstant: 1),
    ])
    backButton.onActivate = { [weak self] in self?.onExit?() }
    sessionButton.onActivate = { [weak self] in self?.onSurfaceRequested?(nil) }
    jumpButton.onActivate = { [weak self] in self?.onJump?() }
    reviewButton.onActivate = { [weak self] in
      guard let self else { return }
      if self.reviews.count == 1, let review = self.reviews.first {
        self.onSurfaceRequested?(review.id)
      } else {
        self.makeReviewMenu().popUp(
          positioning: nil,
          at: NSPoint(x: 0, y: self.reviewButton.bounds.maxY + 4),
          in: self.reviewButton
        )
      }
    }
    setAccessibilityRole(.group)
    setAccessibilityLabel("Task")
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  func apply(immersion: TaskImmersion, nodes: [CanvasNode], theme: MosaicTheme) {
    let reviews = nodes.filter { $0.taskReview?.taskID == immersion.taskID }
    // A Codex owner learns its id only from its own first Mosaic tool call.
    let owner = nodes.first { $0.id == immersion.sessionTileID }?.agentConfiguration
    let unconfirmed = owner?.tool.taskCapability?.idSource == .adoptedFromFirstToolCall && owner?.sessionID == nil
    guard self.immersion != immersion || self.reviews != reviews || self.theme != theme
      || sessionUnconfirmed != unconfirmed
    else { return }
    self.immersion = immersion
    self.theme = theme
    self.reviews = reviews
    sessionUnconfirmed = unconfirmed
    sessionLabel.stringValue = unconfirmed ? "Session id not confirmed yet" : "Same session"
    titleLabel.stringValue = immersion.title
    titleLabel.toolTip = immersion.title
    sessionLabel.toolTip = "Session \(immersion.sessionTileID.rawValue.uuidString)"
    titleLabel.font = theme.fontHeadline
    sessionLabel.font = theme.fontCaption
    receiptLabel.font = theme.fontCaption
    receiptLabel.stringValue = immersion.receipt ?? ""
    receiptLabel.toolTip = immersion.receipt
    receiptLabel.isHidden = immersion.receipt == nil
    sessionButton.style = immersion.reviewTileID == nil ? .secondary : .plain
    reviewButton.isHidden = reviews.isEmpty
    receiptAfterSession?.isActive = reviews.isEmpty
    receiptAfterReview?.isActive = !reviews.isEmpty
    reviewButton.style = immersion.reviewTileID == nil ? .plain : .secondary
    if reviews.count == 1, let review = reviews.first {
      reviewButton.title = "Review ready · \(shortID(review.id))"
      reviewButton.systemImage = "doc.text"
    } else {
      reviewButton.title = "Reviews ready · \(reviews.count)"
      reviewButton.systemImage = "chevron.down"
    }
    for button in [backButton, jumpButton, sessionButton, reviewButton] {
      button.theme = theme
    }
    applyColors()
    needsLayout = true
  }

  func makeReviewMenu() -> NSMenu {
    let menu = NSMenu()
    for review in reviews {
      let item = NSMenuItem(
        title: "\(review.title) · \(shortID(review.id))",
        action: #selector(selectReview(_:)),
        keyEquivalent: ""
      )
      item.target = self
      item.representedObject = review.id
      item.state = immersion?.reviewTileID == review.id ? .on : .off
      menu.addItem(item)
    }
    return menu
  }

  @objc private func selectReview(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? CanvasNodeID,
      reviews.contains(where: { $0.id == id })
    else { return }
    onSurfaceRequested?(id)
  }

  private func shortID(_ id: CanvasNodeID) -> String {
    String(id.rawValue.uuidString.prefix(6))
  }

  private func applyColors() {
    titleLabel.textColor = theme.colors.text
    sessionLabel.textColor = theme.colors.tertiaryText
    receiptLabel.textColor = theme.colors.grayText
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.panelBackground.cgColor
      separator.layer?.backgroundColor = theme.colors.subtleBorder.cgColor
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  override func mouseDown(with event: NSEvent) {}
  override func rightMouseDown(with event: NSEvent) {}
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
