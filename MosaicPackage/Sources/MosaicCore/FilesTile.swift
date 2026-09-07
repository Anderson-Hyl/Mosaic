import Foundation

/// Durable state of a files tile, riding in its `content` column as JSON —
/// the `WindowStreamBinding` pattern. An untouched tile keeps empty content:
/// `contentValue` collapses the default configuration to "" so nothing is
/// written until the user configures something.
///
/// - `rootPath`: absolute override — set when a folder is dropped onto the
///   canvas, so the tile browses that folder wherever the room points.
/// - `rootSubdirectory`: relative to the base directory (workspace directory
///   when placed in a region, else the room's, else home). Empty means the
///   base itself.
/// - `selectedPath`: the file the preview pane shows, absolute.
public struct FilesTileConfiguration: Equatable, Sendable, Codable {
  public var rootPath: String?
  public var rootSubdirectory: String
  public var selectedPath: String?

  public init(
    rootPath: String? = nil,
    rootSubdirectory: String = "",
    selectedPath: String? = nil
  ) {
    self.rootPath = rootPath
    self.rootSubdirectory = rootSubdirectory
    self.selectedPath = selectedPath
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    rootPath = try container.decodeIfPresent(String.self, forKey: .rootPath)
    rootSubdirectory = try container.decodeIfPresent(String.self, forKey: .rootSubdirectory) ?? ""
    selectedPath = try container.decodeIfPresent(String.self, forKey: .selectedPath)
  }

  /// Never fails: empty or unparseable content is a tile that has not been
  /// configured, not an error worth surfacing.
  public static func parse(content: String) -> FilesTileConfiguration {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8),
      let configuration = try? JSONDecoder().decode(FilesTileConfiguration.self, from: data)
    else { return FilesTileConfiguration() }
    return configuration
  }

  public var contentValue: String {
    guard self != FilesTileConfiguration() else { return "" }
    let encoder = JSONEncoder()
    // Stable key order so re-encoding an unchanged value never dirties the tile.
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(self) else { return "" }
    return String(decoding: data, as: UTF8.self)
  }

  /// The directory the tree lists, given the tile's base directory.
  public func resolvedRoot(base: String) -> String {
    let root = rootPath ?? base
    let sub = rootSubdirectory.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !sub.isEmpty else { return root }
    return (root as NSString).appendingPathComponent(sub)
  }
}

public enum TileDirectory {
  /// Resolves a tile's inherited directory from explicit membership. The
  /// workspace collection is already scoped to one room, so an unknown or
  /// dangling id safely falls back to the room directory.
  public static func inherited(
    node: CanvasNode,
    workspaces: [CanvasWorkspace],
    room: String?
  ) -> String? {
    inherited(workspaceID: node.workspaceID, workspaces: workspaces, room: room)
  }

  /// Resolves an explicit workspace id without ever consulting tile geometry.
  public static func inherited(
    workspaceID: UUID?,
    workspaces: [CanvasWorkspace],
    room: String?
  ) -> String? {
    let workspaceDirectory = workspaceID.flatMap { id in
      workspaces.first(where: { $0.id == id })?.directoryPath
    }
    return inherited(workspace: workspaceDirectory, room: room)
  }

  public static func inherited(workspace: String?, room: String?) -> String? {
    if let workspace = Self.nonEmpty(workspace) { return workspace }
    if let room = Self.nonEmpty(room) { return room }
    return nil
  }

  public static func pinningInherited(
    kind: CanvasNodeKind,
    content: String,
    directory: String
  ) -> String {
    guard let pin = Self.nonEmpty(directory) else { return content }
    switch kind {
    case .git:
      var configuration = GitTileConfiguration.parse(content: content)
      guard Self.nonEmpty(configuration.rootPath) == nil else { return content }
      configuration.rootPath = pin
      return configuration.contentValue
    case .files:
      var configuration = FilesTileConfiguration.parse(content: content)
      guard Self.nonEmpty(configuration.rootPath) == nil else { return content }
      configuration.rootPath = pin
      return configuration.contentValue
    default:
      return content
    }
  }

  public static func majority(
    nodes: [CanvasNode],
    workspaces: [CanvasWorkspace],
    room: String?
  ) -> String? {
    var counts: [String: Int] = [:]
    var order: [String] = []
    for node in nodes {
      guard let path = resolvedLaunch(node: node, workspaces: workspaces, room: room) else {
        continue
      }
      if counts[path] == nil { order.append(path) }
      counts[path, default: 0] += 1
    }
    guard let best = counts.values.max() else { return nil }
    return order.first { counts[$0] == best }
  }

  public static func resolvedLaunch(
    node: CanvasNode,
    workspaces: [CanvasWorkspace],
    room: String?
  ) -> String? {
    switch node.kind {
    case .files:
      if let pin = nonEmpty(FilesTileConfiguration.parse(content: node.content).rootPath) {
        return pin
      }
    case .git:
      if let pin = nonEmpty(GitTileConfiguration.parse(content: node.content).rootPath) {
        return pin
      }
    case .agent:
      if let pin = nonEmpty(node.agentConfiguration?.workingDirectory) {
        return pin
      }
    default:
      break
    }
    return inherited(node: node, workspaces: workspaces, room: room)
  }

  public static func isDirectoryLagging(launch: String?, workspace: String?) -> Bool {
    guard let workspace = nonEmpty(workspace) else { return false }
    guard let launch = nonEmpty(launch) else { return false }
    return launch != workspace
  }

  private static func nonEmpty(_ path: String?) -> String? {
    guard let path else { return nil }
    let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
