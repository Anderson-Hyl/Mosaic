import Foundation
import Testing

@testable import MosaicCore

@Suite
struct PiTaskSessionTests {
  @Test
  func configurationPreservesTheExactSessionFileAndClearsItWhenCloned() throws {
    let configuration = AgentTileConfiguration(
      tool: .pi, sessionID: UUID(), workingDirectory: "/tmp/project",
      profile: AgentProfile.examples[0], requiresExplicitResume: true,
      sessionFile: "/tmp/Pi sessions/native conversation.jsonl"
    )
    let decoded = try JSONDecoder().decode(
      AgentTileConfiguration.self, from: JSONEncoder().encode(configuration)
    )
    #expect(decoded == configuration)
    #expect(AgentTileConfiguration.parse(content: configuration.contentValue) == configuration)
    let clone = configuration.forgettingSession()
    #expect(clone.tool == .pi)
    #expect(clone.profile == configuration.profile)
    #expect(clone.sessionID == nil)
    #expect(clone.sessionFile == nil)
    #expect(clone.workingDirectory == nil)
    #expect(clone.requiresExplicitResume == nil)
    #expect(AgentTileConfiguration.parse(content: "pi")?.sessionFile == nil)
    #expect(AgentTileConfiguration.parse(content: #"{"tool":"pi"}"#)?.tool == .pi)
  }

  @Test
  func piStartsWithAnExplicitIDButNeverAdoptsOrImplicitlyResumes() throws {
    let configuration = AgentTileConfiguration(tool: .pi)
    let node = CanvasNode(kind: .agent, title: "Pi", frame: .zero,
      content: configuration.contentValue)
    let first = try #require(AgentLaunch.plan(node: node, workingDirectory: "/tmp/project"))
    #expect(first.command == "pi --session-id \(node.id.rawValue.uuidString.lowercased())")
    #expect(!first.isResuming)
    #expect(first.content == "pi")
    let stored = CanvasNode(kind: .agent, title: "Pi", frame: .zero,
      content: AgentTileConfiguration(tool: .pi, sessionID: UUID()).contentValue)
    #expect(AgentLaunch.plan(node: stored, workingDirectory: "/tmp/project") == nil)
    let fileOnly = CanvasNode(kind: .agent, title: "Pi", frame: .zero,
      content: AgentTileConfiguration(tool: .pi, sessionFile: "/tmp/session.jsonl").contentValue)
    #expect(AgentLaunch.plan(node: fileOnly, workingDirectory: "/tmp/project") == nil)
    #expect(AgentTool.pi.startupCommand(sessionID: UUID(), resuming: true) == nil)
    #expect(!AgentSessionLocator().transcriptExists(
      tool: .pi, sessionID: UUID(), workingDirectory: "/tmp/project"
    ))
  }

  @Test
  func processArgumentsDoNotConfirmAPiConversation() {
    let id = UUID()
    let configurations = [
      ["pi", "--session-id", id.uuidString],
      ["pi", "--session-id=\(id.uuidString)"],
      ["pi", "--session", "/tmp/session.jsonl"],
    ]
    for arguments in configurations {
      #expect(AgentHostDiscovery.configuration(
        processes: [.init(pid: 42, executableName: "pi", arguments: arguments)],
        locator: AgentSessionLocator(), workingDirectory: "/tmp/project"
      ) == nil)
    }
  }

  @Test
  func validatesOnlyTheExactNativeHeaderWithoutReadingHistory() throws {
    try withDirectory { directory in
      let id = UUID()
      let file = directory.appendingPathComponent("native.jsonl")
      var contents = try header(id: id, cwd: directory.path)
      contents.append(Data("not JSON history\n".utf8))
      try contents.write(to: file)
      let reference = try PiTaskSessionReference(
        sessionID: id, sessionFile: file.path, workingDirectory: directory.path
      )
      #expect(reference.sessionID == id)
      #expect(reference.sessionFile == file.path)
      #expect(reference.workingDirectory == directory.path)
      #expect(AgentTool.pi.startupCommand(
        sessionID: id, resuming: true, workingDirectory: directory.path, sessionFile: file.path
      ) == "pi --session \(AgentLaunch.terminalQuoted(file.path)!)")
      #expect(try Data(contentsOf: file) == contents)
    }
  }

  @Test
  func missingOrMismatchedRecoveryNeverCreatesOrRewritesAFile() throws {
    try withDirectory { directory in
      let id = UUID()
      let file = directory.appendingPathComponent("native.jsonl")
      #expect(throws: PiTaskSessionError.sessionFileUnavailable) {
        try PiTaskSessionReference(
          sessionID: id, sessionFile: file.path, workingDirectory: directory.path
        )
      }
      #expect(!FileManager.default.fileExists(atPath: file.path))
      let original = try header(id: id, cwd: directory.path)
      try original.write(to: file)
      #expect(throws: PiTaskSessionError.sessionIDMismatch) {
        try PiTaskSessionReference(
          sessionID: UUID(), sessionFile: file.path, workingDirectory: directory.path
        )
      }
      let otherDirectory = directory.appendingPathComponent("other", isDirectory: true)
      try FileManager.default.createDirectory(at: otherDirectory, withIntermediateDirectories: true)
      #expect(throws: PiTaskSessionError.workingDirectoryMismatch) {
        try PiTaskSessionReference(
          sessionID: id, sessionFile: file.path, workingDirectory: otherDirectory.path
        )
      }
      #expect(try Data(contentsOf: file) == original)
    }
  }

  @Test
  func rejectsRelativePathsMissingDirectoriesAndInvalidFirstLines() throws {
    try withDirectory { directory in
      let id = UUID()
      let file = directory.appendingPathComponent("native.jsonl")
      #expect(throws: PiTaskSessionError.invalidSessionFile) {
        try PiTaskSessionReference(
          sessionID: id, sessionFile: "native.jsonl", workingDirectory: directory.path
        )
      }
      #expect(throws: PiTaskSessionError.invalidWorkingDirectory) {
        try PiTaskSessionReference(
          sessionID: id, sessionFile: file.path, workingDirectory: "project"
        )
      }
      #expect(throws: PiTaskSessionError.missingWorkingDirectory) {
        try PiTaskSessionReference(
          sessionID: id, sessionFile: file.path,
          workingDirectory: directory.appendingPathComponent("missing").path
        )
      }
      let validHeader = try header(id: id, cwd: directory.path)
      for firstLine in [Data("{}\n".utf8), Data("\n".utf8),
        Data(repeating: 0x20, count: 64 * 1024)]
      {
        var contents = firstLine
        contents.append(validHeader)
        try contents.write(to: file)
        #expect(throws: PiTaskSessionError.invalidHeader) {
          try PiTaskSessionReference(
            sessionID: id, sessionFile: file.path, workingDirectory: directory.path
          )
        }
      }
      try Data().write(to: file)
      #expect(throws: PiTaskSessionError.invalidHeader) {
        try PiTaskSessionReference(
          sessionID: id, sessionFile: file.path, workingDirectory: directory.path
        )
      }
    }
  }

  private func header(id: UUID, cwd: String) throws -> Data {
    var data = try JSONSerialization.data(withJSONObject: [
      "type": "session", "version": 3, "id": id.uuidString.lowercased(), "cwd": cwd,
    ], options: [.sortedKeys])
    data.append(0x0A)
    return data
  }

  private func withDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-pi-session-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
  }
}
