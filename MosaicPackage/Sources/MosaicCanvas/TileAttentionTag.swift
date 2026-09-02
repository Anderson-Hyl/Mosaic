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
  private var displayedRecord: TileAttentionStore.Record?
  private var ageTimer: Timer?
  private var scheduledDelay: TimeInterval?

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

  var ageTimerIntervalForTesting: TimeInterval? { ageTimer == nil ? nil : scheduledDelay }

  func apply(record: TileAttentionStore.Record?, now: Date, theme: MosaicTheme) {
    let identityChanged =
      displayedRecord?.status != record?.status
      || displayedRecord?.updatedAt != record?.updatedAt
      || displayedRecord?.note != record?.note
    displayedRecord = record
    self.theme = theme
    status = record?.status ?? .quiet
    let text = record.flatMap { TileAttentionCopy.tag(for: $0, now: now) }
    label.stringValue = text ?? ""
    setAccessibilityLabel(text)
    isHidden = text == nil
    paint()
    if identityChanged || ageTimer == nil {
      restartAgeTimer(now: now)
    }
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

  private func restartAgeTimer(now: Date) {
    ageTimer?.invalidate()
    ageTimer = nil
    scheduledDelay = nil
    guard let record = displayedRecord, TileAttentionCopy.showsAge(record) else { return }
    let delay = TileAttentionCopy.nextUpdateDelay(since: record.updatedAt, now: now)
    let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
      Task { @MainActor in
        self?.tickAge()
      }
    }
    timer.tolerance = delay < 2 ? 0.02 : 0.2
    RunLoop.main.add(timer, forMode: .common)
    ageTimer = timer
    scheduledDelay = delay
  }

  private func tickAge() {
    ageTimer = nil
    guard let record = displayedRecord, TileAttentionCopy.showsAge(record) else { return }
    let now = Date()
    let text = TileAttentionCopy.tag(for: record, now: now)
    label.stringValue = text ?? ""
    setAccessibilityLabel(text)
    restartAgeTimer(now: now)
  }

  deinit {
    MainActor.assumeIsolated {
      ageTimer?.invalidate()
    }
  }
}