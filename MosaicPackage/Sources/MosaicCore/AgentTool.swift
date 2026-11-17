import Foundation

public enum AgentTool: String, Equatable, Sendable, CaseIterable, Codable {
  case claude
  case codex
  case grok
  case kiro
  case pi
  case prime

  public var title: String {
    switch self {
    case .claude: "Claude"
    case .codex: "Codex"
    case .grok: "Grok"
    case .kiro: "Kiro"
    case .pi: "Pi"
    case .prime: "Prime"
    }
  }

  public var command: String {
    switch self {
    case .prime: "prime-agent"
    case .kiro: "kiro-cli"
    default: rawValue
    }
  }

  public var systemImage: String {
    switch self {
    case .claude: "sparkle"
    case .codex: "chevron.left.forwardslash.chevron.right"
    case .grok: "bolt"
    case .kiro: "k.circle"
    case .pi: "terminal"
    case .prime: "diamond"
    }
  }

  public static let promoted: [AgentTool] = [.claude, .codex]

  /// Agents offered as a plain tile. Kiro picks its own session id and a plain
  /// tile has no way to learn it, so Kiro is only a Task owner.
  public static let tileChoices: [AgentTool] = allCases.filter { $0 != .kiro }
}
