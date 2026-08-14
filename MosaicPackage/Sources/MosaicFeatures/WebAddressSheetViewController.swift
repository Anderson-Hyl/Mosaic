import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class WebAddressSheetViewController: MosaicSheetViewController {
  private let addressField = MosaicTextField(frame: .zero)
  private let addressLabel = NSTextField(labelWithString: "URL")

  private let onSubmit: (WebAddress) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    address: WebAddress?,
    onSubmit: @escaping (WebAddress) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "Open a page",
      subtitle: "The tile opens this page and keeps it as its homepage.",
      systemImage: "globe",
      width: 440,
      theme: theme
    )
    addressField.text = address?.contentValue ?? ""
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()

    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in
        self?.onCancelled()
      },
      confirm: .init(title: "Place page", style: .primary, isEnabledInitially: false) {
        [weak self] in
        self?.submit()
      }
    )
    addressField.onCommit = { [weak self] _ in self?.submit() }
    addressField.onChange = { [weak self] _ in self?.refreshConfirmState() }
    refreshConfirmState()
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    addressField.focus()
  }

  private func buildContent() {
    addressLabel.font = .systemFont(ofSize: 12, weight: .medium)
    addressLabel.translatesAutoresizingMaskIntoConstraints = false

    addressField.placeholder = "Enter a URL"
    addressField.theme = theme
    addressField.translatesAutoresizingMaskIntoConstraints = false

    contentView.addSubview(addressLabel)
    contentView.addSubview(addressField)

    NSLayoutConstraint.activate([
      addressLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      addressLabel.topAnchor.constraint(equalTo: contentView.topAnchor),

      addressField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      addressField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      addressField.topAnchor.constraint(equalTo: addressLabel.bottomAnchor, constant: 6),
      addressField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    applySheetColors()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    addressLabel.textColor = theme.colors.grayText
    addressField.theme = theme
  }

  private func parsedAddress() -> WebAddress? {
    WebAddress(addressField.text)
  }

  private func refreshConfirmState() {
    confirmButton?.isEnabled = parsedAddress() != nil
  }

  private func submit() {
    guard let address = parsedAddress() else { return }
    onSubmit(address)
  }
}
