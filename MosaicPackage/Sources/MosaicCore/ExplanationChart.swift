import CryptoKit
import Foundation

public enum ExplanationTone: String, Equatable, Sendable {
  case changed
  case unchanged
  case inferred
}

public struct ExplanationPlaybackLine: Equatable, Sendable {
  public enum Role: Equatable, Sendable {
    case context
    case deletion
    case addition
  }

  public var role: Role
  public var text: String
  public var oldLine: Int?
  public var newLine: Int?
}

public struct ExplanationCitation: Equatable, Sendable {
  public var path: String
  public var startLine: Int
  public var endLine: Int
  public var excerpt: String
  public var sha256: String
  public var before: String?
  public var playback: [ExplanationPlaybackLine]?
  public var previousPath: String?
}

public struct ExplanationAside: Equatable, Sendable {
  public var text: String
  public var refs: [ExplanationCitation]
}

public struct ExplanationStep: Equatable, Sendable {
  public var text: String
  public var tone: ExplanationTone
  public var note: String?
  public var refs: [ExplanationCitation]
  public var aside: ExplanationAside?
}

public struct ExplanationView: Equatable, Sendable {
  public var title: String
  public var steps: [ExplanationStep]
}

public enum ExplanationChartError: Error, Equatable, LocalizedError, Sendable {
  case invalidJSON
  case emptyTitle
  case emptySummary
  case titleTooLong
  case summaryTooLong
  case viewCount
  case emptyViewTitle
  case viewTitleTooLong
  case emptySteps
  case stepCount
  case badTone
  case emptyStep
  case refCount
  case emptyAside
  case badPath(String)
  case missingFile(String)
  case badLines(path: String, start: Int, end: Int)
  case lineSpan(path: String, start: Int, end: Int)
  case unreadable(String)
  case cannotRead(String)
  case checksFailed([String])
  case emptyDiff
  case diffTooLarge
  case notARepository
  case diffFailed(String)
  case missingDirectory
  case chartTooLarge
  case pageUnavailable
  case placement(String)

  public var errorDescription: String? {
    switch self {
    case .invalidJSON:
      "The flowchart JSON could not be read."
    case .emptyTitle:
      "The flowchart needs a title."
    case .emptySummary:
      "The flowchart needs a summary."
    case .titleTooLong:
      "The title is longer than \(ExplanationChart.maxTitle) characters."
    case .summaryTooLong:
      "The summary is longer than \(ExplanationChart.maxSummary) characters."
    case .viewCount:
      "The flowchart needs one or two views."
    case .emptyViewTitle:
      "Each view needs a title."
    case .viewTitleTooLong:
      "A view title is longer than \(ExplanationChart.maxTitle) characters."
    case .emptySteps:
      "Each view needs at least one step."
    case .stepCount:
      "A view can have at most \(ExplanationChart.maxSteps) steps."
    case .badTone:
      "A step tone must be changed, unchanged, or inferred."
    case .emptyStep:
      "A step needs text."
    case .refCount:
      "A step can cite at most \(ExplanationChart.maxRefs) source ranges."
    case .emptyAside:
      "An aside needs text."
    case let .badPath(path):
      "The path is outside the working tree: \(path)."
    case let .missingFile(path):
      "No such file in the working tree: \(path)."
    case let .badLines(path, start, end):
      "Lines \(start)–\(end) are not in \(path)."
    case let .lineSpan(path, start, end):
      "\(path) cites lines \(start)–\(end); a citation can cover at most \(ExplanationChart.maxLineSpan) lines."
    case let .unreadable(path):
      "\(path) is not UTF-8 text."
    case let .cannotRead(path):
      "Cannot read \(path)."
    case let .checksFailed(messages):
      messages.joined(separator: "\n")
    case .emptyDiff:
      "The working tree matches HEAD, so there is nothing to freeze."
    case .diffTooLarge:
      "The diff is larger than 400 KB."
    case .notARepository:
      "The working directory is not a git repository."
    case let .diffFailed(message):
      message
    case .missingDirectory:
      "This task has no working directory."
    case .chartTooLarge:
      "The flowchart is larger than 256 KB."
    case .pageUnavailable:
      "The explanation page could not be opened."
    case let .placement(message):
      message
    }
  }
}

public struct ExplanationChart: Equatable, Sendable {
  public static let basis = "Inferred from the diff frozen at submit. Not a runtime trace."
  public static let maxTitle = 120
  public static let maxSummary = 6_000
  public static let maxViews = 2
  public static let maxSteps = 8
  public static let maxRefs = 4
  public static let maxLineSpan = 40
  public static let maxPatchBytes = 400_000
  public static let maxJSONBytes = 256 * 1024

  public var id: UUID
  public var title: String
  public var summary: String
  public var views: [ExplanationView]
  public var patch: String
  public var patchSHA256: String

  public var tileTitle: String {
    let flat = title
      .replacingOccurrences(of: "\n", with: " ")
      .replacingOccurrences(of: "\r", with: " ")
    let prefix = "Explain · "
    let budget = 80 - prefix.count
    let body = flat.count > budget ? String(flat.prefix(budget)) : flat
    return prefix + body
  }

  public var citationCount: Int {
    views.reduce(0) { count, view in
      count + view.steps.reduce(0) { stepCount, step in
        stepCount + step.refs.count + (step.aside?.refs.count ?? 0)
      }
    }
  }

