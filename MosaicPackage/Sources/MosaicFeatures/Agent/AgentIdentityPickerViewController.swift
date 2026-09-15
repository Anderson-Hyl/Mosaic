import AppKit
import MosaicComponents
import MosaicCore

/// Agent Identity Studio: A unified two-column workspace sheet.
/// - Left column: Hero Chamber featuring the 160x160 avatar viewport with
///   dynamic identity radiance, seed shuffle action bar, and in-situ preview.
/// - Right column: Inspector Panel with callsign & role chips, 3x2 chassis archetype
///   grid, color radiance palette, and expandable working instructions.
@MainActor
final class AgentIdentityPickerViewController: MosaicSheetViewController {
  private static let panelWidth: CGFloat = 880

  private struct ArchetypeSpec {
    let style: RobotFaceStyle
    let caption: String
    let detail: String
  }

  private static let archetypes: [ArchetypeSpec] = [
    .init(style: .classic, caption: "Classic", detail: "Dual ear sensors · Stable base"),
    .init(style: .visor, caption: "Visor", detail: "Panoramic optic lens"),
    .init(style: .cyclops, caption: "Cyclops", detail: "Focused single-eye core"),
    .init(style: .cat, caption: "Cat", detail: "Nimble cat ears & whiskers"),
    .init(style: .satellite, caption: "Satellite", detail: "Dual lateral expansion panels"),
    .init(style: .arcade, caption: "Arcade", detail: "Retro console suspended deck"),
  ]

  private let profiles: [AgentProfile]
  private var draft: AgentProfile
  private var isCreatingNew: Bool = false
  private let onSubmit: (AgentProfile) throws -> Void
  private let onCancelled: () -> Void
  private let tile: CanvasNode?
  private let onRemove: (() -> Void)?

  private var familyCards: [AgentFaceCard] = []
  private var identityPills: [AgentIdentityPill] = []
  private var colorButtons: [AccentSwatchButton] = []

  private let heroChamber: AgentHeroChamberView
  private let verticalDivider = NSView(frame: .zero)
  private let nameField = MosaicTextField(frame: .zero)
  private let colorNameLabel = NSTextField(labelWithString: "")

  private let modeBanner = NSView(frame: .zero)
  private let modeBannerIcon = NSTextField(labelWithString: "✦")
  private let modeBannerTitle = NSTextField(labelWithString: "CREATING NEW AGENT IDENTITY")
  private let modeBannerBody = NSTextField(wrappingLabelWithString: "Drafting a new agent from scratch. Enter a unique callsign, pick an archetype, and choose an accent.")

  private let instructionsView = NSTextView()
  private let instructionsScroll = NSScrollView()
  private let instructionsContainer = NSStackView()
  private let instructionsToggle = MosaicButton(
    title: "Working instructions (optional)", systemImage: "chevron.right", style: .plain)
  private let instructionsLabel = NSTextField(labelWithString: "Working instructions")
  private var showsInstructions = false

  private let noteLabel = NSTextField(wrappingLabelWithString: "")
  private let errorLabel = NSTextField(wrappingLabelWithString: "")
  private var labels: [NSTextField] = []
  private var headings: [NSTextField] = []

