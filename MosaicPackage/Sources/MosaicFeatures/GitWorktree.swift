import Foundation

/// Creates a git worktree beside a repository and returns its path.
///
/// Layout: for repo `/path/to/foo` and name `feature`, the worktree is
/// `/path/to/foo-feature` with a new branch of the same sanitized name,
/// starting from the given base (or `HEAD` when base is empty).
public enum GitWorktree: Sendable {
  public struct Failure: Error, LocalizedError, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
  }

  /// Resolves the repository root for any path inside a work tree.
  public static func repositoryRoot(at path: String) throws -> String {
    let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      throw Failure("Choose a git repository folder.")
    }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: trimmed, isDirectory: &isDirectory),
      isDirectory.boolValue
    else {
      throw Failure("Git folder does not exist.")
    }
    let root = try runGit(arguments: ["-C", trimmed, "rev-parse", "--show-toplevel"])
    // `rev-parse` may return a fully resolved path (`/private/var/...` on
    // macOS); standardize so sibling worktree paths match what git wrote.
    return (root as NSString).standardizingPath
  }

  /// Path where a new worktree for `worktreeName` will live, next to the repo.
  public static func path(repositoryRoot: String, worktreeName: String) throws -> String {
    let safe = sanitizeName(worktreeName)
    guard !safe.isEmpty else {
      throw Failure("Worktree name is required.")
    }
    let standardized = (repositoryRoot as NSString).standardizingPath
    let repoURL = URL(fileURLWithPath: standardized, isDirectory: true)
    let parent = repoURL.deletingLastPathComponent()
    let repoName = repoURL.lastPathComponent
    return parent.appendingPathComponent("\(repoName)-\(safe)", isDirectory: true).path
  }

  /// Runs `git worktree add -b <name> <path> [base]` and returns the new path.
  public static func add(
    repositoryPath: String,
    baseBranch: String,
    worktreeName: String
  ) throws -> String {
    let root = try repositoryRoot(at: repositoryPath)
    let branch = sanitizeName(worktreeName)
    guard !branch.isEmpty else {
      throw Failure("Worktree name is required.")
    }
    let destination = try path(repositoryRoot: root, worktreeName: branch)
    if FileManager.default.fileExists(atPath: destination) {
      throw Failure("Path already exists:\n\(destination)")
    }

    var arguments = ["-C", root, "worktree", "add", "-b", branch, destination]
    let base = normalizedBaseBranch(baseBranch)
    if let base {
      arguments.append(base)
    }
    _ = try runGit(arguments: arguments)
    return destination
  }

  /// Empty / placeholder base → current HEAD (omit start-point).
  public static func normalizedBaseBranch(_ raw: String) -> String? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return nil }
    let lowered = trimmed.lowercased()
    if lowered == "head" || lowered == "current head" || lowered == "currenthead" {
      return nil
    }
    return trimmed
  }

  /// Menu title for "use whatever HEAD is now".
  public static let currentHEADTitle = "Current HEAD"

  /// Branches for a base-branch picker: Current HEAD first, then local, then
  /// remotes (deduped). Best-effort — a non-repo path returns just Current HEAD.
  public static func listBaseBranches(repositoryPath: String) -> [String] {
    var items = [currentHEADTitle]
    let trimmed = repositoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return items }

    let output: String
    do {
      output = try runGit(arguments: [
        "-C", trimmed,
        "for-each-ref",
        "--format=%(refname:short)",
        "refs/heads",
        "refs/remotes",
      ])
    } catch {
      return items
    }

    var seen = Set<String>([currentHEADTitle.lowercased()])
    for line in output.split(whereSeparator: \.isNewline) {
      let name = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty else { continue }
      // Skip remote HEAD symbolic names like `origin/HEAD`.
      if name.hasSuffix("/HEAD") { continue }
      let key = name.lowercased()
      guard !seen.contains(key) else { continue }
      seen.insert(key)
      items.append(name)
    }
    return items
  }

  /// Branch/folder-safe form of the worktree name.
  public static func sanitizeName(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._/-"))
    let scalars = trimmed.unicodeScalars.map { scalar -> Character in
      if allowed.contains(scalar) { return Character(scalar) }
      return "-"
    }
    var result = String(scalars)
    while result.contains("--") {
      result = result.replacingOccurrences(of: "--", with: "-")
    }
    return result.trimmingCharacters(in: CharacterSet(charactersIn: "-/."))
  }

  // MARK: - Process

  private static func runGit(arguments: [String]) throws -> String {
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
      throw Failure("Could not run git: \(error.localizedDescription)")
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

    guard process.terminationStatus == 0 else {
      let detail = err.isEmpty ? (out.isEmpty ? "exit \(process.terminationStatus)" : out) : err
      throw Failure(detail)
    }
    return out
  }
}
