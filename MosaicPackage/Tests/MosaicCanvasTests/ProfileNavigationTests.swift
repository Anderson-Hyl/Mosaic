import AppKit
import CustomDump
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor @Suite(.serialized)
struct ProfileNavigationTests {
  private func node(_ index: Int, x: Double, y: Double, size: Double = 260) -> CanvasNode {
    CanvasNode(id: .init(rawValue: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index))!),
      kind: .agent, title: "Task \(index)", frame: .init(x: x, y: y, width: size, height: size),
      content: "claude", profile: AgentProfile(name: index == 1 ? "Builder" : "Reviewer",
        avatarSeed: "portrait-\(index)", faceStyle: index == 1 ? .classic : .cat,
        color: index == 1 ? .blue : .teal))
  }

  @Test func crowdedMapPrioritizesSelectionAndLeavesSmallMarksAsColors() {
    let nodes = [node(1, x: 0, y: 0), node(2, x: 0, y: 0), node(3, x: 300, y: 0, size: 10)]
    let world = CanvasMinimapView.worldBounds(snapshot: .init(nodes: nodes), hubs: [])
    let content = CGRect(x: 8, y: 8, width: 174, height: 116)
    let portraits = CanvasMinimapView.profilePortraits(nodes: nodes, selected: [nodes[1].id],
      visible: Set(nodes.map(\.id)), world: world, content: content, hubRects: [])
    expectNoDifference(portraits.map(\.node.id), [nodes[1].id])
    #expect(content.contains(portraits[0].rect))
    let blocked = CanvasMinimapView.profilePortraits(nodes: nodes, selected: [],
      visible: Set(nodes.map(\.id)), world: world, content: content, hubRects: [portraits[0].rect])
    #expect(blocked.isEmpty)
    #expect(CanvasMinimapView.profilePortraits(nodes: nodes, selected: [], visible: [],
      world: world, content: content, hubRects: []).isEmpty)
  }

  @Test func profileClickSnapsToItsTileWhileScrubbingStaysContinuous() throws {
    let tile = node(1, x: 0, y: 0)
    let map = CanvasMinimapView(frame: .init(x: 0, y: 0, width: 190, height: 132))
    let snapshot = CanvasSceneSnapshot(nodes: [tile])
    map.apply(snapshot: snapshot, canvasViewSize: .zero, theme: .standard)
    let center = CGPoint(x: map.bounds.midX + 4, y: map.bounds.midY)
    expectNoDifference(map.profileNode(at: center)?.id, tile.id)
    expectNoDifference(map.navigationTarget(at: center), tile.frame.center)
    let world = CanvasMinimapView.worldBounds(snapshot: snapshot, hubs: [])
    expectNoDifference(map.navigationTarget(at: center, snapToProfiles: false),
      CanvasMinimapView.worldPoint(at: center, bounds: map.bounds, world: world))
  }

  @Test func waitingIdentityNeverReplacesTheCountOrCreatesAWaitingSignal() {
    let pill = AttentionPillView(frame: .zero)
    let profile = node(2, x: 0, y: 0).profile!
    var jumps = 0
    pill.onJump = { jumps += 1 }
    pill.apply(count: 7, titles: ["Reviewer · API — Studio"], theme: .standard,
      nextProfile: profile, nextTitle: "Reviewer · API — Studio")
    expectNoDifference(pill.count, 7)
    #expect(pill.accessibilityLabel()?.contains("7 waiting") == true)
    #expect(pill.accessibilityLabel()?.contains("Next: Reviewer · API — Studio") == true)
    #expect(pill.accessibilityPerformPress())
    expectNoDifference(jumps, 1)
    pill.apply(count: 0, titles: [], theme: .standard)
    #expect(pill.isHidden)
    #expect(!pill.accessibilityPerformPress())
    expectNoDifference(jumps, 1)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func navigationSurfacesRenderProfilesInBothAppearances(appearance: NSAppearance.Name) throws {
    _ = NSApplication.shared
    let first = node(1, x: 0, y: 0)
    let second = node(2, x: 320, y: 220)
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 660, height: 330),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = try #require(window.contentView)
    host.appearance = NSAppearance(named: appearance)
    host.wantsLayer = true
    host.withEffectiveAppearance { host.layer?.backgroundColor = MosaicTheme.standard.colors.canvasBackground.cgColor }
    let map = CanvasMinimapView(frame: .init(x: 24, y: 174, width: 190, height: 132))
    map.apply(snapshot: .init(nodes: [first, second], selection: [first.id]),
      canvasViewSize: .init(width: 450, height: 300), theme: .standard)
    host.addSubview(map)
    let dense = CanvasMinimapView(frame: .init(x: 236, y: 174, width: 190, height: 132))
    let small = (1...18).map { node($0, x: Double(($0 - 1) % 6) * 220, y: Double(($0 - 1) / 6) * 150, size: 100) }
    dense.apply(snapshot: .init(nodes: small), canvasViewSize: .zero, theme: .standard)
    host.addSubview(dense)
    let pill = AttentionPillView(frame: .zero)
    pill.translatesAutoresizingMaskIntoConstraints = false
    pill.apply(count: 3, titles: [second.profileTitle, first.profileTitle], theme: .standard,
      nextProfile: second.profile, nextTitle: second.profileTitle + " — Studio")
    host.addSubview(pill)
    NSLayoutConstraint.activate([
      pill.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 24),
      pill.topAnchor.constraint(equalTo: map.bottomAnchor, constant: 20),
    ])
    let hud = FocusSwitchHUD(frame: .zero)
    hud.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(hud)
    hud.apply(items: [first, second].map { .init(id: $0.id, title: $0.profileTitle,
      systemImage: $0.kind.systemImage, status: $0.id == second.id ? .waiting : .running,
      isSelected: $0.id == second.id, profile: $0.profile) }, theme: .standard)
    NSLayoutConstraint.activate([
      hud.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -24),
      hud.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -20),
    ])
    window.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
    let avatars = descendants(hud).compactMap { $0 as? AgentAvatarView }
    expectNoDifference(avatars.compactMap(\.profile), [first.profile!, second.profile!])
    #expect(avatars.allSatisfy { !$0.isHidden })
    if let directory = ProcessInfo.processInfo.environment["MOSAIC_PROFILE_PREVIEW_DIR"] {
      try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
      let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      try #require(rep.representation(using: .png, properties: [:])).write(to:
        URL(fileURLWithPath: directory).appendingPathComponent("navigation-\(appearance.rawValue).png"))
    }
  }

  private func descendants(_ view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants($0) }
  }
}
