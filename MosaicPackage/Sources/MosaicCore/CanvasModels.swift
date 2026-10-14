import Foundation

public struct CanvasNodeID: Hashable, Sendable, Codable, RawRepresentable {
  public var rawValue: UUID

  public init(rawValue: UUID) {
    self.rawValue = rawValue
  }

  public init() {
    self.rawValue = UUID()
  }
}

public enum CanvasNodeKind: String, Equatable, Sendable, Codable, CaseIterable {
  case note
  /// A colored sticky note: a note body on a fixed pastel fill.
  case sticky
  /// A compact canvas label. Hugs its text; does not take a workspace slot.
  case text
  case terminal
  case web
  case agent
  case image
  case code
  /// A directory tree with a side-by-side read-only preview. Configuration
  /// rides in `content` as `FilesTileConfiguration` JSON.
  case files
  /// Read-only window onto a git checkout: branch, dirty files, commits
  /// versus a base, and a selected file or commit diff. Configuration rides
  /// in `content` as `GitTileConfiguration` JSON. Never mutates the repo.
  case git
  /// First-party toy tile: Matrix-style digital rain. Optional Lock Mosaic
  /// lives on the tile's gear — the tile itself does not lock anything.
  case rain
  /// Particle raindrops, not the Matrix glyph rain. Weather rides in
  /// `content` as `RainTileConfiguration` (intensity; optional thunderstorm
  /// on heavy). Empty is medium rain.
  case drops
  /// Audio-only white noise. Plays while Mosaic is open and unlocked, even
  /// if the tile is off-screen or in another room.
  case noise
  /// Another app's window, streamed in as pixels. Not an embed — Mosaic never
  /// owns the window, only a picture of it. See
  /// `Documentation/Mosaic · Window Stream Investigation.md`.
  case windowStream
  /// A development goal hanging off an agent or terminal. The body is a
  /// binding to a loop task; the reading comes from that record.
  case loopDoc
  /// One step's captured diff. The patch stays the snapshot it was recorded on.
  case loopCode
  /// One step's checks. A historical verdict stays tied to its snapshot.
  case loopVerification
  case placeholder

  /// Kinds whose title is derived from their body's first line. They are never
  /// rename targets — a written title would be overwritten by the next
  /// keystroke. Notes keep a real title (and a rename) so the sidebar can
  /// name them independently of the body.
  public var isSelfTitling: Bool {
    self == .sticky || self == .text
  }

  public var hasEditableBody: Bool {
    self == .note || self == .sticky || self == .text
  }

  public var occupiesLayoutSlot: Bool {
    self != .text
  }

  public var activatesOnFirstClick: Bool {
    self != .text
  }

  public var minimumSize: CanvasSize {
    switch self {
    case .text: TextTileMetrics.minimumSize
    default: CanvasNode.minimumSize
    }
  }

  public var offersLockMosaic: Bool {
    lockVisual != nil
  }

  public var lockVisual: LockVisual? {
    switch self {
    case .rain: .digitalRain
    case .drops: .rain
    default: nil
    }
  }

  /// SF Symbol used by the sidebar, create sheet, and the MRU HUD.
  public var systemImage: String {
    switch self {
    case .note: "note.text"
    case .sticky: "note"
    case .text: "textformat"
    case .terminal: "terminal"
    case .web: "globe"
    case .agent: "cpu"
    case .windowStream: "macwindow.on.rectangle"
    case .image: "photo"
    case .code: "curlybraces"
    case .files: "folder"
    case .git: "arrow.triangle.branch"
    case .rain: "cloud.heavyrain"
    case .drops: "cloud.rain"
    case .noise: "waveform"
    case .loopDoc: "doc.text"
    case .loopCode: "chevron.left.forwardslash.chevron.right"
    case .loopVerification: "checkmark.seal"
    case .placeholder: "rectangle.dashed"
    }
  }
}

public enum LockVisual: String, Equatable, Sendable {
  case digitalRain
  case rain
}

/// A file on its way onto the canvas, already resolved to a tile kind — and for
/// images to their natural size — so the feature layer never opens anything.
///
/// The tile references the file where it lies; nothing is copied into the app.
public struct DroppedFile: Equatable, Sendable {
  public var path: String
  public var title: String
  public var kind: CanvasNodeKind
  /// Images only: what the tile's proportions are derived from.
  public var pixelSize: CanvasSize?

  public init(path: String, title: String, kind: CanvasNodeKind, pixelSize: CanvasSize? = nil) {
    self.path = path
    self.title = title
    self.kind = kind
    self.pixelSize = pixelSize
  }

  public static func image(path: String, title: String, pixelSize: CanvasSize) -> Self {
    Self(path: path, title: title, kind: .image, pixelSize: pixelSize)
  }

