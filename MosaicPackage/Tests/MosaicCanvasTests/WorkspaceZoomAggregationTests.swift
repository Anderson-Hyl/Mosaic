#if DEBUG
import AppKit
import CustomDump
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct WorkspaceZoomAggregationTests {
  @Test(arguments: [50, 1000])
  func denseCameraPathRemovesHostsAtDistantZoom(count: Int) {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
    canvas.workspaceHarnessController.circlePreviewEnabled = true
    canvas.workspaceRendererMode = .harness
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000953")!
    let workspace = CanvasWorkspace(id: id, name: "Dense", anchor: .zero)
    let nodes = (0..<count).map { index in
      CanvasNode(kind: .note, title: "Member", frame: CanvasRect(x: Double(index % 20) * 200 + 180,
        y: Double(index / 20) * 140 - 300, width: 160, height: 100), workspaceID: id)
    }
    canvas.apply(snapshot: CanvasSceneSnapshot(workspaceDomains: [workspace], nodes: nodes,
      viewport: .default), forceViewport: true)
    for step in 0..<30 {
      canvas.applyCameraForTesting(CanvasViewport(zoom: 0.27 - Double(step) / 1000))
      expectNoDifference(canvas.attachedHostCount, 0)
    }
    let samples = canvas.cameraUpdateMilliseconds.sorted()
    print("Aggregated camera \(count) members: median \(samples[samples.count / 2]) ms, max \(samples.last!) ms (sync CPU, includes entry)")
    expectNoDifference(canvas.currentSnapshot.nodes, nodes)
    canvas.applyCameraForTesting(CanvasViewport(zoom: 0.41))
    #expect(canvas.attachedHostCount > 0)
  }

  @Test func aggregationRestoresLayoutAndKeepsSessionAndSelection() throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    canvas.workspaceHarnessController.circlePreviewEnabled = true
    canvas.workspaceRendererMode = .harness
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000951")!
    let workspace = CanvasWorkspace(id: id, name: "Aggregate", anchor: .zero)
    let member = CanvasNode(kind: .terminal, title: "Shell",
      frame: CanvasRect(x: 180, y: -50, width: 160, height: 100), workspaceID: id)
    let free = CanvasNode(kind: .note, title: "Free",
      frame: CanvasRect(x: -250, y: -50, width: 160, height: 100))
    let session = canvas.terminalSessions.session(for: member.id, startingIfNeeded: nil)
    defer { canvas.terminalSessions.closeSession(for: member.id) }
    var snapshot = CanvasSceneSnapshot(workspaceDomains: [workspace], nodes: [member, free],
      viewport: .default, selection: [member.id])
    func apply(_ zoom: Double) {
      snapshot.viewport = CanvasViewport(zoom: zoom)
      canvas.apply(snapshot: snapshot, forceViewport: true)
    }
    apply(1)
    #expect(canvas.isNodePresented(member.id))
    apply(0.27)
    #expect(!canvas.isNodePresented(member.id))
    #expect(canvas.isNodePresented(free.id))
    expectNoDifference(canvas.attachedHostCount, 1)
    expectNoDifference(canvas.currentSnapshot.selection, [member.id])
    expectNoDifference(canvas.currentSnapshot.nodes, snapshot.nodes)
    #expect(canvas.terminalSessions.session(for: member.id, startingIfNeeded: nil) === session)
    for zoom in [0.29, 0.35, 0.39] {
      apply(zoom)
      #expect(!canvas.isNodePresented(member.id))
    }
    canvas.workspaceHubPresentation = .init(revealedMemberIDs: [member.id])
    #expect(canvas.isNodePresented(member.id))
    canvas.workspaceHubPresentation = .empty
    apply(0.41)
    #expect(canvas.isNodePresented(member.id))
    expectNoDifference(canvas.attachedHostCount, 2)
    expectNoDifference(canvas.currentSnapshot.nodes, snapshot.nodes)
    #expect(canvas.terminalSessions.session(for: member.id, startingIfNeeded: nil) === session)
    expectNoDifference(canvas.currentSnapshot.workspaces.map(\.workspace), [workspace])
  }

  @Test func policyKeepsProtectedOrOffscreenHubMembersAvailable() {
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000952")!
    var workspace = CanvasWorkspace(id: id, name: "Protected", anchor: .zero)
    let node = CanvasNode(kind: .note, title: "Focused", frame: .zero, workspaceID: id)
    let visible = CanvasRect(x: -100, y: -100, width: 200, height: 200)
    var policy = WorkspaceZoomAggregation()
    policy.update(zoom: 0.2)
    expectNoDifference(policy.workspaceIDs(workspaces: [workspace], nodes: [node], visibleWorld: visible,
      protectedNodeIDs: [node.id]), [])
    expectNoDifference(policy.workspaceIDs(workspaces: [workspace], nodes: [node], visibleWorld: visible,
      protectedNodeIDs: []), [id])
    workspace.anchor = CanvasPoint(x: 2000, y: 0)
    expectNoDifference(policy.workspaceIDs(workspaces: [workspace], nodes: [node], visibleWorld: visible,
      protectedNodeIDs: []), [])
    policy.update(zoom: 0.4)
    #expect(!policy.isDistant)
    policy.update(zoom: 0.35)
    #expect(!policy.isDistant)
  }
}
#endif
