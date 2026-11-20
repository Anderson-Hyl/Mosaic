import Foundation
import MosaicCore

/// A read-only projection, not a second selection store. Window visibility is
/// owned by the native split item and never follows this value.
enum InspectorSubject: Equatable {
  case empty
  case unsupportedSelection
  case workspace(Workspace)
  case tile(Tile)

  /// Display-only projection of one tile. Deliberately does NOT hold the
  /// CanvasNode: node content is a plain-text body that can be long, and
  /// the subject is rebuilt and Equatable-compared on every state change
  /// in apply(). Every field here is a small display value.
  struct Tile: Equatable {
    var id: CanvasNodeID
    var kind: CanvasNodeKind
    var title: String
    var primaryPath: String?
    var gitRootPath: String?
    /// Node ids whose attention status feeds the Activity row. Exactly
    /// [id] when the kind carries a process, else [].
    var processNodeIDs: [CanvasNodeID]
    /// The agent profile's name, when the tile has one. Display-only:
    /// never instructions, face style, avatar seed, or color. Whether it
    /// becomes a pool row is decided in properties(for:), not here.
    var profileName: String?
    /// Kind-specific read-only rows for the property pool, in order:
    /// attribution, Profile, one kind row, Color swatch (sticky only,
    /// visual — no text value), Size, Shortcut — each omitted when
    /// inapplicable. At most 5 in practice (an agent member tile with
    /// a shortcut); never more than 6; exceeding 6 is a programmer
    /// error.
    var properties: [Property]

    struct Property: Equatable {
      var caption: String
      var value: String
      /// When non-nil, the row renders this fill as a swatch instead
      /// of text: `value` is then empty and the view hides the value
      /// field. `swatchLabel` is the VoiceOver-only name (never
      /// displayed as text).
      var swatch: MosaicRGBA? = nil
      var swatchLabel: String? = nil
    }

    /// - Parameters:
    ///   - workspaceName: the resolved workspace domain name for a member
    ///     tile, or nil for a free tile. The derivation applies the
    ///     "Untitled Workspace" fallback before passing it in.
    ///   - roomName: the resolved current room name for a free tile, or
    ///     nil for a member tile. The derivation applies the
    ///     "Untitled Room" fallback before passing it in.
    ///   The names are used only to build `properties`; they are not
    ///   stored as fields.
    init(node: CanvasNode, workspaceName: String?, roomName: String?) {
      id = node.id
      kind = node.kind
      title = node.kind == .agent
        ? node.profileTitle
        : (node.title.isEmpty ? node.kind.rawValue.capitalized : node.title)
      primaryPath = Self.primaryPath(for: node)
      gitRootPath = Self.gitRootPath(for: node)
      processNodeIDs = node.kind.carriesProcess ? [node.id] : []
      profileName = Self.trimmed(node.effectiveProfile?.name)
      properties = Self.properties(
        for: node, profileName: profileName,
        workspaceName: workspaceName, roomName: roomName)
      assert(properties.count <= 6, "Tile property pool holds at most 6 rows")
    }

    /// The tile's "directory" value. One function, one exhaustive switch,
    /// no default case: adding a CanvasNodeKind fails to compile until
    /// it is mapped here. All decoders are the kinds' existing total
    /// parse entry points (never throw, default on bad input).
    static func primaryPath(for node: CanvasNode) -> String? {
      let raw: String?
      switch node.kind {
      case .files:
        raw = FilesTileConfiguration.parse(content: node.content).rootPath
      case .git:
        raw = GitTileConfiguration.parse(content: node.content).rootPath
      case .agent:
        raw = AgentTileConfiguration.parse(content: node.content)?.workingDirectory
      case .image, .code, .web:
        raw = node.content
      case .note, .sticky, .text, .terminal, .rain, .drops, .noise,
        .windowStream, .placeholder:
        raw = nil
      }
      return trimmed(raw)
    }

