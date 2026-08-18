import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct TileChromeTests {
  private func node(
    _ kind: CanvasNodeKind,
    title: String = "Tile",
    content: String = "",
    digit: Int? = 5
  ) -> CanvasNode {
    CanvasNode(
      kind: kind,
      title: title,
      frame: CanvasRect(x: 0, y: 0, width: 360, height: 240),
      content: content,
      shortcutDigit: digit
    )
  }

  private func labels(in view: NSView, matching text: String) -> [NSTextField] {
    if let field = view as? NSTextField, field.stringValue == text { return [field] }
    return view.subviews.flatMap { labels(in: $0, matching: text) }
  }

  private func first<T: NSView>(in view: NSView, as type: T.Type) -> T? {
    if let match = view as? T { return match }
    for child in view.subviews {
      if let found = first(in: child, as: type) { return found }
    }
    return nil
  }

  private func buttons(in view: NSView, labeled label: String) -> [TileTitleBarButton] {
    if let button = view as? TileTitleBarButton,
      button.accessibilityLabel() == label
    {
      return [button]
    }
    return view.subviews.flatMap { buttons(in: $0, labeled: label) }
  }

  @Test(arguments: [
    CanvasNodeKind.code,
    .image,
    .rain,
    .drops,
    .noise,
    .git,
  ])
  func chromeTilesShowAShortcutBadgeOnPreview(kind: CanvasNodeKind) throws {
    let node = node(kind)
    let view: NSView
    switch kind {
    case .code:
      view = CodeNodeView(node: node, tier: .preview, theme: .standard)
    case .image:
      view = ImageNodeView(node: node, tier: .preview, theme: .standard)
    case .rain:
      view = RainNodeView(node: node, tier: .preview, theme: .standard)
    case .drops:
      view = ParticleNodeView(node: node, tier: .preview, theme: .standard)
    case .noise:
      view = NoiseNodeView(node: node, tier: .preview, theme: .standard)
    case .git:
      view = GitNodeView(node: node, tier: .preview, theme: .standard)
    default:
      return
    }
    view.frame = NSRect(x: 0, y: 0, width: 360, height: 240)
    view.layoutSubtreeIfNeeded()
    let badge = try #require(labels(in: view, matching: "⌘5").first)
    #expect(!badge.isHidden)
    #expect(badge.textColor == MosaicTheme.standard.colors.tertiaryText)
  }

  @Test
  func noteEditorUsesDesignLineHeight() throws {
    let node = node(.note, title: "Scratch", content: "A free tile.")
    let view = NoteNodeView(node: node, tier: .live, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: 260, height: 180)
    view.layoutSubtreeIfNeeded()
    let editor = try #require(first(in: view, as: NSTextView.self))
    #expect(editor.textContainer?.lineFragmentPadding == 0)
    #expect(
      abs((editor.defaultParagraphStyle?.lineHeightMultiple ?? 0) - 1.55) < 0.001
    )
  }

  @Test
  func shortcutBadgesHideOnThumbnail() {
    var node = node(.code)
    node.shortcutDigit = 3
    let view = CodeNodeView(node: node, tier: .thumbnail, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: 120, height: 80)
    view.layoutSubtreeIfNeeded()
    #expect(labels(in: view, matching: "⌘3").first?.isHidden == true)
  }

  @Test
  func gitBadgeSitsOnTheTitleBaseline() throws {
    let node = node(.git, title: "Git")
    let view = GitNodeView(node: node, tier: .preview, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: 360, height: 240)
    view.layoutSubtreeIfNeeded()
    let title = try #require(labels(in: view, matching: "Git").first)
    let badge = try #require(labels(in: view, matching: "⌘5").first)
    let titleBaseline = title.frame.minY + title.firstBaselineOffsetFromTop
    let badgeBaseline = badge.frame.minY + badge.firstBaselineOffsetFromTop
    #expect(abs(titleBaseline - badgeBaseline) < 0.5)
  }

  @Test
  func filesRefreshSitsInTheTitleCluster() throws {
    let node = node(.files, title: "Files")
    let view = FilesNodeView(
      node: node,
      tier: .preview,
      theme: .standard,
      sessions: FilesSessionStore()
    )
    view.frame = NSRect(x: 0, y: 0, width: 420, height: 280)
    view.layoutSubtreeIfNeeded()
    let title = try #require(labels(in: view, matching: "Files").first)
    let refresh = try #require(buttons(in: view, labeled: "Refresh").first)
    #expect(!refresh.isHidden)
    #expect(abs(refresh.frame.midY - title.frame.midY) < 2)
  }

  @Test
  func filesTreeRowsUseCaptionType() throws {
    let row = FilesRowView(identifier: NSUserInterfaceItemIdentifier("files.row"))
    row.configure(
      with: FileSystemItem(path: "/tmp"),
      theme: .standard
    )
    let name = try #require(row.subviews.compactMap { $0 as? NSTextField }.first)
    #expect(name.font?.pointSize == MosaicTheme.standard.fontSizeCaption)
  }

  @Test
  func noiseThumbnailKeepsTheWaveform() {
    let node = node(.noise, title: "Noise")
    let view = NoiseNodeView(node: node, tier: .thumbnail, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: 120, height: 80)
    view.layoutSubtreeIfNeeded()
    let icons = view.subviews.compactMap { $0 as? NSImageView }
    #expect(icons.contains { !$0.isHidden })
    #expect(labels(in: view, matching: "Noise").first?.isHidden == true)
  }

  @Test
  func imageMissingThumbnailHidesThePath() throws {
    let node = node(.image, title: "shot.png", content: "/Users/me/Desktop/shot.png")
    let view = ImageNodeView(node: node, tier: .thumbnail, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: 160, height: 110)
    view.layoutSubtreeIfNeeded()
    let empty = try #require(first(in: view, as: TileEmptyState.self))
    #expect(!empty.isHidden)
    let pathLabels = labels(in: view, matching: "image not found · /Users/me/Desktop/shot.png")
    #expect(pathLabels.allSatisfy { $0.isHidden })
  }

  @Test
  func codeMissingShowsAnEmptyState() throws {
    let node = node(.code, title: "Gone.swift", content: "/no/such/file.swift")
    let view = CodeNodeView(node: node, tier: .preview, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: 360, height: 240)
    view.layoutSubtreeIfNeeded()
    let empty = try #require(first(in: view, as: TileEmptyState.self))
    #expect(!empty.isHidden)
    #expect(labels(in: view, matching: "file not found · /no/such/file.swift").isEmpty == false)
  }

  @Test
  func terminalEmptyStateOffersAStartAction() throws {
    let node = node(.terminal, title: "Repo shell")
    let view = TerminalNodeView(
      node: node,
      tier: .preview,
      theme: .standard,
      sessions: TerminalSessionStore()
    )
    view.frame = NSRect(x: 0, y: 0, width: 360, height: 240)
    view.layoutSubtreeIfNeeded()
    let empty = try #require(first(in: view, as: TileEmptyState.self))
    #expect(!empty.isHidden)
    let action = try #require(first(in: empty, as: TileActionButton.self))
    #expect(action.title == "Start shell")
    #expect(!action.isHidden)
  }

  @Test
  func webEmptyPlaceholderOffersEnterAddress() {
    let placeholder = WebNodeView.placeholder(status: .blank, homepage: nil, hasPage: false)
    #expect(placeholder?.actionTitle == "Enter address")
  }

  @Test
  func webNavigationButtonsUseTheSmallGlyphSize() throws {
    let node = node(.web, title: "Docs")
    let view = WebNodeView(
      node: node,
      tier: .preview,
      theme: .standard,
      sessions: WebSessionStore()
    )
    view.frame = NSRect(x: 0, y: 0, width: 360, height: 240)
    view.layoutSubtreeIfNeeded()
    let back = try #require(buttons(in: view, labeled: "Back").first)
    #expect(abs(back.bounds.width - MosaicGlyphButtonSize.small.side) < 0.5)
  }

  @Test
  func stormToggleOnStateUsesTheWarningToken() {
    let toggle = RainStormToggle()
    toggle.apply(theme: .standard)
    toggle.setOn(true)
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
      let painted = toggle.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
      let expected = MosaicTheme.standard.colors.warning.usingColorSpace(.sRGB)
      #expect(painted?.redComponent == expected?.redComponent)
      #expect(painted?.greenComponent == expected?.greenComponent)
      #expect(painted?.blueComponent == expected?.blueComponent)
    }
  }
}