  public static func freeze(
    submission: Data,
    patch: String,
    root: URL,
    repoPrefix: String? = nil,
    read: (URL) throws -> Data = { try Data(contentsOf: $0) }
  ) throws -> ExplanationChart {
    if patch.isEmpty { throw ExplanationChartError.emptyDiff }
    if patch.utf8.count > maxPatchBytes { throw ExplanationChartError.diffTooLarge }
    if submission.count > maxJSONBytes { throw ExplanationChartError.chartTooLarge }
    let decoded: ExplanationSubmission
    do {
      decoded = try JSONDecoder().decode(ExplanationSubmission.self, from: submission)
    } catch {
      throw ExplanationChartError.invalidJSON
    }
    let title = decoded.title.trimmingCharacters(in: .whitespacesAndNewlines)
    if title.isEmpty { throw ExplanationChartError.emptyTitle }
    if title.count > maxTitle { throw ExplanationChartError.titleTooLong }
    let summary = decoded.summary.trimmingCharacters(in: .whitespacesAndNewlines)
    if summary.isEmpty { throw ExplanationChartError.emptySummary }
    if summary.count > maxSummary { throw ExplanationChartError.summaryTooLong }
    if decoded.views.isEmpty || decoded.views.count > maxViews {
      throw ExplanationChartError.viewCount
    }

    let patchIndex = PatchIndex(patch: patch)
    var failures: [ExplanationChartError] = []
    var views: [ExplanationView] = []
    for view in decoded.views {
      let viewTitle = view.title.trimmingCharacters(in: .whitespacesAndNewlines)
      if viewTitle.isEmpty { throw ExplanationChartError.emptyViewTitle }
      if viewTitle.count > maxTitle { throw ExplanationChartError.viewTitleTooLong }
      if view.steps.isEmpty { throw ExplanationChartError.emptySteps }
      if view.steps.count > maxSteps { throw ExplanationChartError.stepCount }
      var steps: [ExplanationStep] = []
      for step in view.steps {
        let text = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { throw ExplanationChartError.emptyStep }
        guard let tone = ExplanationTone(rawValue: step.tone) else {
          throw ExplanationChartError.badTone
        }
        let requested = step.refs ?? []
        if requested.count > maxRefs { throw ExplanationChartError.refCount }
        let rawAside = step.aside
        let asideText = rawAside?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawAside != nil, asideText?.isEmpty != false { throw ExplanationChartError.emptyAside }
        let asideRequested = rawAside?.refs ?? []
        if asideRequested.count > maxRefs { throw ExplanationChartError.refCount }

        var citations: [ExplanationCitation] = []
        for ref in requested where failures.count < 8 {
          switch cite(ref: ref, index: patchIndex, root: root, repoPrefix: repoPrefix, read: read) {
          case let .success(citation):
            citations.append(citation)
          case let .failure(error):
            failures.append(error)
          }
        }
        var aside: ExplanationAside?
        if let asideText {
          var asideCitations: [ExplanationCitation] = []
          for ref in asideRequested where failures.count < 8 {
            switch cite(ref: ref, index: patchIndex, root: root, repoPrefix: repoPrefix, read: read) {
            case let .success(citation):
              asideCitations.append(citation)
            case let .failure(error):
              failures.append(error)
            }
          }
          aside = ExplanationAside(text: asideText, refs: asideCitations)
        }
        let note = step.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        steps.append(ExplanationStep(
          text: text,
          tone: tone,
          note: note?.isEmpty == false ? note : nil,
          refs: citations,
          aside: aside
        ))
      }
      views.append(ExplanationView(title: viewTitle, steps: steps))
    }
    switch failures.count {
    case 0:
      break
    case 1:
      throw failures[0]
    default:
      throw ExplanationChartError.checksFailed(failures.compactMap(\.errorDescription))
    }
    return ExplanationChart(
      id: UUID(),
      title: title,
      summary: summary,
      views: views,
      patch: patch,
      patchSHA256: sha256Hex(Data(patch.utf8))
    )
  }

