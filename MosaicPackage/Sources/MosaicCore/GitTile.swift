import Foundation

public struct GitTileConfiguration: Equatable, Sendable, Codable {
  public var rootPath: String?
  public var baseRef: String?
  public var selectedItem: String?

  public init(
    rootPath: String? = nil,
    baseRef: String? = nil,
    selectedItem: String? = nil
  ) {
    self.rootPath = rootPath
    self.baseRef = baseRef
    self.selectedItem = selectedItem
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

  public var isPinned: Bool {
    let pin = rootPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return !pin.isEmpty
  }

  public func resolvedProbePath(base: String) -> String {
    let pin = rootPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return pin.isEmpty ? base : pin
  }
}

public enum GitSelection: Equatable, Sendable {
  case untracked(path: String)
  case changed(path: String)
  case commit(sha: String)

  public var itemID: String {
    switch self {
    case .untracked(let path): "untracked:\(path)"
    case .changed(let path): "changed:\(path)"
    case .commit(let sha): "commit:\(sha)"
    }
  }

  public var relativePath: String? {
    switch self {
    case .untracked(let path), .changed(let path): path
    case .commit: nil
    }
  }

  public static func parse(itemID: String) -> GitSelection? {
    if let path = itemID.stripPrefix("untracked:"), !path.isEmpty {
      return .untracked(path: path)
    }
    if let path = itemID.stripPrefix("changed:"), !path.isEmpty {
      return .changed(path: path)
    }
    if let sha = itemID.stripPrefix("commit:"), !sha.isEmpty {
      return .commit(sha: sha)
    }
    return nil
  }
}

public struct GitCommitSummary: Equatable, Sendable {
  public var sha: String
  public var subject: String

  public init(sha: String, subject: String) {
    self.sha = sha
    self.subject = subject
  }
}

public struct GitSnapshot: Equatable, Sendable {
  public var repositoryRoot: String
  public var branch: String?
  public var isDetached: Bool
  public var upstream: String?
  public var ahead: Int?
  public var behind: Int?
  public var baseRef: String?
  public var aheadOfBase: Int?
  public var behindBase: Int?
  public var statusLines: [String]
  public var recentCommits: [String]
  public var branchCommits: [GitCommitSummary]
  public var error: String?

  public init(
    repositoryRoot: String,
    branch: String? = nil,
    isDetached: Bool = false,
    upstream: String? = nil,
    ahead: Int? = nil,
    behind: Int? = nil,
    baseRef: String? = nil,
    aheadOfBase: Int? = nil,
    behindBase: Int? = nil,
    statusLines: [String] = [],
    recentCommits: [String] = [],
    branchCommits: [GitCommitSummary] = [],
    error: String? = nil
  ) {
    self.repositoryRoot = repositoryRoot
    self.branch = branch
    self.isDetached = isDetached
    self.upstream = upstream
    self.ahead = ahead
    self.behind = behind
    self.baseRef = baseRef
    self.aheadOfBase = aheadOfBase
    self.behindBase = behindBase
    self.statusLines = statusLines
    self.recentCommits = recentCommits
    self.branchCommits = branchCommits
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

  public var headline: String {
    if let error { return error }
    if isDetached {
      let tip = branch.map { "detached \($0)" } ?? "detached HEAD"
      return statusLines.isEmpty ? tip : "\(tip) · \(statusLines.count) changed"
    }
    let name = branch ?? "unknown"
    var parts = [name]
    if let baseRef, (aheadOfBase ?? 0) > 0 || (behindBase ?? 0) > 0 {
      if let aheadOfBase, aheadOfBase > 0 { parts.append("↑\(aheadOfBase)") }
      if let behindBase, behindBase > 0 { parts.append("↓\(behindBase)") }
      parts.append(GitInspect.shortBaseName(baseRef))
    } else {
      if let ahead, ahead > 0 { parts.append("↑\(ahead)") }
      if let behind, behind > 0 { parts.append("↓\(behind)") }
    }
    if statusLines.isEmpty {
      parts.append("clean")
    } else {
      parts.append("\(statusLines.count) changed")
    }
    return parts.joined(separator: " · ")
  }
}

public struct GitDiffLine: Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    case header
    case hunk
    case context
    case addition
    case deletion
    case meta
  }

  public var kind: Kind
  public var text: String
  public var oldLine: Int?
  public var newLine: Int?

