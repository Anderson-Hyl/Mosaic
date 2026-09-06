import AppKit
import CustomDump
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct CameraContentDeferralTests {
  @Test(arguments: [NodeRenderTier.preview, .thumbnail])
  func cameraHostDoesNotConstructHeavyContentUntilSettled(tier: NodeRenderTier) {
    let factory = ViewportCullingTests.SpyFactory()
    let node = CanvasNode(kind: .git, title: "Git", frame: CanvasRect(x: 0, y: 0, width: 320, height: 240))
    let host = CanvasNodeHostView(node: node, tier: tier, contentFactory: factory, deferContent: true)
    host.frame = CGRect(x: 0, y: 0, width: 320, height: 240)
    host.update(node: node, tier: tier, isSelected: false, zoom: 0.5, deferContent: true)
    expectNoDifference(factory.makeCount, 0)
    expectNoDifference(host.needsContentMaterialization, tier != .thumbnail)
    #expect(host.isShowingGlanceForTesting)
    host.update(node: node, tier: .preview, isSelected: false, zoom: 0.5)
    expectNoDifference(factory.makeCount, 1)
    #expect(!host.needsContentMaterialization)
    #expect(!host.isShowingGlanceForTesting)
    let content = host.contentView
    host.update(node: node, tier: .live, isSelected: true, zoom: 1)
    #expect(host.contentView === content)
    expectNoDifference(factory.makeCount, 1)
  }
}

private actor SnapshotGate {
  private var requests: [String: CheckedContinuation<GitSnapshot, Never>] = [:]
  private var observers: [String: CheckedContinuation<Void, Never>] = [:]
  func load(_ path: String) async -> GitSnapshot {
    await withCheckedContinuation { continuation in
      requests[path] = continuation
      observers.removeValue(forKey: path)?.resume()
    }
  }
  func wait(_ path: String) async {
    if requests[path] != nil { return }
    await withCheckedContinuation { observers[path] = $0 }
  }
  func complete(_ path: String) {
    requests.removeValue(forKey: path)?.resume(returning: GitSnapshot(repositoryRoot: path, branch: path))
  }
}

@MainActor
struct GitAsyncSnapshotTests {
  @Test func supersededResultsCannotOverwriteNewDirectory() async {
    let gate = SnapshotGate()
    var node = CanvasNode(kind: .git, title: "Git", frame: .zero,
      content: GitTileConfiguration(rootPath: "/tmp/mosaic-probe-a").contentValue)
    let view = GitNodeView(node: node, tier: .preview, theme: .standard,
      loadSnapshot: { path, _ in await gate.load(path) })
    let old = view.pendingSnapshotForTesting
    #expect(view.snapshotForTesting == nil)
    await gate.wait("/tmp/mosaic-probe-a")
    node.content = GitTileConfiguration(rootPath: "/tmp/mosaic-probe-b").contentValue
    view.apply(node: node, tier: .preview, theme: .standard, isSelected: false)
    let latest = view.pendingSnapshotForTesting
    await gate.wait("/tmp/mosaic-probe-b")
    await gate.complete("/tmp/mosaic-probe-b")
    await latest?.value
    expectNoDifference(view.snapshotForTesting?.repositoryRoot, "/tmp/mosaic-probe-b")
    await gate.complete("/tmp/mosaic-probe-a")
    await old?.value
    expectNoDifference(view.snapshotForTesting?.repositoryRoot, "/tmp/mosaic-probe-b")
    view.detachOutline()
  }

  @Test func removedViewRejectsPendingResult() async {
    let gate = SnapshotGate()
    let node = CanvasNode(kind: .git, title: "Git", frame: .zero,
      content: GitTileConfiguration(rootPath: "/tmp/mosaic-probe-removed").contentValue)
    let view = GitNodeView(node: node, tier: .preview, theme: .standard,
      loadSnapshot: { path, _ in await gate.load(path) })
    let task = view.pendingSnapshotForTesting
    await gate.wait("/tmp/mosaic-probe-removed")
    view.detachOutline()
    await gate.complete("/tmp/mosaic-probe-removed")
    await task?.value
    #expect(view.snapshotForTesting == nil)
  }
}