  public func pageHTML() -> String {
    var chart = ""
    var ordinal = 0
    for view in views {
      chart += "<section class=\"view\"><h2>\(escape(view.title))</h2><div class=\"flow\">"
      for (index, step) in view.steps.enumerated() {
        if index > 0 { chart += "<div class=\"arrow\" aria-hidden=\"true\"></div>" }
        let stepID = "s\(ordinal)"
        chart += "<div class=\"row\">"
        chart += nodeButton(id: stepID, tone: step.tone, text: step.text, aside: false)
        chart += citationTemplate(
          id: stepID, heading: step.text, note: step.note, refs: step.refs, playsFirst: true
        )
        if let aside = step.aside {
          let asideID = "a\(ordinal)"
          chart += nodeButton(id: asideID, tone: .inferred, text: aside.text, aside: true)
          chart += citationTemplate(
            id: asideID, heading: aside.text, note: nil, refs: aside.refs, playsFirst: false
          )
        }
        chart += "</div>"
        ordinal += 1
      }
      chart += "</div></section>"
    }
    let ranges = citationCount == 1 ? "1 cited range" : "\(citationCount) cited ranges"
    return """
    <!DOCTYPE html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>\(escape(title))</title>
    <style>
    :root {
      color-scheme: light dark;
      --stage-bg: rgba(0, 0, 0, 0.035);
      --del-bg: rgba(217, 48, 37, 0.16);
      --del-bar: #d93025;
      --del-mark: #b3261e;
      --add-bg: rgba(24, 128, 56, 0.18);
      --add-bar: #188038;
      --add-mark: #137333;
      --changed-accent: #1a73e8;
      --changed-bg: rgba(26, 115, 232, 0.08);
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --stage-bg: rgba(255, 255, 255, 0.04);
        --del-bg: rgba(248, 81, 73, 0.28);
        --del-bar: #f85149;
        --del-mark: #ff7b72;
        --add-bg: rgba(46, 160, 67, 0.32);
        --add-bar: #3fb950;
        --add-mark: #56d364;
        --changed-accent: #58a6ff;
        --changed-bg: rgba(88, 166, 255, 0.12);
      }
    }
    body { margin: 0; background: #f6f6f4; background: Canvas; color: #1c1c1a; color: CanvasText;
      font: 15px/1.45 ui-sans-serif, -apple-system, BlinkMacSystemFont, sans-serif;
      display: grid; grid-template-rows: auto 1fr auto; min-height: 100vh; }
    header, footer { padding: 16px 22px; }
    header { border-bottom: 1px solid color-mix(in srgb, CanvasText 16%, transparent); }
    .basis { margin: 0 0 8px; font-size: 13px; letter-spacing: 0.01em; }
    h1 { margin: 0; font-size: 22px; font-weight: 600; }
    main { display: grid; grid-template-columns: minmax(260px, 0.9fr) minmax(300px, 1.1fr); min-height: 0; }
    .text, .chart { padding: 18px 22px 28px; min-width: 0; }
    .text { border-right: 1px solid color-mix(in srgb, CanvasText 12%, transparent); }
    .summary { margin: 0; white-space: pre-wrap; }
    details { margin-top: 18px; }
    summary { cursor: pointer; }
    pre { white-space: pre-wrap; overflow-wrap: anywhere; font: 14px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; }
    .views { display: grid; gap: 22px; }
    h2 { margin: 0 0 12px; font-size: 15px; font-weight: 600; }
    .flow { display: flex; flex-direction: column; }
    .arrow { width: 2px; height: 16px; margin: 0 0 0 22px; background: color-mix(in srgb, CanvasText 40%, transparent); }
    .row { display: flex; gap: 10px; align-items: stretch; }
    button.node { flex: 1 1 auto; margin: 0; padding: 10px 12px; text-align: left; color: inherit;
      background: transparent; border: 1px solid color-mix(in srgb, CanvasText 28%, transparent);
      border-radius: 10px; font: inherit; cursor: pointer; }
    button.node.changed { border-color: color-mix(in srgb, var(--changed-accent) 50%, transparent); background: var(--changed-bg); }
    button.node.changed .tone { color: var(--changed-accent); font-weight: 600; }
    button.node.unchanged { opacity: 0.72; }
    button.node.inferred, button.node.aside { border-style: dashed; }
    button.node.is-selected { border-color: var(--changed-accent); box-shadow: 0 0 0 1px var(--changed-accent); }
    .tone { display: block; margin-bottom: 4px; font-size: 12px; text-transform: uppercase; letter-spacing: 0.04em; }
    .label { display: block; white-space: pre-wrap; }
    #excerpt { margin-top: 18px; padding-top: 12px; border-top: 1px solid color-mix(in srgb, CanvasText 12%, transparent); }
    #excerpt .hint { margin: 0; opacity: 0.7; }
    .reason { margin: 0 0 12px; }
    .reason span { display: block; white-space: pre-wrap; opacity: 0; transform: translateY(8px);
      transition: opacity 420ms ease, transform 420ms ease; }
    .reason.is-on span { opacity: 1; transform: none; }
    button.replay { margin: 12px 0 0; padding: 8px 12px; color: inherit; background: transparent;
      border: 1px solid color-mix(in srgb, CanvasText 28%, transparent); border-radius: 10px;
      font: inherit; cursor: pointer; }
    .stage { margin-top: 12px; }
    .code-scroll { overflow-x: auto; padding: 4px 0; border-radius: 8px; background: var(--stage-bg); }
    .code { position: relative; height: calc(var(--rows) * 28px); min-width: 100%; transition: height 400ms ease; }
    .stage.is-after .code { height: calc(var(--after) * 28px); }
    .line { position: absolute; left: 0; min-width: 100%; height: 28px; top: calc(var(--b) * 28px);
      font: 14px/28px ui-monospace, SFMono-Regular, Menlo, monospace; white-space: pre;
      transition: top 400ms ease, opacity 400ms ease, transform 400ms ease; }
    .line.remove { background: var(--del-bg); box-shadow: inset 3px 0 0 var(--del-bar); }
    .line.remove .mark { color: var(--del-mark); font-weight: 600; }
    .line.add { top: calc(var(--a) * 28px); opacity: 0; transform: translateY(8px);
      background: var(--add-bg); box-shadow: inset 3px 0 0 var(--add-bar); pointer-events: none; }
    .line.add .mark { color: var(--add-mark); font-weight: 600; }
    .line.add .src { user-select: none; }
    .stage.is-after .line.keep { top: calc(var(--a) * 28px); }
    .stage.is-after .line.remove { opacity: 0; transform: translateX(-12px); pointer-events: none; }
    .stage.is-after .line.remove .src { user-select: none; }
    .stage.is-after .line.add { opacity: 1; transform: none; pointer-events: auto; }
    .stage.is-after .line.add .src { user-select: text; }
    .gutter, .mark { user-select: none; }
    .gutter { display: inline-block; min-width: 5.5em; }
    .gutter .n { display: inline-block; min-width: 2.4em; text-align: right; opacity: 0.55; }
    .mark { display: inline-block; width: 1.2em; }
    .src { user-select: text; }
    .where, .hash, .note { margin: 8px 0; }
    .status { margin: 12px 0 0; font-size: 13px; }
    .stage.is-resetting .code, .stage.is-resetting .line { transition: none !important; }
    .stage.is-reduced .code, .stage.is-reduced .line { transition: none; }
    .stage.is-reduced .code { height: auto; }
    .stage.is-reduced .line { position: relative; top: auto; opacity: 1; transform: none; pointer-events: auto; }
    .stage.is-reduced .line .src { user-select: text; }
    @media (prefers-reduced-motion: reduce) {
      .reason span, .line, .code { transition: none; }
      .code { height: auto; }
      .line { position: relative; top: auto; opacity: 1; transform: none; pointer-events: auto; }
      .line .src { user-select: text; }
      .line.add { opacity: 1; transform: none; pointer-events: auto; }
    }
    .hash { font: 12px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; overflow-wrap: anywhere; }
    footer { border-top: 1px solid color-mix(in srgb, CanvasText 12%, transparent); font: 12px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; overflow-wrap: anywhere; }
    @media (max-width: 800px) { main { grid-template-columns: 1fr; } .text { border-right: 0; border-bottom: 1px solid color-mix(in srgb, CanvasText 12%, transparent); } }
    </style>
    </head>
    <body>
    <header>
    <p class="basis">\(escape(Self.basis))</p>
    <h1>\(escape(title))</h1>
    </header>
    <main>
    <section class="text">
    <p class="summary">\(escape(summary))</p>
    <details><summary>Frozen diff</summary><pre>\(escape(patch))</pre></details>
    </section>
    <section class="chart"><div class="views">\(chart)</div>
    <p id="status" class="status" aria-live="polite">Select a step.</p>
    <div id="excerpt"><p class="hint">Select a step.</p></div>
    </section>
    </main>
    <footer>\(escape(ranges)) checked against the working tree. Frozen diff \(escape(patchSHA256)).</footer>
    <script>
    var playGeneration = 0;
    function stopStage(stage) {
      if (!stage) return;
      window.clearTimeout(stage.holdTimer);
      stage.classList.add("is-resetting");
      stage.classList.remove("is-after");
      stage.classList.remove("is-reduced");
      void stage.offsetWidth;
      stage.classList.remove("is-resetting");
    }
    function play(stage) {
      if (!stage || stage.getAttribute("data-plays") !== "yes") return;
      stopStage(stage);
      var token = ++playGeneration;
      stage.playToken = token;
      if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
        stage.classList.add("is-reduced");
        return;
      }
      void stage.offsetWidth;
      stage.holdTimer = window.setTimeout(function () {
        if (stage.playToken !== token) return;
        stage.classList.add("is-after");
      }, 1000);
    }
    document.querySelectorAll("button.node").forEach(function (button) {
      button.addEventListener("click", function () {
        document.querySelectorAll("button.node.is-selected").forEach(function (other) {
          other.classList.remove("is-selected");
          other.setAttribute("aria-pressed", "false");
        });
        button.classList.add("is-selected");
        button.setAttribute("aria-pressed", "true");
        var excerpt = document.getElementById("excerpt");
        stopStage(excerpt.querySelector(".stage"));
        excerpt.replaceChildren();
        var template = document.getElementById(button.getAttribute("data-template"));
        if (template && template.content) excerpt.append(template.content.cloneNode(true));
        var reason = excerpt.querySelector(".reason");
        if (reason) requestAnimationFrame(function () { reason.classList.add("is-on"); });
        var stage = excerpt.querySelector(".stage");
        play(stage);
        var replay = excerpt.querySelector(".replay");
        if (replay) replay.addEventListener("click", function () { play(excerpt.querySelector(".stage")); });
        var status = document.getElementById("status");
        if (status) {
          var label = button.querySelector(".label");
          var where = excerpt.querySelector(".where");
          var name = label ? label.textContent : "";
          var place = where ? where.textContent : "";
          status.textContent = place ? name + ". " + place : name;
        }
      });
    });
    </script>
    </body>
    </html>
    """
  }
}