  public init(kind: Kind, text: String, oldLine: Int? = nil, newLine: Int? = nil) {
    self.kind = kind
    self.text = text
    self.oldLine = oldLine
    self.newLine = newLine
  }
}

public struct GitPreview: Equatable, Sendable {
  public var heading: String
  public var body: String
  public var sections: [GitPreviewSection]

  public init(heading: String, body: String = "", sections: [GitPreviewSection] = []) {
    self.heading = heading
    self.body = body
    self.sections = sections
  }
}

public struct GitPreviewSection: Equatable, Sendable {
  public var path: String
  public var diff: String

  public init(path: String, diff: String) {
    self.path = path
    self.diff = diff
  }
}

public enum GitInspect: Sendable {
  public static let maxStatusLines = 80
  public static let maxCommits = 40
  public static let maxPreviewFiles = 5
  public static let maxDiffLines = 400

  public static func hubCaption(from snapshot: GitSnapshot) -> String? {
    guard snapshot.error == nil else { return nil }
    let branch: String
    if snapshot.isDetached {
      branch = snapshot.branch.map { "detached \($0)" } ?? "detached"
    } else if let name = snapshot.branch, !name.isEmpty {
      branch = name
    } else {
      return nil
    }
    if snapshot.dirtyCount > 0 {
      return "\(branch) · \(snapshot.dirtyCount)"
    }
    return branch
  }

