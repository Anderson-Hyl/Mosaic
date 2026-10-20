import Foundation
import Observation

public struct ManagedAgentConfiguration: Codable, Equatable, Sendable {
  public var managedAgent = true
  public var adapterID: String
  public var directory: String
  public var executable: String?
  public var arguments: [String]?
  public init(adapterID: String, directory: String, executable: String? = nil, arguments: [String]? = nil) {
    self.adapterID = adapterID; self.directory = directory
    self.executable = executable; self.arguments = arguments
  }
  public static func parse(_ content: String) -> Self? {
    guard let value = try? JSONDecoder().decode(Self.self, from: Data(content.utf8)), value.managedAgent else { return nil }
    return value
  }
  public var contentValue: String {
    String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self)
  }
}

/// One visible message in a managed agent conversation. The tile projects
/// this record; the agent transport never owns a view-specific transcript.
public struct ManagedAgentMessage: Identifiable, Equatable, Sendable {
  public enum Role: String, Equatable, Sendable {
    case user, agent, system
  }
  public var id: UUID
  public var role: Role
  public var text: String
  public var isStreaming: Bool
  public init(id: UUID = UUID(), role: Role, text: String, isStreaming: Bool = false) {
    self.id = id; self.role = role; self.text = text; self.isStreaming = isStreaming
  }
}

@MainActor @Observable
public final class ManagedAgentSessionStore {
  public static let shared = ManagedAgentSessionStore()
  public enum Phase: Equatable, Sendable { case idle, preparing, ready, running, stopping, failed }
  public struct Permission: Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let detail: String
    public init(id: UUID, title: String, detail: String) { self.id = id; self.title = title; self.detail = detail }
  }
  public struct Entry: Equatable, Sendable {
    public var phase: Phase = .idle
    public var detail = "Prepare the session before sending a task. Preparation creates no goal and runs no model."
    public var transcript = ""
    /// Structured conversation shown by the managed tile. `transcript` remains
    /// the bounded compatibility log and legacy fallback.
    public var messages: [ManagedAgentMessage] = []
    public var loopAvailable = false
    public var permission: Permission?
    public var authentication: [(id: String, name: String)] = []
    public init() {}
    /// Older fixtures and restored sessions only carry `transcript`.
    public var displayMessages: [ManagedAgentMessage] {
      if !messages.isEmpty { return messages }
      let value = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !value.isEmpty else { return [] }
      return [.init(role: .agent, text: value)]
    }
    public static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.phase == rhs.phase && lhs.detail == rhs.detail && lhs.transcript == rhs.transcript
        && lhs.messages == rhs.messages
        && lhs.loopAvailable == rhs.loopAvailable && lhs.permission == rhs.permission
        && lhs.authentication.map(\.id) == rhs.authentication.map(\.id)
    }
  }
  public var entries: [UUID: Entry] = [:]
  public var prepare: ((UUID, ManagedAgentConfiguration) -> Void)?
  public var submit: ((UUID, String) -> Void)?
  public var stop: ((UUID) -> Void)?
  public var close: ((UUID) -> Void)?
  public var authenticate: ((UUID, String) -> Void)?
  public var answerPermission: ((UUID, UUID, Bool) -> Void)?
  public init() {}
  public func append(_ text: String, to id: UUID) {
    var entry = entries[id] ?? Entry()
    entry.transcript = String((entry.transcript + text).suffix(100_000))
    entries[id] = entry
  }

  /// Starts a user turn. The previous agent message is no longer streaming.
  public func appendUser(_ text: String, to id: UUID) {
    var entry = entries[id] ?? Entry()
    if let last = entry.messages.indices.last, entry.messages[last].role == .agent {
      entry.messages[last].isStreaming = false
    }
    entry.messages.append(.init(role: .user, text: text))
    entry.transcript = String((entry.transcript + "\nYou: \(text)\n\nAgent: ").suffix(100_000))
    entries[id] = entry
  }

  /// Appends a streaming agent chunk to the current agent message.
  public func appendAgent(_ text: String, to id: UUID) {
    var entry = entries[id] ?? Entry()
    if let last = entry.messages.indices.last, entry.messages[last].role == .agent,
      entry.messages[last].isStreaming {
      entry.messages[last].text += text
    } else {
      entry.messages.append(.init(role: .agent, text: text, isStreaming: true))
    }
    entry.transcript = String((entry.transcript + text).suffix(100_000))
    entries[id] = entry
  }

  public func finishAgentMessage(to id: UUID) {
    guard var entry = entries[id], let last = entry.messages.indices.last,
      entry.messages[last].role == .agent else { return }
    entry.messages[last].isStreaming = false
    entries[id] = entry
  }
}
