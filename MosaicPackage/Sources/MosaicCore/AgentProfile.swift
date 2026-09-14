import Foundation

/// A reusable working identity, independent of CLI, folder and conversation.
/// Tiles keep a snapshot so editing the catalog never changes a live agent.
public struct AgentProfile: Codable, Equatable, Hashable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var instructions: String
  public var avatarSeed: String
  public var faceStyle: RobotFaceStyle
  public var color: WorkspaceAccent?
  public var avatarRecipe: RobotAvatarRecipe

  public init(
    id: UUID = UUID(), name: String, instructions: String = "",
    avatarSeed: String = UUID().uuidString,
    faceStyle: RobotFaceStyle = .classic, color: WorkspaceAccent? = nil,
    avatarRecipe: RobotAvatarRecipe = .layered
  ) {
    self.id = id
    self.name = name
    self.instructions = instructions
    self.avatarSeed = avatarSeed
    self.faceStyle = faceStyle
    self.color = color
    self.avatarRecipe = avatarRecipe
  }

  private enum CodingKeys: String, CodingKey {
    case id, name, instructions, avatarSeed, faceStyle, color, avatarRecipe
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    name = try values.decode(String.self, forKey: .name)
    instructions = try values.decode(String.self, forKey: .instructions)
    avatarSeed = try values.decode(String.self, forKey: .avatarSeed)
    faceStyle = try values.decodeIfPresent(RobotFaceStyle.self, forKey: .faceStyle) ?? .classic
    color = try values.decodeIfPresent(WorkspaceAccent.self, forKey: .color)
    avatarRecipe = try values.decodeIfPresent(RobotAvatarRecipe.self, forKey: .avatarRecipe) ?? .original
  }

  public static let examples: [Self] = [
    Self(
      id: UUID(uuidString: "00000000-0000-4000-8000-000000000101")!,
      name: "Builder",
      instructions: "Implement the user's requested changes. Inspect the existing code first, preserve unrelated work, and run focused validation. Explain what changed and what you verified.",
      avatarSeed: "mosaic-builder-v1"
    ),
    Self(
      id: UUID(uuidString: "00000000-0000-4000-8000-000000000102")!,
      name: "Reviewer",
      instructions: "Review the code and changes for correctness, regressions, and missing validation. Report actionable findings with file references. Do not modify files unless the user explicitly asks you to. If there are no findings, say so and mention any validation limits.",
      avatarSeed: "mosaic-reviewer-v1"
    ),
  ]

  /// Fixed FNV-1a over UTF-8. Do not use Swift's randomized Hasher here.
  /// This recipe is v1: preserve it so saved faces do not change on upgrade.
  public var avatarCode: UInt64 {
    avatarSeed.utf8.reduce(14_695_981_039_346_656_037) {
      ($0 ^ UInt64($1)) &* 1_099_511_628_211
    }
  }

  public var launchInstructions: String {
    "Your working identity in Mosaic is \(name).\n\(instructions)"
  }

  /// Keep the tile's own title available when several tiles share one profile.
  public func title(for tileTitle: String) -> String {
    tileTitle.isEmpty || tileTitle == name ? name : "\(name) · \(tileTitle)"
  }
}

/// Missing versions decode as the original artwork. Upgrades are explicit.
public enum RobotAvatarRecipe: Int, Codable, Sendable {
  case original = 1
  case layered = 2
}

public enum RobotFaceStyle: String, Codable, CaseIterable, Sendable {
  case classic, visor, cyclops, cat, satellite, arcade

  public var title: String { rawValue.capitalized }
}
