import Foundation
import MosaicGeometry

public struct LiveSessionCensus: Equatable, Sendable {
  public var agents: Int
  public var terminals: Int
  public var sampleTitle: String?

  public init(agents: Int = 0, terminals: Int = 0, sampleTitle: String? = nil) {
    self.agents = agents
    self.terminals = terminals
    self.sampleTitle = sampleTitle
  }

  public var total: Int { agents + terminals }
  public var isEmpty: Bool { total == 0 }

  public static func of(
    nodes: some Sequence<CanvasNode>,
    isRunning: (CanvasNodeID) -> Bool
  ) -> LiveSessionCensus {
    var agents = 0
    var terminals = 0
    var sampleTitle: String?
    for node in nodes {
      guard node.kind.carriesProcess, isRunning(node.id) else { continue }
      if node.kind == .agent {
        agents += 1
      } else {
        terminals += 1
      }
      if sampleTitle == nil, !node.title.isEmpty {
        sampleTitle = node.title
      }
    }
    return LiveSessionCensus(agents: agents, terminals: terminals, sampleTitle: sampleTitle)
  }
}

public enum TerminationReason: Equatable, Sendable {
  case quit
  case updateInstall
}

public struct TerminationPrompt: Equatable, Sendable {
  public var message: String
  public var informative: String
  public var proceedTitle: String

  public init(message: String, informative: String, proceedTitle: String) {
    self.message = message
    self.informative = informative
    self.proceedTitle = proceedTitle
  }

  public static func liveSessions(
    _ census: LiveSessionCensus,
    reason: TerminationReason
  ) -> TerminationPrompt? {
    guard !census.isEmpty else { return nil }
    let ending =
      census.total == 1
      ? "ends that session."
      : "ends those sessions."
    let action: String
    let message: String
    let proceedTitle: String
    switch reason {
    case .quit:
      action = "Quitting"
      message = "Quit Mosaic?"
      proceedTitle = "Quit"
    case .updateInstall:
      action = "Restarting"
      message = "Install and Restart?"
      proceedTitle = "Install and Restart"
    }
    return TerminationPrompt(
      message: message,
      informative: "\(sessionClause(census)) still running. \(action) \(ending)",
      proceedTitle: proceedTitle
    )
  }

  private static func sessionClause(_ census: LiveSessionCensus) -> String {
    if census.total == 1, let title = census.sampleTitle {
      return "“\(title)” is"
    }
    if census.total == 1, census.agents == 1 {
      return "An agent is"
    }
    if census.total == 1 {
      return "A terminal is"
    }
    var parts: [String] = []
    if census.agents > 0 {
      parts.append(census.agents == 1 ? "1 agent" : "\(census.agents) agents")
    }
    if census.terminals > 0 {
      parts.append(census.terminals == 1 ? "1 terminal" : "\(census.terminals) terminals")
    }
    return "\(parts.joined(separator: " and ")) are"
  }
}
