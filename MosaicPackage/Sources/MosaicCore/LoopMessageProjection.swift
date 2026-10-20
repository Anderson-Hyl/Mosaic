import Foundation

public extension LoopTask {
  /// The main goal thread (`stepID == nil`) or one step thread. The projection
  /// is deterministic so a view can diff and scroll without re-creating rows.
  func messageThread(stepID threadStepID: UUID? = nil) -> [LoopMessage] {
    var messages: [LoopMessage] = []
    let plan = adoptedPlan
    if let threadStepID {
      let row = LoopStepProjection.rows(self).first { $0.id == threadStepID }
      if let row {
        messages.append(stepMessage(row, pinned: true))
      }
      messages.append(LoopMessage(
        id: LoopMessageIdentity.id(taskID: id, key: "step-acceptance-\(threadStepID.uuidString)"),
        kind: .acceptance, author: .mosaic,
        text: plan?.acceptance ?? "",
        stepID: threadStepID, pinned: true
      ))
    } else {
      messages.append(LoopMessage(
        id: LoopMessageIdentity.id(taskID: id, key: "plan"),
        kind: .plan, author: .mosaic,
        text: planText(plan), pinned: true
      ))
      messages.append(LoopMessage(
        id: LoopMessageIdentity.id(taskID: id, key: "acceptance"),
        kind: .acceptance, author: .mosaic,
        text: plan?.acceptance ?? "", pinned: true
      ))
      for row in LoopStepProjection.rows(self) where row.placed {
        messages.append(stepMessage(row, pinned: false))
      }
    }
    for feedback in feedbackMessages {
      guard threadStepID == nil || feedback.context.stepID == threadStepID else { continue }
      messages.append(LoopMessage(
        id: feedback.id, kind: .user, author: .user, text: feedback.text,
        stepID: feedback.context.stepID, timestamp: feedback.createdAt
      ))
      if !feedback.reply.isEmpty {
        messages.append(LoopMessage(
          id: LoopMessageIdentity.id(taskID: id, key: "reply-\(feedback.id.uuidString)"),
          kind: .agent, author: .agent, text: feedback.reply,
          stepID: feedback.context.stepID, timestamp: feedback.createdAt
        ))
      } else if feedback.status == .awaitingReply || feedback.status == .sending {
        messages.append(LoopMessage(
          id: LoopMessageIdentity.id(taskID: id, key: "pending-\(feedback.id.uuidString)"),
          kind: .system, author: .mosaic, text: "Waiting for the Agent…",
          stepID: feedback.context.stepID, timestamp: feedback.createdAt
        ))
      }
    }
    return messages.sorted { lhs, rhs in
      if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
      if lhs.timestamp != rhs.timestamp { return lhs.timestamp < rhs.timestamp }
      return lhs.id.uuidString < rhs.id.uuidString
    }
  }

  private func planText(_ plan: LoopRevision?) -> String {
    guard let plan else { return "No plan yet." }
    let acceptance = plan.acceptance.trimmingCharacters(in: .whitespacesAndNewlines)
    return "Goal\n\(plan.goal)\n\nUnderstanding\n\(plan.understanding)\n\nAcceptance\n\(acceptance)"
  }

  private func stepMessage(_ row: LoopStepRow, pinned: Bool) -> LoopMessage {
    LoopMessage(
      id: row.id, kind: .step, author: .mosaic, text: row.line,
      stepID: row.id, pinned: pinned,
      timestamp: Date(timeIntervalSince1970: Double(row.number ?? 0)),
      step: .init(
        id: row.id, number: row.number, name: row.name, status: row.status,
        isCurrent: row.isPointer, isKey: row.isKey, keyReason: row.keyReason,
        hasOutput: row.hasOutput
      )
    )
  }
}
