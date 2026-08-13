import AppKit
import LocalAuthentication
import MosaicCanvas

@MainActor
public final class MosaicLockOverlay: NSView {
  public var onUnlock: (() -> Void)?

  private let rainView = DigitalRainView(seed: 13)
  private let prompt = NSTextField(labelWithString: "Mosaic is locked")
  private let button = NSButton(title: "Unlock", target: nil, action: nil)
  private var isAuthenticating = false

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor

    rainView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(rainView)

    prompt.font = .systemFont(ofSize: 15, weight: .medium)
    prompt.textColor = NSColor.white.withAlphaComponent(0.86)
    prompt.alignment = .center
    prompt.translatesAutoresizingMaskIntoConstraints = false
    addSubview(prompt)

    button.bezelStyle = .flexiblePush
    button.target = self
    button.action = #selector(unlock)
    button.translatesAutoresizingMaskIntoConstraints = false
    addSubview(button)

    NSLayoutConstraint.activate([
      rainView.leadingAnchor.constraint(equalTo: leadingAnchor),
      rainView.trailingAnchor.constraint(equalTo: trailingAnchor),
      rainView.topAnchor.constraint(equalTo: topAnchor),
      rainView.bottomAnchor.constraint(equalTo: bottomAnchor),
      prompt.centerXAnchor.constraint(equalTo: centerXAnchor),
      prompt.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -24),
      button.centerXAnchor.constraint(equalTo: centerXAnchor),
      button.topAnchor.constraint(equalTo: prompt.bottomAnchor, constant: 12),
    ])
    rainView.setAnimating(true)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }

  @objc public func unlock() {
    authenticate()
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
