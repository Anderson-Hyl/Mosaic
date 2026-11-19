import AppKit
import Darwin
import Foundation
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite struct TerminalHangUpTests {
  /// An interactive login shell ignores SIGTERM; hangUp must still end it and
  /// its foreground job, the way Continue in Task needs before resuming.
  @Test func hangUpEndsInteractiveShellAndForegroundJob() async throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let marker = directory.appendingPathComponent("pid")
    let sessions = TerminalSessionStore(configuration: .init(
      executable: "/bin/zsh", arguments: ["-f", "-i"], workingDirectory: directory.path))
    defer { sessions.closeAll() }
    let id = CanvasNodeID()
    sessions.startOrReuse(for: id, startupCommand:
      "sh -c 'echo $$ > \(marker.path); exec sleep 600'")
    let deadline = Date().addingTimeInterval(8)
    while (try? String(contentsOf: marker, encoding: .utf8)) == nil, Date() < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    let text = try String(contentsOf: marker, encoding: .utf8)
    let job = try #require(Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    let shell = try #require(sessions.session(for: id)?.process?.shellPid)
    #expect(kill(job, 0) == 0)
    #expect(await sessions.hangUp(for: id).isEmpty)
    #expect(kill(job, 0) != 0)
    #expect(kill(shell, 0) != 0)
    #expect(!sessions.hasSession(for: id))
  }
}
