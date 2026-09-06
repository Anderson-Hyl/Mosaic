#if DEBUG
import AppKit
import CustomDump
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct WorkspaceCirclePreviewTests {
  @Test func enteringCirclePreviewRemovesLegacyWaitingPulse() throws {
    let controller = WorkspaceHarnessController()
    controller.circlePreviewEnabled = false
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    controller.install(in: host)
    defer { controller.uninstall() }
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000911")!
    let member = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000912")!),
      kind: .terminal, title: "Member", frame: CanvasRect(x: 180, y: 0, width: 160, height: 100),
      workspaceID: id)
    let attention = TileAttentionStore()
    attention.now = { Date(timeIntervalSince1970: 1_700_000_000) }
    controller.attention = attention
    controller.apply(workspaces: [CanvasWorkspace(id: id, name: "Workspace", anchor: .zero)], nodes: [member])
    let size = CanvasSize(width: 800, height: 600)
    controller.project(viewport: .default, viewSize: size)
    attention.report(.waiting, for: member.id)
    let oldPulse = controller.activePulseLayerForTesting
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { #expect(oldPulse != nil) }
    controller.circlePreviewEnabled = true
    controller.project(viewport: .default, viewSize: size)
    #expect(controller.activePulseLayerForTesting == nil)
    #expect(oldPulse?.superlayer == nil)
    expectNoDifference(controller.circlePreview.items.first?.waitingCount, 1)
    expectNoDifference(attention.status(for: member.id), .waiting)
  }

  @Test(arguments: [false, true])
  func waitingUsesExplicitMembersAcrossFoldAndAggregationWithoutLegacyPulse(folded: Bool) throws {
    let controller = WorkspaceHarnessController()
    controller.circlePreviewEnabled = true
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 800))
    host.wantsLayer = true
    controller.install(in: host)
    defer { controller.uninstall() }
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000911")!
    var workspace = CanvasWorkspace(id: id, name: "Workspace", anchor: .zero)
    workspace.isFolded = folded
    let member = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000912")!),
      kind: .terminal, title: "Member", frame: CanvasRect(x: 180, y: 0, width: 160, height: 100),
      workspaceID: id)
    let free = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000913")!),
      kind: .terminal, title: "Free", frame: member.frame)
    let attention = TileAttentionStore()
    attention.now = { Date(timeIntervalSince1970: 1_700_000_000) }
    controller.attention = attention
    controller.apply(workspaces: [workspace], nodes: [member, free])
    controller.project(viewport: .default, viewSize: CanvasSize(width: 1000, height: 800))
    let world = controller.worldScene
    let routes = controller.circleRouteCache.recomputeCount
    attention.markRunning(for: member.id)
    attention.report(.waiting, for: free.id)
    expectNoDifference(controller.circlePreview.items.first?.waitingCount, 0)
    attention.report(.waiting, for: member.id)
    expectNoDifference(controller.circlePreview.items.first?.waitingCount, 1)
    #expect(controller.activePulseLayerForTesting == nil)
    expectNoDifference(controller.worldScene, world)
    expectNoDifference(controller.circleRouteCache.recomputeCount, routes)
    controller.presentation = .init(revealedMemberIDs: [member.id])
    expectNoDifference(controller.circlePreview.items.first?.waitingCount, 1)
    controller.circleAggregatedWorkspaceIDs = [id]
    controller.project(viewport: CanvasViewport(zoom: 0.1), viewSize: CanvasSize(width: 1000, height: 800))
    let item = try #require(controller.circlePreview.items.first)
    expectNoDifference(item.circle.width, 56)
    expectNoDifference(item.waitingCount, 1)
    #expect(WorkspaceCirclePreviewView.waitingArcFrame(for: item, theme: .standard) != nil)
    for status: TileAttentionReport in [.succeeded, .failed, .clear] {
      attention.report(status, for: member.id)
      expectNoDifference(controller.circlePreview.items.first?.waitingCount, 0)
    }
    expectNoDifference(controller.nodes, [member, free])
    expectNoDifference(controller.circleRouteCache.recomputeCount, routes)
  }

  @Test func foldedCountsUseExplicitMembershipAndRuntimeRevealWithoutRerouting() throws {
    let controller = WorkspaceHarnessController()
    controller.circlePreviewEnabled = true
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 800))
    controller.install(in: host)
    defer { controller.uninstall() }
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000911")!
    var workspace = CanvasWorkspace(id: id, name: "Folded", anchor: .zero)
    workspace.isFolded = true
    let member = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000912")!),
      kind: .note, title: "Member", frame: CanvasRect(x: 180, y: 0, width: 160, height: 100),
      workspaceID: id)
    let free = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000913")!),
      kind: .note, title: "Free", frame: CanvasRect(x: 180, y: 140, width: 160, height: 100))
    controller.apply(workspaces: [workspace], nodes: [member, free])
    let size = CanvasSize(width: 1000, height: 800)
    controller.project(viewport: .default, viewSize: size)
    expectNoDifference(controller.circlePreview.items.first?.visibilityText, "Folded · 1 hidden")
    let routes = controller.circleRouteCache.recomputeCount
    controller.presentation = .init(revealedMemberIDs: [member.id, free.id])
    expectNoDifference(controller.circlePreview.items.first?.visibilityText, "Folded · 1 shown · 0 hidden")
    expectNoDifference(controller.circleRouteCache.recomputeCount, routes)
    expectNoDifference(controller.nodes, [member, free])
    workspace.isFolded = false
    controller.apply(workspaces: [workspace], nodes: [member, free])
    controller.circleAggregatedWorkspaceIDs = [id]
    controller.project(viewport: CanvasViewport(zoom: 0.1), viewSize: size)
    let item = try #require(controller.circlePreview.items.first)
    expectNoDifference(item.circle.width, 56)
    #expect(!item.isFolded)
    expectNoDifference(item.visibilityText, "")
    expectNoDifference(controller.circleRouteCache.recomputeCount, routes)
  }

  @Test(arguments: [12, 50, 1000])
  func cameraOnlyProjectionReusesWorldRoutes(count: Int) throws {
    let controller = WorkspaceHarnessController()
    controller.circlePreviewEnabled = true
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 800))
    controller.install(in: host)
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000911")!
    var workspace = CanvasWorkspace(id: id, name: "Cached", anchor: .zero)
    var nodes = (0..<count).map { index in
      CanvasNode(kind: .note, title: "Member", frame: CanvasRect(
        x: Double(index % 20) * 200 + 180, y: Double(index / 20) * 140 - 300,
        width: 160, height: 100), workspaceID: id)
    }
    let size = CanvasSize(width: 1000, height: 800)
    controller.apply(workspaces: [workspace], nodes: nodes)
    controller.project(viewport: .default, viewSize: size)
    expectNoDifference(controller.circleRouteCache.recomputeCount, count)
    for step in 0..<60 {
      controller.project(viewport: CanvasViewport(center: CanvasPoint(x: Double(step), y: 0),
        zoom: 1 - Double(step) / 100), viewSize: size)
    }
    expectNoDifference(controller.circleRouteCache.recomputeCount, count)
    let samples = Array(controller.circleProjectionMilliseconds.suffix(60)).sorted()
    print("Circle projection \(count) members: median \(samples[30]) ms, p95 \(samples[57]) ms (CPU only)")
    nodes[0].frame.origin.x += 10
    controller.apply(workspaces: [workspace], nodes: nodes)
    // Low zoom does not defer invalidation until the line becomes visible again.
    expectNoDifference(controller.circleRouteCache.recomputeCount, count + 1)
    workspace.name = "Renamed"
    workspace.accent = .pink
    workspace.isFolded = true
    controller.apply(workspaces: [workspace], nodes: nodes)
    expectNoDifference(controller.circlePreview.items.first?.accent, .pink)
    expectNoDifference(controller.circleRouteCache.recomputeCount, count + 1)
    nodes.removeLast()
    controller.apply(workspaces: [workspace], nodes: nodes)
    expectNoDifference(controller.circleRouteCache.entries.count, count - 1)
    workspace.anchor = CanvasPoint(x: 10, y: 10)
    controller.apply(workspaces: [workspace], nodes: nodes)
    expectNoDifference(controller.circleRouteCache.recomputeCount, count * 2)
    controller.uninstall()
    #expect(controller.circleRouteCache.entries.isEmpty)
  }

  @Test(arguments: [0, 1, 2, 8, 16])
  func previewIsPassiveAndDoesNotChangeMembership(count: Int) throws {
    let controller = WorkspaceHarnessController()
    controller.circlePreviewEnabled = true
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 800))
    controller.install(in: host)
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000901")!
    let workspace = CanvasWorkspace(id: id, name: "Preview", anchor: .zero)
    let nodes = (0..<count).map { index in
      CanvasNode(kind: .note, title: "Member \(index)",
        frame: CanvasRect(x: 180, y: Double(index) * 45 - 300, width: 160, height: 100), workspaceID: id)
    }
    controller.apply(workspaces: [workspace], nodes: nodes)
    let size = CanvasSize(width: 1000, height: 800)
    controller.project(viewport: .default, viewSize: size)
    #expect(controller.circlePreview.items.count == 1)
    #expect(controller.circlePreview.items.first?.count == count)
    #expect(controller.circlePreview.hitTest(.zero) == nil)
    #expect(controller.hubOverlay.isHidden)
    #expect(controller.visibleHubViews.isEmpty)
    #expect(controller.wireLayer.commandCount == count)
    #expect(controller.nodes == nodes)
    #expect(controller.workspaceValues == [workspace])
    #expect(controller.wireSegmentHitTest(atViewPoint: .zero,
      transform: CanvasTransform(viewport: .default, viewSize: size)) == nil)
    controller.project(viewport: CanvasViewport(zoom: 0.44), viewSize: size)
    expectNoDifference(controller.wireLayer.commandCount, count)
    if let command = controller.wireLayer.commandsForTesting.first {
      #expect(command.color.alpha > 0 && command.color.alpha < 0.5)
    }
    controller.project(viewport: CanvasViewport(zoom: 0.1), viewSize: size)
    expectNoDifference(controller.wireLayer.commandCount, count)
    if let selected = nodes.first {
      controller.project(viewport: CanvasViewport(zoom: 0.1), viewSize: size, selection: [selected.id])
      expectNoDifference(controller.wireLayer.commandCount, count)
    }
    controller.circleAggregatedWorkspaceIDs = [id]
    controller.project(viewport: CanvasViewport(zoom: 0.1), viewSize: size)
    expectNoDifference(controller.wireLayer.commandCount, 0)
    #expect(controller.circlePreview.items.first?.circle.width == 56)
    var folded = workspace
    folded.isFolded = true
    controller.apply(workspaces: [folded], nodes: nodes)
    #expect(controller.wireLayer.commandCount == 0)
    #expect(controller.circlePreview.items.first?.count == count)
    controller.isEnabled = false
    #expect(controller.circlePreview.isHidden)
    #expect(controller.wireLayer.isHidden)
    controller.uninstall()
    #expect(controller.circlePreview.superview == nil)
  }
}
#endif
