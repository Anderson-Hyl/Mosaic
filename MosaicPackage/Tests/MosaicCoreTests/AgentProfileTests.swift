import CustomDump
import Foundation
import Testing
@testable import MosaicCore

@Suite struct AgentProfileTests {
  @Test func legacyProfilesKeepTheirIdentityAndNewStylesRoundTrip() throws {
    let raw = #"{"id":"00000000-0000-4000-8000-000000000101","name":"Builder","instructions":"Build","avatarSeed":"hello"}"#
    let old = try JSONDecoder().decode(AgentProfile.self, from: Data(raw.utf8))
    expectNoDifference(old.faceStyle, .classic)
    // The color is mandatory now; a profile saved before that decodes to blue.
    expectNoDifference(old.color, .standard)
    expectNoDifference(old.avatarCode, 0xa430d84680aabd0b)
    let explicitNil = #"{"id":"00000000-0000-4000-8000-000000000101","name":"Builder","instructions":"Build","avatarSeed":"hello","color":null}"#
    expectNoDifference(try JSONDecoder().decode(AgentProfile.self, from: Data(explicitNil.utf8)).color, .standard)
    for style in RobotFaceStyle.allCases {
      var profile = old
      profile.faceStyle = style
      profile.color = .pink
      let decoded = try JSONDecoder().decode(AgentProfile.self, from: JSONEncoder().encode(profile))
      expectNoDifference(decoded, profile)
    }
  }

  @Test func layeredFacesPersistAndDoNotDependOnTileContext() throws {
    let traits = RobotAvatarTraits(seed: 0xa430d84680aabd0b)
    expectNoDifference([traits.shell, traits.eyes, traits.mouth, traits.antenna, traits.ears, traits.panel],
      [1, 5, 4, 0, 0, 3])
    let profile = AgentProfile(name: "Builder", avatarSeed: "stable-face")
    let decoded = try JSONDecoder().decode(AgentProfile.self, from: JSONEncoder().encode(profile))
    expectNoDifference(decoded, profile)
    var tile = CanvasNode(kind: .files, title: "Build", frame: .zero, profile: profile)
    tile.title = "A different task"
    tile.content = "/tmp/a-different-project"
    expectNoDifference(tile.effectiveProfile, profile)
    let first = AgentProfile(name: "Same name")
    let second = AgentProfile(name: "Same name")
    #expect(first.avatarSeed != second.avatarSeed)
  }

  @Test func twoRolesInOneFolderHaveIndependentSessions() throws {
    let locator = AgentSessionLocator(homeDirectory: FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString))
    let plans = try AgentProfile.examples.map { profile in
      let node = CanvasNode(kind: .agent, title: profile.name, frame: .zero,
        content: AgentTileConfiguration(tool: .claude, profile: profile).contentValue)
      return try #require(AgentLaunch.plan(node: node, workingDirectory: "/tmp/shared-project",
        locator: locator))
    }
    #expect(plans[0].sessionID != plans[1].sessionID)
    #expect(!plans[0].isResuming && !plans[1].isResuming)
    #expect(plans[0].command.contains("--append-system-prompt"))
    #expect(plans[0].command.contains("Builder"))
    #expect(plans[1].command.contains("Reviewer"))
    #expect(AgentProfile.examples[0].avatarCode != AgentProfile.examples[1].avatarCode)
  }

  @Test func profileSurvivesEncodingDiscoveryAndClone() throws {
    let profile = AgentProfile.examples[0]
    let bound = AgentTileConfiguration(tool: .claude, sessionID: UUID(), profile: profile)
    let restored = try #require(AgentTileConfiguration.parse(content: bound.contentValue))
    expectNoDifference(restored, bound)
    let discovered = AgentTileConfiguration(tool: .claude, sessionID: UUID())
      .preservingProfile(from: restored)
    expectNoDifference(discovered.profile, profile)
    let clone = restored.forgettingSession()
    #expect(clone.sessionID == nil)
    expectNoDifference(clone.profile, profile)
    expectNoDifference(AgentTileConfiguration.parse(content: "claude")?.profile, nil)
    expectNoDifference(AgentTileConfiguration.parse(content: "{\"tool\":\"claude\"}")?.tool, .claude)
  }

  @Test func resumeUsesTheBoundConversationAndSameRole() throws {
    let session = UUID()
    let configuration = AgentTileConfiguration(tool: .claude, sessionID: session,
      profile: AgentProfile.examples[1])
    let node = CanvasNode(kind: .agent, title: "Review", frame: .zero,
      content: configuration.contentValue)
    let plan = try #require(AgentLaunch.plan(node: node, workingDirectory: "/tmp/other-folder"))
    #expect(plan.isResuming)
    expectNoDifference(plan.sessionID, session)
    #expect(plan.command.hasPrefix("claude --resume \(session.uuidString.lowercased())"))
    #expect(plan.command.contains(configuration.profile!.instructions))
  }

  @Test func changingNameAndRoleDoesNotChangeFace() throws {
    var profile = AgentProfile.examples[0]
    let code = profile.avatarCode
    profile.name = "Implementation"
    profile.instructions = "A different job"
    expectNoDifference(profile.avatarCode, code)
    let decoded = try JSONDecoder().decode(AgentProfile.self, from: JSONEncoder().encode(profile))
    expectNoDifference(decoded.avatarCode, code)
    let id = profile.id
    profile.avatarSeed = "another-face"
    expectNoDifference(profile.id, id)
    #expect(profile.avatarCode != code)
    // A known vector protects saved faces against accidental hash changes.
    expectNoDifference(AgentProfile(name: "", avatarSeed: "hello").avatarCode,
      0xa430d84680aabd0b)
  }

  @Test func promptIsOneLiteralShellArgument() throws {
    let profile = AgentProfile(name: "A's $HOME `printf bad`",
      instructions: "First line\nSecond: $(printf injected); \\\"quotes\\\"", avatarSeed: "fixed")
    let node = CanvasNode(kind: .agent, title: "Test", frame: .zero,
      content: AgentTileConfiguration(tool: .claude, profile: profile).contentValue)
    let plan = try #require(AgentLaunch.plan(node: node, workingDirectory: "/tmp"))
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    // A shell function stands in for Claude; no model or external command runs.
    process.arguments = ["-f", "-c", "claude() { printf '%s\\0' \"$@\"; }; " + plan.command]
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    expectNoDifference(process.terminationStatus, 0)
    let arguments = String(decoding: data, as: UTF8.self).split(separator: "\0").map(String.init)
    expectNoDifference(arguments, ["--session-id", node.id.rawValue.uuidString.lowercased(),
      "--append-system-prompt", profile.launchInstructions])
  }
}
