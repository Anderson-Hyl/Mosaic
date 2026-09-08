import AVFoundation
import AppKit
import MosaicCore

public enum MosaicTourMedia {
  case image(NSImage)
  case video(URL)

  @MainActor
  public static func named(_ name: String, in bundle: Bundle = .main) -> MosaicTourMedia? {
    guard let image = NSImage(named: name) ?? bundle.image(forResource: name) else { return nil }
    return .image(image)
  }
}

public struct MosaicTourPage {
  public var media: MosaicTourMedia?
  public var title: String
  public var body: String

  public init(media: MosaicTourMedia?, title: String, body: String) {
    self.media = media
    self.title = title
    self.body = body
  }
}

/// The slideshow card: a media well the art is cut to fit exactly, and a panel
/// under it whose height is locked to the wordiest page so nothing resizes
/// between slides.
///
/// The dots live in the panel rather than on the art, which is what lets the
/// well stay unscrimmed all the way to its bottom edge — a slide can put
/// content in its last row and still be read.
@MainActor
public final class MosaicTourView: NSView {
  public static let mediaSize = NSSize(width: 660, height: 412)

  public var onFinish: (() -> Void)?
  public var onClose: (() -> Void)?

  private let pages: [MosaicTourPage]
  private var theme: MosaicTheme
  private let continueTitle: String
  private let finishTitle: String

  private let mediaWell = MosaicTourMediaView(frame: .zero)
  private let scrim = CAGradientLayer()
  private let panel = NSView(frame: .zero)
  private let titleLabel = NSTextField(wrappingLabelWithString: "")
  private let bodyLabel = NSTextField(wrappingLabelWithString: "")
  private let dots = MosaicTourDotsView(frame: .zero)
  private let backButton = MosaicButton(title: "Back", style: .plain)
  private let advanceButton = MosaicButton(title: "Continue", style: .primary)
  private let skipButton = MosaicButton(title: "Skip", style: .plain)
  private var index = 0

  public init(
    pages: [MosaicTourPage],
    theme: MosaicTheme,
    continueButtonTitle: String = "Continue",
    finishButtonTitle: String = "Done"
  ) {
    self.pages = pages
    self.theme = theme
    self.continueTitle = continueButtonTitle
    self.finishTitle = finishButtonTitle
    super.init(frame: NSRect(origin: .zero, size: Self.contentSize(pages: pages, theme: theme)))
    build()
    show(index: 0, animated: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func build() {
    wantsLayer = true
    layer?.cornerRadius = 20
    layer?.masksToBounds = true

    mediaWell.translatesAutoresizingMaskIntoConstraints = false
    addSubview(mediaWell)

    scrim.colors = []
    scrim.startPoint = CGPoint(x: 0.5, y: 0)
    scrim.endPoint = CGPoint(x: 0.5, y: 1)
    layer?.addSublayer(scrim)

    panel.wantsLayer = true
    panel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(panel)

    titleLabel.font = theme.fontDisplay
    titleLabel.maximumNumberOfLines = 2
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(titleLabel)

    bodyLabel.font = theme.fontMenu
    bodyLabel.maximumNumberOfLines = 3
    bodyLabel.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(bodyLabel)

    dots.count = pages.count
    dots.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(dots)

    skipButton.theme = theme
    skipButton.onActivate = { [weak self] in self?.onClose?() }
    skipButton.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(skipButton)

    backButton.theme = theme
    backButton.onActivate = { [weak self] in self?.stepBack() }
    backButton.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(backButton)

    advanceButton.theme = theme
    advanceButton.onActivate = { [weak self] in self?.stepForward() }
    advanceButton.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(advanceButton)

    let inset = Self.panelInset
    NSLayoutConstraint.activate([
      mediaWell.topAnchor.constraint(equalTo: topAnchor),
      mediaWell.leadingAnchor.constraint(equalTo: leadingAnchor),
      mediaWell.trailingAnchor.constraint(equalTo: trailingAnchor),
      mediaWell.heightAnchor.constraint(equalToConstant: Self.mediaSize.height),

      panel.topAnchor.constraint(equalTo: mediaWell.bottomAnchor),
      panel.leadingAnchor.constraint(equalTo: leadingAnchor),
      panel.trailingAnchor.constraint(equalTo: trailingAnchor),
      panel.bottomAnchor.constraint(equalTo: bottomAnchor),

      titleLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: inset),
      titleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: inset),
      titleLabel.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -inset),

      bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: theme.spacingS),
      bodyLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      bodyLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),