  init(theme: MosaicTheme, profiles: [AgentProfile], tile: CanvasNode? = nil,
    onSubmit: @escaping (AgentProfile) throws -> Void, onCancel: @escaping () -> Void,
    onRemove: (() -> Void)? = nil) {
    var choices = profiles
    if let current = tile?.effectiveProfile {
      if let index = choices.firstIndex(where: { $0.id == current.id }) { choices[index] = current }
      else { choices.append(current) }
    }
    self.profiles = choices
    self.tile = tile
    self.onRemove = onRemove
    let initialDraft = tile?.effectiveProfile ?? choices.first ?? AgentProfile(name: "")
    self.draft = initialDraft
    self.isCreatingNew = tile?.effectiveProfile == nil && choices.isEmpty
    self.heroChamber = AgentHeroChamberView(profile: initialDraft, theme: theme)
    self.onSubmit = onSubmit
    self.onCancelled = onCancel

    super.init(
      title: tile == nil ? "Agent Identity Studio" : "Choose a profile",
      subtitle: tile?.title ?? "Shape and configure your collaborator identity.",
      systemImage: "cpu", symbolPointSize: 18, artworkSize: 32,
      width: Self.panelWidth, theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()
    setHeaderPills()
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in self?.onCancelled() },
      confirm: .init(title: tile == nil ? "Add Claude" : "Apply profile", style: .primary) { [weak self] in self?.submit() }
    )
    populateDraft()
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    view.window?.makeFirstResponder(nameField)
  }

  // MARK: - Header Pills

  private func setHeaderPills() {
    var pills: [AgentIdentityPill] = []
    for (index, profile) in profiles.enumerated() {
      let pill = AgentIdentityPill(frame: .zero)
      pill.name = profile.name
      pill.profile = profile
      pill.target = self
      pill.action = #selector(identitySelected(_:))
      pill.tag = index
      pill.toolTip = profile.name
      identityPills.append(pill)
      pills.append(pill)
    }
    let add = AgentIdentityPill(frame: .zero)
    add.name = "New"
    add.systemImage = "plus"
    add.target = self
    add.action = #selector(identitySelected(_:))
    add.tag = profiles.count
    add.toolTip = "Start a new identity"
    identityPills.append(add)
    pills.append(add)

    let row = NSStackView(views: pills)
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 7
    setHeaderAccessory(row)
  }

  // MARK: - Content Construction

  private func buildContent() {
    errorLabel.isHidden = true
    buildSeedFieldBinding()
    buildNameField()
    buildInstructionsEditor()

    let noteLine = tile == nil
      ? "The callsign shows on the tile; the face keeps collaborators distinct."
      : tile?.agentTool == .claude
        ? "Appearance updates now. Instructions apply the next time Claude starts."
        : "A profile gives this tile a distinct visual identity."
    noteLabel.stringValue = noteLine

    // Right inspector content
    var inspectorSections: [NSView] = [
      buildModeBanner(),
      buildNameSection(),
      buildArchetypeSection(),
      buildColorSection(),
    ]

    let usesInstructions = tile == nil || tile?.agentTool == .claude
    if usesInstructions {
      instructionsToggle.onActivate = { [weak self] in self?.toggleInstructions() }
      instructionsContainer.orientation = .vertical
      instructionsContainer.alignment = .leading
      instructionsContainer.spacing = 8
      instructionsContainer.translatesAutoresizingMaskIntoConstraints = false

      let directiveChips = buildDirectiveChips()
      instructionsContainer.addArrangedSubview(directiveChips)
      instructionsContainer.addArrangedSubview(instructionsScroll)

      let instructionsSection = group([instructionsToggle, instructionsLabel, instructionsContainer],
                                      spacing: 8, intrinsic: [instructionsToggle])
      inspectorSections.append(instructionsSection)
      applyInstructionsVisibility()
    }

    inspectorSections.append(group([noteLabel, errorLabel], spacing: 4))

    if tile?.effectiveProfile != nil, onRemove != nil {
      let remove = MosaicButton(title: "Remove from this tile", style: .secondary)
      remove.theme = theme
      remove.onActivate = onRemove
      inspectorSections.append(remove)
    }

    let inspectorStack = NSStackView(views: inspectorSections)
    inspectorStack.orientation = .vertical
    inspectorStack.alignment = .leading
    inspectorStack.spacing = 20
    inspectorStack.translatesAutoresizingMaskIntoConstraints = false
    for section in inspectorSections {
      section.widthAnchor.constraint(equalTo: inspectorStack.widthAnchor).isActive = true
    }

    let inspectorScroll = NSScrollView()
    inspectorScroll.drawsBackground = false
    inspectorScroll.borderType = .noBorder
    inspectorScroll.hasVerticalScroller = true
    inspectorScroll.autohidesScrollers = true
    inspectorScroll.documentView = inspectorStack
    inspectorScroll.translatesAutoresizingMaskIntoConstraints = false

    heroChamber.translatesAutoresizingMaskIntoConstraints = false

    verticalDivider.wantsLayer = true
    verticalDivider.translatesAutoresizingMaskIntoConstraints = false

    contentView.addSubview(heroChamber)
    contentView.addSubview(verticalDivider)
    contentView.addSubview(inspectorScroll)

    NSLayoutConstraint.activate([
      heroChamber.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      heroChamber.topAnchor.constraint(equalTo: contentView.topAnchor),
      heroChamber.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor),
      heroChamber.widthAnchor.constraint(equalToConstant: 270),

      verticalDivider.leadingAnchor.constraint(equalTo: heroChamber.trailingAnchor, constant: 22),
      verticalDivider.topAnchor.constraint(equalTo: contentView.topAnchor),
      verticalDivider.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      verticalDivider.widthAnchor.constraint(equalToConstant: 1),

      inspectorScroll.leadingAnchor.constraint(equalTo: verticalDivider.trailingAnchor, constant: 22),
      inspectorScroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      inspectorScroll.topAnchor.constraint(equalTo: contentView.topAnchor),
      inspectorScroll.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      inspectorStack.widthAnchor.constraint(equalTo: inspectorScroll.widthAnchor),

      inspectorScroll.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, constant: -150),
      instructionsScroll.heightAnchor.constraint(equalToConstant: 100),
    ])

    applyTheme()
  }

  // MARK: - Inspector Sections

  private func buildModeBanner() -> NSView {
    modeBanner.wantsLayer = true
    modeBanner.translatesAutoresizingMaskIntoConstraints = false

    modeBannerIcon.font = theme.fontSemibold
    modeBannerIcon.translatesAutoresizingMaskIntoConstraints = false

    modeBannerTitle.font = theme.fontMonoCaptionMedium
    modeBannerTitle.translatesAutoresizingMaskIntoConstraints = false

    modeBannerBody.font = theme.fontCaption
    modeBannerBody.textColor = theme.colors.grayText
    modeBannerBody.translatesAutoresizingMaskIntoConstraints = false

    let headerLine = NSStackView(views: [modeBannerIcon, modeBannerTitle])
    headerLine.orientation = .horizontal
    headerLine.alignment = .centerY
    headerLine.spacing = 6
    headerLine.translatesAutoresizingMaskIntoConstraints = false

    let bannerStack = NSStackView(views: [headerLine, modeBannerBody])
    bannerStack.orientation = .vertical
    bannerStack.alignment = .leading
    bannerStack.spacing = 3
    bannerStack.translatesAutoresizingMaskIntoConstraints = false

    modeBanner.addSubview(bannerStack)
    NSLayoutConstraint.activate([
      bannerStack.leadingAnchor.constraint(equalTo: modeBanner.leadingAnchor, constant: 12),
      bannerStack.trailingAnchor.constraint(equalTo: modeBanner.trailingAnchor, constant: -12),
      bannerStack.topAnchor.constraint(equalTo: modeBanner.topAnchor, constant: 9),
      bannerStack.bottomAnchor.constraint(equalTo: modeBanner.bottomAnchor, constant: -9),
    ])
    return modeBanner
  }

  private func buildNameSection() -> NSView {
    let headerRow = sectionHeaderRow(
      title: "Agent Callsign (Name)",
      hint: "Unique callsign in the collaboration network"
    )

    let roleChips = buildRoleChips()
    let stack = NSStackView(views: [headerRow, nameField, roleChips])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false

    nameField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    return stack
  }

  private func buildRoleChips() -> NSView {
    let row = NSStackView()
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 6

    let prefix = NSTextField(labelWithString: "Quick roles:")
    prefix.font = theme.fontCaption
    prefix.textColor = theme.colors.grayText
    row.addArrangedSubview(prefix)

    let roles = ["Architect", "Reviewer", "Bug Hunter", "Synthesizer"]
    for role in roles {
      let chip = makeChipButton(title: role) { [weak self] in
        guard let self else { return }
        self.draft.name = role
        self.nameField.text = role
        self.refreshConfirmState()
        self.refreshAppearance()
      }
      row.addArrangedSubview(chip)
    }
    return row
  }

  private func buildArchetypeSection() -> NSView {
    let headerRow = sectionHeaderRow(
      title: "Chassis Archetype",
      hint: "Expressing the same feature seed across distinct silhouettes"
    )

    familyCards.removeAll()
    for (index, spec) in Self.archetypes.enumerated() {
      let card = AgentFaceCard(frame: .zero)
      card.caption = spec.caption
      card.detail = spec.detail
      card.target = self
      card.action = #selector(faceSelected(_:))
      card.tag = index
      card.translatesAutoresizingMaskIntoConstraints = false
      card.heightAnchor.constraint(equalToConstant: 58).isActive = true
      familyCards.append(card)
    }

    let row1 = NSStackView(views: Array(familyCards.prefix(3)))
    row1.orientation = .horizontal
    row1.distribution = .fillEqually
    row1.spacing = 10

    let row2 = NSStackView(views: Array(familyCards.suffix(3)))
    row2.orientation = .horizontal
    row2.distribution = .fillEqually
    row2.spacing = 10

    let grid = NSStackView(views: [row1, row2])
    grid.orientation = .vertical
    grid.alignment = .leading
    grid.spacing = 10
    grid.translatesAutoresizingMaskIntoConstraints = false
    row1.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
    row2.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true

    let stack = NSStackView(views: [headerRow, grid])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    grid.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    return stack
  }

  private func buildColorSection() -> NSView {
    let caption = eyebrow("Color Radiance")
    caption.setContentHuggingPriority(.required, for: .horizontal)

    colorNameLabel.font = theme.fontMonoCaptionMedium
    colorNameLabel.textColor = theme.colors.grayText
    colorNameLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

    let spacer = NSView()
    spacer.setContentHuggingPriority(.init(1), for: .horizontal)

    let headerRow = NSStackView(views: [caption, spacer, colorNameLabel])
    headerRow.orientation = .horizontal
    headerRow.alignment = .firstBaseline
    headerRow.spacing = 8

    let colorsRow = NSStackView()
    colorsRow.orientation = .horizontal
    colorsRow.spacing = 10

    colorButtons.removeAll()
    for accent in WorkspaceAccent.allCases {
      let button = AccentSwatchButton(frame: .zero)
      button.accent = accent
      button.target = self
      button.action = #selector(colorSelected(_:))
      button.toolTip = accent.title
      button.translatesAutoresizingMaskIntoConstraints = false
      button.widthAnchor.constraint(equalToConstant: AccentSwatchButton.side).isActive = true
      button.heightAnchor.constraint(equalToConstant: AccentSwatchButton.side).isActive = true
      colorButtons.append(button)
      colorsRow.addArrangedSubview(button)
    }

    let stack = NSStackView(views: [headerRow, colorsRow])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    headerRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    return stack
  }

  private func buildDirectiveChips() -> NSView {
    let row = NSStackView()
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 6

    let presets: [(name: String, text: String)] = [
      ("Auditing", "Rigorous code review with a focus on type safety, race conditions, and edge cases."),
      ("Prototyping", "Rapid prototyping, prioritizing core interactions and crisp UI behavior."),
      ("Refactoring", "Minimalist refactoring, eliminating redundancy and improving test coverage."),
    ]

    for preset in presets {
      let chip = makeChipButton(title: preset.name) { [weak self] in
        guard let self else { return }
        self.draft.instructions = preset.text
        self.instructionsView.string = preset.text
        self.refreshAppearance()
      }
      row.addArrangedSubview(chip)
    }
    return row
  }

  private func makeChipButton(title: String, action: @escaping () -> Void) -> MosaicButton {
    let button = MosaicButton(title: title, style: .secondary)
    button.theme = theme
    button.onActivate = action
    return button
  }

  private func sectionHeaderRow(title: String, hint: String) -> NSView {
    let caption = eyebrow(title)
    caption.setContentHuggingPriority(.required, for: .horizontal)

    let hintLabel = NSTextField(labelWithString: hint)
    hintLabel.font = theme.fontCaption
    hintLabel.textColor = theme.colors.grayText
    hintLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    labels.append(hintLabel)

    let spacer = NSView()
    spacer.setContentHuggingPriority(.init(1), for: .horizontal)

    let row = NSStackView(views: [caption, spacer, hintLabel])
    row.orientation = .horizontal
    row.alignment = .firstBaseline
    row.spacing = 8
    return row
  }

  private func buildSeedFieldBinding() {
    let seedField = heroChamber.seedField
    seedField.placeholder = AgentProfile.randomSeed()
    seedField.onChange = { [weak self] seed in
      guard let self else { return }
      self.draft.avatarSeed = seed
      self.refreshAppearance()
    }
    seedField.onShuffle = { [weak self] in self?.shuffleSeed() }
  }

  private func buildNameField() {
    nameField.placeholder = "e.g. Builder, Scout, Reviewer"
    nameField.setAccessibilityLabel("Identity name")
    nameField.onChange = { [weak self] name in
      guard let self else { return }
      self.draft.name = name
      self.refreshConfirmState()
      self.refreshAppearance()
    }
    nameField.onCommit = { [weak self] _ in self?.submit() }
  }

  private func buildInstructionsEditor() {
    instructionsView.isRichText = false
    instructionsView.isAutomaticQuoteSubstitutionEnabled = false
    instructionsView.isAutomaticDashSubstitutionEnabled = false
    instructionsView.isAutomaticTextReplacementEnabled = false
    instructionsView.allowsUndo = true
    instructionsView.isVerticallyResizable = true
    instructionsView.isHorizontallyResizable = false
    instructionsView.autoresizingMask = [.width]
    instructionsView.textContainerInset = NSSize(width: 8, height: 8)
    instructionsView.textContainer?.widthTracksTextView = true
    instructionsView.setAccessibilityLabel("Working instructions")
    instructionsScroll.documentView = instructionsView
    instructionsScroll.hasVerticalScroller = true
    instructionsScroll.autohidesScrollers = true
    instructionsScroll.borderType = .noBorder
    instructionsScroll.wantsLayer = true
    labels.append(instructionsLabel)
  }

  private func group(_ views: [NSView], spacing: CGFloat = 8, intrinsic: [NSView] = []) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = spacing
    stack.translatesAutoresizingMaskIntoConstraints = false
    for view in views where !intrinsic.contains(where: { $0 === view }) {
      view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    return stack
  }

  private func eyebrow(_ title: String) -> NSTextField {
    let field = NSTextField(labelWithString: title.uppercased())
    headings.append(field)
    return field
  }

  // MARK: - Testing Hooks

  var draftFaceForTesting: AgentAvatarView {
    let index = RobotFaceStyle.allCases.firstIndex(of: draft.faceStyle) ?? 0
    return familyCards[index].avatarView
  }

  var seedFieldForTesting: AgentSeedField { heroChamber.seedField }

  // MARK: - Theme

  override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    heroChamber.theme = theme
    verticalDivider.layer?.backgroundColor = theme.colors.subtleBorder.cgColor
    nameField.theme = theme
    instructionsToggle.theme = theme
    refreshAppearance()

    for label in labels {
      label.font = theme.fontRegular
      label.textColor = theme.colors.grayText
    }
    for heading in headings {
      heading.font = theme.fontMonoCaptionMedium
      heading.textColor = theme.colors.grayText
    }
    colorNameLabel.font = theme.fontMonoCaptionMedium
    colorNameLabel.textColor = theme.colors.grayText

    instructionsView.font = theme.fontRegular
    instructionsView.textColor = theme.colors.text
    instructionsView.insertionPointColor = theme.colors.text
    instructionsView.backgroundColor = theme.colors.background
    instructionsScroll.layer?.cornerRadius = theme.cornerRadiusSmall
    instructionsScroll.layer?.masksToBounds = true
    noteLabel.font = theme.fontRegular
    noteLabel.textColor = theme.colors.grayText
    errorLabel.font = theme.fontRegular
    errorLabel.textColor = theme.colors.danger
  }

  // MARK: - Actions

  @objc private func identitySelected(_ sender: AgentIdentityPill) {
    let index = sender.tag
    let startingFresh = !profiles.indices.contains(index)
    isCreatingNew = startingFresh
    draft = startingFresh ? AgentProfile(name: "") : profiles[index]
    populateDraft()
    if startingFresh { nameField.focus() }
  }

  @objc private func faceSelected(_ sender: AgentFaceCard) {
    guard RobotFaceStyle.allCases.indices.contains(sender.tag) else { return }
    draft.faceStyle = RobotFaceStyle.allCases[sender.tag]
    refreshAppearance()
  }

  @objc private func colorSelected(_ sender: AccentSwatchButton) {
    draft.color = sender.accent
    refreshAppearance()
  }

  private func shuffleSeed() {
    draft.avatarSeed = AgentProfile.randomSeed()
    refreshAppearance()
  }

  private func populateDraft() {
    nameField.text = draft.name
    instructionsView.string = draft.instructions
    instructionsView.undoManager?.removeAllActions()
    refreshAppearance()
    errorLabel.isHidden = true
    refreshConfirmState()
  }

  private func refreshConfirmState() {
    confirmButton?.isEnabled = !nameField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func refreshHeaderMark() {
    view.withEffectiveAppearance {
      setHeaderArtwork(
        AgentAvatarView.mark(
          for: draft, theme: theme, size: 32, scale: AgentAvatarView.scale(of: view),
          well: true))
    }
  }

  private func applyInstructionsChevron() {
    instructionsToggle.systemImage = showsInstructions ? "chevron.down" : "chevron.right"
    instructionsToggle.setAccessibilityValue(showsInstructions ? "Expanded" : "Collapsed")
  }

  private func toggleInstructions() {
    showsInstructions.toggle()
    applyInstructionsVisibility()
  }

  private func applyInstructionsVisibility() {
    instructionsLabel.isHidden = !showsInstructions
    instructionsContainer.isHidden = !showsInstructions
    instructionsScroll.isHidden = !showsInstructions
    applyInstructionsChevron()
  }

  private func refreshAppearance() {
    refreshHeaderMark()
    heroChamber.isCreatingNew = isCreatingNew
    heroChamber.profile = draft
    heroChamber.seedField.value = draft.avatarSeed

    let accentColor = MosaicPalette.color(draft.color.rgba)
    colorNameLabel.stringValue = Self.colorDescription(for: draft.color)

    // Dynamic Header Title, Subtitle, and Confirm Button
    if isCreatingNew {
      setHeaderCopy(
        title: "Create New Agent Identity",
        subtitle: "Roll a seed, choose an archetype silhouette, and name your collaborator."
      )
      confirmButton?.title = tile == nil ? "Create Claude" : "Create & Apply"
      nameField.placeholder = "Enter new callsign (e.g. Architect, Scout)..."
    } else {
      let profileName = draft.name.isEmpty ? "Agent" : draft.name
      setHeaderCopy(
        title: tile == nil ? "Configure \(profileName)" : "Choose a Profile",
        subtitle: tile?.title ?? "Shape and configure your collaborator identity."
      )
      confirmButton?.title = tile == nil ? "Add Claude" : "Apply Profile"
      nameField.placeholder = "e.g. Builder, Scout, Reviewer"
    }

    // Dynamic Mode Banner
    modeBanner.isHidden = !isCreatingNew
    view.withEffectiveAppearance {
      let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      modeBanner.layer?.cornerRadius = theme.cornerRadiusSmall
      modeBanner.layer?.backgroundColor = isDark
        ? accentColor.withAlphaComponent(0.12).cgColor
        : accentColor.withAlphaComponent(0.08).cgColor
      modeBanner.layer?.borderWidth = 1
      modeBanner.layer?.borderColor = accentColor.withAlphaComponent(0.35).cgColor
      modeBannerIcon.textColor = accentColor
      modeBannerTitle.textColor = accentColor
    }

    for (index, spec) in Self.archetypes.enumerated() where familyCards.indices.contains(index) {
      var sample = draft
      sample.faceStyle = spec.style
      familyCards[index].profile = sample
      familyCards[index].theme = theme
      familyCards[index].accentColor = accentColor
      familyCards[index].state = draft.faceStyle == spec.style ? .on : .off
    }

    for (index, profile) in profiles.enumerated() where identityPills.indices.contains(index) {
      identityPills[index].theme = theme
      identityPills[index].accentColor = accentColor
      identityPills[index].state = (!isCreatingNew && profile.id == draft.id) ? .on : .off
    }

    if let addPill = identityPills.last {
      addPill.theme = theme
      addPill.accentColor = accentColor
      addPill.state = isCreatingNew ? .on : .off
    }

    for (index, accent) in WorkspaceAccent.allCases.enumerated() where colorButtons.indices.contains(index) {
      colorButtons[index].state = draft.color == accent ? .on : .off
    }

    if isCreatingNew {
      if draft.name.isEmpty {
        setFooterNote("STATUS: ✦ Drafting new identity — enter a callsign above to create")
      } else {
        setFooterNote("STATUS: Ready to create \(draft.name) (\(draft.color.title))")
      }
    } else {
      let statusName = draft.name.isEmpty ? "Unset" : draft.name
      setFooterNote("STATUS: Configuring \(statusName) (\(draft.color.title))")
    }
  }

  private static func colorDescription(for accent: WorkspaceAccent) -> String {
    switch accent {
    case .blue: "Cobalt Blue · #2D74CC"
    case .teal: "Emerald Teal · #3E9294"
    case .orange: "Amber Orange · #D29752"
    case .green: "Sage Green · #7CB878"
    case .pink: "Orchid Pink · #C98BC4"
    case .red: "Coral Red · #D96B66"
    }
  }

  private func submit() {
    guard confirmButton?.isEnabled == true else { return }
    draft.name = nameField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    draft.instructions = instructionsView.string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard draft.name.utf8.count <= 120, draft.instructions.utf8.count <= 8_192,
      !draft.launchInstructions.contains("\0") else {
      showError("Use a shorter name or instructions (up to 8 KB), without null characters.")
      return
    }
    do { try onSubmit(draft) }
    catch { showError("Could not save identity: \(error.localizedDescription)") }
  }

  private func showError(_ message: String) {
    errorLabel.stringValue = message
    errorLabel.isHidden = false
  }
}