public enum ExplanationDiff {
  public static func capture(workingDirectory: String) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = [
      "-C", workingDirectory,
      "-c", "diff.noprefix=false",
      "-c", "diff.mnemonicPrefix=false",
      "diff", "HEAD", "--no-ext-diff", "--no-color",
      "--src-prefix=a/", "--dst-prefix=b/",
    ]
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = FileHandle.nullDevice
    do {
      try process.run()
    } catch {
      throw ExplanationChartError.diffFailed("Could not run git.")
    }
    let output = PipeBuffer()
    let errors = PipeBuffer()
    let limit = ExplanationChart.maxPatchBytes
    let group = DispatchGroup()
    let outQueue = DispatchQueue(label: "mosaic.explanation.diff.out")
    let errQueue = DispatchQueue(label: "mosaic.explanation.diff.err")
    group.enter()
    outQueue.async {
      let handle = stdout.fileHandleForReading
      while true {
        let chunk = handle.readData(ofLength: 65_536)
        if chunk.isEmpty { break }
        if !output.overflowed {
          if output.data.count + chunk.count > limit {
            output.overflowed = true
            process.terminate()
          } else {
            output.data.append(chunk)
          }
        }
      }
      group.leave()
    }
    group.enter()
    errQueue.async {
      errors.data = stderr.fileHandleForReading.readDataToEndOfFile()
      group.leave()
    }
    group.wait()
    process.waitUntilExit()
    if output.overflowed {
      throw ExplanationChartError.diffTooLarge
    }
    let status = process.terminationStatus
    if status == 0 {
      if output.data.isEmpty { throw ExplanationChartError.emptyDiff }
      if output.data.count > limit { throw ExplanationChartError.diffTooLarge }
      guard let text = String(data: output.data, encoding: .utf8) else {
        throw ExplanationChartError.diffFailed("The diff is not UTF-8.")
      }
      return text
    }
    let errText = String(data: errors.data, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if errText.localizedCaseInsensitiveContains("not a git repository") {
      throw ExplanationChartError.notARepository
    }
    let clipped = errText.count > 500 ? String(errText.prefix(500)) : errText
    throw ExplanationChartError.diffFailed(clipped.isEmpty ? "git diff exited \(status)." : clipped)
  }

  public static func repositoryPrefix(workingDirectory: String) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", workingDirectory, "rev-parse", "--show-prefix"]
    let stdout = Pipe()
    process.standardOutput = stdout
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    do {
      try process.run()
    } catch {
      return nil
    }
    let data = stdout.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0, var text = String(data: data, encoding: .utf8) else {
      return nil
    }
    while text.last == "\n" || text.last == "\r" {
      text.removeLast()
    }
    return text
  }
}

private struct ExplanationSubmission: Decodable {
  var title: String
  var summary: String
  var views: [View]

  struct View: Decodable {
    var title: String
    var steps: [Step]
  }

  struct Step: Decodable {
    var text: String
    var tone: String
    var note: String?
    var refs: [Ref]?
    var aside: Aside?
  }

  struct Aside: Decodable {
    var text: String
    var refs: [Ref]?
  }

  struct Ref: Decodable {
    var path: String
    var startLine: Int
    var endLine: Int
  }
}

private final class PipeBuffer: @unchecked Sendable {
  var data = Data()
  var overflowed = false
}

private func sha256Hex(_ data: Data) -> String {
  "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func escape(_ text: String) -> String {
  text.replacingOccurrences(of: "&", with: "&amp;")
    .replacingOccurrences(of: "<", with: "&lt;")
    .replacingOccurrences(of: ">", with: "&gt;")
    .replacingOccurrences(of: "\"", with: "&quot;")
}

private func nodeButton(id: String, tone: ExplanationTone, text: String, aside: Bool) -> String {
  let asideClass = aside ? " aside" : ""
  return """
  <button type="button" class="node \(tone.rawValue)\(asideClass)" data-template="\(id)" aria-controls="excerpt" aria-pressed="false">\
  <span class="tone">\(tone.rawValue)</span><span class="label">\(escape(text))</span></button>
  """
}

private func citationTemplate(
  id: String, heading: String, note: String?, refs: [ExplanationCitation], playsFirst: Bool
) -> String {
  var body = "<div class=\"beat\"><p class=\"reason\"><span>\(escape(heading))</span></p>"
  if let note, !note.isEmpty {
    body += "<p class=\"note\">\(escape(note))</p>"
  }
  if refs.isEmpty {
    body += "<p class=\"where\">No source lines cited.</p></div>"
    return "<template id=\"\(id)\">\(body)</template>"
  }
  let first = refs[0]
  if playsFirst, let playback = first.playback {
    body += playingRef(first, playback: playback)
    body += "<button type=\"button\" class=\"replay\">再看一次</button>"
  } else {
    body += staticRef(first)
  }
  for ref in refs.dropFirst() {
    body += staticRef(ref)
  }
  body += "</div>"
  return "<template id=\"\(id)\">\(body)</template>"
}

private func lineLabel(_ ref: ExplanationCitation) -> String {
  let place = ref.previousPath.map { "\($0) → \(ref.path)" } ?? ref.path
  return ref.startLine == ref.endLine
    ? "\(place):\(ref.startLine)"
    : "\(place):\(ref.startLine)–\(ref.endLine)"
}

private func staticRef(_ ref: ExplanationCitation) -> String {
  "<p class=\"where\">\(escape(lineLabel(ref)))</p><pre>\(escape(ref.excerpt))</pre><p class=\"hash\">\(escape(ref.sha256))</p>"
}