  public static func hubCaption(directoryPath: String) -> String? {
    let trimmed = directoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: trimmed, isDirectory: &isDirectory),
      isDirectory.boolValue
    else { return nil }
    guard let porcelain = try? runGit(arguments: [
      "-C", trimmed,
      "status",
      "--porcelain=v1",
      "-b",
    ])
    else { return nil }
    var snapshot = GitSnapshot(repositoryRoot: trimmed)
    applyPorcelain(porcelain, to: &snapshot)
    if snapshot.isDetached, snapshot.branch == nil,
      let short = try? runGit(arguments: [
        "-C", trimmed, "rev-parse", "--short", "HEAD",
      ])
    {
      snapshot.branch = short
    }
    return hubCaption(from: snapshot)
  }

  public static func isRepository(at path: String) -> Bool {
    let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    let marker = (trimmed as NSString).appendingPathComponent(".git")
    if FileManager.default.fileExists(atPath: marker) { return true }
    let inside = try? runGit(arguments: [
      "-C", trimmed,
      "rev-parse",
      "--is-inside-work-tree",
    ])
    return inside == "true"
  }

  public static func snapshot(probePath: String, preferredBase: String? = nil) -> GitSnapshot {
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

    fillBaseComparison(
      preferred: preferredBase,
      into: &snapshot
    )
    fillCommitLog(into: &snapshot)
    return snapshot
  }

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

  public static func baseRefCandidates(
    preferred: String?,
    originHead: String?,
    upstream: String?
  ) -> [String] {
    var seen = Set<String>()
    var result: [String] = []
    func add(_ raw: String?) {
      guard let raw else { return }
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return }
      result.append(trimmed)
    }
    add(preferred)
    add(originHead)
    if let originHead, originHead.hasPrefix("origin/") {
      add(String(originHead.dropFirst("origin/".count)))
    }
    add("main")
    add("master")
    add("origin/main")
    add("origin/master")
    add(upstream)
    return result
  }

  public static func shortBaseName(_ ref: String) -> String {
    if ref.hasPrefix("origin/") {
      return String(ref.dropFirst("origin/".count))
    }
    if let slash = ref.lastIndex(of: "/") {
      return String(ref[ref.index(after: slash)...])
    }
    return ref
  }

  public static func parseOnelineLog(_ output: String) -> [GitCommitSummary] {
    output
      .split(whereSeparator: \.isNewline)
      .compactMap { line -> GitCommitSummary? in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let space = trimmed.firstIndex(of: " ") {
          let sha = String(trimmed[..<space])
          let subject = String(trimmed[trimmed.index(after: space)...])
            .trimmingCharacters(in: .whitespaces)
          guard !sha.isEmpty else { return nil }
          return GitCommitSummary(sha: sha, subject: subject)
        }
        return GitCommitSummary(sha: trimmed, subject: "")
      }
  }

  public static func parseLeftRightCount(_ output: String) -> (behind: Int, ahead: Int)? {
    let parts = output
      .split { $0 == "\t" || $0.isWhitespace }
      .compactMap { Int($0) }
    guard parts.count >= 2 else { return nil }
    return (behind: parts[0], ahead: parts[1])
  }

  public static func parseNameStatus(_ output: String) -> [GitStatusEntry] {
    output
      .split(whereSeparator: \.isNewline)
      .compactMap { line -> GitStatusEntry? in
        let trimmed = String(line)
        guard !trimmed.isEmpty else { return nil }
        let columns = trimmed.split(separator: "\t", omittingEmptySubsequences: false)
          .map(String.init)
        guard let code = columns.first, !code.isEmpty else { return nil }
        let path: String
        if columns.count >= 3 {
          path = columns[2]
        } else if columns.count >= 2 {
          path = columns[1]
        } else {
          return nil
        }
        let cleaned = path.trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return nil }
        return GitStatusEntry(code: String(code.prefix(1)), path: cleaned)
      }
  }

  public static func parseDiff(_ output: String) -> [GitDiffLine] {
    var lines: [GitDiffLine] = []
    var oldNext = 0
    var newNext = 0
    for raw in output.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let line = String(raw)
      if line.hasPrefix("diff --git") || line.hasPrefix("index ")
        || line.hasPrefix("--- ") || line.hasPrefix("+++ ")
        || line.hasPrefix("new file") || line.hasPrefix("deleted file")
        || line.hasPrefix("old mode") || line.hasPrefix("new mode")
        || line.hasPrefix("similarity index") || line.hasPrefix("rename ")
      {
        lines.append(GitDiffLine(kind: .header, text: line))
        continue
      }
      if line.hasPrefix("\\") {
        lines.append(GitDiffLine(kind: .meta, text: line))
        continue
      }
      if line.hasPrefix("@@") {
        if let hunk = parseHunkHeader(line) {
          oldNext = hunk.oldStart
          newNext = hunk.newStart
        }
        lines.append(GitDiffLine(kind: .hunk, text: line))
        continue
      }
      if line.hasPrefix("+") {
        if newNext <= 0 { newNext = 1 }
        let number = newNext
        newNext += 1
        lines.append(GitDiffLine(kind: .addition, text: line, newLine: number))
        continue
      }
      if line.hasPrefix("-") {
        if oldNext <= 0 { oldNext = 1 }
        let number = oldNext
        oldNext += 1
        lines.append(GitDiffLine(kind: .deletion, text: line, oldLine: number))
        continue
      }
      let oldNumber = oldNext > 0 ? oldNext : nil
      let newNumber = newNext > 0 ? newNext : nil
      if oldNext > 0 { oldNext += 1 }
      if newNext > 0 { newNext += 1 }
      lines.append(
        GitDiffLine(kind: .context, text: line, oldLine: oldNumber, newLine: newNumber)
      )
    }
    return lines
  }

  public static func preview(
    repositoryRoot: String,
    selection: GitSelection
  ) -> GitPreview {
    let root = (repositoryRoot as NSString).standardizingPath
    switch selection {
    case .untracked(let path):
      return GitPreview(
        heading: path,
        sections: [
          GitPreviewSection(
            path: path,
            diff: diff(repositoryRoot: root, path: path, untracked: true)
          ),
        ]
      )
    case .changed(let path):
      return GitPreview(
        heading: path,
        sections: [
          GitPreviewSection(
            path: path,
            diff: diff(repositoryRoot: root, path: path, untracked: false)
          ),
        ]
      )
    case .commit(let sha):
      return commitPreview(repositoryRoot: root, sha: sha)
    }
  }

  private static func firstInt(in text: String, pattern: String) -> Int? {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range),
      match.numberOfRanges > 1,
      let capture = Range(match.range(at: 1), in: text)
    else { return nil }
    return Int(text[capture])
  }

  private static func fillBaseComparison(
    preferred: String?,
    into snapshot: inout GitSnapshot
  ) {
    let originHead = try? runGit(arguments: [
      "-C", snapshot.repositoryRoot,
      "rev-parse",
      "--abbrev-ref",
      "origin/HEAD",
    ])
    let candidates = baseRefCandidates(
      preferred: preferred,
      originHead: originHead,
      upstream: snapshot.upstream
    )
    for ref in candidates {
      guard refExists(ref, in: snapshot.repositoryRoot) else { continue }
      snapshot.baseRef = ref
      if let counts = try? runGit(arguments: [
        "-C", snapshot.repositoryRoot,
        "rev-list",
        "--left-right",
        "--count",
        "\(ref)...HEAD",
      ]), let parsed = parseLeftRightCount(counts)
      {
        snapshot.behindBase = parsed.behind
        snapshot.aheadOfBase = parsed.ahead
      }
      return
    }
  }

  private static func fillCommitLog(into snapshot: inout GitSnapshot) {
    let arguments: [String]
    if let base = snapshot.baseRef {
      arguments = [
        "-C", snapshot.repositoryRoot,
        "log",
        "-\(maxCommits)",
        "--oneline",
        "--no-decorate",
        "\(base)..HEAD",
      ]
    } else {
      arguments = [
        "-C", snapshot.repositoryRoot,
        "log",
        "-\(maxCommits)",
        "--oneline",
        "--no-decorate",
      ]
    }
    guard let log = try? runGit(arguments: arguments) else { return }
    let commits = parseOnelineLog(log)
    snapshot.branchCommits = commits
    snapshot.recentCommits = commits.map { commit in
      commit.subject.isEmpty ? commit.sha : "\(commit.sha) \(commit.subject)"
    }
  }

  private static func refExists(_ ref: String, in root: String) -> Bool {
    (try? runGit(arguments: [
      "-C", root,
      "rev-parse",
      "--verify",
      "--quiet",
      "\(ref)^{commit}",
    ])) != nil
  }

  private static func commitPreview(repositoryRoot: String, sha: String) -> GitPreview {
    let message = (try? runGit(arguments: [
      "-C", repositoryRoot,
      "log",
      "-1",
      "--format=%s%n%b",
      sha,
    ])) ?? sha
    let lines = message.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      .map(String.init)
    let heading = lines.first?.trimmingCharacters(in: .whitespaces) ?? sha
    let body = lines.dropFirst().joined(separator: "\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)

    let nameStatus = (try? runGit(arguments: [
      "-C", repositoryRoot,
      "show",
      "--name-status",
      "--format=",
      "--first-parent",
      sha,
    ])) ?? ""
    let files = parseNameStatus(nameStatus)
    if files.isEmpty {
      return GitPreview(heading: heading, body: body)
    }

    var sections: [GitPreviewSection] = []
    var remaining = maxDiffLines
    for file in files.prefix(maxPreviewFiles) {
      guard remaining > 0 else { break }
      let raw = (try? runGit(
        arguments: [
          "-C", repositoryRoot,
          "show",
          "--no-color",
          "--format=",
          sha,
          "--",
          file.path,
        ],
        allowedStatuses: [0, 1]
      )) ?? ""
      let clipped = clipDiff(raw, remaining: remaining)
      remaining -= clipped.used
      sections.append(GitPreviewSection(path: file.path, diff: clipped.text))
    }
    return GitPreview(heading: heading, body: body, sections: sections)
  }

  private static func clipDiff(_ diff: String, remaining: Int) -> (text: String, used: Int) {
    let lines = diff.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    if lines.count <= remaining {
      return (diff, lines.count)
    }
    let kept = lines.prefix(remaining).map(String.init).joined(separator: "\n")
    return (kept + "\n… \(lines.count - remaining) more lines", remaining)
  }

  private static func parseHunkHeader(_ line: String) -> (oldStart: Int, newStart: Int)? {
    guard let regex = try? NSRegularExpression(pattern: #"@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@"#)
    else { return nil }
    let range = NSRange(line.startIndex..., in: line)
    guard let match = regex.firstMatch(in: line, range: range),
      match.numberOfRanges > 2,
      let oldRange = Range(match.range(at: 1), in: line),
      let newRange = Range(match.range(at: 2), in: line),
      let oldStart = Int(line[oldRange]),
      let newStart = Int(line[newRange])
    else { return nil }
    return (oldStart, newStart)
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
      let absolute = (root as NSString).appendingPathComponent(path)
      if let output = try? runGit(
        arguments: [
          "-C", root, "diff", "--no-color", "--no-index", "--", "/dev/null", absolute,
        ],
        allowedStatuses: [0, 1]
      ), !output.isEmpty {
        return output
      }
      if let data = FileManager.default.contents(atPath: absolute),
        let text = String(data: data, encoding: .utf8)
      {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return lines.prefix(maxDiffLines).map { "+\($0)" }.joined(separator: "\n")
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

extension String {
  fileprivate func stripPrefix(_ prefix: String) -> String? {
    guard hasPrefix(prefix) else { return nil }
    return String(dropFirst(prefix.count))
  }
}
