import AppKit
import MosaicComponents
import MosaicCore

public enum WorkspaceWireOrigin: Equatable, Sendable {
  case vacantPort(workspaceID: UUID)
  case tilePort(nodeID: CanvasNodeID, workspaceID: UUID)
}

public enum WorkspaceWireCandidate: Equatable, Sendable {
  case tile(nodeID: CanvasNodeID, edge: PortEdge, currentWorkspaceID: UUID?)
  case vacantPort(workspaceID: UUID)
  case blank
}

public struct WorkspaceWireSession: Equatable, Sendable {
  public var origin: WorkspaceWireOrigin
  public var pointerWorld: CanvasPoint
  public var startWorld: CanvasPoint
  public var candidate: WorkspaceWireCandidate?
  public var didSnap: Bool
  public var previousTileEdge: PortEdge?

  public init(
    origin: WorkspaceWireOrigin,
    pointerWorld: CanvasPoint,
    startWorld: CanvasPoint? = nil,
    candidate: WorkspaceWireCandidate? = nil,
    didSnap: Bool = false,
    previousTileEdge: PortEdge? = nil
  ) {
    self.origin = origin
    self.pointerWorld = pointerWorld
    self.startWorld = startWorld ?? pointerWorld
    self.candidate = candidate
    self.didSnap = didSnap
    self.previousTileEdge = previousTileEdge
  }

  public var sourceWorkspaceID: UUID {
    switch origin {
    case let .vacantPort(workspaceID), let .tilePort(_, workspaceID):
      workspaceID
    }
  }

  public var sourceNodeID: CanvasNodeID? {
    if case let .tilePort(nodeID, _) = origin { return nodeID }
    return nil
  }
}

public enum WorkspaceWireCommit: Equatable, Sendable {
  case membership(
    nodeIDs: [CanvasNodeID],
    workspaceID: UUID?,
    frameUpdates: [CanvasNodeFrameUpdate]
  )
  case createAtBlank(workspaceID: UUID, point: CanvasPoint)
  case cancelled
}

@MainActor
public final class WorkspaceWireDraftChrome {
  public let previewLayer = CAShapeLayer()
  public let snapHaloLayer = CAShapeLayer()
  public let feedbackChip = WorkspaceWireFeedbackChip(frame: .zero)
  public private(set) var hapticCount = 0
  public var hapticHandler: (() -> Void)?

  public init() {
    previewLayer.name = "mosaic.workspaceWire.preview"
    previewLayer.fillColor = nil
    previewLayer.lineCap = .round
    previewLayer.lineJoin = .round
    previewLayer.lineDashPattern = [4, 3]
    previewLayer.zPosition = 50

    snapHaloLayer.name = "mosaic.workspaceWire.snapHalo"
    snapHaloLayer.fillColor = nil
    snapHaloLayer.zPosition = 51
    snapHaloLayer.isHidden = true

    feedbackChip.isHidden = true
  }

  public func install(in view: NSView) {
    if let layer = view.layer {
      if previewLayer.superlayer !== layer {
        previewLayer.removeFromSuperlayer()
        layer.addSublayer(previewLayer)
      }
      if snapHaloLayer.superlayer !== layer {
        snapHaloLayer.removeFromSuperlayer()
        layer.addSublayer(snapHaloLayer)
      }
    }
    if feedbackChip.superview !== view {
      feedbackChip.removeFromSuperview()
      view.addSubview(feedbackChip)
    }
  }

  public func clear() {
    previewLayer.path = nil
    previewLayer.isHidden = true
    snapHaloLayer.path = nil
    snapHaloLayer.isHidden = true
    feedbackChip.isHidden = true
  }

  public func updatePreview(
    from start: CGPoint,
    to end: CGPoint,
    accent: NSColor,
    reduceMotion: Bool
  ) {
    let dx = end.x - start.x
    let handle = max(28, abs(dx) * 0.45)
    let path = CGMutablePath()
    path.move(to: start)
    path.addCurve(
      to: end,
      control1: CGPoint(x: start.x + (dx >= 0 ? handle : -handle), y: start.y),
      control2: CGPoint(x: end.x - (dx >= 0 ? handle : -handle), y: end.y)
    )
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    previewLayer.isHidden = false
    previewLayer.path = path
    previewLayer.strokeColor = accent.withAlphaComponent(0.9).cgColor
    previewLayer.lineWidth = reduceMotion ? 1.4 : 1.8
    previewLayer.lineDashPattern = reduceMotion ? nil : [4, 3]
    CATransaction.commit()
  }

  public func updateSnapHalo(at point: CGPoint?, accent: NSColor) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    guard let point else {
      snapHaloLayer.isHidden = true
      snapHaloLayer.path = nil
      CATransaction.commit()
      return
    }
    snapHaloLayer.isHidden = false
    snapHaloLayer.path = CGPath(
      ellipseIn: CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14),
      transform: nil
    )
    snapHaloLayer.fillColor = accent.withAlphaComponent(0.22).cgColor
    snapHaloLayer.strokeColor = nil
    CATransaction.commit()
  }

  public func updateFeedback(text: String?, theme: MosaicTheme, near point: CGPoint) {
    guard let text, !text.isEmpty else {
      feedbackChip.isHidden = true
      return
    }
    feedbackChip.update(text: text, theme: theme)
    feedbackChip.isHidden = false
    let size = feedbackChip.fittingSize
    feedbackChip.frame = CGRect(
      x: point.x + 12,
      y: point.y - size.height - 8,
      width: size.width,
      height: size.height
    )
  }

  public func fireSnapHaptic(reduceMotion: Bool) {
    guard !reduceMotion else { return }
    hapticCount += 1
    if let hapticHandler {
      hapticHandler()
    } else {
      NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
  }
}

@MainActor
public final class WorkspaceWireFeedbackChip: NSView {
  private let label = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    label.maximumNumberOfLines = 1
    label.lineBreakMode = .byTruncatingTail
    addSubview(label)
    setAccessibilityElement(true)
    setAccessibilityRole(.staticText)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  public override var fittingSize: CGSize {
    let font = label.font ?? theme.fontCaption
    let textSize = (label.stringValue as NSString).size(withAttributes: [.font: font])
    return CGSize(
      width: ceil(textSize.width) + theme.spacingM * 2,
      height: max(theme.controlHeight - theme.spacingXS, ceil(textSize.height) + theme.spacingS)
    )
  }

  public func update(text: String, theme: MosaicTheme) {
    self.theme = theme
    label.stringValue = text
    label.font = theme.fontCaption
    label.textColor = theme.colors.text
    layer?.backgroundColor = theme.colors.elevatedBackground.cgColor
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.borderWidth = 1
    layer?.borderColor = theme.colors.accent.cgColor
    setAccessibilityLabel(text)
    needsLayout = true
  }

  public override func layout() {
    super.layout()
    label.frame = bounds.insetBy(dx: theme.spacingM, dy: theme.spacingXS)
  }
}
