import Foundation

public enum AgentTool: String, Equatable, Sendable, CaseIterable, Codable {
  case claude
  case codex
  case grok

  public var title: String {
    switch self {
    case .claude: "Claude"
    case .codex: "Codex"
    case .grok: "Grok"
    }
  }

  public var command: String { rawValue }

  public var systemImage: String {
    switch self {
    case .claude: "sparkle"
    case .codex: "chevron.left.forwardslash.chevron.right"
    case .grok: "bolt"
    }
  }

  public static let promoted: [AgentTool] = [.claude, .codex]
}
