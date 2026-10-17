import Darwin
import Foundation
import Testing
@testable import MosaicFeatures

struct LoopCheckProcessTests {
  @Test func preservesActualExitAndBoundsOutput() async throws {
    let result = try await LoopCheckProcess().run(command: "printf 'actual-output'; exit 7",
      directory: "/tmp", environment: [:])
    #expect(result.exitCode == 7)
    #expect(result.output == "actual-output")
    #expect(result.interruption == nil)
    let flood = try await LoopCheckProcess().run(command: "printf '%10000s' x", directory: "/tmp",
      environment: [:], outputLimit: 128)
    #expect(flood.exitCode == 0)
    #expect(flood.truncated)
    #expect(flood.output.utf8.count < 256)
  }

  @Test func timeoutAndCancellationAreNeverSuccessfulChecks() async throws {
    let timed = try await LoopCheckProcess().run(command: "/bin/sleep 20", directory: "/tmp", environment: [:], timeout: 0.1)
    #expect(timed.exitCode == nil)
    #expect(timed.interruption == "The check timed out.")
    let process = LoopCheckProcess()
    process.cancel()
    let cancelled = try await process.run(command: "exit 0", directory: "/tmp", environment: [:])
    #expect(cancelled.exitCode == nil)
    #expect(cancelled.interruption != nil)
  }

  @Test func backgroundChildIsKilledAndCannotBecomePassingEvidence() async throws {
    let result = try await LoopCheckProcess().run(command: "/bin/sleep 30 & print $!; exit 0",
      directory: "/tmp", environment: [:])
    #expect(result.exitCode == nil)
    #expect(result.interruption != nil)
    let child = try #require(Int32(result.output.trimmingCharacters(in: .whitespacesAndNewlines)))
    let deadline = Date().addingTimeInterval(2)
    while kill(child, 0) == 0 && Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    #expect(kill(child, 0) != 0)
  }

  @Test func cancellationKillsForegroundDescendants() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-check-process-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let process = LoopCheckProcess()
    let task = Task { try await process.run(command: "/bin/sleep 30 & print $! > child; wait",
      directory: root.path, environment: [:]) }
    let marker = root.appendingPathComponent("child")
    let deadline = Date().addingTimeInterval(3)
    while !FileManager.default.fileExists(atPath: marker.path), Date() < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    process.cancel()
    let result = try await task.value
    #expect(result.exitCode == nil)
    #expect(result.interruption != nil)
    let child = try #require(Int32(String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
    let stopDeadline = Date().addingTimeInterval(2)
    while kill(child, 0) == 0 && Date() < stopDeadline { try await Task.sleep(for: .milliseconds(20)) }
    #expect(kill(child, 0) != 0)
  }
}
