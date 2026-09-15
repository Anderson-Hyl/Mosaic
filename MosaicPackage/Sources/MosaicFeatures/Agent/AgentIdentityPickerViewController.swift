import AppKit
import MosaicComponents
import MosaicCore

/// A draft is only saved on submission. The catalog is never
/// mutated by selection, typing or regenerating a face.
///
/// The sheet is one act of choosing, in the order the choice is actually made:
/// the saved identities are pills in the header, the seed that draws the face
/// is the first field, the six families stand side by side at that seed, and
/// the name, the color and the only solid button share the footer. Nothing that
/// stands for a profile here is an SF Symbol — the `+` starts one.
@MainActor
final class AgentIdentityPickerViewController: MosaicSheetViewController {
  /// The gap between family columns. Six across is the point: the wells stay
  /// square and every family is drawn at the same seed.
  private static let familySpacing: CGFloat = 12
  /// Wide enough for six family columns and for the footer's commit row.
  private static let panelWidth: CGFloat = 780
  /// Preferred width of the name field; it gives way before the swatches do.
  private static let nameFieldWidth: CGFloat = 200

  private let profiles: [AgentProfile]
  private var draft: AgentProfile
  private let onSubmit: (AgentProfile) throws -> Void
  private let onCancelled: () -> Void
  private let tile: CanvasNode?
  private let onRemove: (() -> Void)?
  private var familyCards: [AgentFaceCard] = []
  private var identityPills: [AgentIdentityPill] = []
  private var colorButtons: [AccentSwatchButton] = []
  private let nameField = MosaicTextField(frame: .zero)
  private let seedField = AgentSeedField(frame: .zero)
  private let traitsLabel = NSTextField(labelWithString: "")
  private let instructionsView = NSTextView()
  private let instructionsScroll = NSScrollView()
  /// Working instructions are a preset for Claude, not part of picking a face,
  /// so they stay folded away until asked for.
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
    draft = tile?.effectiveProfile ?? choices.first ?? AgentProfile(name: "")
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    // The symbol only reserves the badge slot for layout; `refreshHeaderMark`
    // replaces it with the draft's robot, which is what a profile looks like
    // everywhere else in the app.
    super.init(title: tile == nil ? "New agent identity" : "Choose a profile",
      subtitle: tile?.title ?? "Choose the shape, then name it.",
      systemImage: "cpu", symbolPointSize: 18, artworkSize: 32,
      width: Self.panelWidth, theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidLoad() {
    super.viewDidLoad()
    buildFooter()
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

  // MARK: - Header

  /// Saved identities are chosen the way faces are: pills, each a face with its
  /// name, and `New` last. They share the header with the title so the sheet's
  /// first question — reuse a face or start one — is answered before the form.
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

  // MARK: - Content

  private func buildContent() {
    buildInstructionsEditor()
    errorLabel.isHidden = true
    buildSeedField()
    buildNameField()

    let noteLine = tile == nil
      ? "The name shows on the tile; the face keeps tiles apart."
      : tile?.agentTool == .claude
        ? "Appearance updates now. Instructions apply the next time Claude starts."
        : "A profile gives this tile a visual identity."
    noteLabel.stringValue = noteLine

    let usesInstructions = tile == nil || tile?.agentTool == .claude
    instructionsToggle.onActivate = { [weak self] in self?.toggleInstructions() }
    // One rhythm: sections are separated by 20, the things inside them by 8,
    // and the family heading sits 9 above its lineup.
    var sections: [NSView] = [
      seedField,
      group([familyHeadingRow(), buildFamilyLineup()], spacing: 9),
    ]
    if usesInstructions {
      sections.append(
        group([instructionsToggle, instructionsLabel, instructionsScroll], intrinsic: [instructionsToggle]))
    }
    sections.append(group([noteLabel, errorLabel]))
    if tile?.effectiveProfile != nil, onRemove != nil {
      let remove = MosaicButton(title: "Remove from this tile", style: .secondary)
      remove.theme = theme
      remove.onActivate = onRemove
      sections.append(remove)
    }
    let stack = NSStackView(views: sections)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 20
    stack.translatesAutoresizingMaskIntoConstraints = false
    for section in sections {
      section.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    applyInstructionsVisibility()

    // A sheet this tall must not be clipped by a short window, so the form
    // scrolls once it would take more than its share of the sheet. On a tall
    // window the fit constraint wins and nothing scrolls.
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.borderType = .noBorder
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.documentView = stack
    scroll.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(scroll)
    let fits = scroll.heightAnchor.constraint(equalTo: stack.heightAnchor)
    fits.priority = .defaultHigh
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: contentView.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      stack.widthAnchor.constraint(equalTo: scroll.widthAnchor),
      fits,
      // Everything the panel spends outside this scroll area: header, footer,
      // insets and the host's own margin. A tall window therefore shows the
      // whole form and only a short one scrolls.
      scroll.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, constant: -156),
    ])
    NSLayoutConstraint.activate([
      instructionsScroll.heightAnchor.constraint(equalToConstant: 120),
    ])
    applyTheme()
  }

