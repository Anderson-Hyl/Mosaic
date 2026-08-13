import Foundation

/// Durable state of a git inspect tile, in `content` as JSON — same shape as
/// `FilesTileConfiguration`. Empty content means inherit the workspace/room
/// directory (or home) and resolve a repo root from there.
///
/// - `rootPath`: absolute override — pin the tile to a specific checkout.
public struct GitTileConfiguration: Equatable, Sendable, Codable {
  public var rootPath: String?

  public init(rootPath: String? = nil) {
    self.rootPath = rootPath
  }

  public static func parse(content: String) -> GitTileConfiguration {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8),
      let configuration = try? JSONDecoder().decode(GitTileConfiguration.self, from: data)
    else { return GitTileConfiguration() }
    return configuration
  }

  public var contentValue: String {
    guard self != GitTileConfiguration() else { return "" }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(self) else { return "" }
    return String(decoding: data, as: UTF8.self)
  }

  /// Starting path for `git rev-parse --show-toplevel`: pin, else the base
  /// (workspace / room / home).
  public func resolvedProbePath(base: String) -> String {
    let pin = rootPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return pin.isEmpty ? base : pin
  }
}

/// One read of a checkout: branch, dirty list, recent commits. Pure data for
/// the tile view; never includes write actions.
public struct GitSnapshot: Equatable, Sendable {
  public var repositoryRoot: String
  public var branch: String?
  public var isDetached: Bool
  public var upstream: String?
  public var ahead: Int?
  public var behind: Int?
  /// `git status --porcelain=v1` file lines (no branch header), capped.
  public var statusLines: [String]
  /// `git log --oneline`, capped.
  public var recentCommits: [String]
  /// Non-nil when the probe path is not a git work tree, or git failed.
  public var error: String?

  public init(
    repositoryRoot: String,
    branch: String? = nil,
    isDetached: Bool = false,
    upstream: String? = nil,
    ahead: Int? = nil,
    behind: Int? = nil,
    statusLines: [String] = [],
    recentCommits: [String] = [],
    error: String? = nil
  ) {
    self.repositoryRoot = repositoryRoot
    self.branch = branch
    self.isDetached = isDetached
    self.upstream = upstream
    self.ahead = ahead
    self.behind = behind
    self.statusLines = statusLines
    self.recentCommits = recentCommits
    self.error = error
  }

  public var isClean: Bool {
    error == nil && statusLines.isEmpty
  }

  public var statusEntries: [GitStatusEntry] {
    GitInspect.statusEntries(from: statusLines)
  }

  public var dirtyCount: Int {
    statusLines.count
  }

  /// One-line summary for thumbnails and title bars.
  public var headline: String {
    if let error { return error }
    if isDetached {
      let tip = branch.map { "detached \($0)" } ?? "detached HEAD"
      return statusLines.isEmpty ? tip : "\(tip) · \(statusLines.count) changed"
    }
    let name = branch ?? "unknown"
    var parts = [name]
    if let ahead, ahead > 0 { parts.append("↑\(ahead)") }
    if let behind, behind > 0 { parts.append("↓\(behind)") }
    if statusLines.isEmpty {
      parts.append("clean")
    } else {
      parts.append("\(statusLines.count) changed")
    }
    return parts.joined(separator: " · ")
  }
}

/// Best-effort read-only git queries for the inspect tile.
public enum GitInspect: Sendable {
  public static let maxStatusLines = 80
  public static let maxCommits = 16

