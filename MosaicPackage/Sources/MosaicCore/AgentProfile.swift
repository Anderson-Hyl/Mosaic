import Foundation
import MosaicGeometry

/// A reusable working identity, independent of CLI, folder and conversation.
/// Tiles keep a snapshot so editing the catalog never changes a live agent.
public struct AgentProfile: Codable, Equatable, Hashable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var instructions: String
  public var avatarSeed: String
  public var faceStyle: RobotFaceStyle
  /// Always set. Profiles saved before the color was mandatory used `nil` to
  /// mean "follow the app tint"; those decode to `standard`.
  public var color: WorkspaceAccent

  public init(
    id: UUID = UUID(), name: String, instructions: String = "",
    avatarSeed: String = AgentProfile.randomSeed(),
    faceStyle: RobotFaceStyle = .classic, color: WorkspaceAccent = .standard
  ) {
    self.id = id
    self.name = name
    self.instructions = instructions
    self.avatarSeed = avatarSeed
    self.faceStyle = faceStyle
    self.color = color
  }

  /// A short, readable seed — a word and a number. The artwork only hashes the
  /// string, so the shape is free, and a person can read it back off the
  /// picker's `seed://` row and type it again to get the same face.
  public static func randomSeed() -> String {
    let words = [
      "amber", "basalt", "cinder", "cobalt", "delta", "ember", "flint", "garnet",
      "harbor", "indigo", "jasper", "kelp", "lantern", "nimbus", "onyx", "prism",
      "quartz", "rivet", "sable", "tundra", "umber", "verdigris", "willow", "zircon",
    ]
    let word = words.randomElement() ?? "mosaic"
    return "\(word)-\(Int.random(in: 100...999))"
  }

  private enum CodingKeys: String, CodingKey {
    case id, name, instructions, avatarSeed, faceStyle, color
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    name = try values.decode(String.self, forKey: .name)
    instructions = try values.decode(String.self, forKey: .instructions)
    avatarSeed = try values.decode(String.self, forKey: .avatarSeed)
    faceStyle = try values.decodeIfPresent(RobotFaceStyle.self, forKey: .faceStyle) ?? .classic
    color = try values.decodeIfPresent(WorkspaceAccent.self, forKey: .color) ?? .standard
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
  /// Keep seed hashing stable independently of the artwork that consumes it.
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

public enum RobotFaceStyle: String, Codable, CaseIterable, Sendable {
  case classic, visor, cyclops, cat, satellite, arcade

  public var title: String { rawValue.capitalized }

  // TODO: localize once a String Catalog is in place.
  /// The silhouette in one line, for the picker's family columns. The seed
  /// varies the features; the family owns the shape. Kept short enough to sit
  /// on one line under a family's well.
  public var blurb: String {
    switch self {
    case .classic: "Side ears and two feet"
    case .visor: "One wide lens"
    case .cyclops: "A single large eye"
    case .cat: "Ears and whiskers"
    case .satellite: "Side panels"
    case .arcade: "Console ledge"
    }
  }
}