  /// The seed is the face's only input, so it leads the form.
  private func buildSeedField() {
    seedField.placeholder = AgentProfile.randomSeed()
    seedField.onChange = { [weak self] seed in
      guard let self else { return }
      self.draft.avatarSeed = seed
      self.refreshAppearance()
    }
    seedField.onShuffle = { [weak self] in self?.shuffleSeed() }
  }

  private func buildNameField() {
    nameField.placeholder = "Identity name"
    nameField.setAccessibilityLabel("Identity name")
    nameField.onChange = { [weak self] name in
      guard let self else { return }
      self.draft.name = name
      self.refreshConfirmState()
    }
    nameField.onCommit = { [weak self] _ in self?.submit() }
  }

  /// Name, color and the commit buttons are one bar; the fields go into the
  /// sheet's footer so the plate that holds Cancel and Add Claude is the same
  /// plate the draft is named on.
  private func buildFooter() {
    let nameWidth = nameField.widthAnchor.constraint(equalToConstant: Self.nameFieldWidth)
    nameWidth.priority = .defaultHigh
    NSLayoutConstraint.activate([
      nameWidth,
      nameField.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
    ])
    let row = NSStackView(views: [nameField, colorHeading(), buildColorRow()])
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 16
    row.setCustomSpacing(8, after: row.arrangedSubviews[1])
    setFooterAccessory(row)
  }

  /// `FAMILY` names the section; the feature counts say what the seed above it
  /// actually varies, so the numbers live with the model that owns them.
  private func familyHeadingRow() -> NSView {
    let caption = eyebrow("Family")
    caption.setContentHuggingPriority(.required, for: .horizontal)
    traitsLabel.stringValue = [
      "seed varies shell \(RobotAvatarTraits.shellCount)",
      "eyes \(RobotAvatarTraits.eyeCount)",
      "mouth \(RobotAvatarTraits.mouthCount)",
      "antenna \(RobotAvatarTraits.antennaCount)",
      "ears \(RobotAvatarTraits.earCount)",
      "panels \(RobotAvatarTraits.panelCount)",
    ].joined(separator: " · ")
    traitsLabel.lineBreakMode = .byTruncatingTail
    traitsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let spacer = NSView()
    spacer.setContentHuggingPriority(.init(1), for: .horizontal)
    let row = NSStackView(views: [caption, spacer, traitsLabel])
    row.orientation = .horizontal
    row.alignment = .firstBaseline
    row.spacing = 14
    return row
  }

  /// Six families, all drawn at the current seed and color, side by side. Each
  /// card is one control: the well is the target, and selection is an accent
  /// edge plus a wash (`MosaicSelectionChrome`), never a mutated label.
  private func buildFamilyLineup() -> NSView {
    for (index, style) in RobotFaceStyle.allCases.enumerated() {
      let card = AgentFaceCard(frame: .zero)
      card.caption = style.title
      card.detail = style.blurb
      card.target = self
      card.action = #selector(faceSelected(_:))
      card.tag = index
      card.translatesAutoresizingMaskIntoConstraints = false
      familyCards.append(card)
    }
    let lineup = NSStackView(views: familyCards)
    lineup.orientation = .horizontal
    lineup.alignment = .top
    lineup.distribution = .fillEqually
    lineup.spacing = Self.familySpacing
    return lineup
  }

