import AppKit
import LocalAuthentication
import MosaicCanvas
import MosaicComponents
import MosaicCore

@MainActor
public final class MosaicLockOverlay: NSView {
  public var onUnlock: (() -> Void)?

  private let sceneView: NSView
  private let plate = NSView(frame: .zero)
  private let iconView = NSImageView(frame: .zero)
  private let prompt = NSTextField(labelWithString: "Mosaic is locked")
  private let hint = NSTextField(labelWithString: "Touch ID or password to continue")
  private let unlockButton: MosaicButton
  private var isAuthenticating = false

  public init(
    frame frameRect: NSRect,
    theme: MosaicTheme = .standard,
    visual: LockVisual = .digitalRain
  ) {
    var buttonTheme = theme
    buttonTheme.controlHeight = 36
    self.unlockButton = MosaicButton(title: "Unlock", systemImage: "lock.open", style: .primary)
    self.unlockButton.theme = buttonTheme
    switch visual {
    case .digitalRain:
      let rain = DigitalRainView(seed: 13)
      rain.setAnimating(true)
      self.sceneView = rain
    case .rain:
      let rain = ParticleHostView(effect: .rain, seed: 0x4C6F_636B_5261_696E)
      rain.setAnimating(true)
      self.sceneView = rain
    case .fire:
      let fire = ParticleHostView(effect: .fire)
      fire.setAnimating(true)
      self.sceneView = fire
    }
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor

    sceneView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(sceneView)

    plate.wantsLayer = true
    plate.layer?.cornerRadius = 18
    plate.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
    plate.layer?.borderWidth = 1
    plate.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
    plate.translatesAutoresizingMaskIntoConstraints = false
    addSubview(plate)

    iconView.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Locked")
    iconView.symbolConfiguration = .init(pointSize: 28, weight: .semibold)
    iconView.contentTintColor = .white
    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    plate.addSubview(iconView)

    prompt.font = .systemFont(ofSize: 28, weight: .semibold)
    prompt.textColor = .white
    prompt.alignment = .center
    prompt.translatesAutoresizingMaskIntoConstraints = false
    plate.addSubview(prompt)

    hint.font = .systemFont(ofSize: 13, weight: .regular)
    hint.textColor = NSColor.white.withAlphaComponent(0.72)
    hint.alignment = .center
    hint.translatesAutoresizingMaskIntoConstraints = false
    plate.addSubview(hint)

    unlockButton.onActivate = { [weak self] in self?.authenticate() }
    unlockButton.translatesAutoresizingMaskIntoConstraints = false
    plate.addSubview(unlockButton)

    NSLayoutConstraint.activate([
      sceneView.leadingAnchor.constraint(equalTo: leadingAnchor),
      sceneView.trailingAnchor.constraint(equalTo: trailingAnchor),
      sceneView.topAnchor.constraint(equalTo: topAnchor),
      sceneView.bottomAnchor.constraint(equalTo: bottomAnchor),

      plate.centerXAnchor.constraint(equalTo: centerXAnchor),
      plate.centerYAnchor.constraint(equalTo: centerYAnchor),
      plate.widthAnchor.constraint(equalToConstant: 360),

      iconView.topAnchor.constraint(equalTo: plate.topAnchor, constant: 28),
      iconView.centerXAnchor.constraint(equalTo: plate.centerXAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 32),
      iconView.heightAnchor.constraint(equalToConstant: 32),

      prompt.leadingAnchor.constraint(equalTo: plate.leadingAnchor, constant: 24),
      prompt.trailingAnchor.constraint(equalTo: plate.trailingAnchor, constant: -24),
      prompt.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 14),

      hint.leadingAnchor.constraint(equalTo: plate.leadingAnchor, constant: 24),
      hint.trailingAnchor.constraint(equalTo: plate.trailingAnchor, constant: -24),
      hint.topAnchor.constraint(equalTo: prompt.bottomAnchor, constant: 8),

      unlockButton.centerXAnchor.constraint(equalTo: plate.centerXAnchor),
      unlockButton.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 20),
      unlockButton.widthAnchor.constraint(equalToConstant: 180),
      unlockButton.bottomAnchor.constraint(equalTo: plate.bottomAnchor, constant: -28),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }
  public override var acceptsFirstResponder: Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    let hit = super.hitTest(point)
    if hit === plate || hit === iconView || hit === prompt || hit === hint {
      return self
    }
    return hit
  }

  public override func mouseDown(with event: NSEvent) {
    authenticate()
  }

  public override func keyDown(with event: NSEvent) {
    if event.charactersIgnoringModifiers == "\r" || event.charactersIgnoringModifiers == " " {
      authenticate()
      return
    }
    super.keyDown(with: event)
  }

  public func authenticate() {
    guard !isAuthenticating else { return }
    isAuthenticating = true
    let context = LAContext()
    var error: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
      isAuthenticating = false
      onUnlock?()
      return
    }
    context.evaluatePolicy(
      .deviceOwnerAuthentication,
      localizedReason: "Unlock Mosaic"
    ) { [weak self] success, _ in
      Task { @MainActor in
        self?.isAuthenticating = false
        if success {
          self?.onUnlock?()
        }
      }
    }
  }
}