private func playingRef(_ ref: ExplanationCitation, playback: [ExplanationPlaybackLine]) -> String {
  var beforeSlot = 0
  var afterSlot = 0
  var beforeCount = 0
  var afterCount = 0
  var lines = ""
  for line in playback {
    let oldText = line.oldLine.map(String.init) ?? ""
    let newText = line.newLine.map(String.init) ?? ""
    let gutter = "<span class=\"gutter\" aria-hidden=\"true\"><span class=\"n old\">\(oldText)</span><span class=\"n new\">\(newText)</span></span>"
    switch line.role {
    case .context:
      lines += "<div class=\"line keep\" style=\"--b:\(beforeSlot);--a:\(afterSlot)\">\(gutter)<span class=\"mark\" aria-hidden=\"true\"> </span><span class=\"src\">\(escape(line.text))</span></div>"
      beforeSlot += 1
      afterSlot += 1
      beforeCount += 1
      afterCount += 1
    case .deletion:
      lines += "<div class=\"line remove\" style=\"--b:\(beforeSlot)\">\(gutter)<span class=\"mark\" aria-hidden=\"true\">−</span><span class=\"src\">\(escape(line.text))</span></div>"
      beforeSlot += 1
      beforeCount += 1
    case .addition:
      lines += "<div class=\"line add\" style=\"--a:\(afterSlot)\">\(gutter)<span class=\"mark\" aria-hidden=\"true\">+</span><span class=\"src\">\(escape(line.text))</span></div>"
      afterSlot += 1
      afterCount += 1
    }
  }
  return """
  <div class="stage" data-plays="yes"><p class="where">\(escape(lineLabel(ref)))</p>\
  <div class="code-scroll"><div class="code" style="--rows:\(beforeCount);--after:\(afterCount)">\(lines)</div></div><p class="hash">\(escape(ref.sha256))</p></div>
  """
}

private func containedFile(relative: String, root: URL) throws -> URL {
  if relative.isEmpty || relative.count > 400 || relative.hasPrefix("/")
    || relative.contains("\0") || relative.contains("\n") || relative.contains("\r")
    || relative.contains("\\")
  {
    throw ExplanationChartError.badPath(relative)
  }
  let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
  if parts.isEmpty || parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) {
    throw ExplanationChartError.badPath(relative)
  }
  let rootURL = root.resolvingSymlinksInPath().standardizedFileURL
  var rootPath = rootURL.path
  if !rootPath.hasSuffix("/") { rootPath += "/" }
  var file = rootURL
  for part in parts {
    file.append(component: part)
  }
  file = file.resolvingSymlinksInPath().standardizedFileURL
  guard file.path.hasPrefix(rootPath) else { throw ExplanationChartError.badPath(relative) }
  return file
}

private func cite(
  ref: ExplanationSubmission.Ref,
  index: PatchIndex,
  root: URL,
  repoPrefix: String?,
  read: (URL) throws -> Data
) -> Result<ExplanationCitation, ExplanationChartError> {
  if ref.startLine < 1 || ref.endLine < ref.startLine || ref.startLine > 1_000_000 || ref.endLine > 1_000_000 {
    return .failure(.badLines(path: ref.path, start: ref.startLine, end: ref.endLine))
  }
  if ref.endLine - ref.startLine + 1 > ExplanationChart.maxLineSpan {
    return .failure(.lineSpan(path: ref.path, start: ref.startLine, end: ref.endLine))
  }
  let url: URL
  do {
    url = try containedFile(relative: ref.path, root: root)
  } catch let error as ExplanationChartError {
    return .failure(error)
  } catch {
    return .failure(.badPath(ref.path))
  }
  let data: Data
  do {
    data = try read(url)
  } catch let error as ExplanationChartError {
    return .failure(error)
  } catch let cocoa as CocoaError where cocoa.code == .fileReadNoSuchFile || cocoa.code == .fileNoSuchFile {
    return .failure(.missingFile(ref.path))
  } catch {
    let ns = error as NSError
    if ns.domain == NSPOSIXErrorDomain && ns.code == 2 {
      return .failure(.missingFile(ref.path))
    }
    return .failure(.cannotRead(ref.path))
  }
  guard String(data: data, encoding: .utf8) != nil else {
    return .failure(.unreadable(ref.path))
  }
  var ranges: [Range<Data.Index>] = []
  var lineStart = data.startIndex
  var cursor = data.startIndex
  while cursor < data.endIndex {
    if data[cursor] == 0x0A {
      let next = data.index(after: cursor)
      ranges.append(lineStart..<next)
      lineStart = next
      cursor = next
    } else {
      cursor = data.index(after: cursor)
    }
  }
  if lineStart < data.endIndex {
    ranges.append(lineStart..<data.endIndex)
  }
  guard ref.endLine <= ranges.count else {
    return .failure(.badLines(path: ref.path, start: ref.startLine, end: ref.endLine))
  }
  var excerpt = Data()
  for range in ranges[(ref.startLine - 1)...(ref.endLine - 1)] {
    excerpt.append(data[range])
  }
  guard let shown = String(data: excerpt, encoding: .utf8) else {
    return .failure(.unreadable(ref.path))
  }
  let projected = projectCitation(
    index: index, path: ref.path, repoPrefix: repoPrefix, start: ref.startLine, end: ref.endLine, excerpt: shown
  )
  return .success(ExplanationCitation(
    path: ref.path, startLine: ref.startLine, endLine: ref.endLine,
    excerpt: shown, sha256: sha256Hex(excerpt), before: projected.before,
    playback: projected.playback, previousPath: projected.previousPath
  ))
}

private struct PatchFile {
  var oldPath: String
  var newPath: String
  var hunks: [PatchHunk]?
  var binary: Bool
}

private struct PatchHunk {
  var oldStart: Int
  var oldCount: Int
  var newStart: Int
  var newCount: Int
  var lines: [PatchBody]
}

private struct PatchBody {
  enum Kind {
    case context
    case addition
    case deletion
  }

  var kind: Kind
  var text: String
  var noNewline: Bool
}

private struct PatchIndex {
  var files: [PatchFile]

