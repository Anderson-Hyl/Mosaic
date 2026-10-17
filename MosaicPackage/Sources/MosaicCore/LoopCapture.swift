import Foundation
import CryptoKit

public struct LoopCapture: Equatable, Sendable {
  public var snapshot: LoopSnapshot
  public var groups: [LoopDiffGroup]
  public var fromLastCommit: Bool

  public init(snapshot: LoopSnapshot, groups: [LoopDiffGroup], fromLastCommit: Bool) {
    self.snapshot = snapshot
    self.groups = groups
    self.fromLastCommit = fromLastCommit
  }
}

public enum LoopCaptureError: Error, Equatable {
  case git(String)
}

public enum LoopGit {
  /// An isolated index records the actual tree, including existing dirty files.
  /// The user's index and checkout are never changed.
  public static func checkpoint(directory: String) throws -> String {
    let directory = try output(["rev-parse", "--show-toplevel"], directory: directory, allowed: [0])
    let index = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-loop-index-\(UUID())")
    defer { try? FileManager.default.removeItem(at: index) }
    let environment = ["GIT_INDEX_FILE": index.path]
    let head = try output(["rev-parse", "--verify", "HEAD"], directory: directory, allowed: [0, 128])
    _ = try output(head.isEmpty ? ["read-tree", "--empty"] : ["read-tree", head], directory: directory, allowed: [0], environment: environment)
    _ = try output(["add", "-A", "--", "."], directory: directory, allowed: [0], environment: environment)
    return try output(["write-tree"], directory: directory, allowed: [0], environment: environment)
  }

  public static func capture(directory: String, baselineTree: String? = nil) throws -> LoopCapture {
    let snapshot = try currentSnapshot(directory: directory)
    let tree = try checkpoint(directory: directory)
    let baseline = try baselineTree ?? (snapshot.head.isEmpty
      ? output(["hash-object", "-t", "tree", "--stdin"], directory: directory, allowed: [0]) : snapshot.head)
    let patch = try output(["diff", "--no-ext-diff", "--no-textconv", "--binary", baseline, tree],
      directory: directory, allowed: [0])
    guard try currentSnapshot(directory: directory) == snapshot else {
      throw LoopCaptureError.git("The code was still changing during capture. Wait for writes to finish, then retry.")
    }
    return LoopCapture(snapshot: snapshot, groups: LoopDiffGrouping.groups(from: patch), fromLastCommit: false)
  }

  public static func liveSnapshot(directory: String) -> LoopSnapshot? {
    try? currentSnapshot(directory: directory)
  }

  private static func currentSnapshot(directory: String) throws -> LoopSnapshot {
    let directory = try output(["rev-parse", "--show-toplevel"], directory: directory, allowed: [0])
    let head = try output(["rev-parse", "--verify", "HEAD"], directory: directory, allowed: [0, 128])
    let status = try output(["status", "--porcelain", "--untracked-files=all"], directory: directory, allowed: [0])
    let paths = try output(["ls-files", "-z", "--cached", "--others", "--exclude-standard"],
      directory: directory, allowed: [0]).split(separator: "\0").map(String.init)
    var hash = SHA256()
    hash.update(data: Data(head.utf8))
    for path in Set(paths).sorted() {
      hash.update(data: Data(("\0" + path + "\0").utf8))
      let url = URL(fileURLWithPath: directory).appendingPathComponent(path)
      guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
        hash.update(data: Data("deleted".utf8)); continue
      }
      hash.update(data: Data(String(describing: attributes[.posixPermissions]).utf8))
      if attributes[.type] as? FileAttributeType == .typeSymbolicLink {
        hash.update(data: Data(try FileManager.default.destinationOfSymbolicLink(atPath: url.path).utf8))
      } else if attributes[.type] as? FileAttributeType == .typeRegular {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        while let data = try file.read(upToCount: 256 * 1024), !data.isEmpty { hash.update(data: data) }
      } else {
        throw LoopCaptureError.git("This round does not fingerprint submodules or special files: \(path)")
      }
    }
    let fingerprint = hash.finalize().map { String(format: "%02x", $0) }.joined()
    let dirty = !status.isEmpty
    return LoopSnapshot(head: head, fingerprint: fingerprint, dirty: dirty,
      label: String(head.prefix(7)) + (dirty ? " · uncommitted changes" : ""))
  }

  static func output(
    _ arguments: [String], directory: String, allowed: Set<Int32>, environment: [String: String] = [:]
  ) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", directory] + arguments
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = FileHandle.nullDevice
    let outHandle = stdout.fileHandleForReading
    let errHandle = stderr.fileHandleForReading
    let collected = CollectedOutput()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .utility).async {
      collected.appendOut(outHandle.readDataToEndOfFile())
      group.leave()
    }
    group.enter()
    DispatchQueue.global(qos: .utility).async {
      collected.appendErr(errHandle.readDataToEndOfFile())
      group.leave()
    }
    do {
      try process.run()
    } catch {
      throw LoopCaptureError.git(error.localizedDescription)
    }
    process.waitUntilExit()
    group.wait()
    let err = String(data: collected.err, encoding: .utf8) ?? ""
    guard allowed.contains(process.terminationStatus) else {
      let detail = err.trimmingCharacters(in: .whitespacesAndNewlines)
      throw LoopCaptureError.git(detail.isEmpty ? "exit \(process.terminationStatus)" : detail)
    }
    let out = String(data: collected.out, encoding: .utf8) ?? ""
    return out.trimmingCharacters(in: .newlines)
  }
}

private final class CollectedOutput: @unchecked Sendable {
  private let lock = NSLock()
  private var outData = Data()
  private var errData = Data()

  func appendOut(_ data: Data) {
    lock.lock()
    outData = data
    lock.unlock()
  }

  func appendErr(_ data: Data) {
    lock.lock()
    errData = data
    lock.unlock()
  }

  var out: Data {
    lock.lock()
    defer { lock.unlock() }
    return outData
  }

  var err: Data {
    lock.lock()
    defer { lock.unlock() }
    return errData
  }
}

/// Legacy JSON archive. New writes go to `LoopTaskStore`; this only remains as
/// the source for the one-time SQLite migration.
public enum LoopTaskArchive {
  public static func load(roomID: UUID) -> [LoopTask] {
    (try? loadAll())?.filter { $0.roomID == roomID } ?? []
  }

  public static func replace(roomID: UUID, tasks: [LoopTask]) {
    var all = (try? loadAll()) ?? []
    all.removeAll { $0.roomID == roomID }
    all.append(contentsOf: tasks)
    try? saveAll(all)
  }

  static func fileURL() throws -> URL {
    try MosaicSupport.directory().appendingPathComponent("loop-tasks.json")
  }

  public static func loadAll() throws -> [LoopTask] {
    let url = try fileURL()
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    let data = try Data(contentsOf: url)
    return try JSONDecoder().decode([LoopTask].self, from: data)
  }

  public static func saveAll(_ tasks: [LoopTask]) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(tasks).write(to: try fileURL(), options: .atomic)
  }
}
