import CoreGraphics
import Foundation
import IssueReporting
import Observation
import WriteFieldData

struct PaperSelection: Equatable, Sendable {
  var from: Int = 0
  var to: Int = 0
  var exact: String = ""
  var prefix: String = ""
  var suffix: String = ""
  var isEmpty: Bool = true
}

struct CaretParagraph: Equatable, Sendable {
  var minY: CGFloat = 0
  var maxY: CGFloat = 0
  var index: Int = 0
  var isValid: Bool = false

  var height: CGFloat { max(0, maxY - minY) }

  func frame(in editorFrame: CGRect) -> CGRect? {
    guard isValid else { return nil }
    return CGRect(
      x: editorFrame.minX,
      y: editorFrame.minY + minY,
      width: editorFrame.width,
      height: height
    )
  }
}

@MainActor
@Observable
final class PaperSession {
  var composing = false
  var selection = PaperSelection()
  var caretParagraph = CaretParagraph()

  @ObservationIgnored @Dependency(\.defaultDatabase) var database
  @ObservationIgnored private var topicID: UUID?
  @ObservationIgnored private var lastPersisted = ""
  @ObservationIgnored private var persistTask: Task<Void, Never>?
  @ObservationIgnored private var pendingBody: String?

  func attach(topicID: UUID, persistedBody: String) {
    if self.topicID != topicID {
      persistTask?.cancel()
      persistTask = nil
      pendingBody = nil
      self.topicID = topicID
      lastPersisted = persistedBody
    }
  }

  func handleComposition(_ composing: Bool) {
    if self.composing == composing { return }
    self.composing = composing
    if composing {
      persistTask?.cancel()
      persistTask = nil
    } else {
      schedulePersist()
    }
  }

  func handleDoc(body: String, composing: Bool) {
    if composing {
      handleComposition(true)
      return
    }
    pendingBody = body
    if self.composing {
      self.composing = false
    }
    schedulePersist()
  }

  func handleLayout(selection: PaperSelection, caretParagraph: CaretParagraph) {
    if composing { return }
    if self.selection == selection, self.caretParagraph == caretParagraph { return }
    self.selection = selection
    self.caretParagraph = caretParagraph
  }

  func flush() {
    persistTask?.cancel()
    persistTask = nil
    persistNow()
  }

  private func schedulePersist() {
    persistTask?.cancel()
    persistTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(1500))
      guard !Task.isCancelled else { return }
      self?.persistNow()
    }
  }

  private func persistNow() {
    guard let topicID, let pendingBody else { return }
    guard
      let body = BodySaveGate.decision(
        composing: composing,
        proposed: pendingBody,
        lastPersisted: lastPersisted
      )
    else { return }
    withErrorReporting {
      try database.write { db in
        try Topic.updateBody(id: topicID, body: body, db: db)
      }
      lastPersisted = body
    }
  }
}
