import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class CanvasWorkspaceNSView: NSView {
  public let canvasView = InfiniteCanvasNSView(frame: .zero)
  public let chromeView = CanvasChromeView(frame: .zero)

  public var theme: MosaicTheme = .standard {
    didSet { applyTheme() }
  }

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    canvasView.translatesAutoresizingMaskIntoConstraints = false
    chromeView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(canvasView)
    addSubview(chromeView)

    NSLayoutConstraint.activate([
      canvasView.leadingAnchor.constraint(equalTo: leadingAnchor),
      canvasView.trailingAnchor.constraint(equalTo: trailingAnchor),
      canvasView.topAnchor.constraint(equalTo: topAnchor),
      canvasView.bottomAnchor.constraint(equalTo: bottomAnchor),

      chromeView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      chromeView.topAnchor.constraint(equalTo: topAnchor, constant: 12),
      chromeView.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
    ])

    applyTheme()
  }

  private func applyTheme() {
    canvasView.theme = theme
    chromeView.apply(theme: theme)
  }

  public func apply(snapshot: CanvasSceneSnapshot, forceViewport: Bool = false) {
    canvasView.apply(snapshot: snapshot, forceViewport: forceViewport)
    chromeView.update(
      backgroundStyle: snapshot.backgroundStyle,
      zoom: snapshot.viewport.zoom,
      nodeCount: snapshot.nodes.count,
      selectionCount: snapshot.selection.count
    )
  }
}
