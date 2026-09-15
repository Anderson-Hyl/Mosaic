import AppKit
import MosaicComponents
import MosaicCore

/// A draft is only saved on submission. The catalog is never
/// mutated by selection, typing or regenerating a face.
///
/// The sheet is laid out as a specimen gallery: the face is shown in a well,
/// the seed that generates it is legible and shufflable, and each family is one
/// selectable card. Nothing here is an SF Symbol — a profile is a robot
/// everywhere in the app.
@MainActor
final class AgentIdentityPickerViewController: MosaicSheetViewController {
  /// The face sits in a well rather than on the bare sheet.
  private static let portraitWell: CGFloat = 108
  /// Identity chips per row in the hero.
  private static let chipsPerRow = 3

  private let profiles: [AgentProfile]
  private var draft: AgentProfile
  private let onSubmit: (AgentProfile) throws -> Void
  private let onCancelled: () -> Void
  private let tile: CanvasNode?
  private let onRemove: (() -> Void)?
  private var faceCards: [AgentFaceCard] = []
  private var identityCards: [AgentFaceCard] = []
  private var colorButtons: [AccentSwatchButton] = []
  private var scaleSamples: [AgentAvatarView] = []
  private let nameField = MosaicTextField(frame: .zero)
  private let seedValueLabel = NSTextField(labelWithString: "")
  private let traitsLabel = NSTextField(labelWithString: "")
  private let instructionsView = NSTextView()
  private let instructionsScroll = NSScrollView()
  private let avatar = AgentAvatarView(frame: .zero)
  private let shuffleButton = MosaicButton(
    title: "Shuffle", systemImage: "arrow.triangle.2.circlepath", style: .secondary)
  /// Working instructions are a preset for Claude, not part of picking a face,
  /// so they stay folded away until asked for.
  private let instructionsToggle = MosaicButton(
    title: "Working instructions (optional)", systemImage: "chevron.right", style: .plain)
  private let instructionsLabel = NSTextField(labelWithString: "Working instructions")
  private var showsInstructions = false
  private let noteLabel = NSTextField(wrappingLabelWithString:
    "Each new tile starts a separate conversation. Reusing an identity keeps its face and working instructions.")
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
    super.init(title: "Choose a profile", subtitle: tile?.title ?? "Claude · A new conversation",
      systemImage: "cpu", symbolPointSize: 18, artworkSize: 32, width: 560, theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in self?.onCancelled() },
      confirm: .init(title: tile == nil ? "Add Claude" : "Apply profile", style: .primary) { [weak self] in self?.submit() }
    )
    setFooterNote(tile == nil ? "Other tiles keep their saved profiles." : "Applies to this tile. Other tiles keep their saved profiles.")
    populateDraft()
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    view.window?.makeFirstResponder(nameField)
  }

  // MARK: - Content

  private func buildContent() {
    buildInstructionsEditor()
    errorLabel.isHidden = true

    let hero = buildHero()
    let canvasRow = buildCanvasRow()
    let gallery = buildFaceGallery()
    let colors = buildColorRow()
    instructionsToggle.onActivate = { [weak self] in self?.toggleInstructions() }
    let usesInstructions = tile == nil || tile?.agentTool == .claude
    noteLabel.stringValue = tile == nil
      ? "The name shows on the tile; the face keeps tiles apart."
      : usesInstructions
        ? "Appearance updates now. Instructions apply the next time Claude starts."
        : "A profile gives this tile a visual identity."
    // One rhythm: sections are separated by 20, the things inside them by 8.
    let appearanceGroup = group([hero, canvasRow])
    let faceGroup = group([heading("Face"), gallery])
    let colorGroup = group([colorHeadingRow(colors)])
    var sections: [NSView] = [appearanceGroup, faceGroup, colorGroup]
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

    // A gallery this tall must not be clipped by a short window, so it scrolls
    // once it would take more than its share of the sheet. On a tall window the
    // fit constraint wins and nothing scrolls.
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
      // whole gallery and only a short one scrolls.
      scroll.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, constant: -156),
    ])
    NSLayoutConstraint.activate([
      avatar.widthAnchor.constraint(equalToConstant: Self.portraitWell),
      avatar.heightAnchor.constraint(equalToConstant: Self.portraitWell),
      instructionsScroll.heightAnchor.constraint(equalToConstant: 120),
    ])
    applyTheme()
  }

  /// Saved identities are chosen the same way faces are: chips, each a face with
  /// its name. `New identity` is the last chip. They wrap rather than scroll, so
  /// a long catalog stays readable and the hero keeps a predictable height.
  private func buildIdentityRow() -> NSView {
    var chips: [AgentFaceCard] = []
    for (index, profile) in profiles.enumerated() {
      let card = AgentFaceCard(frame: .zero)
      card.scale = .chip
      card.profile = profile
      card.caption = profile.name
      card.target = self
      card.action = #selector(identitySelected(_:))
      card.tag = index
      card.toolTip = profile.name
      identityCards.append(card)
      chips.append(card)
    }
    let add = AgentFaceCard(frame: .zero)
    add.scale = .chip
    add.profile = nil
    add.symbol = "plus"
    add.caption = "New identity"
    add.target = self
    add.action = #selector(identitySelected(_:))
    add.tag = profiles.count
    add.toolTip = "Start a new identity"
    identityCards.append(add)
    chips.append(add)

    let grid = NSStackView()
    grid.orientation = .vertical
    grid.alignment = .leading
    grid.spacing = 8
    for start in stride(from: 0, to: chips.count, by: Self.chipsPerRow) {
      var row: [NSView] = Array(chips[start..<min(start + Self.chipsPerRow, chips.count)])
      // Equal columns, so one long name cannot squeeze its neighbour; a short
      // last row keeps its shape with invisible spacers.
      while row.count < Self.chipsPerRow { row.append(NSView()) }
      let line = NSStackView(views: row)
      line.orientation = .horizontal
      line.alignment = .top
      line.distribution = .fillEqually
      line.spacing = 8
      grid.addArrangedSubview(line)
      line.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
    }
    return grid
  }

  private func buildHero() -> NSView {
    avatar.showsWell = true
    nameField.placeholder = "Identity name"
    nameField.setAccessibilityLabel("Identity name")
    nameField.onChange = { [weak self] name in
      guard let self else { return }
      self.draft.name = name
      self.avatar.profile = self.draft
      self.refreshConfirmState()
    }
    nameField.onCommit = { [weak self] _ in self?.submit() }
    seedValueLabel.lineBreakMode = .byTruncatingMiddle
    shuffleButton.onActivate = { [weak self] in self?.shuffleSeed() }

    let seedPrefix = NSTextField(labelWithString: "seed://")
    seedPrefix.setContentHuggingPriority(.required, for: .horizontal)
    let seedRow = NSStackView(views: [seedPrefix, seedValueLabel, NSView(), shuffleButton])
    seedRow.orientation = .horizontal
    seedRow.alignment = .centerY
    seedRow.spacing = 6
    seedRow.views[2].setContentHuggingPriority(.init(1), for: .horizontal)

    let nameColumn = fieldColumn(label("Name"), control: nameField)
    let form = NSStackView(views: [buildIdentityRow(), nameColumn, seedRow, traitsLabel])
    form.orientation = .vertical
    form.alignment = .leading
    form.spacing = 10
    for item in form.arrangedSubviews {
      item.widthAnchor.constraint(equalTo: form.widthAnchor).isActive = true
    }

    let hero = NSStackView(views: [avatar, form])
    hero.orientation = .horizontal
    hero.alignment = .top
    hero.spacing = 20
    form.setContentHuggingPriority(.defaultLow, for: .horizontal)
    return hero
  }

  private func fieldColumn(_ caption: NSTextField, control: NSView) -> NSView {
    control.translatesAutoresizingMaskIntoConstraints = false
    let column = NSStackView(views: [caption, control])
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 6
    control.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
    return column
  }

  /// A section: its parts, spaced 8. Members are pinned to the section's width
  /// unless listed in `intrinsic` — a disclosure row must keep its own width
  /// instead of becoming a full-width bar with a centered label.
  private func group(_ views: [NSView], intrinsic: [NSView] = []) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    for view in views where !intrinsic.contains(where: { $0 === view }) {
      view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    return stack
  }

  /// The color section's heading and its swatches share one line: the strip is
  /// narrow and would otherwise leave a whole row half empty.
  private func colorHeadingRow(_ colors: NSView) -> NSView {
    let caption = heading("Color")
    caption.setContentHuggingPriority(.required, for: .horizontal)
    let row = NSStackView(views: [caption, colors, NSView()])
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 12
    row.views[2].setContentHuggingPriority(.init(1), for: .horizontal)
    return row
  }

  /// The reference set proves a face at 32 px; this proves ours at the two sizes
  /// the canvas actually draws it — the tile title bar and a menu row.
  private func buildCanvasRow() -> NSView {
    let row = NSView()
    row.wantsLayer = true
    row.layer?.cornerRadius = theme.cornerRadiusSmall
    row.layer?.borderWidth = 1
    row.layer?.backgroundColor = theme.colors.controlTrack.cgColor
    row.layer?.borderColor = theme.colors.subtleBorder.cgColor
    let caption = NSTextField(labelWithString: "On canvas")
    labels.append(caption)
    var samples: [NSView] = [caption, NSView()]
    for (size, tip) in [
      (AgentAvatarView.chromeSize, "Tile title bar"),
      (AgentAvatarView.menuMarkSize, "Menu row"),
    ] {
      let sample = AgentAvatarView(frame: .zero)
      sample.toolTip = tip
      sample.translatesAutoresizingMaskIntoConstraints = false
      sample.widthAnchor.constraint(equalToConstant: size).isActive = true
      sample.heightAnchor.constraint(equalToConstant: size).isActive = true
      scaleSamples.append(sample)
      samples.append(sample)
    }
    let stack = NSStackView(views: samples)
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    row.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
      stack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
      stack.topAnchor.constraint(equalTo: row.topAnchor, constant: 5),
      stack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -5),
    ])
    return row
  }

  /// Six families, three to a row. Each card is one control: the picture is the
  /// target, and selection is an accent edge rather than a mutated label.
  private func buildFaceGallery() -> NSView {
    for (index, style) in RobotFaceStyle.allCases.enumerated() {
      let card = AgentFaceCard(frame: .zero)
      card.eyebrow = String(format: "%02d", index + 1)
      card.caption = style.title
      card.detail = style.blurb
      card.target = self
      card.action = #selector(faceSelected(_:))
      card.tag = index
      card.translatesAutoresizingMaskIntoConstraints = false
      card.heightAnchor.constraint(greaterThanOrEqualToConstant: 146).isActive = true
      faceCards.append(card)
    }
    let grid = NSStackView()
    grid.orientation = .vertical
    grid.alignment = .leading
    grid.spacing = 8
    for row in stride(from: 0, to: faceCards.count, by: 3) {
      let line = NSStackView(views: Array(faceCards[row..<min(row + 3, faceCards.count)]))
      line.orientation = .horizontal
      line.distribution = .fillEqually
      line.spacing = 8
      grid.addArrangedSubview(line)
      line.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
    }
    return grid
  }

  private func buildColorRow() -> NSView {
    let colors = NSStackView()
    colors.orientation = .horizontal
    colors.spacing = 4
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

  private func label(_ title: String) -> NSTextField {
    let field = NSTextField(labelWithString: title)
    labels.append(field)
    return field
  }

  /// The hero portrait, not one of the small faces on a card.
  var portraitViewForTesting: AgentAvatarView { avatar }

  /// Section heading: the small uppercase eyebrow the reference set uses.
  private func heading(_ title: String) -> NSTextField {
    let field = NSTextField(labelWithString: title.uppercased())
    headings.append(field)
    return field
  }

  // MARK: - Theme

  override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    nameField.theme = theme
    avatar.theme = theme
    shuffleButton.theme = theme
    instructionsToggle.theme = theme
    for sample in scaleSamples { sample.theme = theme }
    refreshAppearance()
    for label in labels {
      label.font = theme.fontMedium
      label.textColor = theme.colors.grayText
    }
    for heading in headings {
      heading.font = theme.fontCaptionSemibold
      heading.textColor = theme.colors.grayText
    }
    for card in identityCards {
      card.theme = theme
    }
    seedValueLabel.font = theme.fontMono
    seedValueLabel.textColor = theme.colors.text
    traitsLabel.font = theme.fontCaption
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

  @objc private func identitySelected(_ sender: AgentFaceCard) {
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
    avatar.profile = draft
    refreshAppearance()
    errorLabel.isHidden = true
    refreshConfirmState()
  }

  private func refreshConfirmState() {
    confirmButton?.isEnabled = !nameField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// The header badge shows the draft's robot, in the same well the canvas uses,
  /// so the sheet that is *about* faces is not the one place without one.
  private func refreshHeaderMark() {
    setHeaderArtwork(
      AgentAvatarView.mark(
        for: draft, theme: theme, size: 32, scale: AgentAvatarView.scale(of: view),
        well: true))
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
    avatar.profile = draft
    refreshHeaderMark()
    seedValueLabel.stringValue = draft.avatarSeed
    traitsLabel.stringValue = [
      "Eyes \(RobotAvatarTraits.eyeCount)",
      "Mouths \(RobotAvatarTraits.mouthCount)",
      "Antennas \(RobotAvatarTraits.antennaCount)",
      "Ears \(RobotAvatarTraits.earCount)",
      "Panels \(RobotAvatarTraits.panelCount)",
    ].joined(separator: " · ")
    for (index, profile) in profiles.enumerated() where identityCards.indices.contains(index) {
      identityCards[index].theme = theme
      identityCards[index].state = profile.id == draft.id ? .on : .off
    }
    // The last chip starts a fresh identity, so it is the selection whenever the
    // draft is not one of the saved ones.
    if let addChip = identityCards.last {
      addChip.theme = theme
      addChip.state = profiles.contains { $0.id == draft.id } ? .off : .on
    }
    for (index, style) in RobotFaceStyle.allCases.enumerated() where faceCards.indices.contains(index) {
      var sample = draft
      sample.faceStyle = style
      faceCards[index].profile = sample
      faceCards[index].theme = theme
      faceCards[index].state = draft.faceStyle == style ? .on : .off
    }
    for sample in scaleSamples { sample.profile = draft }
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