    /// The directory a git caption may be read from, if any. Deliberately
    /// narrower than primaryPath: a files root is a directory, not a
    /// checkout, and captioning it would print "Unavailable" noise for
    /// an ordinary non-repository directory.
    static func gitRootPath(for node: CanvasNode) -> String? {
      let raw: String?
      switch node.kind {
      case .git:
        raw = GitTileConfiguration.parse(content: node.content).rootPath
      case .agent:
        raw = AgentTileConfiguration.parse(content: node.content)?.workingDirectory
      case .note, .sticky, .text, .terminal, .web, .image, .code, .files,
        .rain, .drops, .noise, .windowStream, .placeholder:
        raw = nil
      }
      return trimmed(raw)
    }

    /// Kind-specific read-only rows, in order: attribution, Profile, one
    /// kind row, Color swatch (sticky only, visual, no text value),
    /// Size, then the Shortcut row.
    /// Every value is trimmed; an empty value omits the row.
    /// The Profile row appears only when it adds information: the name
    /// slot already uses profileTitle, so when the tile's own title is
    /// empty or already is the profile name, the name slot already shows
    /// it and a Profile row would duplicate it. The rule lives here, in
    /// the derivation, because render cannot recover the tile's own
    /// title from the subject (an agent tile's subject title is its
    /// profileTitle, not its own title).
    /// Attribution is exactly one row: Workspace for a member tile,
    /// Room for a free tile. Position is deliberately absent: the origin
    /// changes on every drag, and putting it in the subject would
    /// re-render the pane continuously while dragging; size changes
    /// only on resize, so it is stable.
    static func properties(
      for node: CanvasNode, profileName: String?,
      workspaceName: String?, roomName: String?
    ) -> [Property] {
      var properties: [Property] = []
      if let workspaceName {
        properties.append(Property(caption: "Workspace", value: workspaceName))
      } else if let roomName {
        properties.append(Property(caption: "Room", value: roomName))
      }
      if let profileName, !node.title.isEmpty, node.title != profileName {
        properties.append(Property(caption: "Profile", value: profileName))
      }
      switch node.kind {
      case .agent:
        if let config = AgentTileConfiguration.parse(content: node.content) {
          properties.append(Property(caption: "Tool", value: config.tool.title))
        }
      case .files:
        if let selected = trimmed(FilesTileConfiguration.parse(content: node.content).selectedPath) {
          properties.append(Property(caption: "Selected path", value: selected))
        }
      case .git:
        if let base = trimmed(GitTileConfiguration.parse(content: node.content).baseRef) {
          properties.append(Property(caption: "Base branch", value: base))
        }
      case .sticky:
        // Sticky color IS the tile's body color, so it is defining
        // information, not decoration. Nil reads as standard. The row
        // is a visual swatch, not text: the title survives only as
        // the swatch's VoiceOver label.
        let color = node.stickyColor ?? .standard
        properties.append(Property(caption: "Color", value: "", swatch: color.fill, swatchLabel: color.title))
      case .note, .text, .terminal, .web, .image, .code, .rain,
        .drops, .noise, .windowStream, .placeholder:
        break
      }
      properties.append(Property(
        caption: "Size",
        value: "\(dimensionText(node.frame.size.width)) × \(dimensionText(node.frame.size.height))"))
      if let digit = node.shortcutDigit {
        properties.append(Property(caption: "Shortcut", value: "⌘\(digit)"))
      }
      return properties
    }

    /// Integral dimensions print without a fraction ("320"); anything
    /// else prints with one decimal ("320.5").
    private static func dimensionText(_ value: Double) -> String {
      value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
    }

    private static func trimmed(_ value: String?) -> String? {
      let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return trimmed.isEmpty ? nil : trimmed
    }
  }

  /// Node ids whose attention status feeds the Activity row, for any
  /// subject. The hub case returns its process members; the tile case
  /// its single process id; anything else is empty.
  var processNodeIDs: [CanvasNodeID] {
    switch self {
    case let .workspace(workspace): workspace.processMemberIDs
    case let .tile(tile): tile.processNodeIDs
    case .empty, .unsupportedSelection: []
    }
  }

