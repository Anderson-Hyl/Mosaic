import AppKit
import ComposableArchitecture
import MosaicCanvas
import MosaicComponents
import MosaicCore

@MainActor
public final class MosaicRootViewController: NSViewController {
  private let store: StoreOf<AppFeature>
  private var splitController: NSSplitViewController?
  private var sidebarController: SidebarViewController?
  private var canvasController: CanvasWorkspaceViewController?
  private var workspaceEditor: WorkspaceEditorViewController?
  private var launchingView: NSView?
  /// Owned here, above the canvas controller, which gets rebuilt on phase
  /// changes and (later) Room switches. Terminal sessions must outlive that.
  private let terminalSessions = TerminalSessionStore()

  public convenience init() {
    self.init(
      store: Store(initialState: AppFeature.State()) {
        AppFeature()
      }
    )
  }

  public init(store: StoreOf<AppFeature>) {
    self.store = store
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 1_120, height: 760))
    root.wantsLayer = true
    view = root
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    view.wantsLayer = true

    observe { [weak self] in
      guard let self else { return }
      self.render(phase: self.store.phase, tint: self.store.tint)
      // New shells open in the active workspace's folder.
      self.terminalSessions.useWorkingDirectory(self.store.activeWorkspaceDirectory)
      self.presentWorkspaceEditorIfNeeded()
    }

    store.send(.viewAppeared)
  }

  private func render(phase: AppFeature.State.Phase, tint: MosaicRGBA) {
    let theme = MosaicTheme(tint: tint)
    view.layer?.backgroundColor = theme.colors.elevatedBackground.cgColor

    switch phase {
    case .launching:
      showLaunching(theme: theme)
    case .ready:
      showCanvas(theme: theme)
    }
  }

  private func showLaunching(theme: MosaicTheme) {
    if let splitController {
      splitController.view.removeFromSuperview()
      splitController.removeFromParent()
      self.splitController = nil
      canvasController = nil
      sidebarController = nil
    }

    if launchingView == nil {
      let container = NSView(frame: .zero)
      container.translatesAutoresizingMaskIntoConstraints = false

      let icon = NSImageView()
      icon.image = NSImage(
        systemSymbolName: "square.grid.3x3.square",
        accessibilityDescription: "Mosaic"
      )
      icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 36, weight: .regular)
      icon.contentTintColor = theme.colors.accent
      icon.translatesAutoresizingMaskIntoConstraints = false

      let title = NSTextField(labelWithString: "Mosaic")
      title.font = .systemFont(ofSize: 22, weight: .semibold)
      title.textColor = theme.colors.text
      title.alignment = .center

      // TODO: localize once a String Catalog is in place.
      let subtitle = NSTextField(labelWithString: "Preparing your local workspace…")
      subtitle.font = theme.fontRegular
      subtitle.textColor = theme.colors.grayText
      subtitle.alignment = .center

      let stack = NSStackView(views: [icon, title, subtitle])
      stack.orientation = .vertical
      stack.alignment = .centerX
      stack.spacing = theme.spacingM
      stack.translatesAutoresizingMaskIntoConstraints = false
      container.addSubview(stack)

      NSLayoutConstraint.activate([
        stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      ])
      launchingView = container
    }

    guard let launchingView else { return }
    if launchingView.superview !== view {
      view.subviews.forEach { $0.removeFromSuperview() }
      launchingView.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(launchingView)
      NSLayoutConstraint.activate([
        launchingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        launchingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        launchingView.topAnchor.constraint(equalTo: view.topAnchor),
        launchingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      ])
    }
  }

  private func showCanvas(theme: MosaicTheme) {
    launchingView?.removeFromSuperview()
    launchingView = nil

    if let canvasController {
      canvasController.apply(theme: theme)
      sidebarController?.apply(theme: theme)
      applySplitDivider(theme: theme)
      return
    }

    let sidebar = SidebarViewController(store: store, theme: theme)
    let canvas = CanvasWorkspaceViewController(
      store: store.scope(state: \.canvas, action: \.canvas),
      theme: theme,
      terminalSessions: terminalSessions
    )

    let split = NSSplitViewController()
    let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
    sidebarItem.minimumThickness = 180
    sidebarItem.maximumThickness = 360
    sidebarItem.canCollapse = true
    // The sidebar carries the palette's panel colour, so the system's
    // translucent sidebar material would fight it.
    sidebarItem.allowsFullHeightLayout = false
    split.addSplitViewItem(sidebarItem)
    split.addSplitViewItem(NSSplitViewItem(viewController: canvas))
    split.splitView.dividerStyle = .thin
    split.splitView.autosaveName = "Mosaic.Sidebar"

    addChild(split)
    split.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(split.view)
    NSLayoutConstraint.activate([
      split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      split.view.topAnchor.constraint(equalTo: view.topAnchor),
      split.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      view.widthAnchor.constraint(greaterThanOrEqualToConstant: 900),
      view.heightAnchor.constraint(greaterThanOrEqualToConstant: 600),
    ])

    splitController = split
    sidebarController = sidebar
    canvasController = canvas
    applySplitDivider(theme: theme)
  }

  /// Presents the new-workspace sheet as a child controller covering the split,
  /// so it dims the whole window rather than sliding out of the title bar.
  private func presentWorkspaceEditorIfNeeded() {
    let target = store.workspaceEditor
    if target == nil {
      workspaceEditor?.view.removeFromSuperview()
      workspaceEditor?.removeFromParent()
      workspaceEditor = nil
      return
    }
    guard workspaceEditor == nil, let target else { return }

    let editor = WorkspaceEditorViewController(
      theme: MosaicTheme(tint: store.tint),
      defaultDirectory: target.defaultDirectory,
      onSubmit: { [weak self] draft in
        self?.store.send(.workspaceEditorSubmitted(draft))
      },
      onCancel: { [weak self] in
        self?.store.send(.workspaceEditorCancelled)
      }
    )
    addChild(editor)
    editor.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(editor.view)
    NSLayoutConstraint.activate([
      editor.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      editor.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      editor.view.topAnchor.constraint(equalTo: view.topAnchor),
      editor.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    workspaceEditor = editor
    view.window?.makeFirstResponder(editor)
    editor.viewDidAppear()
  }

  private func applySplitDivider(theme: MosaicTheme) {
    guard let splitController else { return }
    splitController.view.withEffectiveAppearance {
      splitController.splitView.layer?.backgroundColor = theme.colors.border.cgColor
    }
  }
}