  init(patch: String) {
    let records = patchRecords(patch)
    var files: [PatchFile] = []
    var index = 0
    while index < records.count {
      let line = records[index]
      guard line.hasPrefix("diff --git "), let paths = gitDiffPaths(line) else {
        index += 1
        continue
      }
      index += 1
      var binary = false
      var hunks: [PatchHunk] = []
      var malformed = false
      while index < records.count, !records[index].hasPrefix("diff --git ") {
        let record = records[index]
        if record.hasPrefix("Binary files ") || record.hasPrefix("GIT binary patch") {
          binary = true
          index += 1
          while index < records.count, !records[index].hasPrefix("diff --git ") { index += 1 }
          break
        }
        guard record.hasPrefix("@@") else {
          index += 1
          continue
        }
        guard let header = parseHunkHeader(record) else {
          malformed = true
          break
        }
        index += 1
        var body: [PatchBody] = []
        var oldLeft = header.oldCount
        var newLeft = header.newCount
        while oldLeft > 0 || newLeft > 0 {
          if index >= records.count || records[index].hasPrefix("diff --git ") {
            malformed = true
            break
          }
          let bodyLine = records[index]
          index += 1
          if bodyLine.hasPrefix("\\") {
            if let last = body.indices.last {
              body[last].noNewline = true
            }
            continue
          }
          if bodyLine.hasPrefix("+") {
            guard newLeft > 0 else {
              malformed = true
              break
            }
            newLeft -= 1
            body.append(PatchBody(kind: .addition, text: String(bodyLine.dropFirst()), noNewline: false))
          } else if bodyLine.hasPrefix("-") {
            guard oldLeft > 0 else {
              malformed = true
              break
            }
            oldLeft -= 1
            body.append(PatchBody(kind: .deletion, text: String(bodyLine.dropFirst()), noNewline: false))
          } else if bodyLine.hasPrefix(" ") {
            guard newLeft > 0, oldLeft > 0 else {
              malformed = true
              break
            }
            newLeft -= 1
            oldLeft -= 1
            body.append(PatchBody(kind: .context, text: String(bodyLine.dropFirst()), noNewline: false))
          } else {
            malformed = true
            break
          }
        }
        if malformed { break }
        if index < records.count, records[index].hasPrefix("\\") {
          if let last = body.indices.last {
            body[last].noNewline = true
          }
          index += 1
        }
        hunks.append(PatchHunk(
          oldStart: header.oldStart,
          oldCount: header.oldCount,
          newStart: header.newStart,
          newCount: header.newCount,
          lines: body
        ))
      }
      if malformed {
        while index < records.count, !records[index].hasPrefix("diff --git ") { index += 1 }
        files.append(PatchFile(oldPath: paths.old, newPath: paths.new, hunks: nil, binary: false))
      } else {
        files.append(PatchFile(
          oldPath: paths.old,
          newPath: paths.new,
          hunks: binary ? [] : hunks,
          binary: binary
        ))
      }
    }
    self.files = files
  }
}

private enum PatchMatch {
  case absent
  case ambiguous
  case file(PatchFile)
}

private func matchFile(_ files: [PatchFile], path: String, repoPrefix: String?) -> PatchMatch {
  if let repoPrefix {
    let normalized = repoPrefix.isEmpty
      ? path
      : (repoPrefix.hasSuffix("/") ? repoPrefix + path : repoPrefix + "/" + path)
    let exact = files.filter { $0.newPath == normalized }
    if exact.count == 1, let file = exact.first { return .file(file) }
    if exact.count > 1 { return .ambiguous }
    return .absent
  }
  let exact = files.filter { $0.newPath == path }
  if exact.count == 1, let file = exact.first { return .file(file) }
  if exact.count > 1 { return .ambiguous }
  let suffix = "/" + path
  let nested = files.filter { $0.newPath.hasSuffix(suffix) }
  if nested.count == 1, let file = nested.first { return .file(file) }
  if nested.count > 1 { return .ambiguous }
  return .absent
}

private struct NumberedLine {
  enum Kind {
    case context
    case addition
    case deletion
  }

  var kind: Kind
  var text: String
  var oldLine: Int?
  var newLine: Int?
  var noNewline: Bool
  var anchor: Int
}

private struct ExcerptParts {
  var texts: [String]
  var endings: [String]
  var separator: String
  var trailingNewline: Bool
}

private enum Projection {
  case unchanged
  case withheld
  case play(String, [ExplanationPlaybackLine])
}

private func projectCitation(
  index: PatchIndex, path: String, repoPrefix: String?, start: Int, end: Int, excerpt: String
) -> (before: String?, playback: [ExplanationPlaybackLine]?, previousPath: String?) {
  switch matchFile(index.files, path: path, repoPrefix: repoPrefix) {
  case .absent, .ambiguous:
    return (excerpt, nil, nil)
  case let .file(file):
    let previous = file.oldPath != file.newPath && file.oldPath != "/dev/null" ? file.oldPath : nil
    guard let hunks = file.hunks else { return (nil, nil, previous) }
    if file.binary || hunks.isEmpty { return (excerpt, nil, previous) }
    let hit = hunks.filter { hunkIntersects($0, start: start, end: end) }
    if hit.isEmpty { return (excerpt, nil, previous) }
    if hit.count != 1 { return (nil, nil, previous) }
    switch projectHunk(hit[0], hunks: hunks, start: start, end: end, excerpt: excerpt) {
    case .unchanged:
      return (excerpt, nil, previous)
    case .withheld:
      return (nil, nil, previous)
    case let .play(before, lines):
      return (before, lines, previous)
    }
  }
}

private func hunkIntersects(_ hunk: PatchHunk, start: Int, end: Int) -> Bool {
  if hunk.newCount > 0 {
    let last = hunk.newStart + hunk.newCount - 1
    if hunk.newStart <= end && start <= last { return true }
  }
  let hasDelete = hunk.lines.contains { $0.kind == .deletion }
  if hunk.newCount == 0 {
    return hasDelete && hunk.newStart + 1 >= start && hunk.newStart <= end
  }
  return hasDelete && hunk.newStart >= start && hunk.newStart <= end
}

