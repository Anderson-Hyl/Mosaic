import Dependencies
import Foundation
import MosaicCore
import SQLiteData

public enum AppSettingsStore {
  public static func loadAgentProfiles() throws -> [AgentProfile] {
    @Dependency(\.defaultDatabase) var database
    return try database.read { db in
      guard let raw = try AppSettings.find(AppSettings.singletonID).fetchOne(db)?.agentProfilesRaw
      else { return AgentProfile.examples }
      return try JSONDecoder().decode([AgentProfile].self, from: Data(raw.utf8))
    }
  }

  public static func saveAgentProfile(_ profile: AgentProfile) throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try database.write { db in
      var settings = try AppSettings.find(AppSettings.singletonID).fetchOne(db)
        ?? AppSettings(updatedAt: now)
      var profiles = try settings.agentProfilesRaw.map {
        try JSONDecoder().decode([AgentProfile].self, from: Data($0.utf8))
      } ?? AgentProfile.examples
      if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
        profiles[index] = profile
      } else {
        profiles.append(profile)
      }
      settings.agentProfilesRaw = String(decoding: try JSONEncoder().encode(profiles), as: UTF8.self)
      settings.updatedAt = now
      try AppSettings.upsert { settings }.execute(db)
    }
  }

  public static func loadSoundtrack() async throws -> RoomSoundtrack? {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      try AppSettings.find(AppSettings.singletonID).fetchOne(db)?.soundtrack
    }
  }

  public static func setSoundtrack(_ soundtrack: RoomSoundtrack?) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try await database.write { db in
      var settings =
        try AppSettings.find(AppSettings.singletonID).fetchOne(db)
        ?? AppSettings(updatedAt: now)
      settings.soundtrack = soundtrack
      settings.updatedAt = now
      try AppSettings.upsert { settings }.execute(db)
    }
  }

  public static func loadSidebarPinned() throws -> Bool {
    @Dependency(\.defaultDatabase) var database
    return try database.read { db in
      try AppSettings.find(AppSettings.singletonID).fetchOne(db)?.isSidebarPinned ?? false
    }
  }

  public static func setSidebarPinned(_ pinned: Bool) throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    try database.write { db in
      var settings =
        try AppSettings.find(AppSettings.singletonID).fetchOne(db)
        ?? AppSettings(updatedAt: now)
      settings.isSidebarPinned = pinned
      settings.updatedAt = now
      try AppSettings.upsert { settings }.execute(db)
    }
  }
}
