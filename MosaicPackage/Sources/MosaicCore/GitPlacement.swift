import Foundation

public enum GitDirectorySource: Equatable, Sendable {
  case pin
  case workspace
  case room
  case home

  public static func resolve(
    isPinned: Bool,
    workspaceDirectory: String?,
    roomDirectory: String?
  ) -> GitDirectorySource {
    if isPinned { return .pin }
    if TileDirectory.inherited(workspace: workspaceDirectory, room: nil) != nil {
      return .workspace
    }
    if TileDirectory.inherited(workspace: nil, room: roomDirectory) != nil {
      return .room
    }
    return .home
  }
}

public struct GitPlacementContext: Equatable, Sendable {
  public var currentWorkspaceID: UUID?
  public var gitWorkspaces: [GitWorkspaceCandidate]

  public init(
    currentWorkspaceID: UUID? = nil,
    gitWorkspaces: [GitWorkspaceCandidate] = []
  ) {
    self.currentWorkspaceID = currentWorkspaceID
    self.gitWorkspaces = gitWorkspaces
  }
}

public struct GitWorkspaceCandidate: Equatable, Sendable, Identifiable {
  public var id: UUID
  public var name: String

  public init(id: UUID, name: String) {
    self.id = id
    self.name = name
  }

  public var displayName: String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "Untitled" : trimmed
  }
}

public enum GitPlacementAction: Equatable, Sendable {
  case followContainer(GitDirectorySource)
  case moveInto(GitWorkspaceCandidate)
  case bindWorkspace
  case bindRoom

  public var isPrimary: Bool {
    switch self {
    case .moveInto, .followContainer: true
    case .bindWorkspace, .bindRoom: false
    }
  }

  public var title: String {
    switch self {
    case .followContainer(.workspace):
      "Follow workspace folder"
    case .followContainer:
      "Follow room folder"
    case let .moveInto(workspace):
      "Move into \(workspace.displayName)"
    case .bindWorkspace:
      "Choose a git folder for this workspace…"
    case .bindRoom:
      "Choose a git folder for this room…"
    }
  }
}

public struct GitPlacementGuidance: Equatable, Sendable {
  public var headline: String
  public var detail: String
  public var probePath: String
  public var source: GitDirectorySource
  public var actions: [GitPlacementAction]

  public init(
    headline: String,
    detail: String,
    probePath: String,
    source: GitDirectorySource,
    actions: [GitPlacementAction]
  ) {
    self.headline = headline
    self.detail = detail
    self.probePath = probePath
    self.source = source
    self.actions = actions
  }

  public static func make(
    error: String,
    probePath: String,
    source: GitDirectorySource,
    currentWorkspaceID: UUID?,
    gitWorkspaces: [GitWorkspaceCandidate]
  ) -> GitPlacementGuidance {
    let destinations = gitWorkspaces.filter { $0.id != currentWorkspaceID }
    var actions: [GitPlacementAction] = []
    if source == .pin {
      actions.append(.followContainer(currentWorkspaceID == nil ? .room : .workspace))
    }
    for destination in destinations.prefix(4) {
      actions.append(.moveInto(destination))
    }
    if currentWorkspaceID != nil {
      if !gitWorkspaces.contains(where: { $0.id == currentWorkspaceID }) {
        actions.append(.bindWorkspace)
      }
    } else {
      actions.append(.bindRoom)
    }
    return GitPlacementGuidance(
      headline: error,
      detail: detail(for: source),
      probePath: probePath,
      source: source,
      actions: actions
    )
  }

  private static func detail(for source: GitDirectorySource) -> String {
    switch source {
    case .pin:
      "This folder was pinned when the tile moved rooms. It is not a git checkout."
    case .workspace:
      "This workspace folder is not a git checkout."
    case .room:
      "This room folder is not a git checkout."
    case .home:
      "This tile is using the home folder, which is not a git checkout."
    }
  }
}
