import Foundation
import MosaicCore
import Observation

@MainActor
@Observable
final class InspectorGitMetadata {
  struct Context: Equatable, Sendable {
    var workspaceID: UUID
    var path: String
  }

  enum Status: Equatable {
    case empty
    case loading
    case unavailable
    case ready(String)
  }

  private(set) var context: Context?
  private(set) var status: Status = .empty
  @ObservationIgnored private var revision = 0
  @ObservationIgnored private let read: @Sendable (String) async -> String?

  init(read: @escaping @Sendable (String) async -> String? = {
    await InspectorGitReader.shared.caption(path: $0)
  }) {
    self.read = read
  }

  @discardableResult
  func inspectedWorkspaceChanged(id: UUID?, path: String?) -> Bool {
    let path = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let next = id.flatMap { path.isEmpty ? nil : Context(workspaceID: $0, path: path) }
    guard context != next else { return false }
    revision &+= 1
    context = next
    status = .empty
    return true
  }

  func refreshButtonTapped() async {
    guard !Task.isCancelled, let context else { return }
    revision &+= 1
    let requestedRevision = revision
    status = .loading
    let caption = await read(context.path)?.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !Task.isCancelled, revision == requestedRevision, self.context == context else { return }
    status = caption.flatMap { $0.isEmpty ? nil : $0 }.map(Status.ready) ?? .unavailable
  }
}

private actor InspectorGitReader {
  static let shared = InspectorGitReader()

  func caption(path: String) -> String? {
    guard !Task.isCancelled else { return nil }
    let caption = GitInspect.hubCaption(directoryPath: path)
    return Task.isCancelled ? nil : caption
  }
}
