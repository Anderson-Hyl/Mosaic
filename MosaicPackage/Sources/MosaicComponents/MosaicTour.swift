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
  public enum ArtworkStyle { case framed, layered }
  public var media: MosaicTourMedia?
  public var title: String
  public var body: String
  public var artworkStyle: ArtworkStyle

  public init(
    media: MosaicTourMedia?, title: String, body: String, artworkStyle: ArtworkStyle = .framed
  ) {
    self.media = media
    self.title = title
    self.body = body
    self.artworkStyle = artworkStyle
  }
}

/// A quiet stage for the complete artwork, followed by one centered reading
/// column. The window is sized once to the longest page so paging never moves
/// the primary action or clips a longer translation.
@MainActor
public final class MosaicTourView: NSView {
  /// Source artwork size. The stage fits this aspect ratio without cropping.
  public static let mediaSize = NSSize(width: 660, height: 412)

  public var onFinish: (() -> Void)?
  public var onClose: (() -> Void)?

  private let pages: [MosaicTourPage]
  private let theme: MosaicTheme
  private let continueTitle: String
  private let finishTitle: String

  private let stage: MosaicTourBackdropView
  private let mediaWell = MosaicTourMediaView(frame: .zero)
  private let panel = NSView(frame: .zero)
  private let headingLabel = NSTextField(labelWithString: "Mosaic · Quick tour")
  private let titleLabel = NSTextField(wrappingLabelWithString: "")
  private let bodyLabel = NSTextField(wrappingLabelWithString: "")
  private let keyboardHint = NSTextField(labelWithString: "← → to explore  ·  Return to continue")
  private let dots = MosaicTourDotsView(frame: .zero)
  private let backButton = MosaicGlyphButton(
    systemImage: "chevron.left", accessibilityLabel: "Previous page",
    size: .large, chrome: .floating, toolTip: "Previous page (←)"
  )
  private let closeButton = MosaicGlyphButton(
    systemImage: "xmark", accessibilityLabel: "Close tour",
    size: .large, chrome: .floating, toolTip: "Close tour (Esc)"
  )
  private let advanceButton = MosaicButton(title: "Continue", style: .primary)
  private var index = 0

