import AppKit
import MosaicComponents
import MosaicCore

/// The left Hero Chamber of the Agent Identity Studio: houses the 160x160
/// hero avatar viewport with its radiance glow, the seed shuffle and edit pill,
/// and the in-situ workspace preview card.
@MainActor
final class AgentHeroChamberView: NSView {
  var profile: AgentProfile {
    didSet { refresh() }
  }

  var theme: MosaicTheme = .standard {
    didSet {
      seedField.theme = theme
      refresh()
    }
  }

  var isCreatingNew: Bool = false {
    didSet { refresh() }
  }

  let seedField = AgentSeedField(frame: .zero)

  private let heroViewport = NSView(frame: .zero)
  private let radialGlowLayer = CAGradientLayer()
  private let statusBadge = NSView(frame: .zero)
  private let badgeDot = NSView(frame: .zero)
  private let badgeText = NSTextField(labelWithString: "ACTIVE")
  private let heroAvatar = AgentAvatarView(frame: .zero)

  private let insituBox = NSView(frame: .zero)
  private let insituTitle = NSTextField(labelWithString: "IN-SITU PREVIEW · LIVE WORKSPACE")
  private let insituCard = NSView(frame: .zero)
  private let insituAvatar = AgentAvatarView(frame: .zero)
  private let insituNameLabel = NSTextField(labelWithString: "")
  private let insituStatusLabel = NSTextField(labelWithString: "Idle · Ready")
  private let insituBubble = NSView(frame: .zero)
  private let insituBubbleAccent = NSView(frame: .zero)
  private let insituBubbleText = NSTextField(labelWithString: "")

