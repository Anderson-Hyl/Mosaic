import Foundation
import MosaicCore

/// Presentation-only adapter for the retired rectangle canvas.
///
/// This type is intentionally owned by MosaicCanvas. The legacy rectangle,
/// layout, and hit-testing API never crosses into persistence or feature
/// domain state; `CanvasWorkspace` and `CanvasWorkspacePresentation` are the
/// only values used by those layers.
@available(*, deprecated, message: "Use CanvasWorkspacePresentation outside MosaicCanvas")
public struct CanvasWorkspaceRegion: Equatable, Identifiable, Sendable {
  public var presentation: CanvasWorkspacePresentation

  public init(
    id: UUID,
    name: String,
    summary: String = "",
    directoryPath: String? = nil,
    anchor: CanvasPoint? = nil,
    shortcutDigit: Int? = nil,
    frame: CanvasRect = .zero,
    layout: WorkspaceLayout = .freeform,
    accent: WorkspaceAccent = .standard,
    wallpaper: WorkspaceWallpaper = .none
  ) {
    self.presentation = CanvasWorkspacePresentation(
      id: id,
      name: name,
      summary: summary,
      directoryPath: directoryPath,
      anchor: anchor,
      frame: frame,
      layout: layout,
      accent: accent,
      wallpaper: wallpaper,
      shortcutDigit: shortcutDigit
    )
  }

  public init(presentation: CanvasWorkspacePresentation) {
    self.presentation = presentation
  }

  public init(
    workspace: CanvasWorkspace,
    frame: CanvasRect = .zero,
    layout: WorkspaceLayout = .freeform,
    wallpaper: WorkspaceWallpaper = .none
  ) {
    self.presentation = CanvasWorkspacePresentation(
      workspace: workspace,
      frame: frame,
      layout: layout,
      wallpaper: wallpaper
    )
  }

  public var id: UUID { presentation.id }
  public var name: String {
    get { presentation.name }
    set { presentation.name = newValue }
  }
  public var summary: String {
    get { presentation.summary }
    set { presentation.summary = newValue }
  }
  public var directoryPath: String? {
    get { presentation.directoryPath }
    set { presentation.directoryPath = newValue }
  }
  public var anchor: CanvasPoint? {
    get { presentation.anchor }
    set { presentation.anchor = newValue }
  }
  public var frame: CanvasRect {
    get { presentation.frame }
    set { presentation.frame = newValue }
  }
  public var layout: WorkspaceLayout {
    get { presentation.layout }
    set { presentation.layout = newValue }
  }
  public var accent: WorkspaceAccent {
    get { presentation.accent }
    set { presentation.accent = newValue }
  }
  public var wallpaper: WorkspaceWallpaper {
    get { presentation.wallpaper }
    set { presentation.wallpaper = newValue }
  }
  public var shortcutDigit: Int? {
    get { presentation.shortcutDigit }
    set { presentation.shortcutDigit = newValue }
  }

  public var workspace: CanvasWorkspace {
    presentation.workspace
  }

  /// Geometry is presentation-only and is used solely by the legacy canvas
  /// hit/drop/layout adapter.
  public func contains(_ tileFrame: CanvasRect) -> Bool {
    frame.contains(tileFrame.center)
  }
}

extension Array where Element == CanvasWorkspaceRegion {
  /// Topmost region containing the tile, only for legacy canvas presentation.
  public func region(containing tileFrame: CanvasRect) -> CanvasWorkspaceRegion? {
    last { $0.contains(tileFrame) }
  }
}