  public init(
    pages: [MosaicTourPage],
    theme: MosaicTheme,
    continueButtonTitle: String = "Continue",
    finishButtonTitle: String = "Done"
  ) {
    self.pages = pages
    self.theme = theme
    self.stage = MosaicTourBackdropView(theme: theme)
    self.continueTitle = continueButtonTitle
    self.finishTitle = finishButtonTitle
    super.init(frame: NSRect(origin: .zero, size: Self.contentSize(pages: pages, theme: theme)))
    build()
    showPage(at: 0, animated: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func build() {
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusLarge
    layer?.masksToBounds = true
    layer?.borderWidth = 1

    stage.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stage)

    mediaWell.layer?.cornerRadius = theme.cornerRadiusMedium
    mediaWell.layer?.borderWidth = 1
    mediaWell.translatesAutoresizingMaskIntoConstraints = false
    stage.addSubview(mediaWell)

    headingLabel.font = theme.fontCaptionSemibold
    headingLabel.alignment = .center
    headingLabel.translatesAutoresizingMaskIntoConstraints = false
    stage.addSubview(headingLabel)

    closeButton.theme = theme
    closeButton.onActivate = { [weak self] in self?.onClose?() }
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    stage.addSubview(closeButton)

    backButton.theme = theme
    backButton.onActivate = { [weak self] in self?.stepBack() }
    backButton.translatesAutoresizingMaskIntoConstraints = false
    stage.addSubview(backButton)

    panel.wantsLayer = true
    panel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(panel)

    titleLabel.font = theme.fontDisplay
    titleLabel.alignment = .center
    titleLabel.maximumNumberOfLines = 0
    titleLabel.wantsLayer = true
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(titleLabel)

    bodyLabel.font = theme.fontMenu
    bodyLabel.alignment = .center
    bodyLabel.maximumNumberOfLines = 0
    bodyLabel.wantsLayer = true
    bodyLabel.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(bodyLabel)

    dots.pageTitles = pages.map(\.title)
    dots.onSelect = { [weak self] in self?.showPage(at: $0) }
    dots.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(dots)

    var actionTheme = theme
    actionTheme.controlHeight = Self.actionHeight
    actionTheme.cornerRadiusSmall = theme.cornerRadiusLarge
    actionTheme.fontSizeBody = theme.fontSizeHeadline
    advanceButton.theme = actionTheme
    advanceButton.onActivate = { [weak self] in self?.stepForward() }
    advanceButton.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(advanceButton)

    keyboardHint.font = theme.fontCaption
    keyboardHint.alignment = .center
    keyboardHint.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(keyboardHint)

    let inset = Self.panelInset
    NSLayoutConstraint.activate([
      stage.topAnchor.constraint(equalTo: topAnchor),
      stage.leadingAnchor.constraint(equalTo: leadingAnchor),
      stage.trailingAnchor.constraint(equalTo: trailingAnchor),
      stage.heightAnchor.constraint(equalToConstant: Self.stageHeight),

      headingLabel.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
      headingLabel.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
      headingLabel.leadingAnchor.constraint(
        greaterThanOrEqualTo: backButton.trailingAnchor, constant: inset),
      headingLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: closeButton.leadingAnchor, constant: -inset),
      backButton.topAnchor.constraint(equalTo: stage.topAnchor, constant: theme.spacingM),
      backButton.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: inset),
      closeButton.topAnchor.constraint(equalTo: backButton.topAnchor),
      closeButton.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -inset),

      mediaWell.topAnchor.constraint(equalTo: stage.topAnchor, constant: Self.mediaTop),
      mediaWell.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: inset),
      mediaWell.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -inset),
      mediaWell.heightAnchor.constraint(equalToConstant: Self.displayedMediaHeight),

      panel.topAnchor.constraint(equalTo: stage.bottomAnchor),
      panel.leadingAnchor.constraint(equalTo: leadingAnchor),
      panel.trailingAnchor.constraint(equalTo: trailingAnchor),
      panel.bottomAnchor.constraint(equalTo: bottomAnchor),

      dots.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
      dots.topAnchor.constraint(equalTo: panel.topAnchor),
      titleLabel.topAnchor.constraint(equalTo: dots.bottomAnchor, constant: theme.spacingS),
      titleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: Self.textInset),
      titleLabel.trailingAnchor.constraint(
        equalTo: panel.trailingAnchor, constant: -Self.textInset),
      bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: theme.spacingS),
      bodyLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      bodyLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),

      advanceButton.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
      advanceButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
      advanceButton.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.leadingAnchor),
      advanceButton.trailingAnchor.constraint(lessThanOrEqualTo: titleLabel.trailingAnchor),
      advanceButton.topAnchor.constraint(
        greaterThanOrEqualTo: bodyLabel.bottomAnchor, constant: inset),
      advanceButton.bottomAnchor.constraint(
        equalTo: keyboardHint.topAnchor, constant: -theme.spacingM),
      keyboardHint.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
      keyboardHint.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -inset),
    ])
    refreshInk()
  }

  public override var isFlipped: Bool { true }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshInk()
  }

  private func refreshInk() {
    withEffectiveAppearance {
      let colors = theme.colors
      layer?.backgroundColor = colors.sheetBackground.cgColor
      layer?.borderColor = colors.sheetHairline.cgColor
      let layered = pages.indices.contains(index) && pages[index].artworkStyle == .layered
      mediaWell.layer?.backgroundColor =
        layered ? NSColor.clear.cgColor : colors.canvasBackground.cgColor
      mediaWell.layer?.borderWidth = layered ? 0 : 1
      mediaWell.layer?.borderColor = colors.sheetHairline.cgColor
      headingLabel.textColor = colors.grayText
      titleLabel.textColor = colors.text
      bodyLabel.textColor = colors.grayText
      keyboardHint.textColor = colors.grayText
      dots.tint = colors.accent
      dots.trackTint = colors.grayText.withAlphaComponent(theme.alphaStroke)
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
    showPage(at: index + 1)
  }

  public func stepBack() {
    guard index > 0 else { return }
    showPage(at: index - 1)
  }

  /// Used by both sequential navigation and the page indicator.
  public func showPage(at next: Int, animated: Bool = true) {
    guard pages.indices.contains(next) else { return }
    let animate =
      animated && next != index && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    index = next
    let page = pages[next]
    refreshInk()
    mediaWell.apply(page.media, animated: animate)
    dots.select(next, animated: animate)
    backButton.isHidden = next == 0
    advanceButton.title = isOnLastPage ? finishTitle : continueTitle
    keyboardHint.stringValue =
      isOnLastPage
      ? "← → to explore  ·  Return to finish"
      : "← → to explore  ·  Return to continue"

    // Update the model immediately; keyed transitions never queue stale text
    // assignments when someone pages faster than the animation duration.
    titleLabel.stringValue = page.title
    bodyLabel.stringValue = page.body
    MosaicTourTransition.apply(to: titleLabel.layer, animated: animate)
    MosaicTourTransition.apply(to: bodyLabel.layer, animated: animate)
    setAccessibilityLabel("Page \(next + 1) of \(pages.count): \(page.title)")
  }

  // MARK: - Keys

  public override var acceptsFirstResponder: Bool { true }

  public override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 53:
      onClose?()
    case 123:
      stepBack()
    case 124:
      // Browsing to the right must not dismiss the last page.
      if !isOnLastPage { stepForward() }
    case 36, 76, 49:
      stepForward()
    case 48:
      if event.modifierFlags.contains(.shift) {
        window?.selectPreviousKeyView(self)
      } else {
        window?.selectNextKeyView(self)
      }
    default:
      super.keyDown(with: event)
    }
  }

  var advanceTitleForTesting: String { advanceButton.title }
  var isBackVisibleForTesting: Bool { !backButton.isHidden }
  var isCloseVisibleForTesting: Bool { !closeButton.isHidden }
  var titleTextForTesting: String { titleLabel.stringValue }
  var bodyTextForTesting: String { bodyLabel.stringValue }
  var dotCountForTesting: Int { dots.pageTitles.count }
  var mediaFrameForTesting: NSRect { convert(mediaWell.bounds, from: mediaWell) }
  var actionFrameForTesting: NSRect { convert(advanceButton.bounds, from: advanceButton) }
  var bodyFrameForTesting: NSRect { convert(bodyLabel.bounds, from: bodyLabel) }

  // MARK: - Sizing

  static let panelInset: CGFloat = 24
  static let textInset: CGFloat = 48
  static let mediaTop: CGFloat = 52
  static let actionHeight: CGFloat = 40
  static var displayedMediaHeight: CGFloat {
    (mediaSize.width - panelInset * 2) * mediaSize.height / mediaSize.width
  }
  static var stageHeight: CGFloat { mediaTop + displayedMediaHeight + 12 }

  public static func contentSize(pages: [MosaicTourPage], theme: MosaicTheme) -> NSSize {
    let textWidth = mediaSize.width - textInset * 2
    let tallest =
      pages.map { page in
        height(of: page.title, font: theme.fontDisplay, width: textWidth)
          + theme.spacingS + height(of: page.body, font: theme.fontMenu, width: textWidth)
      }.max() ?? 0
    let hintHeight = height(of: "Return to continue", font: theme.fontCaption, width: textWidth)
    return NSSize(
      width: mediaSize.width,
      height: ceil(
        stageHeight + MosaicTourDotsView.hitSize + theme.spacingS + tallest
          + panelInset + actionHeight + theme.spacingM + hintHeight + panelInset)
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
    // NSTextField includes cell insets in addition to the glyph bounds.
    return ceil(rect.height) + 2
  }
}

