import AppKit
import ComposableArchitecture
import MosaicCanvas
import MosaicComponents
import MosaicCore

@MainActor
public final class CanvasWorkspaceViewController: NSViewController {
  private let store: StoreOf<CanvasFeature>
  private var theme: MosaicTheme
  private var workspaceView: CanvasWorkspaceNSView?

  public init(store: StoreOf<CanvasFeature>, theme: MosaicTheme = .standard) {
    self.store = store
    self.theme = theme
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    let workspace = CanvasWorkspaceNSView(frame: .zero)
    workspace.theme = theme
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      viewportSettled: { [weak self] viewport in
        self?.store.send(.viewportSettled(viewport))
      },
      selectionChanged: { [weak self] selection in
        self?.store.send(.selectionChanged(selection))
      },
      nodesMoved: { [weak self] updates in
        self?.store.send(.nodesMoved(updates))
      }
    )
    workspace.chromeView.onBackgroundStyleChange = { [weak self] style in
      self?.store.send(.backgroundStyleChanged(style))
    }
    workspaceView = workspace
    view = workspace
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    observe { [weak self] in
      guard let self else { return }
      self.workspaceView?.theme = self.theme
      self.workspaceView?.apply(snapshot: self.store.sceneSnapshot)
    }
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    workspaceView?.theme = theme
    workspaceView?.apply(snapshot: store.sceneSnapshot)
  }
}
