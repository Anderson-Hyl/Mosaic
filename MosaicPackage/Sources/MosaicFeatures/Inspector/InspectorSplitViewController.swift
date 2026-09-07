import AppKit

/// The window-level content/Inspector split. Content contains the unchanged
/// Sidebar/canvas split, with its own two-column autosave domain.
@MainActor
final class InspectorSplitViewController: NSSplitViewController {
  let inspector: InspectorViewController
  let content: NSViewController
  var returnFocusToContent: (() -> Void)?
  let inspectorItem: NSSplitViewItem

  init(content: NSViewController, autosaveName: NSSplitView.AutosaveName? = nil) {
    self.content = content
    let inspector = InspectorViewController()
    self.inspector = inspector
    self.inspectorItem = NSSplitViewItem(inspectorWithViewController: inspector)
    super.init(nibName: nil, bundle: nil)
    addSplitViewItem(NSSplitViewItem(viewController: InspectorContentController(content: content)))
    inspectorItem.isCollapsed = true
    addSplitViewItem(inspectorItem)
    splitView.dividerStyle = .thin
    splitView.autosaveName = autosaveName
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  var isInspectorPresented: Bool { !inspectorItem.isCollapsed }

  func setInspectorPresented(_ presented: Bool) {
    guard presented != isInspectorPresented else { return }
    let responder = view.window?.firstResponder
    // Selectable NSTextFields may use the window's shared field editor, whose
    // superview is not necessarily inside the Inspector.
    let responderView = (responder as? NSTextView)?.delegate as? NSView ?? responder as? NSView
    let returnsFocus = !presented && responderView?.isDescendant(of: inspector.view) == true
    // Native constraint/collapse behavior; no custom breakpoints or camera work.
    inspectorItem.isCollapsed = !presented
    if returnsFocus { returnFocusToContent?() }
  }
}

/// Only the Inspector background reaches into the titlebar. Existing canvas
/// and Sidebar layouts keep their origin below the native window controls.
@MainActor
private final class InspectorContentController: NSViewController {
  let content: NSViewController

  init(content: NSViewController) {
    self.content = content
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func loadView() {
    view = NSView()
    addChild(content)
    content.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(content.view)
    NSLayoutConstraint.activate([
      content.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      content.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      content.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      content.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }
}
