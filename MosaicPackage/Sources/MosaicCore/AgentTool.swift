import Foundation

public enum AgentTool: String, Equatable, Sendable, CaseIterable, Codable {
  case claude
  case codex
  case grok
  case pi
  case prime

  public var title: String {
    switch self {
    case .claude: "Claude"
    case .codex: "Codex"
    case .grok: "Grok"
    case .pi: "Pi"
    case .prime: "Prime"
    }
  }

  public var command: String {
    switch self {
    case .prime: "prime-agent"
    default: rawValue
    }
  }

  public var systemImage: String {
    switch self {
    case .claude: "sparkle"
    case .codex: "chevron.left.forwardslash.chevron.right"
    case .grok: "bolt"
    case .pi: "terminal"
    case .prime: "diamond"
    }
  }

  public static let promoted: [AgentTool] = [.claude, .codex]
}
