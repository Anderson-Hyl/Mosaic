import CustomDump
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import SQLiteData
import Testing
@testable import MosaicPersistence

@Suite(.dependencies {
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct AgentProfilePersistenceTests {
  @Test func v12TilesSurviveProfileMigrationAndReopen() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("tile-profile-\(UUID()).sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let database = try DatabaseQueue(path: url.path)
    let migrator = makeMosaicMigrator()
    try migrator.migrate(database, upTo: "Add agent identity catalog v12")
    let id = UUID()
    let content = AgentTileConfiguration(tool: .claude, sessionID: UUID(), profile: AgentProfile.examples[0]).contentValue
    try database.write { db in
      try #sql("INSERT INTO tiles (id, roomID, kindRaw, title, content) VALUES (\(bind: id), \(bind: Room.lobbyID), 'agent', 'Builder', \(bind: content))").execute(db)
    }
    try migrator.migrate(database)
    let profile = AgentProfile(name: "Research", faceStyle: .visor, color: .green)
    let raw = String(decoding: try JSONEncoder().encode(profile), as: UTF8.self)
    try database.write { db in
      let tile = try #require(try Tile.find(id).fetchOne(db))
      expectNoDifference(tile.content, content)
      expectNoDifference(tile.canvasNode.effectiveProfile, AgentProfile.examples[0])
      try Tile.find(id).update { $0.profileRaw = #bind(raw) }.execute(db)
    }
    let reopened = try DatabaseQueue(path: url.path)
    try migrator.migrate(reopened)
    try reopened.read { db in
      let tile = try #require(try Tile.find(id).fetchOne(db))
      expectNoDifference(tile.canvasNode.effectiveProfile, profile)
      expectNoDifference(tile.content, content)
    }
  }

  @Test func savesAndUpdatesProfilesWithoutLosingOtherSettings() throws {
    expectNoDifference(try AppSettingsStore.loadAgentProfiles(), AgentProfile.examples)
    try AppSettingsStore.setSidebarPinned(true)
    var profile = AgentProfile(name: "Research", instructions: "Read and explain", avatarSeed: "stable")
    try AppSettingsStore.saveAgentProfile(profile)
    expectNoDifference(try AppSettingsStore.loadAgentProfiles(), AgentProfile.examples + [profile])
    profile.name = "Researcher"
    try AppSettingsStore.saveAgentProfile(profile)
    expectNoDifference(try AppSettingsStore.loadAgentProfiles(), AgentProfile.examples + [profile])
    #expect(try AppSettingsStore.loadSidebarPinned())
  }

  @Test func corruptCatalogIsReportedInsteadOfOverwritten() throws {
    @Dependency(\.defaultDatabase) var database
    try database.write { db in
      try AppSettings.upsert {
        AppSettings(agentProfilesRaw: "broken", updatedAt: Date())
      }.execute(db)
    }
    #expect(throws: (any Error).self) { try AppSettingsStore.loadAgentProfiles() }
    #expect(throws: (any Error).self) {
      try AppSettingsStore.saveAgentProfile(AgentProfile.examples[0])
    }
  }

  @Test func v11UpgradeAndReopenPreserveExistingSettings() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("identity-\(UUID()).sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let database = try DatabaseQueue(path: url.path)
    let migrator = makeMosaicMigrator()
    try migrator.migrate(database, upTo: "Add workspace fold preference v11")
    try database.write { db in
      try #sql("UPDATE appSettings SET isSidebarPinned = 1 WHERE id = '00000000-0000-4000-8000-000000000001'")
        .execute(db)
    }
    try migrator.migrate(database)
    try database.read { db in
      let record = try #require(try AppSettings.find(AppSettings.singletonID).fetchOne(db))
      #expect(record.isSidebarPinned)
      #expect(record.agentProfilesRaw == nil)
    }
    let raw = String(decoding: try JSONEncoder().encode(AgentProfile.examples), as: UTF8.self)
    try database.write { db in
      try AppSettings.find(AppSettings.singletonID).update { $0.agentProfilesRaw = #bind(raw) }.execute(db)
    }
    let reopened = try DatabaseQueue(path: url.path)
    try migrator.migrate(reopened)
    try reopened.read { db in
      let record = try #require(try AppSettings.find(AppSettings.singletonID).fetchOne(db))
      expectNoDifference(record.agentProfilesRaw, raw)
      #expect(record.isSidebarPinned)
    }
  }
}
