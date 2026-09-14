import AppKit
import CustomDump
import DependenciesTestSupport
import MosaicCanvas
import MosaicComponents
import MosaicCore
import MosaicPersistence
import Testing
@testable import MosaicFeatures

@MainActor @Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct ProfileDiscoveryTests {
  @Test func searchAndWaitingLabelsKeepBothIdentityAndTileContextAcrossRooms() throws {
    let profile = AgentProfile(name: "Reviewer", faceStyle: .visor, color: .orange)
    let local = CanvasNode(kind: .note, title: "API notes", frame: .zero, profile: profile)
    let remote = RoomStore.TileJumpRecord(id: UUID(), roomID: UUID(), roomName: "Backend",
      title: "Tests", kind: .agent, profile: profile)
    let attention = TileAttentionStore()
    attention.bell(for: .init(rawValue: remote.id))
    let items = JumpPaletteAssembly.items(nodes: [local], loadedRoomID: UUID(), outline: [],
      attention: attention, elsewhere: [remote])
    let matches = JumpPaletteCatalog.filter(items, query: "reviewer")
    expectNoDifference(matches.count, 2)
    expectNoDifference(matches.map(\.profile), [profile, profile])
    #expect(JumpPaletteCatalog.filter(items, query: "API notes").count == 1)
    #expect(JumpPaletteCatalog.filter(items, query: "Backend").count == 1)
    expectNoDifference(matches[0].destination, .tile(local.id))
    expectNoDifference(matches[1].destination, .elsewhere(roomID: remote.roomID, tileID: .init(rawValue: remote.id)))
    expectNoDifference(MosaicRootViewController.waitingTitles(
      waiting: [local.id, .init(rawValue: remote.id)], loaded: [local], elsewhere: [remote]),
      ["Reviewer · API notes", "Reviewer · Tests — Backend"])
    expectNoDifference(attention.allWaitingIDs(), [.init(rawValue: remote.id)])
  }

  @Test func backgroundLookupLoadsModernAndLegacyProfileSnapshots() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let profile = AgentProfile(name: "Builder", faceStyle: .arcade, color: .pink)
    let modern = CanvasNode(kind: .terminal, title: "Build", frame: .init(x: 0, y: 0, width: 320, height: 220), profile: profile)
    let legacy = CanvasNode(kind: .agent, title: "Review", frame: modern.frame,
      content: AgentTileConfiguration(tool: .claude, profile: AgentProfile.examples[1]).contentValue)
    try await RoomStore.persistCanvas(roomID: room.roomID, viewport: .default, backgroundStyle: .grid,
      workspaces: [], nodes: [modern, legacy])
    let records = try await RoomStore.tiles(ids: [modern.id.rawValue, legacy.id.rawValue])
    expectNoDifference(records.first(where: { $0.id == modern.id.rawValue })?.profile, profile)
    expectNoDifference(records.first(where: { $0.id == legacy.id.rawValue })?.profile, AgentProfile.examples[1])
  }

  @Test func jumpPaletteShowsFacesAndFiltersWithoutLosingDestinations() throws {
    _ = NSApplication.shared
    let profile = AgentProfile(name: "Reviewer", faceStyle: .cat, color: .teal)
    let node = CanvasNode(kind: .note, title: "Release checklist", frame: .zero, profile: profile)
    let items = JumpPaletteAssembly.items(nodes: [node], loadedRoomID: UUID(), outline: [],
      attention: TileAttentionStore(), elsewhere: [])
    let controller = JumpPaletteViewController(theme: .standard, onPick: { _ in }, onCancel: {})
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 900, height: 650),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentViewController = controller
    controller.view.frame = NSRect(x: 0, y: 0, width: 900, height: 650)
    controller.apply(items: items)
    controller.applySearchForTesting("Reviewer")
    window.layoutIfNeeded()
    controller.view.layoutSubtreeIfNeeded()
    expectNoDifference(controller.visibleIDsForTesting(), ["tile:\(node.id.rawValue.uuidString)"])
    let avatars = descendants(controller.view).compactMap { $0 as? AgentAvatarView }
    expectNoDifference(avatars.compactMap(\.profile), [profile])
    #expect(avatars.allSatisfy { !$0.isHidden })
    if let directory = ProcessInfo.processInfo.environment["MOSAIC_PROFILE_PREVIEW_DIR"] {
      try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
      let view = controller.view
      let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: rep)
      try #require(rep.representation(using: .png, properties: [:])).write(to:
        URL(fileURLWithPath: directory).appendingPathComponent("profile-search.png"))
    }
  }

  private func descendants(_ view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants($0) }
  }
}