  public static func code(path: String, title: String) -> Self {
    Self(path: path, title: title, kind: .code)
  }

  /// The frame this tile takes on the canvas. An image keeps its own
  /// proportions, scaled to sit comfortably in view rather than at whatever a
  /// camera produced; anything else takes a readable default.
  ///
  /// A very thin image is widened to stay grabbable — the tile is a frame and
  /// the image letterboxes inside it, so that never distorts anything.
  public func tileSize(
    fittingInto bounds: CanvasSize = CanvasSize(width: 420, height: 320),
    minimum: Double = 140
  ) -> CanvasSize {
    guard let pixelSize, pixelSize.width > 0, pixelSize.height > 0 else { return bounds }
    let scale = min(
      bounds.width / pixelSize.width,
      bounds.height / pixelSize.height
    )
    return CanvasSize(
      width: min(bounds.width, max(minimum, pixelSize.width * scale)),
      height: min(bounds.height, max(minimum, pixelSize.height * scale))
    )
  }
}

public enum NodeRenderTier: Equatable, Sendable {
  case thumbnail
  case preview
  case live
}

public struct CanvasNode: Equatable, Identifiable, Sendable {
  /// The digits a camera shortcut can use — the chord is ⌘ plus one key, so
  /// ⌘0 is out and there are nine of them. Every producer of a shortcut (the
  /// tile settings menu, the key monitor, the agent surface) validates here.
  public static let shortcutDigits: ClosedRange<Int> = 1...9

  /// Smallest a tile may be dragged, scaled or set to. Below this a title bar
  /// and its buttons stop fitting.
  public static let minimumSize = CanvasSize(width: 120, height: 80)

  public var id: CanvasNodeID
  public var kind: CanvasNodeKind
  public var title: String
  public var frame: CanvasRect
  /// Plain text body. Deliberately not an archived attributed string: tile
  /// content has to stay legible to the data-layer agent surface.
  public var content: String
  /// The explicit workspace this tile belongs to. Nil means that the tile is
  /// free in its room. Geometry is deliberately not consulted to infer this
  /// value; frames and membership are independent pieces of state.
  public var workspaceID: UUID?
  /// The ⌘-digit camera shortcut assigned to this tile (1–9), or nil. Unique
  /// within a room: pressing ⌘N jumps the camera to this tile, or maximizes
  /// it when a fullscreen presentation is already up.
  public var shortcutDigit: Int?
  /// Sticky tiles only; nil reads as `StickyColor.standard`. Its own column
  /// rather than content JSON so the body stays plain agent-legible text.
  public var stickyColor: StickyColor?
  /// Independent of tile content, directory and provider session.
  public var profile: AgentProfile?

  public var effectiveProfile: AgentProfile? {
    profile ?? (kind == .agent ? AgentTileConfiguration.parse(content: content)?.profile : nil)
  }

  public var profileTitle: String {
    let label = title.isEmpty ? kind.rawValue.capitalized : title
    return effectiveProfile?.title(for: label) ?? label
  }

  public init(
    id: CanvasNodeID = CanvasNodeID(),
    kind: CanvasNodeKind = .placeholder,
    title: String,
    frame: CanvasRect,
    content: String = "",
    workspaceID: UUID? = nil,
    shortcutDigit: Int? = nil,
    stickyColor: StickyColor? = nil,
    profile: AgentProfile? = nil
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.frame = frame
    self.content = content
    self.workspaceID = workspaceID
    self.shortcutDigit = shortcutDigit
    self.stickyColor = stickyColor
    self.profile = profile
  }

  public var agentTool: AgentTool? {
    agentConfiguration?.tool
  }

  public var agentConfiguration: AgentTileConfiguration? {
    guard kind == .agent else { return nil }
    guard var configuration = AgentTileConfiguration.parse(content: content) else { return nil }
    configuration.profile = effectiveProfile
    return configuration
  }

  /// Session this tile enters. Explicit when stored; otherwise the tile id.
  public var agentSessionID: UUID? {
    guard agentTool != nil else { return nil }
    return agentConfiguration?.sessionID ?? id.rawValue
  }
}

/// The durable workspace domain value. Its active fields deliberately do not
/// include the retired region rectangle, layout, or wallpaper. The canvas
/// presentation module may project this value into its legacy rectangle while
/// that UI is still present, but persistence and membership use this value's
/// identity and anchor only.
public struct CanvasWorkspace: Equatable, Identifiable, Sendable {
  public static let shortcutDigits: ClosedRange<Int> = 0...9

