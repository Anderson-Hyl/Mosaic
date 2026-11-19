import Foundation

/// Notices a Plannotator review an agent started on its own (outside Task mode)
/// and reports when it ends, so the agent can be woken instead of waiting for
/// the user to say "the review is done".
///
/// Pure bookkeeping over process snapshots: the caller supplies the tile's
/// process tree on every probe and decides what to do with a finished review.
public struct ReviewExitWatch: Equatable, Sendable {
  public struct Review: Equatable, Hashable, Sendable {
    public var pid: Int32
    /// `annotate` or `review`.
    public var command: String
  }

  private var live: [Int32: Review] = [:]

  public init() {}

  public var isWatching: Bool { !live.isEmpty }

  /// A review is a `plannotator annotate|review …` process. The gate flag is not
  /// required: an agent that blocks or polls on any of them needs the signal.
  public static func review(in process: AgentHostDiscovery.ProcessSnapshot) -> Review? {
    let args = process.arguments
    guard let index = args.prefix(3).firstIndex(where: {
      URL(fileURLWithPath: $0).lastPathComponent == "plannotator"
    }) else {
      return nil
    }
    let rest = args.dropFirst(index + 1)
    guard let command = rest.first(where: { !$0.hasPrefix("-") }),
      command == "annotate" || command == "review"
    else { return nil }
    return Review(pid: process.pid, command: command)
  }

  /// Feed the current processes of one tile. Returns reviews that were alive on
  /// the previous call and are gone now.
  public mutating func update(processes: [AgentHostDiscovery.ProcessSnapshot]) -> [Review] {
    var current: [Int32: Review] = [:]
    for process in processes {
      if let review = Self.review(in: process) { current[review.pid] = review }
    }
    let finished = live.values.filter { current[$0.pid] == nil }.sorted { $0.pid < $1.pid }
    live = current
    return finished
  }

  public mutating func reset() { live = [:] }

  /// The line typed into the agent's prompt. A fixed string: nothing from the
  /// review's command line (a file name may hold a newline or escape bytes)
  /// reaches the PTY, and it does not claim who started the review.
  public static let wakeMessage = "[Mosaic] A Plannotator review in this terminal has ended. "
    + "If you started it, read its output and continue from the reviewer's decision."
}
