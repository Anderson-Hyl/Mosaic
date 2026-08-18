import AppKit
import MosaicComponents
import MosaicCore

/// Compact title-bar caption between the title and the ⌘ badge.
///
/// Hidden at thumbnail and when the status has no tag (quiet / running).
/// Compression yields before the badge or the buttons.
@MainActor
final class TileAttentionTag: NSView {
  private let label = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard
  private var status: TileAttentionStatus = .quiet
  private var minuteTimer: Timer?

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = true
    label.font = .systemFont(ofSize: MosaicTheme.standard.fontSizeCaption, weight: .semibold)
    label.lineBreakMode = .byTruncatingTail
    label.maximumNumberOfLines = 1
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
      heightAnchor.constraint(equalToConstant: 18),
    ])
    setContentHuggingPriority(.required, for: .horizontal)
    setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    setAccessibilityElement(true)
    setAccessibilityRole(.staticText)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  var labelTextForTesting: String { label.stringValue }

  func apply(record: TileAttentionStore.Record?, now: Date, theme: MosaicTheme) {
    self.theme = theme
    status = record?.status ?? .quiet
    let text = record.flatMap { TileAttentionCopy.tag(for: $0, now: now) }
    label.stringValue = text ?? ""
    setAccessibilityLabel(text)
    isHidden = text == nil
    paint()
    refreshTimer(record: record)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    paint()
  }

  private func paint() {
    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusNested
      let fill: NSColor
      let ink: NSColor
      switch status {
      case .waiting:
        fill = theme.colors.waitingMuted
        ink = theme.colors.waiting
      case .succeeded:
        fill = theme.colors.succeededMuted
        ink = theme.colors.succeeded
      case .failed:
        fill = theme.colors.dangerMuted
        ink = theme.colors.danger
      default:
        fill = .clear
        ink = theme.colors.tertiaryText
      }
      layer?.backgroundColor = fill.cgColor
      label.textColor = ink
    }
  }

  private func refreshTimer(record: TileAttentionStore.Record?) {
    minuteTimer?.invalidate()
    minuteTimer = nil
    guard let record, record.status == .waiting || record.status == .succeeded else { return }
    let snapshot = record
    minuteTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        let text = TileAttentionCopy.tag(for: snapshot, now: Date())
        self.label.stringValue = text ?? ""
      }
    }
  }

  deinit {
    MainActor.assumeIsolated {
      minuteTimer?.invalidate()
    }
  }
}