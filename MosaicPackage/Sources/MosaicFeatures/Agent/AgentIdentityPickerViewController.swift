import AppKit
import MosaicComponents
import MosaicCore

/// A draft is only saved on submission. The catalog is never
/// mutated by selection, typing or regenerating a face.
@MainActor
final class AgentIdentityPickerViewController: MosaicSheetViewController {
  private let profiles: [AgentProfile]
  private var draft: AgentProfile
  private let onSubmit: (AgentProfile) throws -> Void
  private let onCancelled: () -> Void
  private let tile: CanvasNode?
  private let onRemove: (() -> Void)?
  private var faceButtons: [MosaicButton] = []
  private var facePreviews: [AgentAvatarView] = []
  private var colorButtons: [MosaicButton] = []
  private let identityPicker = NSPopUpButton()
  private let nameField = MosaicTextField(frame: .zero)
  private let instructionsView = NSTextView()
  private let instructionsScroll = NSScrollView()
  private let avatar = AgentAvatarView(frame: .zero)
  private let anotherFaceButton = MosaicButton(title: "Another face", style: .secondary)
  private let updateArtworkButton = MosaicButton(title: "Update artwork", style: .secondary)
  private let noteLabel = NSTextField(wrappingLabelWithString:
    "Each new tile starts a separate conversation. Reusing an identity keeps its face and working instructions.")
  private let errorLabel = NSTextField(wrappingLabelWithString: "")
  private var labels: [NSTextField] = []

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
    super.init(title: "Choose a profile", subtitle: tile?.title ?? "Claude · A new conversation",
      systemImage: "person.crop.square", width: 660, theme: theme)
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
    identityPicker.selectItem(at: profiles.firstIndex(where: { $0.id == draft.id }) ?? profiles.count)
    populateDraft()
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    view.window?.makeFirstResponder(identityPicker)
  }

  private func buildContent() {
    identityPicker.addItems(withTitles: profiles.map(\.name) + ["New identity…"])
    identityPicker.target = self
    identityPicker.action = #selector(identitySelected)
    identityPicker.setAccessibilityLabel("Agent identity")
    nameField.placeholder = "Identity name"
    nameField.setAccessibilityLabel("Identity name")
    nameField.onChange = { [weak self] name in
      guard let self else { return }
      self.draft.name = name
      self.avatar.profile = self.draft
      self.refreshConfirmState()
    }
    nameField.onCommit = { [weak self] _ in self?.submit() }
    anotherFaceButton.onActivate = { [weak self] in self?.anotherFaceTapped() }
    updateArtworkButton.toolTip = "Preview richer details for this identity. Apply to keep the change."
    updateArtworkButton.onActivate = { [weak self] in
      self?.draft.avatarRecipe = .layered
      self?.refreshAppearance()
    }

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
    errorLabel.isHidden = true

    let form = NSStackView()
    form.orientation = .vertical
    form.alignment = .leading
    form.spacing = 8
    let identityLabel = label("Identity")
    let nameLabel = label("Name")
    let instructionsLabel = label("Working instructions")
    for item in [identityLabel, identityPicker, nameLabel, nameField] {
      form.addArrangedSubview(item)
      item.widthAnchor.constraint(equalTo: form.widthAnchor).isActive = true
    }
    form.setCustomSpacing(16, after: identityPicker)

    let portrait = NSStackView(views: [avatar, anotherFaceButton, updateArtworkButton])
    portrait.orientation = .vertical
    portrait.alignment = .centerX
    portrait.spacing = 12
    let top = NSStackView(views: [portrait, form])
    top.orientation = .horizontal
    top.alignment = .top
    top.spacing = 24

    let faces = NSStackView()
    faces.orientation = .horizontal
    faces.distribution = .fillEqually
    faces.spacing = 8
    for style in RobotFaceStyle.allCases {
      let preview = AgentAvatarView(frame: .zero)
      preview.widthAnchor.constraint(equalToConstant: 44).isActive = true
      preview.heightAnchor.constraint(equalToConstant: 44).isActive = true
      let button = MosaicButton(title: style.title, style: .secondary)
      button.onActivate = { [weak self] in
        self?.draft.faceStyle = style
        self?.draft.avatarRecipe = .layered
        self?.refreshAppearance()
      }
      let choice = NSStackView(views: [preview, button])
      choice.orientation = .vertical
      choice.alignment = .centerX
      choice.spacing = 6
      button.widthAnchor.constraint(equalTo: choice.widthAnchor).isActive = true
      faces.addArrangedSubview(choice)
      faceButtons.append(button)
      facePreviews.append(preview)
    }
    let colors = NSStackView()
    colors.orientation = .horizontal
    colors.distribution = .fillEqually
    colors.spacing = 6
    for color in [WorkspaceAccent?.none] + WorkspaceAccent.allCases.map(Optional.some) {
      let button = MosaicButton(title: color?.title ?? "Theme", style: .primary)
      button.onActivate = { [weak self] in
        self?.draft.color = color
        self?.refreshAppearance()
      }
      colorButtons.append(button)
      colors.addArrangedSubview(button)
    }
    let usesInstructions = tile == nil || tile?.agentTool == .claude
    noteLabel.stringValue = tile == nil
      ? "Each new tile starts a separate conversation. A profile keeps its face and working instructions."
      : usesInstructions
        ? "Appearance updates now. Working instructions apply the next time Claude starts; the current conversation keeps running."
        : "A profile gives this tile a visual identity. Its contents and behavior stay the same."
    var sections: [NSView] = [top, label("Face"), faces, label("Color"), colors]
    if usesInstructions { sections += [instructionsLabel, instructionsScroll] }
    sections += [noteLabel, errorLabel]
    if tile?.effectiveProfile != nil, onRemove != nil {
      let remove = MosaicButton(title: "Remove from this tile", style: .secondary)
      remove.theme = theme
      remove.onActivate = onRemove
      sections.append(remove)
    }
    let stack = NSStackView(views: sections)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(stack)
    for item in [top, faces, colors, noteLabel, errorLabel] + (usesInstructions ? [instructionsScroll] : []) {
      item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      stack.topAnchor.constraint(equalTo: contentView.topAnchor),
      stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      avatar.widthAnchor.constraint(equalToConstant: 96),
      avatar.heightAnchor.constraint(equalToConstant: 96),
      portrait.widthAnchor.constraint(equalToConstant: 120),
      form.trailingAnchor.constraint(equalTo: top.trailingAnchor),
      instructionsScroll.heightAnchor.constraint(equalToConstant: 120),
    ])
    applyTheme()
  }

  private func label(_ title: String) -> NSTextField {
    let field = NSTextField(labelWithString: title)
    labels.append(field)
    return field
  }

  override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    nameField.theme = theme
    avatar.theme = theme
    anotherFaceButton.theme = theme
    updateArtworkButton.theme = theme
    refreshAppearance()
    for label in labels {
      label.font = theme.fontMedium
      label.textColor = theme.colors.grayText
    }
    identityPicker.font = theme.fontRegular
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

  @objc private func identitySelected() {
    let index = identityPicker.indexOfSelectedItem
    draft = profiles.indices.contains(index) ? profiles[index] : AgentProfile(name: "")
    populateDraft()
    if index == profiles.count { nameField.focus() }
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

  private func anotherFaceTapped() {
    draft.avatarSeed = UUID().uuidString
    draft.avatarRecipe = .layered
    refreshAppearance()
  }

  private func refreshAppearance() {
    avatar.profile = draft
    updateArtworkButton.isHidden = draft.avatarRecipe != .original
    for (index, style) in RobotFaceStyle.allCases.enumerated() where faceButtons.indices.contains(index) {
      var sample = draft
      sample.faceStyle = style
      sample.avatarRecipe = .layered
      facePreviews[index].profile = sample
      facePreviews[index].theme = theme
      faceButtons[index].theme = theme
      faceButtons[index].title = (draft.faceStyle == style ? "✓ " : "") + style.title
    }
    for (index, color) in ([WorkspaceAccent?.none] + WorkspaceAccent.allCases.map(Optional.some)).enumerated()
      where colorButtons.indices.contains(index) {
      colorButtons[index].theme = color.map { MosaicTheme(tint: $0.rgba) } ?? theme
      colorButtons[index].title = (draft.color == color ? "✓ " : "") + (color?.title ?? "Theme")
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