@MainActor
private enum MosaicTourTransition {
  static func apply(to layer: CALayer?, animated: Bool) {
    layer?.removeAnimation(forKey: "tourPage")
    guard animated else { return }
    let transition = CATransition()
    transition.type = .fade
    transition.duration = 0.25
    transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    layer?.add(transition, forKey: "tourPage")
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
    CATransaction.setDisableActions(true)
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
    MosaicTourTransition.apply(to: layer, animated: animated)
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
  var pageTitles: [String] = [] { didSet { rebuild() } }
  var tint: NSColor = .controlAccentColor { didSet { refresh() } }
  var trackTint: NSColor = .secondaryLabelColor { didSet { refresh() } }
  var onSelect: ((Int) -> Void)?
  private var current = 0
  private var buttons: [NSButton] = []
  private var dots: [CALayer] = []
  static let hitSize: CGFloat = 28
  private static let dotSize: CGFloat = 6

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var intrinsicContentSize: NSSize {
    NSSize(width: CGFloat(pageTitles.count) * Self.hitSize, height: Self.hitSize)
  }

  func select(_ index: Int, animated: Bool) {
    current = index
    refresh(animated: animated)
  }

  private func rebuild() {
    buttons.forEach { $0.removeFromSuperview() }
    buttons = []
    dots = []
    for (index, title) in pageTitles.enumerated() {
      let button = NSButton(title: "", target: self, action: #selector(pickPage(_:)))
      button.tag = index
      button.isBordered = false
      button.wantsLayer = true
      button.setAccessibilityLabel("Page \(index + 1) of \(pageTitles.count): \(title)")
      button.toolTip = title
      addSubview(button)
      buttons.append(button)
      let dot = CALayer()
      dot.cornerRadius = Self.dotSize / 2
      button.layer?.addSublayer(dot)
      dots.append(dot)
    }
    invalidateIntrinsicContentSize()
    needsLayout = true
    refresh()
  }

  @objc private func pickPage(_ sender: NSButton) {
    onSelect?(sender.tag)
  }

  private func refresh(animated: Bool = false) {
    CATransaction.begin()
    CATransaction.setDisableActions(!animated)
    CATransaction.setAnimationDuration(0.25)
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
    for (index, dot) in dots.enumerated() {
      let isCurrent = index == current
      let width: CGFloat = isCurrent ? 18 : Self.dotSize
      dot.frame = NSRect(
        x: (Self.hitSize - width) / 2, y: (Self.hitSize - Self.dotSize) / 2,
        width: width, height: Self.dotSize
      )
      dot.backgroundColor = (isCurrent ? tint : trackTint).cgColor
      buttons[index].setAccessibilityValue(isCurrent ? "Current page" : "")
    }
    CATransaction.commit()
  }

  override func layout() {
    super.layout()
    for (index, button) in buttons.enumerated() {
      button.frame = NSRect(
        x: CGFloat(index) * Self.hitSize, y: 0, width: Self.hitSize, height: Self.hitSize)
    }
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

    let window = TourWindow(
      contentRect: NSRect(origin: .zero, size: view.frame.size),
      styleMask: [.borderless, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    window.title = "Mosaic Tour"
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

  private final class TourWindow: NSWindow {
    override var canBecomeKey: Bool { true }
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
