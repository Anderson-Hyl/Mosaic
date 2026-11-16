import CryptoKit
import Foundation

/// Why a Prime review produced no approval. None of these is ever approval.
public enum PrimeReviewFailure: Equatable, Sendable {
  /// The launcher ended without publishing a result file.
  case missingResult
  case malformedResult(String)
  /// An approval exists but the plan file no longer matches the approved text.
  case staleSnapshot
  /// The launcher was interrupted, killed or lost before a decision.
  case disconnected
  case processFailed(Int32)
  /// Exit code 2: invalid invocation, startup failure or result publication failure.
  case gateError
  /// The exit code and the result file disagree.
  case inconsistentResult
  case hostingFailed(String)
}

/// Whether the decision reached the Prime conversation. A send is attempted at
/// most once per review result; anything short of a confirmed send is shown, never
/// treated as delivered and never retried blindly.
public enum PrimeReviewDeliveryState: Equatable, Sendable {
  /// The review has no decision that would be sent (still running, or not approved).
  case notApplicable
  case notDelivered
  case delivered
  /// The send was attempted and did not succeed.
  case failed(String)
  /// The send was started but its outcome is unknown (timeout, or an earlier
  /// attempt that never recorded a result). It is not resent.
  case unconfirmed(String)
}

public enum PrimeReviewReceiptState: Equatable, Sendable {
  case starting
  case reviewing(PlannotatorReviewURL)
  case approved(PrimeApprovedSnapshot, feedback: String?)
  case feedback(String)
  case dismissed
  case notApproved(PrimeReviewFailure)

  public var isApproval: Bool {
    if case .approved = self { return true }
    return false
  }

  public var isFinished: Bool {
    switch self {
    case .starting, .reviewing: false
    default: true
    }
  }
}

/// Runtime-only record of one Prime review, shown in the Task header.
public struct PrimeReviewReceipt: Equatable, Sendable {
  public var taskID: UUID
  public var planPath: String
  public var state: PrimeReviewReceiptState
  public var delivery: PrimeReviewDeliveryState

  public init(
    taskID: UUID, planPath: String, state: PrimeReviewReceiptState,
    delivery: PrimeReviewDeliveryState = .notApplicable
  ) {
    self.taskID = taskID
    self.planPath = planPath
    self.state = state
    self.delivery = delivery
  }

  public var summary: String {
    let sent: String
    switch delivery {
    case .notApplicable: sent = ""
    case .delivered: sent = " · Sent to this session"
    case .notDelivered: sent = " · Not sent to this session"
    case let .failed(message): sent = " · Not sent: " + message
    case let .unconfirmed(message): sent = " · Send unconfirmed: " + message
    }
    switch state {
    case .starting: return "Review starting…"
    case .reviewing: return "Review open"
    case .approved: return "Approved" + sent
    case .feedback: return "Changes requested" + sent
    case .dismissed: return "Review dismissed"
    case let .notApproved(failure): return "Not approved · " + Self.describe(failure)
    }
  }

  private static func describe(_ failure: PrimeReviewFailure) -> String {
    switch failure {
    case .missingResult: "No result was written"
    case .malformedResult: "The result was not understood"
    case .staleSnapshot: "The plan changed after approval"
    case .disconnected: "The review was disconnected"
    case let .processFailed(code): "The review failed (exit \(code))"
    case .gateError: "The review could not start or publish"
    case .inconsistentResult: "The result did not match the exit status"
    case let .hostingFailed(message): message
    }
  }
}

/// A decision that may be sent back to the Prime conversation. Only an approval
/// of the current snapshot or feedback is ever offered; never a failure.
public struct PrimeReviewDeliveryRequest: Equatable, Sendable {
  public let taskID: UUID
  public let session: PrimeTaskSessionReference
  public let planPath: String
  public let outcome: PrimeReviewOutcome
  /// The unique result file of this review run. Separates two reviews that
  /// happen to produce identical feedback.
  public let resultFile: String

  public init(
    taskID: UUID, session: PrimeTaskSessionReference, planPath: String, outcome: PrimeReviewOutcome,
    resultFile: String = ""
  ) {
    self.taskID = taskID
    self.session = session
    self.planPath = planPath
    self.outcome = outcome
    self.resultFile = resultFile
  }

  /// Stable per review result. An approval is keyed by session and approved
  /// snapshot hash; feedback by session, this review's result file and the text.
  public var idempotencyKey: String {
    let basis: String
    switch outcome {
    case let .approved(snapshot, _): basis = "approved|" + snapshot.hash
    case let .annotated(feedback): basis = "feedback|" + resultFile + "|" + feedback
    case .dismissed: basis = "dismissed|" + resultFile
    }
    let input = session.sessionID.uuidString.lowercased() + "|" + basis
    return SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  /// Built from the review result only: the approved snapshot's path and hash,
  /// or the feedback text. Never from the model, a transcript or the plan body.
  public var message: String {
    switch outcome {
    case let .approved(snapshot, feedback):
      var text = "Plannotator review approved for this exact snapshot only.\nPath: \(snapshot.path)\nHash: \(snapshot.hash)"
      if let feedback, !feedback.isEmpty { text += "\nReviewer notes:\n" + feedback }
      return text
    case let .annotated(feedback):
      return "Plannotator review requested changes to \(planPath). Feedback:\n" + feedback
    case .dismissed:
      return "Plannotator review was dismissed without a decision."
    }
  }
}

/// Returns a review result to the Prime conversation. The default does nothing;
/// the app wires `PrimeAgentSendDelivery`.
public protocol PrimeReviewResultDelivery: Sendable {
  func deliver(_ request: PrimeReviewDeliveryRequest) async -> PrimeReviewDeliveryState
}

public struct NoOpPrimeReviewResultDelivery: PrimeReviewResultDelivery {
  public init() {}

  public func deliver(_ request: PrimeReviewDeliveryRequest) async -> PrimeReviewDeliveryState {
    .notDelivered
  }
}