  public static func snapshot(probePath: String) -> GitSnapshot {
    let trimmed = probePath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return GitSnapshot(repositoryRoot: "", error: "No directory")
    }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: trimmed, isDirectory: &isDirectory),
      isDirectory.boolValue
    else {
      return GitSnapshot(repositoryRoot: trimmed, error: "Path missing")
    }

    let root: String
    do {
      root = try runGit(arguments: ["-C", trimmed, "rev-parse", "--show-toplevel"])
        .trimmingCharacters(in: .whitespacesAndNewlines)
    } catch {
      return GitSnapshot(
        repositoryRoot: trimmed,
        error: "Not a git repository"
      )
    }
    let standardized = (root as NSString).standardizingPath

    var snapshot = GitSnapshot(repositoryRoot: standardized)
    do {
      let porcelain = try runGit(arguments: [
        "-C", standardized,
        "status",
        "--porcelain=v1",
        "-b",
      ])
      applyPorcelain(porcelain, to: &snapshot)
    } catch {
      snapshot.error = (error as? LocalizedError)?.errorDescription
        ?? error.localizedDescription
      return snapshot
    }

    if snapshot.isDetached, snapshot.branch == nil,
      let short = try? runGit(arguments: [
        "-C", standardized, "rev-parse", "--short", "HEAD",
      ])
    {
      snapshot.branch = short
    }

    if let log = try? runGit(arguments: [
      "-C", standardized,
      "log",
      "-\(maxCommits)",
      "--oneline",
      "--no-decorate",
    ]) {
      snapshot.recentCommits = log
        .split(whereSeparator: \.isNewline)
        .map { String($0).trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    }

    return snapshot
  }

  /// Parses `git status --porcelain=v1 -b` into branch + file lines.
  public static func applyPorcelain(_ output: String, to snapshot: inout GitSnapshot) {
    let lines = output
      .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      .map { String($0) }

    var status: [String] = []
    for line in lines {
      if line.hasPrefix("## ") {
        parseBranchHeader(String(line.dropFirst(3)), into: &snapshot)
        continue
      }
      if line.isEmpty { continue }
      status.append(line)
      if status.count >= maxStatusLines { break }
    }
    snapshot.statusLines = status
  }

  /// `main...origin/main [ahead 1, behind 2]` / `HEAD (no branch)` / `main`.
  /// Pure string parse — no process calls (unit-testable).
  public static func parseBranchHeader(_ header: String, into snapshot: inout GitSnapshot) {
    let trimmed = header.trimmingCharacters(in: .whitespaces)
    if trimmed.hasPrefix("HEAD (no branch)") {
      snapshot.isDetached = true
      snapshot.branch = nil
      return
    }

    let withoutBracket: String
    if let range = trimmed.range(of: " [") {
      withoutBracket = String(trimmed[..<range.lowerBound])
      let bracket = String(trimmed[range.lowerBound...])
      snapshot.ahead = firstInt(in: bracket, pattern: #"ahead (\d+)"#)
      snapshot.behind = firstInt(in: bracket, pattern: #"behind (\d+)"#)
    } else {
      withoutBracket = trimmed
    }

    if let dots = withoutBracket.range(of: "...") {
      snapshot.branch = String(withoutBracket[..<dots.lowerBound])
      snapshot.upstream = String(withoutBracket[dots.upperBound...])
    } else {
      snapshot.branch = withoutBracket
    }
  }

  // MARK: - Process

  private static func firstInt(in text: String, pattern: String) -> Int? {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range),
      match.numberOfRanges > 1,
      let capture = Range(match.range(at: 1), in: text)
    else { return nil }
    return Int(text[capture])
  }

  fileprivate static func runGit(
    arguments: [String],
    allowedStatuses: Set<Int32> = [0]
  ) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = arguments
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = FileHandle.nullDevice

    do {
      try process.run()
    } catch {
      throw GitInspectError("Could not run git: \(error.localizedDescription)")
    }
    process.waitUntilExit()

    let outData = stdout.fileHandleForReading.readDataToEndOfFile()
    let errData = stderr.fileHandleForReading.readDataToEndOfFile()
    let out =
      String(data: outData, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let err =
      String(data: errData, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    guard allowedStatuses.contains(process.terminationStatus) else {
      let detail = err.isEmpty ? (out.isEmpty ? "exit \(process.terminationStatus)" : out) : err
      throw GitInspectError(detail)
    }
    return out
  }
}

public struct GitStatusEntry: Equatable, Sendable {
  public var code: String
  public var path: String

  public init(code: String, path: String) {
    self.code = code
    self.path = path
  }

  public var isUntracked: Bool {
    code.contains("?")
  }
}

extension GitInspect {
  public static func statusEntries(from lines: [String]) -> [GitStatusEntry] {
    lines.compactMap(parseStatusLine)
  }

  public static func parseStatusLine(_ line: String) -> GitStatusEntry? {
    guard line.count >= 4 else { return nil }
    let code = String(line.prefix(2)).trimmingCharacters(in: .whitespaces)
    var path = String(line.dropFirst(min(3, line.count)))
    if let arrow = path.range(of: " -> ") {
      path = String(path[arrow.upperBound...])
    }
    path = path.trimmingCharacters(in: .whitespaces)
    guard !path.isEmpty else { return nil }
    return GitStatusEntry(code: code.isEmpty ? "M" : code, path: path)
  }

  public static func diff(
    repositoryRoot: String,
    path: String,
    untracked: Bool
  ) -> String {
    let root = (repositoryRoot as NSString).standardizingPath
    if untracked {
      if let output = try? runGit(
        arguments: ["-C", root, "diff", "--no-color", "--no-index", "--", "/dev/null", path],
        allowedStatuses: [0, 1]
      ), !output.isEmpty {
        return output
      }
      if let data = FileManager.default.contents(atPath: (root as NSString).appendingPathComponent(path)),
        let text = String(data: data, encoding: .utf8)
      {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return lines.prefix(80).map { "+\($0)" }.joined(separator: "\n")
      }
      return "Untracked file"
    }
    return (try? runGit(
      arguments: ["-C", root, "diff", "--no-color", "--", path],
      allowedStatuses: [0, 1]
    )) ?? ""
  }
}

public struct GitInspectError: Error, LocalizedError, Equatable, Sendable {
  public var message: String
  public init(_ message: String) { self.message = message }
  public var errorDescription: String? { message }
}