  init(profile: AgentProfile, theme: MosaicTheme) {
    self.profile = profile
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    buildHierarchy()
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func buildHierarchy() {
    // 1. Hero Viewport
    heroViewport.wantsLayer = true
    heroViewport.layer?.masksToBounds = true
    heroViewport.translatesAutoresizingMaskIntoConstraints = false

    radialGlowLayer.type = .radial
    radialGlowLayer.startPoint = CGPoint(x: 0.5, y: 0.48)
    radialGlowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
    heroViewport.layer?.addSublayer(radialGlowLayer)

    // Status Badge
    statusBadge.wantsLayer = true
    statusBadge.translatesAutoresizingMaskIntoConstraints = false
    badgeDot.wantsLayer = true
    badgeDot.translatesAutoresizingMaskIntoConstraints = false
    badgeText.translatesAutoresizingMaskIntoConstraints = false

    statusBadge.addSubview(badgeDot)
    statusBadge.addSubview(badgeText)
    heroViewport.addSubview(statusBadge)

    // Hero Avatar View
    heroAvatar.showsWell = false
    heroAvatar.translatesAutoresizingMaskIntoConstraints = false
    heroViewport.addSubview(heroAvatar)

    // 2. Seed Field
    seedField.translatesAutoresizingMaskIntoConstraints = false

    // 3. In-Situ Preview Box
    insituBox.translatesAutoresizingMaskIntoConstraints = false
    insituTitle.translatesAutoresizingMaskIntoConstraints = false
    insituCard.wantsLayer = true
    insituCard.translatesAutoresizingMaskIntoConstraints = false

    insituAvatar.showsWell = true
    insituAvatar.translatesAutoresizingMaskIntoConstraints = false
    insituNameLabel.translatesAutoresizingMaskIntoConstraints = false
    insituNameLabel.lineBreakMode = .byTruncatingTail
    insituStatusLabel.translatesAutoresizingMaskIntoConstraints = false

    insituBubble.wantsLayer = true
    insituBubble.translatesAutoresizingMaskIntoConstraints = false
    insituBubbleAccent.wantsLayer = true
    insituBubbleAccent.translatesAutoresizingMaskIntoConstraints = false
    insituBubbleText.lineBreakMode = .byTruncatingTail
    insituBubbleText.maximumNumberOfLines = 2
    insituBubbleText.translatesAutoresizingMaskIntoConstraints = false

    let topRow = NSStackView(views: [insituAvatar, insituNameLabel, insituStatusLabel])
    topRow.orientation = .horizontal
    topRow.alignment = .centerY
    topRow.spacing = 8
    topRow.translatesAutoresizingMaskIntoConstraints = false

    insituBubble.addSubview(insituBubbleAccent)
    insituBubble.addSubview(insituBubbleText)

    insituCard.addSubview(topRow)
    insituCard.addSubview(insituBubble)

    insituBox.addSubview(insituTitle)
    insituBox.addSubview(insituCard)

    addSubview(heroViewport)
    addSubview(seedField)
    addSubview(insituBox)

    NSLayoutConstraint.activate([
      // Hero Viewport (square aspect ratio)
      heroViewport.leadingAnchor.constraint(equalTo: leadingAnchor),
      heroViewport.trailingAnchor.constraint(equalTo: trailingAnchor),
      heroViewport.topAnchor.constraint(equalTo: topAnchor),
      heroViewport.heightAnchor.constraint(equalTo: heroViewport.widthAnchor),

      // Status Badge top-left
      statusBadge.leadingAnchor.constraint(equalTo: heroViewport.leadingAnchor, constant: 12),
      statusBadge.topAnchor.constraint(equalTo: heroViewport.topAnchor, constant: 12),
      badgeDot.leadingAnchor.constraint(equalTo: statusBadge.leadingAnchor, constant: 6),
      badgeDot.centerYAnchor.constraint(equalTo: statusBadge.centerYAnchor),
      badgeDot.widthAnchor.constraint(equalToConstant: 6),
      badgeDot.heightAnchor.constraint(equalToConstant: 6),
      badgeText.leadingAnchor.constraint(equalTo: badgeDot.trailingAnchor, constant: 5),
      badgeText.trailingAnchor.constraint(equalTo: statusBadge.trailingAnchor, constant: -6),
      badgeText.centerYAnchor.constraint(equalTo: statusBadge.centerYAnchor),
      statusBadge.heightAnchor.constraint(equalToConstant: 22),

      // Hero Avatar in center
      heroAvatar.centerXAnchor.constraint(equalTo: heroViewport.centerXAnchor),
      heroAvatar.centerYAnchor.constraint(equalTo: heroViewport.centerYAnchor),
      heroAvatar.widthAnchor.constraint(equalToConstant: 160),
      heroAvatar.heightAnchor.constraint(equalToConstant: 160),

      // Seed Action Bar
      seedField.leadingAnchor.constraint(equalTo: leadingAnchor),
      seedField.trailingAnchor.constraint(equalTo: trailingAnchor),
      seedField.topAnchor.constraint(equalTo: heroViewport.bottomAnchor, constant: 14),

      // In-Situ Preview
      insituBox.leadingAnchor.constraint(equalTo: leadingAnchor),
      insituBox.trailingAnchor.constraint(equalTo: trailingAnchor),
      insituBox.topAnchor.constraint(equalTo: seedField.bottomAnchor, constant: 20),
      insituBox.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),

      insituTitle.leadingAnchor.constraint(equalTo: insituBox.leadingAnchor),
      insituTitle.trailingAnchor.constraint(equalTo: insituBox.trailingAnchor),
      insituTitle.topAnchor.constraint(equalTo: insituBox.topAnchor),

      insituCard.leadingAnchor.constraint(equalTo: insituBox.leadingAnchor),
      insituCard.trailingAnchor.constraint(equalTo: insituBox.trailingAnchor),
      insituCard.topAnchor.constraint(equalTo: insituTitle.bottomAnchor, constant: 8),
      insituCard.bottomAnchor.constraint(equalTo: insituBox.bottomAnchor),

      topRow.leadingAnchor.constraint(equalTo: insituCard.leadingAnchor, constant: 10),
      topRow.trailingAnchor.constraint(equalTo: insituCard.trailingAnchor, constant: -10),
      topRow.topAnchor.constraint(equalTo: insituCard.topAnchor, constant: 10),

      insituAvatar.widthAnchor.constraint(equalToConstant: 22),
      insituAvatar.heightAnchor.constraint(equalToConstant: 22),

      insituBubble.leadingAnchor.constraint(equalTo: insituCard.leadingAnchor, constant: 10),
      insituBubble.trailingAnchor.constraint(equalTo: insituCard.trailingAnchor, constant: -10),
      insituBubble.topAnchor.constraint(equalTo: topRow.bottomAnchor, constant: 8),
      insituBubble.bottomAnchor.constraint(equalTo: insituCard.bottomAnchor, constant: -10),

      insituBubbleAccent.leadingAnchor.constraint(equalTo: insituBubble.leadingAnchor),
      insituBubbleAccent.topAnchor.constraint(equalTo: insituBubble.topAnchor),
      insituBubbleAccent.bottomAnchor.constraint(equalTo: insituBubble.bottomAnchor),
      insituBubbleAccent.widthAnchor.constraint(equalToConstant: 2.5),

      insituBubbleText.leadingAnchor.constraint(equalTo: insituBubbleAccent.trailingAnchor, constant: 8),
      insituBubbleText.trailingAnchor.constraint(equalTo: insituBubble.trailingAnchor, constant: -8),
      insituBubbleText.topAnchor.constraint(equalTo: insituBubble.topAnchor, constant: 7),
      insituBubbleText.bottomAnchor.constraint(equalTo: insituBubble.bottomAnchor, constant: -7),
    ])
  }

