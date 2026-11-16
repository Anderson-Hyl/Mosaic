import AppKit
import CustomDump
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor @Suite(.serialized) struct AgentIdentityTerminalTests {
  @Test func allTileKindsDisplayTheSameProfileWithoutStartingATerminal() throws {
    _ = NSApplication.shared
    let factory = DefaultCanvasNodeContentFactory()
    let profile = AgentProfile(name: "Research", faceStyle: .cat, color: .pink)
    for kind in CanvasNodeKind.allCases {
      let node = CanvasNode(kind: kind, title: "Sample", frame: CanvasRect(x: 0, y: 0, width: 480, height: 260),
        content: kind == .agent ? "claude" : "", profile: profile)
      let view = factory.makeContentView(for: node, tier: .preview)
      view.frame = NSRect(x: 0, y: 0, width: 480, height: 260)
      view.layoutSubtreeIfNeeded()
      let avatar = try #require(view.subviews.compactMap { $0 as? AgentAvatarView }.first,
        "Missing profile on \(kind)")
      expectNoDifference(avatar.profile, profile)
      #expect(!avatar.isHidden)
      #expect(!factory.terminalSessions.isRunning(node.id))
      if let directory = ProcessInfo.processInfo.environment["MOSAIC_IDENTITY_PREVIEW_DIR"],
        kind == .note || kind == .text {
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(
          to: URL(fileURLWithPath: directory).appendingPathComponent("profile-\(kind.rawValue).png"))
      }
    }
  }

  @Test(arguments: [false, true])
  func roleInstructionsReachTheAgentThroughTheRealPTY(longPrompt: Bool) async throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let output = directory.appendingPathComponent("arguments")
    let instructions = longPrompt ? String(repeating: "Role data line\n", count: 500)
      : "Read only.\nDon't run $(printf wrong) or `printf wrong`.\nReport findings.\tControl: \u{1b}\u{15}"
    let profile = AgentProfile(name: "Reviewer's $HOME",
      instructions: instructions,
      avatarSeed: "pty-test")
    let node = CanvasNode(kind: .agent, title: profile.name, frame: .zero,
      content: AgentTileConfiguration(tool: .claude, profile: profile).contentValue)
    let plan = try #require(AgentLaunch.plan(node: node, workingDirectory: directory.path))
    let sessions = TerminalSessionStore(configuration: .init(executable: "/bin/zsh", arguments: ["-f"],
      workingDirectory: directory.path))
    defer { sessions.closeAll() }
    // Capture the agent arguments locally; never start a real model in a test.
    // Write then rename, so the file never exists half-written.
    let partial = AgentLaunch.shellQuoted(output.path + ".partial")!
    let stub = "claude() { printf '%s\\0' \"$@\" > \(partial) && mv \(partial) \(AgentLaunch.shellQuoted(output.path)!); }; "
    sessions.startOrReuse(for: node.id, startupCommand: stub + plan.command)
    let deadline = Date().addingTimeInterval(8)
    while !FileManager.default.fileExists(atPath: output.path), Date() < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    let data = try Data(contentsOf: output)
    let arguments = String(decoding: data, as: UTF8.self).split(separator: "\0").map(String.init)
    expectNoDifference(arguments, ["--session-id", node.id.rawValue.uuidString.lowercased(),
      "--append-system-prompt", profile.launchInstructions])
  }

  @Test func identityPortraitSurvivesOverviewAndTileRendering() throws {
    _ = NSApplication.shared
    let profile = AgentProfile.examples[0]
    let node = CanvasNode(kind: .agent, title: profile.name,
      frame: CanvasRect(x: 0, y: 0, width: 480, height: 280),
      content: AgentTileConfiguration(tool: .claude, profile: profile).contentValue)
    let sessions = TerminalSessionStore()
    let terminal = TerminalNodeView(node: node, tier: .preview, theme: .standard, sessions: sessions)
    terminal.frame = NSRect(x: 0, y: 0, width: 480, height: 280)
    terminal.layoutSubtreeIfNeeded()
    let portrait = try #require(terminal.subviews.compactMap { $0 as? AgentAvatarView }.first)
    expectNoDifference(portrait.profile, profile)
    #expect(!portrait.isHidden)
    #expect(!sessions.isRunning(node.id), "rendering a preview must not start Claude")
    let glance = GlanceNodeView(frame: NSRect(x: 0, y: 0, width: 140, height: 100))
    glance.apply(node: node, theme: .standard, attention: nil)
    let glancePortrait = try #require(glance.subviews.compactMap { $0 as? AgentAvatarView }.first)
    expectNoDifference(glancePortrait.profile, profile)
    #expect(!glancePortrait.isHidden)
    if let directory = ProcessInfo.processInfo.environment["MOSAIC_IDENTITY_PREVIEW_DIR"] {
      let url = URL(fileURLWithPath: directory)
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      let rep = try #require(terminal.bitmapImageRepForCachingDisplay(in: terminal.bounds))
      terminal.cacheDisplay(in: terminal.bounds, to: rep)
      try #require(rep.representation(using: .png, properties: [:]))
        .write(to: url.appendingPathComponent("identity-tile.png"))
    }
  }
}
