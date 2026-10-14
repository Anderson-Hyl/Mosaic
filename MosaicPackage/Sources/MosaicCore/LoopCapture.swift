import Foundation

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
  public static func capture(directory: String) throws -> LoopCapture {
    let head = try output(["rev-parse", "HEAD"], directory: directory, allowed: [0])
    let status = try output(
      ["status", "--porcelain"], directory: directory, allowed: [0]
    )
    let diff = try output(["diff", "--no-ext-diff", "HEAD"], directory: directory, allowed: [0])
    let untracked = untrackedFiles(directory: directory, status: status)
    let snapshot = LoopSnapshot.make(head: head, status: status, diff: diff + untracked.patch)
    if diff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, untracked.files.isEmpty {
      let shown = (try? output(
        ["show", "-1", "--format=", "--patch", "--", "*.swift", "*.md"],
        directory: directory,
        allowed: [0]
      )) ?? ""
      let capped = LoopDiffGrouping.capped(shown, lines: 220)
      return LoopCapture(
        snapshot: snapshot,
        groups: LoopDiffGrouping.groups(from: capped),
        fromLastCommit: true
      )
    }
    return LoopCapture(
      snapshot: snapshot,
      groups: LoopDiffGrouping.groups(from: diff, untracked: untracked.files),
      fromLastCommit: false
    )
  }

  public static func liveSnapshot(directory: String) -> LoopSnapshot? {
    guard let head = try? output(["rev-parse", "HEAD"], directory: directory, allowed: [0]),
      let status = try? output(["status", "--porcelain"], directory: directory, allowed: [0]),
      let diff = try? output(["diff", "--no-ext-diff", "HEAD"], directory: directory, allowed: [0])
    else { return nil }
    let untracked = untrackedFiles(directory: directory, status: status)
    return LoopSnapshot.make(head: head, status: status, diff: diff + untracked.patch)
  }

  static func untrackedFiles(directory: String, status: String) -> (patch: String, files: [LoopDiffFile]) {
    let paths = status.split(separator: "\n").compactMap { line -> String? in
      guard line.hasPrefix("?? ") else { return nil }
      return String(line.dropFirst(3))
    }.sorted()
    var patch = ""
    var files: [LoopDiffFile] = []
    for path in paths.prefix(8) {
      let url = URL(fileURLWithPath: directory).appendingPathComponent(path)
      guard let text = textExcerpt(url: url) else { continue }
      let body = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(40)
        .map { "+\($0)" }
        .joined(separator: "\n")
      let section = """
        diff --git a/\(path) b/\(path)
        new file mode 100644
        --- /dev/null
        +++ b/\(path)
        \(body)
        """
      patch += "\n" + section
      files.append(LoopDiffFile(path: path, patch: body, noise: LoopDiffGrouping.isNoise(path)))
    }
    return (patch, files)
  }

  static func textExcerpt(url: URL) -> String? {
    guard let data = try? Data(contentsOf: url), data.count < 200_000, !data.contains(0) else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  static func output(
    _ arguments: [String], directory: String, allowed: Set<Int32>
  ) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", directory] + arguments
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

  static func loadAll() throws -> [LoopTask] {
    let url = try fileURL()
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    let data = try Data(contentsOf: url)
    return try JSONDecoder().decode([LoopTask].self, from: data)
  }

  static func saveAll(_ tasks: [LoopTask]) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(tasks).write(to: try fileURL(), options: .atomic)
  }
}