  override func layout() {
    super.layout()
    radialGlowLayer.frame = heroViewport.bounds
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  func refresh() {
    heroAvatar.profile = profile
    heroAvatar.theme = theme

    insituAvatar.profile = profile
    insituAvatar.theme = theme

    if isCreatingNew {
      badgeText.stringValue = "NEW DRAFT"
      if profile.name.isEmpty {
        insituNameLabel.stringValue = "New Agent"
        insituStatusLabel.stringValue = "Drafting..."
        insituBubbleText.stringValue = "Assign a callsign and silhouette to bring this collaborator to life."
      } else {
        insituNameLabel.stringValue = profile.name
        insituStatusLabel.stringValue = "Ready to Create"
        insituBubbleText.stringValue = profile.instructions.isEmpty
          ? "Ready to join the workspace with \(profile.faceStyle.title) chassis."
          : "\"\(profile.instructions)\""
      }
    } else {
      badgeText.stringValue = "ACTIVE"
      insituNameLabel.stringValue = profile.name.isEmpty ? "Agent" : profile.name
      insituStatusLabel.stringValue = "Idle · Ready"
      let quote = profile.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
      if quote.isEmpty {
        insituBubbleText.stringValue = "Reviewed workspace changes; ready to execute next task..."
      } else {
        insituBubbleText.stringValue = "\"\(quote)\""
      }
    }

    insituNameLabel.font = theme.fontSemibold
    insituNameLabel.textColor = theme.colors.text

    insituStatusLabel.font = theme.fontMonoCaption
    insituStatusLabel.textColor = isCreatingNew && profile.name.isEmpty ? theme.colors.warning : theme.colors.grayText

    insituBubbleText.font = theme.fontCaption
    insituBubbleText.textColor = theme.colors.grayText

    insituTitle.font = theme.fontMonoCaptionMedium
    insituTitle.textColor = theme.colors.grayText

    let accent = MosaicPalette.color(profile.color.rgba)
    seedField.accentColor = accent

    withEffectiveAppearance {
      let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      let alpha: CGFloat = isDark ? 0.32 : 0.18

      heroViewport.layer?.cornerRadius = theme.cornerRadiusLarge
      heroViewport.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      heroViewport.layer?.borderWidth = 1
      heroViewport.layer?.borderColor = theme.colors.subtleBorder.cgColor

      radialGlowLayer.colors = [
        accent.withAlphaComponent(alpha).cgColor,
        NSColor.clear.cgColor,
      ]

      statusBadge.layer?.cornerRadius = 6
      statusBadge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.4).cgColor
      statusBadge.layer?.borderWidth = 1
      statusBadge.layer?.borderColor = isCreatingNew
        ? accent.withAlphaComponent(0.4).cgColor
        : NSColor.white.withAlphaComponent(0.12).cgColor

      badgeDot.layer?.cornerRadius = 3
      badgeDot.layer?.backgroundColor = accent.cgColor
      badgeDot.layer?.shadowColor = accent.cgColor
      badgeDot.layer?.shadowOpacity = 0.8
      badgeDot.layer?.shadowRadius = 4
      badgeDot.layer?.shadowOffset = .zero

      badgeText.font = theme.fontMonoCaptionMedium
      badgeText.textColor = .white

      insituCard.layer?.cornerRadius = theme.cornerRadiusSmall
      insituCard.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      insituCard.layer?.borderWidth = 1
      insituCard.layer?.borderColor = theme.colors.subtleBorder.cgColor

      insituBubble.layer?.cornerRadius = theme.cornerRadiusSmall
      insituBubble.layer?.backgroundColor = theme.colors.sheetBackground.cgColor
      insituBubbleAccent.layer?.backgroundColor = accent.cgColor
    }
  }
}