  struct Workspace: Equatable {
    var value: CanvasWorkspace
    var memberCount: Int
    var processMemberIDs: [CanvasNodeID]
    var members: [Member] = []
    var shortcutOwners: [Int: String] = [:]
    var destinations: [Destination] = []
    var roomDestinations: [Destination] = []
  }

  struct Destination: Equatable {
    var id: UUID
    var name: String
  }

  struct Member: Equatable {
    var id: CanvasNodeID
    var title: String
    var kind: CanvasNodeKind
    /// Persistent fold/reveal only; camera aggregation is not membership state.
    var isHidden: Bool
  }
}

extension AppFeature.State {
  var inspectorSubject: InspectorSubject {
    guard phase == .ready, roomID != nil,
      pendingWorkspaceFocus == nil
    else { return .empty }
    // activeWorkspaceID survives Escape and room restoration as directory
    // context. Only the current Hub presentation is an inspected selection.
    let selectedIDs = canvas.selection.union(canvas.focusedNodeID.map { [$0] } ?? [])
    if let expandedWorkspaceID,
      let workspace = canvas.workspaceDomains.first(where: { $0.id == expandedWorkspaceID }),
      selectedIDs.allSatisfy({ canvas.nodes[id: $0]?.workspaceID == workspace.id })
    {
      let members = canvas.nodes.filter { $0.workspaceID == workspace.id }
      return .workspace(.init(
        value: workspace,
        memberCount: members.count,
        processMemberIDs: members.filter(\.kind.carriesProcess).map(\.id),
        members: members.map {
          .init(id: $0.id, title: $0.title, kind: $0.kind,
            isHidden: workspace.isFolded && !revealedWorkspaceMemberIDs.contains($0.id))
        },
        shortcutOwners: canvas.workspaceDomains.reduce(into: [:]) { result, other in
          guard other.id != workspace.id, let digit = other.shortcutDigit else { return }
          result[digit] = other.name.isEmpty ? "Untitled Workspace" : other.name
        },
        destinations: canvas.workspaceDomains.filter { $0.id != workspace.id }.map {
          .init(id: $0.id, name: $0.name.isEmpty ? "Untitled Workspace" : $0.name)
        },
        roomDestinations: outline.filter { $0.id != roomID }.map {
          .init(id: $0.id, name: $0.name.isEmpty ? "Untitled Room" : $0.name)
        }
      ))
    }
    // A tile subject exists only when no workspace resolves from
    // expandedWorkspaceID. When a hub does resolve but the selection
    // fails the hub arm above, the result stays .unsupportedSelection:
    // a selection-only change does not collapse the hub, so a
    // marquee-selected non-member tile under an expanded hub is
    // unsupported until a focus action resolves it.
    if expandedWorkspaceID == nil
      || canvas.workspaceDomains.first(where: { $0.id == expandedWorkspaceID }) == nil,
      selectedIDs.count == 1, let id = selectedIDs.first,
      let node = canvas.nodes[id: id]
    {
      // Attribution names are resolved here, with the same fallbacks
      // the hub derivation uses; the payload only renders them.
      let workspaceName: String?
      let roomName: String?
      if let workspaceID = node.workspaceID {
        let domainName = canvas.workspaceDomains.first(where: { $0.id == workspaceID })?.name
        workspaceName = domainName?.isEmpty == false ? domainName : "Untitled Workspace"
        roomName = nil
      } else {
        workspaceName = nil
        let currentRoomName = outline.first(where: { $0.id == roomID })?.name
        roomName = currentRoomName?.isEmpty == false ? currentRoomName : "Untitled Room"
      }
      return .tile(.init(node: node, workspaceName: workspaceName, roomName: roomName))
    }
    return canvas.selection.isEmpty && canvas.focusedNodeID == nil ? .empty : .unsupportedSelection
  }
}