private func projectHunk(
  _ hunk: PatchHunk, hunks: [PatchHunk], start: Int, end: Int, excerpt raw: String
) -> Projection {
  let excerpt = splitExcerpt(raw)
  guard excerpt.texts.count == end - start + 1, let rows = numbered(hunk) else { return .withheld }
  let decisions = blockDecisions(rows, start: start, end: end)
  if decisions.contains(.refuse) { return .withheld }
  if !decisions.contains(.include) { return .unchanged }

  var playback: [ExplanationPlaybackLine] = []
  var beforeTexts: [String] = []
  var lastNoNewline = false
  var lastIsDeletion = false
  var nextNew = start
  var decisionIndex = 0
  var rowIndex = 0

  func pushBefore(_ text: String, noNewline: Bool, deletion: Bool) {
    beforeTexts.append(text)
    lastNoNewline = noNewline
    lastIsDeletion = deletion
  }

  func pushUnchanged(_ newLine: Int) {
    let offset = newLine - start
    let text = excerpt.texts[offset]
    let old = unchangedOldLine(newLine: newLine, hunks: hunks)
    playback.append(ExplanationPlaybackLine(role: .context, text: text, oldLine: old, newLine: newLine))
    pushBefore(text, noNewline: excerpt.endings[offset].isEmpty, deletion: false)
  }

  while rowIndex < rows.count {
    let row = rows[rowIndex]
    if row.kind == .context {
      if let newLine = row.newLine, newLine >= start, newLine <= end {
        while nextNew < newLine {
          pushUnchanged(nextNew)
          nextNew += 1
        }
        let offset = newLine - start
        if excerpt.texts[offset] != row.text { return .withheld }
        playback.append(ExplanationPlaybackLine(
          role: .context, text: row.text, oldLine: row.oldLine, newLine: newLine
        ))
        pushBefore(row.text, noNewline: row.noNewline || excerpt.endings[offset].isEmpty, deletion: false)
        nextNew = newLine + 1
      }
      rowIndex += 1
      continue
    }
    let blockStart = rowIndex
    while rowIndex < rows.count, rows[rowIndex].kind != .context { rowIndex += 1 }
    let decision = decisions[decisionIndex]
    decisionIndex += 1
    guard decision == .include else { continue }
    let block = rows[blockStart..<rowIndex]
    if let anchor = block.first?.anchor {
      while nextNew < anchor && nextNew <= end {
        pushUnchanged(nextNew)
        nextNew += 1
      }
    }
    for item in block {
      switch item.kind {
      case .deletion:
        playback.append(ExplanationPlaybackLine(
          role: .deletion, text: item.text, oldLine: item.oldLine, newLine: nil
        ))
        pushBefore(item.text, noNewline: item.noNewline, deletion: true)
      case .addition:
        guard let newLine = item.newLine, newLine >= start, newLine <= end else { continue }
        while nextNew < newLine {
          pushUnchanged(nextNew)
          nextNew += 1
        }
        let offset = newLine - start
        if excerpt.texts[offset] != item.text { return .withheld }
        playback.append(ExplanationPlaybackLine(
          role: .addition, text: item.text, oldLine: nil, newLine: newLine
        ))
        nextNew = newLine + 1
      case .context:
        break
      }
    }
  }
  while nextNew <= end {
    pushUnchanged(nextNew)
    nextNew += 1
  }

  var rebuilt = ""
  var seen = 0
  for line in playback where line.role != .deletion {
    guard excerpt.endings.indices.contains(seen) else { return .withheld }
    rebuilt += line.text
    rebuilt += excerpt.endings[seen]
    seen += 1
  }
  if seen != excerpt.texts.count || rebuilt != raw { return .withheld }
  if beforeTexts.count > ExplanationChart.maxLineSpan { return .withheld }
  if !playback.contains(where: { $0.role != .context }) { return .unchanged }

  var before = beforeTexts.joined(separator: excerpt.separator)
  if !beforeTexts.isEmpty {
    if excerpt.trailingNewline && !lastNoNewline {
      before += excerpt.separator
    } else if !excerpt.trailingNewline && lastIsDeletion && !lastNoNewline {
      before += excerpt.separator
    }
  }
  return .play(before, playback)
}

private enum BlockDecision {
  case skip
  case include
  case refuse
}

private func blockDecisions(_ rows: [NumberedLine], start: Int, end: Int) -> [BlockDecision] {
  var decisions: [BlockDecision] = []
  var index = 0
  while index < rows.count {
    if rows[index].kind == .context {
      index += 1
      continue
    }
    let blockStart = index
    while index < rows.count, rows[index].kind != .context { index += 1 }
    decisions.append(decide(Array(rows[blockStart..<index]), start: start, end: end))
  }
  return decisions
}

private func decide(_ block: [NumberedLine], start: Int, end: Int) -> BlockDecision {
  let adds = block.filter { $0.kind == .addition }
  if adds.isEmpty {
    guard let anchor = block.first?.anchor else { return .skip }
    if anchor == start || anchor == end + 1 { return .refuse }
    if anchor > start && anchor <= end { return .include }
    return .skip
  }
  let inside = adds.filter { line in
    guard let newLine = line.newLine else { return false }
    return newLine >= start && newLine <= end
  }
  if inside.isEmpty { return .skip }
  if inside.count != adds.count { return .refuse }
  return .include
}

private func numbered(_ hunk: PatchHunk) -> [NumberedLine]? {
  var oldLine = hunk.oldStart
  var newLine = hunk.newCount == 0 ? hunk.newStart + 1 : hunk.newStart
  var rows: [NumberedLine] = []
  var oldSeen = 0
  var newSeen = 0
  for line in hunk.lines {
    switch line.kind {
    case .context:
      rows.append(NumberedLine(
        kind: .context, text: line.text, oldLine: oldLine, newLine: newLine,
        noNewline: line.noNewline, anchor: newLine
      ))
      oldLine += 1
      newLine += 1
      oldSeen += 1
      newSeen += 1
    case .deletion:
      rows.append(NumberedLine(
        kind: .deletion, text: line.text, oldLine: oldLine, newLine: nil,
        noNewline: line.noNewline, anchor: newLine
      ))
      oldLine += 1
      oldSeen += 1
    case .addition:
      rows.append(NumberedLine(
        kind: .addition, text: line.text, oldLine: nil, newLine: newLine,
        noNewline: line.noNewline, anchor: newLine
      ))
      newLine += 1
      newSeen += 1
    }
  }
  guard oldSeen == hunk.oldCount, newSeen == hunk.newCount else { return nil }
  return rows
}

private func unchangedOldLine(newLine: Int, hunks: [PatchHunk]) -> Int {
  var delta = 0
  for hunk in hunks {
    if hunk.newCount == 0 {
      if newLine <= hunk.newStart { return newLine + delta }
      delta += hunk.oldCount
      continue
    }
    if newLine < hunk.newStart { return newLine + delta }
    let newEnd = hunk.newStart + hunk.newCount - 1
    if newLine <= newEnd { return newLine + delta }
    delta += hunk.oldCount - hunk.newCount
  }
  return newLine + delta
}

private func patchRecords(_ patch: String) -> [String] {
  var records: [String] = []
  var current = ""
  for scalar in patch.unicodeScalars {
    if scalar == "\n" {
      if current.unicodeScalars.last == "\r" { current.unicodeScalars.removeLast() }
      records.append(current)
      current = ""
    } else {
      current.unicodeScalars.append(scalar)
    }
  }
  if !current.isEmpty {
    if current.unicodeScalars.last == "\r" { current.unicodeScalars.removeLast() }
    records.append(current)
  }
  return records
}

