import CryptoKit
import Foundation

public struct TaskReviewHandoff: Equatable, Sendable {
  public let taskID: UUID
  public let reviewID: UUID
  public let sessionID: UUID
  public let sessionFile: String
  public let workingDirectory: String
  public let receiptEntryID: String

  public init(
    taskID: UUID, reviewID: UUID, sessionID: UUID, sessionFile: String,
    workingDirectory: String, receiptEntryID: String
  ) {
    self.taskID = taskID
    self.reviewID = reviewID
    self.sessionID = sessionID
    self.sessionFile = sessionFile
    self.workingDirectory = workingDirectory
    self.receiptEntryID = receiptEntryID
  }
}

public enum TaskReviewDecision: String, Equatable, Sendable {
  case approved
  case changesRequested
  case staleApproval
}

public struct TaskReviewReceipt: Equatable, Sendable {
  public static let messageType = "mosaic-task-review"
  public static let handoffToolName = "mosaic_task_review_delivered"

  public let handoff: TaskReviewHandoff
  public let decision: TaskReviewDecision
  public let path: String
  public let sha256: String
  public let reviewedText: String
  public let feedback: String

  public init(
    handoff: TaskReviewHandoff, decision: TaskReviewDecision, path: String,
    sha256: String, reviewedText: String, feedback: String
  ) {
    self.handoff = handoff
    self.decision = decision
    self.path = path
    self.sha256 = sha256
    self.reviewedText = reviewedText
    self.feedback = feedback
  }

  public static func read(handoff: TaskReviewHandoff) throws -> Self {
    _ = try PiTaskSessionReference(sessionID: handoff.sessionID, sessionFile: handoff.sessionFile,
      workingDirectory: handoff.workingDirectory)
    guard !handoff.receiptEntryID.isEmpty,
      let handle = FileHandle(forReadingAtPath: handoff.sessionFile)
    else { throw TaskReviewReceiptError.unconfirmed }
    defer { try? handle.close() }
    var buffer = Data()
    let decoder = JSONDecoder()
    while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
      buffer.append(chunk)
      while let end = buffer.firstIndex(of: 0x0A) {
        let line = buffer[..<end]
        defer { buffer.removeSubrange(...end) }
        guard let identity = try? decoder.decode(EntryIdentity.self, from: line),
          identity.id == handoff.receiptEntryID
        else { continue }
        guard let entry = try? decoder.decode(Entry.self, from: line),
          entry.type == "custom_message", entry.customType == messageType, entry.display,
          entry.details.taskID == handoff.taskID, entry.details.reviewID == handoff.reviewID,
          entry.details.sessionID == handoff.sessionID,
          (entry.details.path as NSString).isAbsolutePath,
          !entry.details.reviewedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          entry.details.sha256 == SHA256.hash(data: Data(entry.details.reviewedText.utf8))
            .map({ String(format: "%02x", $0) }).joined(),
          !(entry.details.approved && entry.details.stale == true)
        else { throw TaskReviewReceiptError.unconfirmed }
        return Self(handoff: handoff,
          decision: entry.details.approved ? .approved : entry.details.stale == true ? .staleApproval : .changesRequested,
          path: entry.details.path, sha256: entry.details.sha256,
          reviewedText: entry.details.reviewedText, feedback: entry.details.feedback)
      }
    }
    throw TaskReviewReceiptError.unconfirmed
  }

  private struct EntryIdentity: Decodable {
    let id: String?
  }

  private struct Entry: Decodable {
    let type: String
    let customType: String
    let display: Bool
    let details: Details
  }

  private struct Details: Decodable {
    let taskID: UUID
    let reviewID: UUID
    let sessionID: UUID
    let path: String
    let sha256: String
    let reviewedText: String
    let approved: Bool
    let feedback: String
    let stale: Bool?
  }
}

public enum TaskReviewReceiptError: Error, Equatable, LocalizedError, Sendable {
  case unconfirmed

  public var errorDescription: String? {
    "The exact review decision has not been confirmed in this session. The review has been left open."
  }
}

public struct TaskReviewCompletion: Equatable, Sendable {
  public let ownerTileID: CanvasNodeID
  public let reviewTileID: CanvasNodeID
  public let receipt: TaskReviewReceipt
  public var taskID: UUID { receipt.handoff.taskID }
  public var reviewID: UUID { receipt.handoff.reviewID }

  public init(ownerTileID: CanvasNodeID, reviewTileID: CanvasNodeID, receipt: TaskReviewReceipt) {
    self.ownerTileID = ownerTileID
    self.reviewTileID = reviewTileID
    self.receipt = receipt
  }
}