      skipButton.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      skipButton.centerYAnchor.constraint(equalTo: advanceButton.centerYAnchor),

      dots.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
      dots.centerYAnchor.constraint(equalTo: advanceButton.centerYAnchor),
      dots.leadingAnchor.constraint(
        greaterThanOrEqualTo: skipButton.trailingAnchor,
        constant: theme.spacingM
      ),

      backButton.trailingAnchor.constraint(
        equalTo: advanceButton.leadingAnchor,
        constant: -theme.spacingS
      ),
      backButton.centerYAnchor.constraint(equalTo: advanceButton.centerYAnchor),
      backButton.leadingAnchor.constraint(
        greaterThanOrEqualTo: dots.trailingAnchor,
        constant: theme.spacingM
      ),

      advanceButton.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      advanceButton.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -inset),
      advanceButton.topAnchor.constraint(
        greaterThanOrEqualTo: bodyLabel.bottomAnchor,
        constant: theme.spacingL
      ),
    ])
    refreshInk()
  }

  public override var isFlipped: Bool { true }

  public override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    scrim.frame = NSRect(
      x: 0,
      y: mediaWell.frame.maxY - Self.scrimHeight,
      width: bounds.width,
      height: Self.scrimHeight
    )
    CATransaction.commit()
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshInk()
  }

  private func refreshInk() {
    withEffectiveAppearance {
      let plate = theme.colors.sheetBackground
      layer?.backgroundColor = plate.cgColor
      panel.layer?.backgroundColor = plate.cgColor
      mediaWell.layer?.backgroundColor = theme.colors.canvasBackground.cgColor
      scrim.colors = [
        plate.withAlphaComponent(0).cgColor,
        plate.withAlphaComponent(0.55).cgColor,
        plate.cgColor,
      ]
      scrim.locations = [0, 0.72, 1]
      titleLabel.textColor = theme.colors.text
      bodyLabel.textColor = theme.colors.grayText
      dots.tint = theme.colors.accent
      dots.trackTint = theme.colors.grayText.withAlphaComponent(0.32)
    }
  }

  // MARK: - Paging

  public var currentIndex: Int { index }
  public var isOnLastPage: Bool { index >= pages.count - 1 }

  public func stepForward() {
    guard !isOnLastPage else {
      onFinish?()
      return
    }
    show(index: index + 1, animated: true)
  }

  public func stepBack() {
    guard index > 0 else { return }
    show(index: index - 1, animated: true)
  }

  private func show(index next: Int, animated: Bool) {
    guard pages.indices.contains(next) else { return }
    index = next
    let page = pages[next]
    mediaWell.apply(page.media, animated: animated)
    dots.current = next
    backButton.isHidden = next == 0
    skipButton.isHidden = isOnLastPage
    advanceButton.title = isOnLastPage ? finishTitle : continueTitle
    let title = page.title
    let body = page.body
    guard animated else {
      titleLabel.stringValue = title
      bodyLabel.stringValue = body
      return
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.12
      titleLabel.animator().alphaValue = 0
      bodyLabel.animator().alphaValue = 0
    } completionHandler: { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.titleLabel.stringValue = title
        self.bodyLabel.stringValue = body
        NSAnimationContext.runAnimationGroup { context in
          context.duration = 0.18
          self.titleLabel.animator().alphaValue = 1
          self.bodyLabel.animator().alphaValue = 1
        }
      }
    }
  }

  // MARK: - Keys

  public override var acceptsFirstResponder: Bool { true }

  public override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 53:
      onClose?()
    case 123:
      stepBack()
    case 124, 36, 76, 49:
      stepForward()
    default:
      super.keyDown(with: event)
    }
  }

  var advanceTitleForTesting: String { advanceButton.title }
  var isBackVisibleForTesting: Bool { !backButton.isHidden }
  var isSkipVisibleForTesting: Bool { !skipButton.isHidden }
  var titleTextForTesting: String { titleLabel.stringValue }
  var bodyTextForTesting: String { bodyLabel.stringValue }
  var dotCountForTesting: Int { dots.count }

  // MARK: - Sizing

  static let panelInset: CGFloat = 24
  static let scrimHeight: CGFloat = 72

  /// The card is locked to the tallest page so a slide change never resizes the
  /// window, which would read as a jump rather than a page turn.
  public static func contentSize(pages: [MosaicTourPage], theme: MosaicTheme) -> NSSize {
    let width = mediaSize.width
    let textWidth = width - panelInset * 2
    var tallest: CGFloat = 0
    for page in pages {
      let title = height(of: page.title, font: theme.fontDisplay, width: textWidth)
      let body = height(of: page.body, font: theme.fontMenu, width: textWidth)
      tallest = max(tallest, title + theme.spacingS + body)
    }
    let controls = theme.spacingL + theme.controlHeight
    return NSSize(
      width: width,
      height: mediaSize.height + panelInset * 2 + tallest + controls
    )
  }

  private static func height(of text: String, font: NSFont, width: CGFloat) -> CGFloat {
    guard !text.isEmpty else { return 0 }
    let box = NSSize(width: width, height: .greatestFiniteMagnitude)
    let rect = (text as NSString).boundingRect(
      with: box,
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: font]
    )
    return ceil(rect.height)
  }
}

