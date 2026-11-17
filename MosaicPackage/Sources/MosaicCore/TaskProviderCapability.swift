import Foundation

/// What a Task owner provider can do, kept to the providers that have a
/// review adapter. Not a plugin registry: add a case only with its adapter.
public struct TaskProviderCapability: Equatable, Sendable {
  public enum IDSource: Equatable, Sendable {
    /// Mosaic picks the session id at launch (Pi, Claude `--session-id`, Grok `-s`);
    /// for a generic CLI it is a Mosaic-minted id the CLI never sees.
    case chosenAtLaunch
    /// The agent picks it; Mosaic adopts the id the agent's own first
    /// Mosaic tool call reports (Codex `_meta.threadId`, Kiro's own session lock).
    case adoptedFromFirstToolCall
  }

  public enum ReviewTransport: Equatable, Sendable {
    case piExtension
    case blockingMCP
  }

  public var idSource: IDSource
  public var reviewTransport: ReviewTransport

  public init(idSource: IDSource, reviewTransport: ReviewTransport) {
    self.idSource = idSource
    self.reviewTransport = reviewTransport
  }
}

extension AgentTool {
  /// Nil when Mosaic has no Task review adapter for this tool.
  public var taskCapability: TaskProviderCapability? {
    switch self {
    case .pi: TaskProviderCapability(idSource: .chosenAtLaunch, reviewTransport: .piExtension)
    case .codex, .kiro: TaskProviderCapability(idSource: .adoptedFromFirstToolCall, reviewTransport: .blockingMCP)
    case .grok, .claude, .generic: TaskProviderCapability(idSource: .chosenAtLaunch, reviewTransport: .blockingMCP)
    case .prime: nil
    }
  }
}
