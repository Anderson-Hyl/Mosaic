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

    public static func message(from error: Error) -> String {
      (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  struct RegisteredWorktree: Equatable, Sendable {
    var path: String
    var branch: String?
    var isPrunable: Bool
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
    let root: String
    do {
      root = try runGit(arguments: ["-C", trimmed, "rev-parse", "--show-toplevel"])
    } catch let error as Failure {
      if error.message.localizedCaseInsensitiveContains("not a git repository") {
        throw Failure("That folder is not a git repository.")
      }
      throw error
    }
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

  /// Throws if this name cannot be cut as a new worktree — missing repo,
  /// colliding path, leftover registration, or a branch that already exists.
  /// The sheet calls this so Create can fail on the form instead of going silent.
  public static func preflight(repositoryPath: String, worktreeName: String) throws {
    let root = try repositoryRoot(at: repositoryPath)
    let branch = sanitizeName(worktreeName)
    guard !branch.isEmpty else {
      throw Failure("Worktree name is required.")
    }
    let destination = try path(repositoryRoot: root, worktreeName: branch)
    try diagnoseConflicts(repositoryRoot: root, branch: branch, destination: destination)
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
    try diagnoseConflicts(repositoryRoot: root, branch: branch, destination: destination)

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

  // MARK: - Conflicts

  static func diagnoseConflicts(
    repositoryRoot: String,
    branch: String,
    destination: String
  ) throws {
    var problems: [String] = []
    let dest = canonicalPath(destination)
    let registered = listWorktrees(repositoryRoot: repositoryRoot)
      .first { canonicalPath($0.path) == dest }

    if FileManager.default.fileExists(atPath: dest) {
      problems.append("Path already exists:\n\(dest)")
    } else if let registered {
      if registered.isPrunable {
        problems.append(
          """
          “\(dest)” is still registered as a worktree, but the folder is gone. \
          Run git worktree prune, or pick another name.
          """
        )
      } else {
        problems.append("A worktree is already using:\n\(dest)")
      }
    }

    if localBranchExists(branch, repositoryRoot: repositoryRoot) {
      problems.append(
        "A branch named “\(branch)” already exists. Pick a different worktree name."
      )
    }

    if !problems.isEmpty {
      throw Failure(problems.joined(separator: "\n\n"))
    }
  }

  static func localBranchExists(_ name: String, repositoryRoot: String) -> Bool {
    do {
      _ = try runGit(arguments: [
        "-C", repositoryRoot,
        "show-ref",
        "--verify",
        "--quiet",
        "refs/heads/\(name)",
      ])
      return true
    } catch {
      return false
    }
  }

  static func listWorktrees(repositoryRoot: String) -> [RegisteredWorktree] {
    let output: String
    do {
      output = try runGit(arguments: [
        "-C", repositoryRoot,
        "worktree",
        "list",
        "--porcelain",
      ])
    } catch {
      return []
    }
    return parseWorktreeList(output)
  }

  static func parseWorktreeList(_ output: String) -> [RegisteredWorktree] {
    var entries: [RegisteredWorktree] = []
    var path: String?
    var branch: String?
    var isPrunable = false

    func flush() {
      guard let path else { return }
      entries.append(
        RegisteredWorktree(
          path: canonicalPath(path),
          branch: branch,
          isPrunable: isPrunable
        )
      )
    }

    for raw in output.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let line = String(raw)
      if line.isEmpty {
        flush()
        path = nil
        branch = nil
        isPrunable = false
        continue
      }
      if line.hasPrefix("worktree ") {
        flush()
        path = String(line.dropFirst("worktree ".count))
        branch = nil
        isPrunable = false
      } else if line.hasPrefix("branch ") {
        var ref = String(line.dropFirst("branch ".count))
        if ref.hasPrefix("refs/heads/") {
          ref.removeFirst("refs/heads/".count)
        }
        branch = ref
      } else if line.hasPrefix("prunable") {
        isPrunable = true
      }
    }
    flush()
    return entries
  }

  /// Same folder even when the last component is gone — `/var` vs `/private/var`
  /// only collapse via `standardizingPath` while the path still exists.
  static func canonicalPath(_ path: String) -> String {
    let trimmed = (path as NSString).standardizingPath
    if FileManager.default.fileExists(atPath: trimmed) {
      return (trimmed as NSString).resolvingSymlinksInPath
    }
    let url = URL(fileURLWithPath: trimmed)
    let parent = url.deletingLastPathComponent().path
    if FileManager.default.fileExists(atPath: parent) {
      let resolvedParent = (parent as NSString).resolvingSymlinksInPath
      return URL(fileURLWithPath: resolvedParent, isDirectory: true)
        .appendingPathComponent(url.lastPathComponent)
        .path
    }
    if trimmed.hasPrefix("/private/") {
      return String(trimmed.dropFirst("/private".count))
    }
    return trimmed
  }

  /// Drop progress / `fatal:` so a leftover git line can sit on the sheet.
  static func displayGitError(_ raw: String) -> String {
    let cleaned = raw
      .split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty && !$0.hasPrefix("Preparing worktree") }
      .map { line -> String in
        if line.hasPrefix("fatal: ") { return String(line.dropFirst("fatal: ".count)) }
        if line.hasPrefix("error: ") { return String(line.dropFirst("error: ".count)) }
        return line
      }
    let text = cleaned.joined(separator: "\n")
    return text.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : text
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
    var environment = ProcessInfo.processInfo.environment
    environment["GIT_TERMINAL_PROMPT"] = "0"
    environment["GIT_PAGER"] = "cat"
    process.environment = environment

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
      throw Failure(displayGitError(detail))
    }
    return out
  }
}