  private func buildColorRow() -> NSView {
    let colors = NSStackView()
    colors.orientation = .horizontal
    // 8 pt between 32 pt swatches: the pitch `AccentSwatchButton` publishes.
    colors.spacing = AccentSwatchButton.pitch - AccentSwatchButton.side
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
      colors.addArrangedSubview(button)
    }
    return colors
  }

  private func colorHeading() -> NSTextField {
    let caption = eyebrow("Color")
    caption.setContentHuggingPriority(.required, for: .horizontal)
    return caption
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

  /// A section: its parts, spaced 8 unless it needs a tighter or looser fit.
  /// Members are pinned to the section's width unless listed in `intrinsic` — a
  /// disclosure row must keep its own width instead of becoming a full-width
  /// bar with a centered label.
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

  /// Section eyebrow: the small mono caps the reference set uses.
  private func eyebrow(_ title: String) -> NSTextField {
    let field = NSTextField(labelWithString: title.uppercased())
    headings.append(field)
    return field
  }

  /// The face the draft is drawn with. In this sheet the chosen family's well
  /// *is* the preview — that is what the lineup is for.
  var draftFaceForTesting: AgentAvatarView {
    let index = RobotFaceStyle.allCases.firstIndex(of: draft.faceStyle) ?? 0
    return familyCards[index].avatarView
  }

  /// The seed row, for a host that types a seed the way a person does.
  var seedFieldForTesting: AgentSeedField { seedField }

  // MARK: - Theme

  override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    nameField.theme = theme
    seedField.theme = theme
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
    traitsLabel.font = theme.fontMonoCaption
    traitsLabel.textColor = theme.colors.grayText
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

  /// A new seed keeps the family, the color and the profile id; only the face
  /// changes. The seed is shown, so the change is legible rather than magic.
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

  /// The header badge shows the draft's robot, in the same well the canvas uses,
  /// so the sheet that is *about* faces is not the one place without one. The
  /// mark is an appearance-independent bitmap: resolve it against this sheet's
  /// appearance, not whatever the app happens to be drawing with.
  private func refreshHeaderMark() {
    view.withEffectiveAppearance {
      setHeaderArtwork(
        AgentAvatarView.mark(
          for: draft, theme: theme, size: 32, scale: AgentAvatarView.scale(of: view),
          well: true))
    }
  }

  /// A disclosure row: the chevron turns, the label stays put.
  private func applyInstructionsChevron() {
    instructionsToggle.systemImage = showsInstructions ? "chevron.down" : "chevron.right"
    instructionsToggle.setAccessibilityValue(showsInstructions ? "Expanded" : "Collapsed")
  }

  private func toggleInstructions() {
    showsInstructions.toggle()
    applyInstructionsVisibility()
  }

  /// The text view keeps its contents while folded, so applying a profile never
  /// silently drops instructions the user wrote earlier.
  private func applyInstructionsVisibility() {
    instructionsLabel.isHidden = !showsInstructions
    instructionsScroll.isHidden = !showsInstructions
    applyInstructionsChevron()
  }

  private func refreshAppearance() {
    refreshHeaderMark()
    seedField.value = draft.avatarSeed
    for (index, style) in RobotFaceStyle.allCases.enumerated() where familyCards.indices.contains(index) {
      var sample = draft
      sample.faceStyle = style
      familyCards[index].profile = sample
      familyCards[index].theme = theme
      familyCards[index].state = draft.faceStyle == style ? .on : .off
    }
    for (index, profile) in profiles.enumerated() where identityPills.indices.contains(index) {
      identityPills[index].theme = theme
      identityPills[index].state = profile.id == draft.id ? .on : .off
    }
    // The last pill starts a fresh identity, so it is the current one whenever
    // the draft is not one of the saved identities.
    if let addPill = identityPills.last {
      addPill.theme = theme
      addPill.state = profiles.contains { $0.id == draft.id } ? .off : .on
    }
    for (index, accent) in WorkspaceAccent.allCases.enumerated() where colorButtons.indices.contains(index) {
      colorButtons[index].state = draft.color == accent ? .on : .off
    }
  }

  private func submit() {
    guard confirmButton?.isEnabled == true else { return }
    draft.name = nameField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    draft.instructions = instructionsView.string.trimmingCharacters(in: .whitespacesAndNewlines)
    // Keep the launch command bounded; the shell receives this as one argument.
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
