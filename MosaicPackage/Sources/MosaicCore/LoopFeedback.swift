import Foundation

public enum LoopFeedbackIntent: String, Codable, CaseIterable, Equatable, Sendable {
  case ask, refine, rewrite

  public var title: String {
    switch self {
    case .ask: "Ask"
    case .refine: "Refine"
    case .rewrite: "Rewrite"
    }
  }
}

/// The exact page the person read, independent of the live execution pointer.
public struct LoopFeedbackContext: Codable, Equatable, Sendable {
  public var taskID: UUID
  public var tileID: UUID
  public var role: LoopTileBinding.Role
  public var viewedRevision: Int
  public var stepID: UUID?
  public var attemptID: UUID?
  public var codeFingerprint: String?

  public init(task: LoopTask, tileID: UUID, role: LoopTileBinding.Role) {
    taskID = task.id
    self.tileID = tileID
    self.role = role
    viewedRevision = task.selectedRevision
    stepID = task.activeStepID
    let attempt = task.attempts.indices.contains(task.selectedAttempt)
      ? task.attempts[task.selectedAttempt] : nil
    attemptID = role == .doc ? nil : attempt?.id
    codeFingerprint = role == .doc ? nil : attempt?.snapshot.fingerprint
  }
}

public struct LoopFeedbackMessage: Codable, Equatable, Sendable, Identifiable {
  public enum Status: String, Codable, Equatable, Sendable {
    case sending, awaitingReply, answered, failed
  }
  public var id: UUID
  public var context: LoopFeedbackContext
  public var intent: LoopFeedbackIntent
  public var text: String
  public var reply: String
  public var status: Status
  public var createdAt: Date

  public init(
    id: UUID = UUID(), context: LoopFeedbackContext, intent: LoopFeedbackIntent, text: String,
    reply: String = "", status: Status = .awaitingReply, createdAt: Date = Date()
  ) {
    self.id = id
    self.context = context
    self.intent = intent
    self.text = text
    self.reply = reply
    self.status = status
    self.createdAt = createdAt
  }
}
