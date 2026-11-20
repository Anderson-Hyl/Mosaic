import AppKit
import Foundation
import MosaicCore
import Testing

@testable import MosaicCanvas

/// A review an agent runs in the background leaves its tile's process tree
/// (the tool shell exits, launchd adopts it, and it often has no tty). The
/// tile id in its environment is what ties it back.
@MainActor
@Suite(.serialized)
struct DetachedReviewTests {
  private func wait(upTo seconds: Double = 10, for condition: () -> Bool) async -> Bool {
    let deadline = Date(timeIntervalSinceNow: seconds)
    while Date() < deadline {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
  }

  @Test func everyTileShellCarriesItsTileID() async throws {
    let id = CanvasNodeID(rawValue: UUID())
    let environment = TerminalSessionStore.environment(for: id)
    #expect(environment.contains("MOSAIC_TILE_ID=\(id.rawValue.uuidString)"))
    #expect(environment.contains("TERM=xterm-256color"), "SwiftTerm's defaults stay")

    // End to end: the shell itself sees it.
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(
      configuration: .init(
        executable: "/bin/sh", arguments: ["-c", "echo tile=$MOSAIC_TILE_ID; sleep 5"],
        workingDirectory: NSTemporaryDirectory()
      )
    )
    defer { sessions.closeAll() }
    sessions.session(for: id, startingIfNeeded: nil)
    let shown = await wait {
      (try? sessions.readScreen(for: id).text.contains("tile=\(id.rawValue.uuidString)")) == true
    }
    #expect(shown)
  }

  /// macOS hides the environment of platform binaries (/bin/sleep), so the
  /// parser is checked on a `KERN_PROCARGS2` image built by hand: argc, exec
  /// path, padding, argv, environment, then the trailing strings.
  @Test func theArgumentImageYieldsArgumentsAndEnvironment() {
    var bytes: [UInt8] = []
    withUnsafeBytes(of: Int32(3)) { bytes.append(contentsOf: $0) }
    func string(_ value: String) { bytes.append(contentsOf: Array(value.utf8) + [0]) }
    string("/Users/u/.local/bin/plannotator")
    bytes.append(contentsOf: [0, 0, 0])
    string("plannotator")
    string("annotate")
    string("plan.md")
    string("TERM=xterm-256color")
    string("MOSAIC_TILE_ID=ABC")
    bytes.append(0)
    string("ptr_munge=")
    let buffer = bytes.map { CChar(bitPattern: $0) }
    let parsed = ProcessTable.parseArguments(buffer, size: buffer.count)
    #expect(parsed.arguments == ["plannotator", "annotate", "plan.md"])
    #expect(parsed.environment == ["TERM=xterm-256color", "MOSAIC_TILE_ID=ABC"])
  }

  @Test func detachedReviewsAreMatchedOnlyToTheTileTheyName() {
    let tile = CanvasNodeID(rawValue: UUID())
    let other = CanvasNodeID(rawValue: UUID())
    let gone = CanvasNodeID(rawValue: UUID())
    let names: [pid_t: String] = [
      10: "plannotator",  // detached, names `tile`
      11: "plannotator",  // already in a tree
      12: "plannotator",  // names a tile with no session
      13: "plannotator",  // no tile id (started outside Mosaic)
      14: "node",  // not a review binary
      15: "plannotator",  // names `other`
      16: "plannotator",  // garbage id
    ]
    let ids: [pid_t: String] = [
      10: tile.rawValue.uuidString, 11: tile.rawValue.uuidString,
      12: gone.rawValue.uuidString, 14: tile.rawValue.uuidString,
      15: other.rawValue.uuidString, 16: "not-a-uuid\n",
    ]
    let found = TerminalSessionStore.detachedReviewPids(
      names: names, excluding: [11], tiles: [tile, other]
    ) { ids[$0] }
    #expect(found == [tile: [10], other: [15]])
  }

  /// The watch sees a detached review like any other: present, then gone,
  /// and the tile gets its wake.
  @Test func aDetachedReviewEndingWakesItsTile() {
    var watch = ReviewExitWatch()
    let agent = AgentHostDiscovery.ProcessSnapshot(pid: 5, executableName: "kiro-cli", arguments: ["kiro-cli"])
    let review = AgentHostDiscovery.ProcessSnapshot(
      pid: 10, executableName: "plannotator",
      arguments: ["/Users/u/.local/bin/plannotator", "annotate", "plan.md", "--gate", "--json"]
    )
    #expect(watch.update(processes: [agent, review]).isEmpty)
    #expect(watch.update(processes: [agent]).map(\.pid) == [10])
  }
}