private func splitExcerpt(_ text: String) -> ExcerptParts {
  var texts: [String] = []
  var endings: [String] = []
  var current = ""
  let scalars = text.unicodeScalars
  var index = scalars.startIndex
  while index < scalars.endIndex {
    let scalar = scalars[index]
    let next = scalars.index(after: index)
    if scalar == "\r", next < scalars.endIndex, scalars[next] == "\n" {
      texts.append(current)
      endings.append("\r\n")
      current = ""
      index = scalars.index(after: next)
      continue
    }
    if scalar == "\n" {
      texts.append(current)
      endings.append("\n")
      current = ""
      index = next
      continue
    }
    current.unicodeScalars.append(scalar)
    index = next
  }
  if !current.isEmpty {
    texts.append(current)
    endings.append("")
  }
  return ExcerptParts(
    texts: texts,
    endings: endings,
    separator: endings.contains("\r\n") ? "\r\n" : "\n",
    trailingNewline: scalars.last == "\n"
  )
}

private func parseHunkHeader(_ line: String) -> (oldStart: Int, oldCount: Int, newStart: Int, newCount: Int)? {
  guard line.hasPrefix("@@ -") else { return nil }
  let rest = line.dropFirst(4)
  guard let plus = rest.firstIndex(of: "+") else { return nil }
  let oldPart = rest[..<plus].trimmingCharacters(in: .whitespaces)
  let afterPlus = rest[plus...].dropFirst()
  guard let marker = afterPlus.range(of: " @@") else { return nil }
  let newPart = afterPlus[..<marker.lowerBound]
  guard let old = span(oldPart), let new = span(newPart),
    new.start >= 0, new.count >= 0, old.count >= 0
  else { return nil }
  return (old.start, old.count, new.start, new.count)
}

private func span(_ text: some StringProtocol) -> (start: Int, count: Int)? {
  let parts = text.split(separator: ",", omittingEmptySubsequences: false)
  guard parts.count == 1 || parts.count == 2, let start = Int(parts[0]), start >= 0 else { return nil }
  if parts.count == 1 { return (start, 1) }
  guard let count = Int(parts[1]), count >= 0 else { return nil }
  return (start, count)
}

private func gitDiffPaths(_ header: String) -> (old: String, new: String)? {
  let prefix = "diff --git "
  guard header.hasPrefix(prefix) else { return nil }
  var rest = Substring(header.dropFirst(prefix.count))
  if rest.first == "\"" {
    guard let old = quotedGitPath(&rest) else { return nil }
    if rest.first == "\"" {
      guard let new = quotedGitPath(&rest), rest.isEmpty else { return nil }
      let strippedNew = stripGitPrefix(new)
      guard !strippedNew.isEmpty else { return nil }
      return (stripGitPrefix(old), strippedNew)
    }
    guard rest.hasPrefix("b/") else { return nil }
    let new = String(rest.dropFirst(2))
    guard !new.isEmpty else { return nil }
    return (stripGitPrefix(old), new)
  }
  guard rest.hasPrefix("a/") else { return nil }
  if rest.last == "\"" {
    var searchStart = rest.startIndex
    while let marker = rest[searchStart...].range(of: " \"") {
      var candidate = rest[rest.index(after: marker.lowerBound)...]
      if let new = quotedGitPath(&candidate), candidate.isEmpty {
        let old = String(rest[rest.index(rest.startIndex, offsetBy: 2)..<marker.lowerBound])
        let strippedNew = stripGitPrefix(new)
        guard !old.isEmpty, !strippedNew.isEmpty else { return nil }
        return (old, strippedNew)
      }
      searchStart = marker.upperBound
    }
    return nil
  }
  let count = rest.count
  if count >= 5, (count - 1).isMultiple(of: 2) {
    let half = (count - 1) / 2
    let mid = rest.index(rest.startIndex, offsetBy: half)
    if rest[mid] == " " {
      let left = rest[..<mid]
      let right = rest[rest.index(after: mid)...]
      if left.hasPrefix("a/"), right.hasPrefix("b/"), left.dropFirst(2) == right.dropFirst(2) {
        let same = String(left.dropFirst(2))
        if !same.isEmpty { return (same, same) }
      }
    }
  }
  guard let split = rest.range(of: " b/") else { return nil }
  let old = String(rest[rest.index(rest.startIndex, offsetBy: 2)..<split.lowerBound])
  let new = String(rest[split.upperBound...])
  guard !new.isEmpty else { return nil }
  return (old, new)
}

private func stripGitPrefix(_ path: String) -> String {
  if path.hasPrefix("a/") || path.hasPrefix("b/") { return String(path.dropFirst(2)) }
  return path
}

private func quotedGitPath(_ rest: inout Substring) -> String? {
  guard rest.first == "\"" else { return nil }
  rest = rest.dropFirst()
  var bytes: [UInt8] = []
  while let character = rest.first {
    rest = rest.dropFirst()
    if character == "\"" {
      if rest.first == " " { rest = rest.dropFirst() }
      return String(bytes: bytes, encoding: .utf8)
    }
    if character == "\\" {
      guard let next = rest.first else { return nil }
      rest = rest.dropFirst()
      switch next {
      case "\\": bytes.append(UInt8(ascii: "\\"))
      case "\"": bytes.append(UInt8(ascii: "\""))
      case "a": bytes.append(0x07)
      case "b": bytes.append(0x08)
      case "f": bytes.append(0x0C)
      case "n": bytes.append(UInt8(ascii: "\n"))
      case "r": bytes.append(UInt8(ascii: "\r"))
      case "t": bytes.append(UInt8(ascii: "\t"))
      case "v": bytes.append(0x0B)
      default:
        guard let value = next.asciiValue, (48...55).contains(value) else { return nil }
        var octal = String(next)
        for _ in 0..<2 {
          guard let digit = rest.first, let scalar = digit.asciiValue, (48...55).contains(scalar) else { break }
          octal.append(digit)
          rest = rest.dropFirst()
        }
        guard let byte = UInt8(octal, radix: 8) else { return nil }
        bytes.append(byte)
      }
      continue
    }
    guard let encoded = String(character).utf8.first, String(character).utf8.count == 1 else {
      bytes.append(contentsOf: Array(String(character).utf8))
      continue
    }
    bytes.append(encoded)
  }
  return nil
}