/// Holds one page's art. A video loops silently for as long as its slide is on
/// screen; reduce-motion gets the still first frame instead.
@MainActor
private final class MosaicTourMediaView: NSView {
  private let imageLayer = CALayer()
  private var media: MosaicTourMedia?
  private var player: AVQueuePlayer?
  private var looper: AVPlayerLooper?
  private var playerLayer: AVPlayerLayer?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true
    imageLayer.contentsGravity = .resizeAspect
    layer?.addSublayer(imageLayer)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.frame = bounds
    playerLayer?.frame = bounds
    imageLayer.contentsScale = window?.backingScaleFactor ?? 2
    CATransaction.commit()
  }

  func apply(_ media: MosaicTourMedia?, animated: Bool) {
    self.media = media
    tearDownPlayer()
    CATransaction.begin()
    CATransaction.setDisableActions(!animated)
    if animated {
      CATransaction.setAnimationDuration(0.22)
    }
    switch media {
    case .image(let image):
      imageLayer.isHidden = false
      imageLayer.contents = cgImage(from: image)
    case .video(let url):
      imageLayer.isHidden = true
      imageLayer.contents = nil
      startPlayer(url: url)
    case nil:
      imageLayer.isHidden = true
      imageLayer.contents = nil
    }
    CATransaction.commit()
  }

  private func startPlayer(url: URL) {
    let item = AVPlayerItem(url: url)
    let queue = AVQueuePlayer(items: [item])
    queue.isMuted = true
    queue.actionAtItemEnd = .none
    let layer = AVPlayerLayer(player: queue)
    layer.videoGravity = .resizeAspect
    layer.frame = bounds
    self.layer?.addSublayer(layer)
    player = queue
    playerLayer = layer
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      queue.seek(to: .zero)
      return
    }
    looper = AVPlayerLooper(player: queue, templateItem: item)
    queue.play()
  }

  private func tearDownPlayer() {
    player?.pause()
    looper = nil
    player = nil
    playerLayer?.removeFromSuperlayer()
    playerLayer = nil
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window == nil {
      tearDownPlayer()
    } else {
      refreshImageContents()
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshImageContents()
  }

  private func refreshImageContents() {
    guard case .image(let image) = media else { return }
    imageLayer.contents = cgImage(from: image)
  }

  private func cgImage(from image: NSImage) -> CGImage? {
    var rect = NSRect(origin: .zero, size: image.size)
    var resolved: CGImage?
    effectiveAppearance.performAsCurrentDrawingAppearance {
      resolved = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
    return resolved
  }
}

@MainActor
private final class MosaicTourDotsView: NSView {
  var count = 0 { didSet { rebuild() } }
  var current = 0 { didSet { refresh() } }
  var tint: NSColor = .controlAccentColor { didSet { refresh() } }
  var trackTint: NSColor = .secondaryLabelColor { didSet { refresh() } }

  private var dots: [CALayer] = []
  private static let size: CGFloat = 6
  private static let activeWidth: CGFloat = 16
  private static let gap: CGFloat = 6

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var intrinsicContentSize: NSSize {
    guard count > 0 else { return NSSize(width: 0, height: Self.size) }
    let inactive = CGFloat(count - 1) * Self.size
    let gaps = CGFloat(count - 1) * Self.gap
    return NSSize(width: inactive + gaps + Self.activeWidth, height: Self.size)
  }

  private func rebuild() {
    dots.forEach { $0.removeFromSuperlayer() }
    dots = (0..<count).map { _ in
      let dot = CALayer()
      dot.cornerRadius = Self.size / 2
      layer?.addSublayer(dot)
      return dot
    }
    invalidateIntrinsicContentSize()
    refresh()
  }

  private func refresh() {
    var x: CGFloat = 0
    for (index, dot) in dots.enumerated() {
      let isCurrent = index == current
      let width = isCurrent ? Self.activeWidth : Self.size
      dot.frame = NSRect(x: x, y: 0, width: width, height: Self.size)
      dot.backgroundColor = (isCurrent ? tint : trackTint).cgColor
      x += width + Self.gap
    }
  }

  override func layout() {
    super.layout()
    refresh()
  }
}

@MainActor
public final class MosaicTourWindowController {
  private var window: NSWindow?
  private var delegate: WindowDelegate?

  public init() {}

  @discardableResult
  public func present(
    pages: [MosaicTourPage],
    theme: MosaicTheme = .standard,
    continueButtonTitle: String = "Continue",
    finishButtonTitle: String = "Done",
    onFinish: (() -> Void)? = nil,
    onClose: (() -> Void)? = nil
  ) -> NSWindow {
    if let existing = window {
      existing.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      return existing
    }

    let view = MosaicTourView(
      pages: pages,
      theme: theme,
      continueButtonTitle: continueButtonTitle,
      finishButtonTitle: finishButtonTitle
    )
    view.onFinish = { [weak self] in
      onFinish?()
      self?.close()
    }
    view.onClose = { [weak self] in
      onClose?()
      self?.close()
    }

    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: view.frame.size),
      styleMask: [.borderless, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = true
    window.isMovableByWindowBackground = true
    window.isReleasedWhenClosed = false
    window.level = .floating
    window.collectionBehavior = [.managed, .participatesInCycle, .fullScreenAuxiliary]
    window.contentView = view
    window.center()

    let delegate = WindowDelegate { [weak self] in
      self?.window = nil
      self?.delegate = nil
    }
    window.delegate = delegate
    self.delegate = delegate

    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    NSApp.activate(ignoringOtherApps: true)

    self.window = window
    return window
  }

  public func close() {
    window?.close()
    window = nil
    delegate = nil
  }

  private final class WindowDelegate: NSObject, NSWindowDelegate {
    private let onClose: () -> Void

    init(onClose: @escaping () -> Void) {
      self.onClose = onClose
    }

    func windowWillClose(_ notification: Notification) {
      onClose()
    }
  }
}