  public var id: UUID
  public var name: String
  /// One-line description, shown alongside the name where there is room —
  /// the fullscreen header, not the canvas title strip.
  public var summary: String
  public var directoryPath: String?
  /// Durable hub position. Nil is used only before first placement.
  public var anchor: CanvasPoint?
  public var accent: WorkspaceAccent
  /// Workspace-local camera shortcut (0–9), independent from tile shortcuts.
  public var shortcutDigit: Int?
  /// Durable workspace preference: fold member tiles into hub presentation.
  public var isFolded: Bool

  public init(
    id: UUID,
    name: String,
    summary: String = "",
    directory: String? = nil,
    anchor: CanvasPoint? = nil,
    accent: WorkspaceAccent = .standard,
    shortcut: Int? = nil,
    isFolded: Bool = false
  ) {
    self.id = id
    self.name = name
    self.summary = summary
    self.directoryPath = directory
    self.anchor = anchor
    self.accent = accent
    self.shortcutDigit = shortcut
    self.isFolded = isFolded
  }

  /// Data-oriented spelling for the workspace directory.
  public var directory: String? {
    get { directoryPath }
    set { directoryPath = newValue }
  }

  /// Data-oriented spelling for the workspace shortcut.
  public var shortcut: Int? {
    get { shortcutDigit }
    set { shortcutDigit = newValue }
  }

  public static func isValidShortcut(_ digit: Int?) -> Bool {
    guard let digit else { return true }
    return shortcutDigits.contains(digit)
  }
}

/// Compatibility presentation state for the retired rectangle canvas. This is
/// deliberately separate from `CanvasWorkspace`: the legacy size, layout, and
/// wallpaper are display state, not workspace identity or membership facts.
/// It has no containment or hit-testing behavior; those operations stay at the
/// MosaicCanvas boundary.
public struct CanvasWorkspacePresentation: Equatable, Identifiable, Sendable {
  public var workspace: CanvasWorkspace
  public var frame: CanvasRect
  public var layout: WorkspaceLayout
  public var wallpaper: WorkspaceWallpaper

  public init(
    workspace: CanvasWorkspace,
    frame: CanvasRect = .zero,
    layout: WorkspaceLayout = .freeform,
    wallpaper: WorkspaceWallpaper = .none
  ) {
    self.workspace = workspace
    self.frame = frame
    self.layout = layout
    self.wallpaper = wallpaper
  }

  /// Transitional initializer for callers that still assemble the clean
  /// workspace and its presentation values together.
  public init(
    id: UUID,
    name: String,
    summary: String = "",
    directoryPath: String? = nil,
    anchor: CanvasPoint? = nil,
    frame: CanvasRect = .zero,
    layout: WorkspaceLayout = .freeform,
    accent: WorkspaceAccent = .standard,
    wallpaper: WorkspaceWallpaper = .none,
    shortcutDigit: Int? = nil,
    isFolded: Bool = false
  ) {
    self.workspace = CanvasWorkspace(
      id: id,
      name: name,
      summary: summary,
      directory: directoryPath,
      anchor: anchor,
      accent: accent,
      shortcut: shortcutDigit,
      isFolded: isFolded
    )
    self.frame = frame
    self.layout = layout
    self.wallpaper = wallpaper
  }

  public var id: UUID { workspace.id }
  public var name: String {
    get { workspace.name }
    set { workspace.name = newValue }
  }
  public var summary: String {
    get { workspace.summary }
    set { workspace.summary = newValue }
  }
  public var directoryPath: String? {
    get { workspace.directoryPath }
    set { workspace.directoryPath = newValue }
  }
  public var anchor: CanvasPoint? {
    get { workspace.anchor }
    set { workspace.anchor = newValue }
  }
  public var accent: WorkspaceAccent {
    get { workspace.accent }
    set { workspace.accent = newValue }
  }
  public var shortcutDigit: Int? {
    get { workspace.shortcutDigit }
    set { workspace.shortcutDigit = newValue }
  }
  public var isFolded: Bool {
    get { workspace.isFolded }
    set { workspace.isFolded = newValue }
  }
}

public enum NodeRenderTierResolver {
  public static let previewMinimumZoom = 0.35
  public static let previewMinimumScreenHeight = 48.0
  public static func tier(
    for node: CanvasNode,
    viewport: CanvasViewport,
    isSelected: Bool,
    isFocused: Bool
  ) -> NodeRenderTier {
    // `.live` means "running the real, expensive view" — for a note that is an
    // NSTextView, for a terminal it will be a PTY. Only the focused tile earns
    // it; selection alone must not, or select-all would spin up one live view
    // per visible tile.
    if isFocused {
      return .live
    }

    let screenHeight = node.frame.height * viewport.zoom
    if viewport.zoom < previewMinimumZoom || screenHeight < previewMinimumScreenHeight {
      return .thumbnail
    }
    return .preview
  }
}
