import CustomDump
import Foundation
import Testing
@testable import MosaicFeatures

@MainActor
struct InspectorGitMetadataTests {
  private let id = UUID(uuidString: "00000000-0000-4000-8000-000000000992")!

  @Test func cancelledTaskDoesNotStartARead() async {
    let model = InspectorGitMetadata { _ in
      Issue.record("Cancelled work must not start Git")
      return nil
    }
    model.inspectedWorkspaceChanged(id: id, path: "/tmp/project")
    let task = Task { await model.refreshButtonTapped() }
    task.cancel()
    await task.value
    expectNoDifference(model.status, .empty)
  }

  @Test func emptyContextDoesNotReadAndUnavailableIsNotReportedAsNonRepository() async {
    let model = InspectorGitMetadata { _ in
      Issue.record("Empty context must not query Git")
      return nil
    }
    model.inspectedWorkspaceChanged(id: id, path: "  ")
    await model.refreshButtonTapped()
    expectNoDifference(model.status, .empty)
    let unavailable = InspectorGitMetadata { _ in nil }
    unavailable.inspectedWorkspaceChanged(id: id, path: "/tmp/project")
    await unavailable.refreshButtonTapped()
    expectNoDifference(unavailable.status, .unavailable)
  }

  @Test func contextNormalizationKeepsSameSelectionAndExplicitRefreshCanUpdate() async {
    let model = InspectorGitMetadata { path in
      expectNoDifference(path, "/tmp/project")
      return " main · 2 changed "
    }
    #expect(model.inspectedWorkspaceChanged(id: id, path: " /tmp/project \n"))
    await model.refreshButtonTapped()
    expectNoDifference(model.status, .ready("main · 2 changed"))
    #expect(!model.inspectedWorkspaceChanged(id: id, path: "/tmp/project"))
    expectNoDifference(model.status, .ready("main · 2 changed"))
    model.inspectedWorkspaceChanged(id: nil, path: nil)
    expectNoDifference(model.status, .empty)
  }

  @Test func delayedResultCannotReplaceNewWorkspaceOrClearedSelection() async {
    let reader = PendingReader()
    let model = InspectorGitMetadata { await reader.read($0) }
    model.inspectedWorkspaceChanged(id: id, path: "/a")
    let first = Task { await model.refreshButtonTapped() }
    await reader.waitForRequest("/a")
    expectNoDifference(model.status, .loading)
    model.inspectedWorkspaceChanged(id: id, path: "/b")
    let second = Task { await model.refreshButtonTapped() }
    await reader.waitForRequest("/b")
    await reader.resolve("/b", caption: "branch-b")
    await second.value
    expectNoDifference(model.status, .ready("branch-b"))
    await reader.resolve("/a", caption: "stale-a")
    await first.value
    expectNoDifference(model.status, .ready("branch-b"))
    let third = Task { await model.refreshButtonTapped() }
    await reader.waitForRequest("/b")
    model.inspectedWorkspaceChanged(id: nil, path: nil)
    await reader.resolve("/b", caption: "stale-b")
    await third.value
    expectNoDifference(model.status, .empty)
  }
}

private actor PendingReader {
  private var pending: [String: CheckedContinuation<String?, Never>] = [:]
  private var waiters: [String: CheckedContinuation<Void, Never>] = [:]

  func read(_ path: String) async -> String? {
    await withCheckedContinuation {
      pending[path] = $0
      waiters.removeValue(forKey: path)?.resume()
    }
  }

  func waitForRequest(_ path: String) async {
    if pending[path] != nil { return }
    await withCheckedContinuation { waiters[path] = $0 }
  }

  func resolve(_ path: String, caption: String?) {
    pending.removeValue(forKey: path)?.resume(returning: caption)
  }
}
