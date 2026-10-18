import AppKit
import Markdown
import MosaicComponents
import MosaicCore
import WebKit

/// A fixed, read-only HTML surface for the maximized Task loop tiles.
///
/// The native tile keeps its title bar and action bar. Only the body moves to
/// HTML, and only while the tile is maximized: the normal tile still owns the
/// step spine, output ports and context menus. The HTML copy is a projection
/// of `LoopTask`; it never mutates execution state.
struct LoopHTMLDocument {
  enum State: String {
    case accepted
    case current
    case checksPassed
    case needsReview
    case recheck
    case blocked
    case failed
    case removed
    case notStarted
  }

  struct PlanRow: Equatable {
    var id: UUID
    var number: Int?
    var name: String
    var status: String
    var state: State
    var note: String?
    var isReading: Bool
    var isKey: Bool
    var keyReason: String?
  }

  struct DependencyEdge: Equatable {
    var from: Int
    var to: Int
    var source: String
  }

  struct CheckRow: Equatable {
    var name: String
    var detail: String
    var verdict: String
    var passed: Bool
  }

  struct DiffFile: Equatable {
    var path: String
    var lines: [DiffLine]
  }

  struct DiffLine: Equatable {
    enum Kind { case context, addition, deletion, header }
    var kind: Kind
    var text: String
  }

  struct DiffGroup: Equatable {
    var title: String
    var intent: String
    var files: [DiffFile]
  }

  struct Status: Equatable {
    var title: String
    var detail: String
    var tone: String
  }

  var status: Status
  var meta: [String]
  var title: String
  var eyebrow: String
  var badge: String
  var attemptNumber: Int?
  var snapshotLabel: String?
  var goal: String?
  var understanding: String?
  var acceptance: String?
  var plan: [PlanRow]
  var planMeta: String
  var dependencies: [DependencyEdge]
  var issues: [String]
  var banner: String?
  var source: String?
  var codePrompt: String?
  var groups: [DiffGroup]
  var checks: [CheckRow]

  static func make(
    task: LoopTask, role: LoopTileBinding.Role, display: LoopDisplay, includePlan: Bool = true
  ) -> LoopHTMLDocument? {
    guard let revision = task.revision else { return nil }
    let projection = LoopStepProjection.current(task) ?? LoopStepProjection.reading(task)
    let attempt = task.attempts.indices.contains(task.selectedAttempt)
      ? task.attempts[task.selectedAttempt] : task.attempts.last
    let status = makeStatus(task: task, role: role, projection: projection, attempt: attempt)
    let title = revision.title ?? revision.stepTitle
    let eyebrow: String
    let badge: String
    switch role {
    case .doc:
      eyebrow = "Task loop · Doc"
      badge = "Plan v\(task.selectedRevision + 1)"
    case .code:
      eyebrow = "Task loop · Code"
      badge = "Attempt \(task.selectedAttempt + 1)"
    case .verification:
      eyebrow = "Task loop · Verification"
      badge = "Attempt \(task.selectedAttempt + 1)"
    }
    var meta: [String] = []
    if let projection {
      meta.append("Step \(projection.index) of \(projection.count)")
    }
    if let attempt {
      meta.append("Attempt \(task.selectedAttempt + 1)")
      meta.append(attempt.snapshot.label)
    }
    meta.append("Plan v\(task.selectedRevision + 1)")

    var plan: [PlanRow] = []
    if role == .doc, includePlan {
      let rows = LoopStepProjection.rows(task, display: display)
      let edges = task.dependencyEdges(
        for: revision, planRevision: task.selectedRevision
      )
      let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
      var downstream: [UUID: Set<UUID>] = [:]
      for edge in edges {
        for dependency in edge.dependsOn {
          downstream[dependency, default: []].insert(edge.stepID)
        }
      }
      func gates(_ id: UUID) -> Int {
        var seen: Set<UUID> = []
        var pending = Array(downstream[id] ?? [])
        while let next = pending.popLast() {
          guard seen.insert(next).inserted else { continue }
          pending.append(contentsOf: downstream[next] ?? [])
        }
        return seen.count
      }
      plan = rows.map { row in
        let edge = edges.first { $0.stepID == row.id }
        var parts: [String] = []
        if let edge, !edge.dependsOn.isEmpty {
          let names = edge.dependsOn.compactMap { byID[$0]?.number }.map(String.init)
          if !names.isEmpty {
            parts.append("Depends on \(names.joined(separator: ", "))")
            if edge.source == .userCorrection { parts.append("corrected") }
          }
        } else if let edge, edge.source == .userCorrection {
          parts.append("Independent · corrected")
        }
        if revision.dependencyPolicy == .explicit {
          let count = gates(row.id)
          if count > 0 { parts.append("Gates \(count)") }
        }
        return PlanRow(
          id: row.id,
          number: row.number,
          name: row.name,
          status: row.status,
          state: state(for: row),
          note: parts.isEmpty ? nil : parts.joined(separator: " · "),
          isReading: display.readingStepID == row.id,
          isKey: task.effectiveKey(for: row.id),
          keyReason: task.effectiveKeyReason(for: row.id)
        )
      }
    }

    let numbers = Dictionary(uniqueKeysWithValues: plan.compactMap { row in
      row.number.map { (row.id, $0) }
    })
    let dependencies = plan.flatMap { row -> [DependencyEdge] in
      guard let to = row.number else { return [] }
      let source = task.effectiveDependencySource(row.id)
      guard source != .serialAssumption else { return [] }
      return task.effectiveDependsOn(row.id).compactMap { upstream in
        guard let from = numbers[upstream] else { return nil }
        return DependencyEdge(from: from, to: to, source: source?.rawValue ?? "plan")
      }
    }

    var banner: String?
    if task.selectedRevision != task.activeRevision {
      banner = "Viewing plan v\(task.selectedRevision + 1). The adopted plan is v\(task.activeRevision + 1)."
    } else if task.abandoned {
      banner = "Plan abandoned. The code was not rolled back."
    } else if !task.repairConflictStepIDs.isEmpty {
      let conflicts = task.repairConflictStepIDs.compactMap { id in
        LoopStepProjection.rows(task).first { $0.id == id }?.name
      }
      banner = "File overlap with \(conflicts.map { "“\($0)”" }.joined(separator: ", ")). Review both diffs before accepting; this is a warning, not a merge."
    }

    let checks = (attempt?.checks ?? []).map { check in
      let passed = check.verdict == "Passed"
      let detail = [check.command, check.evidence]
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
      return CheckRow(name: check.name, detail: detail, verdict: check.verdict, passed: passed)
    }

    var groups: [DiffGroup] = []
    if role == .code, let attempt {
      groups = attempt.groups.map { group in
        DiffGroup(
          title: group.title,
          intent: group.intent,
          files: group.files.map { file in
            DiffFile(path: file.path, lines: diffLines(file.patch))
          }
        )
      }
    }

    return LoopHTMLDocument(
      status: status,
      meta: meta,
      title: title,
      eyebrow: eyebrow,
      badge: badge,
      attemptNumber: attempt.map { _ in task.selectedAttempt + 1 },
      snapshotLabel: attempt?.snapshot.label,
      goal: role == .doc ? revision.goal : nil,
      understanding: role == .doc ? revision.understanding : nil,
      acceptance: role == .doc || role == .verification ? revision.acceptance : nil,
      plan: plan,
      planMeta: role == .doc ? "\(plan.count) steps" : (attempt?.snapshot.label.split(separator: " · ").first.map(String.init) ?? "No snapshot"),
      dependencies: dependencies,
      issues: role == .doc ? task.unresolvedIssues.map(\.text) : [],
      banner: banner,
      source: role == .doc ? task.directory : nil,
      codePrompt: role == .code || role == .verification ? attempt?.prompt : nil,
      groups: groups,
      checks: checks
    )
  }

  private static func makeStatus(
    task: LoopTask, role: LoopTileBinding.Role,
    projection: LoopStepProjection?, attempt: LoopAttempt?
  ) -> Status {
    if task.abandoned {
      return Status(title: "Plan abandoned", detail: "The code was not rolled back.", tone: "warning")
    }
    if let repair = task.repair {
      let name = LoopStepProjection.rows(task).first { $0.id == repair.stepID }?.name
      if repair.kind == .recheck {
        return Status(
          title: "Rechecking \(name ?? "this step")",
          detail: "No file edits are expected. The live step returns after the recheck.",
          tone: "warning"
        )
      }
      return Status(
        title: "Repairing \(name ?? "this step")",
        detail: "Accepted steps are not redone. The code is not reset.",
        tone: "warning"
      )
    }
    if let issue = task.unresolvedIssues.first {
      let step = LoopStepProjection.rows(task).first { $0.id == issue.stepID }?.name
      return Status(
        title: "Problem reported",
        detail: step.map { "\($0) needs review." } ?? "A step needs review.",
        tone: "warning"
      )
    }
    if let recheck = task.recheckStepIDs.first,
      let step = LoopStepProjection.rows(task).first(where: { $0.id == recheck })?.name {
      return Status(
        title: "Recheck pending",
        detail: "\(step) needs a fresh check.",
        tone: "warning"
      )
    }
    switch task.phase {
    case .planning:
      return Status(title: "Planning", detail: task.phase.detail, tone: "muted")
    case .planReady:
      return Status(title: "Plan ready", detail: "Start when ready.", tone: "accent")
    case .implementing:
      return Status(
        title: "Implementing",
        detail: projection.flatMap { $0.name.isEmpty ? nil : $0.name } ?? task.phase.detail,
        tone: "accent"
      )
    case .awaitingReview:
      return Status(
        title: sentenceCase(projection?.visibleJudgment ?? "Awaiting review"),
        detail: task.failure ?? "Waiting for you to review this step.",
        tone: projection?.judgment.contains("problem") == true ? "warning" : "success"
      )
    case .stopping, .executionUnknown, .paused, .completed:
      return Status(title: task.phase.title, detail: task.failure ?? task.phase.detail, tone: "warning")
    case .legacy:
      return Status(title: task.phase.title, detail: task.phase.detail, tone: "muted")
    }
  }

  private static func sentenceCase(_ value: String) -> String {
    guard let first = value.first else { return value }
    return first.uppercased() + value.dropFirst()
  }

  private static func state(for row: LoopStepRow) -> State {
    if !row.placed { return .removed }
    let status = row.status
    if status.contains("problem reported") { return .needsReview }
    if status.contains("dependency needs review") { return .blocked }
    if status.contains("recheck") { return .recheck }
    if status.hasPrefix("Accepted") || status.contains("Accepted ·") { return .accepted }
    if status.contains("Failed") { return .failed }
    if row.isPointer { return .current }
    if status.contains(LoopStepProjection.checksPassed) { return .checksPassed }
    return .notStarted
  }

  private static func diffLines(_ patch: String) -> [DiffLine] {
    patch.split(separator: "\n", omittingEmptySubsequences: false).map { raw in
      let line = String(raw)
      let kind: DiffLine.Kind
      if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("diff --git")
        || line.hasPrefix("index ") {
        kind = .header
      } else if line.hasPrefix("+") { kind = .addition }
      else if line.hasPrefix("-") { kind = .deletion }
      else if line.hasPrefix("@@") { kind = .header }
      else { kind = .context }
      return DiffLine(kind: kind, text: line)
    }
  }
}

private enum LoopHTMLText {
  static func escape(_ value: String) -> String {
    value
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
  }

  /// The source is escaped before parsing so a task cannot inject raw HTML.
  /// Markdown syntax still works; the generated tags are the only tags.
  static func markdown(_ value: String) -> String {
    let escaped = value.replacingOccurrences(of: "<", with: "&lt;")
    var html = HTMLFormatter.format(Document(parsing: escaped))
    html = html.replacingOccurrences(
      of: #"<img[^>]*>"#, with: "", options: .regularExpression)
    html = html.replacingOccurrences(
      of: "href=\"(?:javascript|data):[^\"]*\"", with: "href=\"#\"",
      options: .regularExpression)
    html = html.replacingOccurrences(of: "<table>", with: "<div class=\"table-scroll\"><table>")
    html = html.replacingOccurrences(of: "</table>", with: "</table></div>")
    return html
  }
}

@MainActor
enum LoopHTMLRenderer {
  static func render(_ doc: LoopHTMLDocument, role: LoopTileBinding.Role, theme: MosaicTheme) -> String {
    let body: String
    switch role {
    case .doc: body = docBody(doc)
    case .code: body = codeBody(doc)
    case .verification: body = verificationBody(doc)
    }
    let hasPlan = role == .doc && !doc.plan.isEmpty
    let statusMeta = doc.meta.filter { !$0.hasPrefix("Plan v") }.joined(separator: " · ")
    let footLeft = role == .doc ? "\(doc.badge) · \(doc.planMeta)" : doc.badge
    let footRight = role == .doc ? "Accepting stops at this step." : doc.planMeta
    let pillClass: String
    switch doc.status.tone {
    case "success": pillClass = "ok"
    case "warning": pillClass = "warn"
    case "danger": pillClass = "danger"
    case "accent": pillClass = "accent"
    default: pillClass = "muted"
    }
    return """
    <!doctype html>
    <html>
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
    <style>\(css(theme))</style>
    </head>
    <body>
    <main class="page tone-\(pillClass)">
      <header class="head">
        <div>
          <p class="crumb">\(LoopHTMLText.escape(doc.eyebrow))</p>
          <h1>\(LoopHTMLText.escape(doc.title))</h1>
          \(statusMeta.isEmpty ? "" : "<p class=\"meta\">\(LoopHTMLText.escape(statusMeta))</p>")
        </div>
        <div class="head-right">
          <span class="pill \(pillClass)"><span class="dot"></span>\(LoopHTMLText.escape(doc.status.title))</span>
          <span class="pill">\(LoopHTMLText.escape(doc.badge))</span>
        </div>
      </header>
      <div class="workspace\(hasPlan ? "" : " no-plan")">
        \(hasPlan ? planRail(doc) : "")
        <article class="main">
          \(doc.banner.map { "<div class=notice>\(LoopHTMLText.escape($0))</div>" } ?? "")
          \(body)
          \(doc.issues.isEmpty ? "" : issues(doc.issues))
          <footer class="doc-foot"><span>\(LoopHTMLText.escape(footLeft))</span><span>\(LoopHTMLText.escape(footRight))</span></footer>
        </article>
        \(contextView(doc, role: role))
      </div>
    </main>
    <script>\(script)</script>
    </body>
    </html>
    """
  }

  private static func docBody(_ doc: LoopHTMLDocument) -> String {
    var out = ""
    if let goal = doc.goal {
      out += """
      <p class="goal-label">Goal</p>
      <p class="goal">\(LoopHTMLText.escape(goal))</p>
      """
    }
    if let understanding = doc.understanding, !understanding.isEmpty {
      out += "<section><h2>Understanding</h2>\(LoopHTMLText.markdown(understanding))</section>"
    }
    if let acceptance = doc.acceptance, !acceptance.isEmpty {
      out += "<section><h2>Acceptance</h2>\(LoopHTMLText.markdown(acceptance))</section>"
    }
    if !doc.checks.isEmpty {
      out += checksSection(doc.checks)
    }
    return out
  }

  private static func planRail(_ doc: LoopHTMLDocument) -> String {
    let accepted = doc.plan.filter { $0.state == .accepted }.count
    let current = doc.plan.filter { $0.state == .current }.count
    let removed = doc.plan.filter { $0.state == .removed }.count
    let openCount = doc.plan.filter { $0.state == .notStarted || $0.state == .checksPassed }.count
    let segmentHTML = doc.plan.map { row -> String in
      let cls: String
      switch row.state {
      case .accepted: cls = "done"
      case .current: cls = "now"
      case .removed: cls = "removed"
      default: cls = ""
      }
      return "<span class=\"\(cls)\"></span>"
    }.joined()
    var meta = "\(current) current · \(openCount) open"
    if accepted > 0 { meta = "\(accepted) accepted · " + meta }
    if removed > 0 { meta += " · \(removed) removed" }
    var out = """
    <aside class="plan">
      <div class="rail-head"><p class="label">Plan</p><span>\(LoopHTMLText.escape(doc.planMeta))</span></div>
      <div class="progress">\(segmentHTML)</div>
      <p class="progress-meta">\(LoopHTMLText.escape(meta))</p>
      <ol class="steps">
    """
    for row in doc.plan {
      out += planRow(row)
    }
    out += "</ol><p class=rail-foot>Key marks a step to read first; it does not gate execution.</p></aside>"
    return out
  }

  private static func contextView(_ doc: LoopHTMLDocument, role: LoopTileBinding.Role) -> String {
    var out = """
    <aside class="context">
      <div class="context-block">
        <p class="label">This step</p>
        <div class="ctx-row"><span>Status</span><b>\(LoopHTMLText.escape(doc.status.title))</b></div>
        \(doc.attemptNumber.map { "<div class=ctx-row><span>Attempt</span><b>\($0)</b></div>" } ?? "")
        \(doc.snapshotLabel.map { label in
          let short = label.split(separator: " · ").first.map(String.init) ?? label
          return "<div class=ctx-row><span>Snapshot</span><b>\(LoopHTMLText.escape(short))</b></div>"
        } ?? "")
      </div>
    """
    let accepted = doc.plan.filter { $0.state == .accepted }.count
    let current = doc.plan.filter { $0.state == .current }.count
    let openCount = doc.plan.filter { $0.state == .notStarted || $0.state == .checksPassed }.count
    let segments = doc.plan.map { row -> String in
      switch row.state {
      case .accepted: "done"
      case .current: "now"
      case .removed: "removed"
      default: ""
      }
    }.map { "<span class=\"\($0)\"></span>" }.joined()
    if !doc.plan.isEmpty {
      out += """
      <div class="context-block">
        <p class="label">Progress</p>
        <div class="context-progress">\(segments)</div>
        <p class="note">\(accepted) accepted · \(current) current · \(openCount) open</p>
      </div>
      """
    }
    if role == .code {
      let files = doc.groups.reduce(0) { $0 + $1.files.count }
      out += """
      <div class="context-block">
        <p class="label">Change</p>
        <div class="ctx-row"><span>Files</span><b>\(files)</b></div>
        <div class="ctx-row"><span>Groups</span><b>\(doc.groups.count)</b></div>
      </div>
      """
    } else if role == .verification {
      let passed = doc.checks.filter(\.passed).count
      out += """
      <div class="context-block">
        <p class="label">Checks</p>
        <div class="ctx-row"><span>Passed</span><b>\(passed) / \(doc.checks.count)</b></div>
      </div>
      """
    }
    if !doc.dependencies.isEmpty {
      out += """
      <div class="context-block">
        <p class="label">Dependencies</p>
      """
      for edge in doc.dependencies {
        out += "<div class=dep-row><span>\(edge.from) → \(edge.to)</span><em>\(LoopHTMLText.escape(edge.source == "userCorrection" ? "corrected" : edge.source == "explicitPlan" ? "plan" : "serial"))</em></div>"
      }
      out += "</div>"
    }
    if let source = doc.source, !source.isEmpty {
      out += """
      <div class="context-block">
        <p class="label">Source</p>
        <code class="path">\(LoopHTMLText.escape(source))</code>
        <p class="note">Bound at creation.</p>
      </div>
      """
    }
    out += "</aside>"
    return out
  }

  private static func sentenceCase(_ value: String) -> String {
    guard let first = value.first else { return value }
    return first.uppercased() + value.dropFirst()
  }

  private static func planRow(_ row: LoopHTMLDocument.PlanRow) -> String {
    let number = row.number.map { "\($0)" } ?? "–"
    let stateClass = row.state.rawValue
    let statusClass: String
    switch row.state {
    case .accepted, .checksPassed: statusClass = "success"
    case .needsReview, .recheck, .blocked: statusClass = "warning"
    case .failed: statusClass = "danger"
    case .current:
      statusClass = row.status.lowercased().contains("checks passed") ? "success" : "accent"
    default: statusClass = "muted"
    }
    let note = row.note.map { "<div class=step-note>\(LoopHTMLText.escape($0))</div>" } ?? ""
    let reading = row.isReading ? "<span class=reading-chip>Reading</span>" : ""
    let key = row.isKey ? "<span class=key-chip>Key</span>" : ""
    let keyNote = row.isKey ? row.keyReason.map {
      "<div class=step-key>\(LoopHTMLText.escape($0))</div>"
    } ?? "" : ""
    let readingClass = row.isReading ? " reading" : ""
    let keyClass = row.isKey ? " key" : ""
    let accessibility = [
      number == "–" ? row.name : "\(number). \(row.name)",
      row.status.isEmpty ? nil : row.status,
      row.isKey ? "Key step" : nil,
      row.keyReason,
    ].compactMap { $0 }.joined(separator: ". ")
    return """
    <li class="step \(stateClass)\(readingClass)\(keyClass)" data-step-id="\(row.id.uuidString)" tabindex="0" role="button" aria-label="\(LoopHTMLText.escape(accessibility))">
      <span class="node">\(number)</span>
      <div class="step-name">\(LoopHTMLText.escape(row.name))\(key)\(reading)</div>
      \(note)
      \(keyNote)
      <div class="step-state \(statusClass)">\(LoopHTMLText.escape(sentenceCase(row.status.isEmpty ? "Not started" : row.status)))</div>
    </li>
    """
  }

  private static func codeBody(_ doc: LoopHTMLDocument) -> String {
    var out = ""
    if let prompt = doc.codePrompt, !prompt.isEmpty {
      out += "<section><h2>Intent</h2>\(LoopHTMLText.markdown(prompt))</section>"
    }
    if doc.groups.isEmpty {
      out += "<section><h2>Change</h2><p class=muted>This version has no diff to show.</p></section>"
    }
    for group in doc.groups {
      out += "<section class=group><div class=section-head><h2>\(LoopHTMLText.escape(group.title))</h2><span class=section-meta>\(group.files.count) file\(group.files.count == 1 ? "" : "s")</span></div>"
      if !group.intent.isEmpty {
        out += "<p class=group-intent>\(LoopHTMLText.markdown(group.intent))</p>"
      }
      for file in group.files {
        out += "<div class=file><code>\(LoopHTMLText.escape(file.path))</code><pre class=diff>"
        for line in file.lines {
          out += "<span class=\(line.kind.htmlClass)>\(LoopHTMLText.escape(line.text))</span>\n"
        }
        out += "</pre></div>"
      }
      out += "</section>"
    }
    if !doc.checks.isEmpty {
      out += checksSection(doc.checks)
    }
    return out
  }

  private static func verificationBody(_ doc: LoopHTMLDocument) -> String {
    var out = ""
    if let acceptance = doc.acceptance, !acceptance.isEmpty {
      out += "<section><h2>Acceptance</h2>\(LoopHTMLText.markdown(acceptance))</section>"
    }
    if doc.checks.isEmpty {
      out += "<section><h2>Checks</h2><p class=muted>No checks recorded yet.</p></section>"
    } else {
      out += checksSection(doc.checks)
    }
    if let code = doc.codePrompt, !code.isEmpty {
      out += "<section><h2>Attempt</h2>\(LoopHTMLText.markdown(code))</section>"
    }
    return out
  }

  private static func checksSection(_ checks: [LoopHTMLDocument.CheckRow]) -> String {
    let passed = checks.filter(\.passed).count
    let summary = "\(passed) passed" + (checks.count == passed ? "" : " · \(checks.count - passed) not passed")
    var out = "<section class=checks><div class=section-head><h2>Checks</h2><span class=section-meta>\(summary)</span></div><div class=check-list>"
    for check in checks {
      out += """
      <div class="check-row \(check.passed ? "passed" : "failed")">
        <span class="check-mark">\(check.passed ? "✓" : "✕")</span>
        <div><div class="check-name">\(LoopHTMLText.escape(check.name))</div><div class="check-detail">\(LoopHTMLText.escape(check.detail))</div></div>
        <span class="check-state">\(LoopHTMLText.escape(check.verdict))</span>
      </div>
      """
    }
    out += "</div></section>"
    return out
  }

  private static func issues(_ issues: [String]) -> String {
    var out = "<section class=issues><h2>Issues</h2>"
    for issue in issues {
      out += "<p>\(LoopHTMLText.escape(issue))</p>"
    }
    out += "</section>"
    return out
  }

  private static func css(_ theme: MosaicTheme) -> String {
    let c = theme.colors
    let canvas = hex(c.canvasBackground)
    let surface = hex(c.background)
    let surface2 = hex(c.controlSurface)
    let border = hex(c.border)
    let borderSoft = hex(c.subtleBorder)
    let text = hex(c.text)
    let secondary = hex(c.grayText)
    let muted = hex(c.tertiaryText)
    let accent = hex(c.accent)
    let success = hex(c.success)
    let warning = hex(c.warning)
    let danger = hex(c.danger)
    return """
    :root{color-scheme:light dark;--canvas:\(canvas);--surface:\(surface);--surface2:\(surface2);--border:\(border);--border-soft:\(borderSoft);--text:\(text);--secondary:\(secondary);--muted:\(muted);--accent:\(accent);--success:\(success);--warning:\(warning);--danger:\(danger);--mono:"SFMono-Regular","SF Mono",Menlo,monospace;--sans:-apple-system,BlinkMacSystemFont,"SF Pro Text","Helvetica Neue",sans-serif;--serif:ui-serif,"New York","Iowan Old Style",Georgia,serif;--panel:rgba(255,255,255,.026);--panel-border:rgba(255,255,255,.075);--panel-shadow:0 18px 50px rgba(0,0,0,.24);--accent-wash:rgba(111,172,247,.09)}
    *{box-sizing:border-box}html,body{margin:0;min-height:100%;background:radial-gradient(900px 460px at 50% -10%,rgba(45,116,204,.10),transparent 60%),linear-gradient(180deg,#0b111a 0%,#090d14 100%);color:var(--text);font:14px/23px var(--sans);-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}
    .page{width:min(1280px,calc(100% - 40px));margin:0 auto;min-height:100vh;display:flex;flex-direction:column;padding:22px 0 24px}
    .head{display:grid;grid-template-columns:1fr auto;gap:12px 24px;padding:0 2px 16px;border-bottom:0;position:sticky;top:0;z-index:20;background:linear-gradient(180deg,#0b111a 0%,#0b111a 82%,rgba(11,17,26,.94))}
    .crumb{margin:0 0 6px;color:var(--muted);font-size:11px;line-height:16px;letter-spacing:.035em}
    h1{margin:0;font:500 28px/35px var(--serif);letter-spacing:-.022em}
    .head-right{display:flex;align-items:flex-start;gap:8px;padding-top:18px}
    .pill{display:inline-flex;align-items:center;gap:6px;padding:3px 8px;border:1px solid var(--border);border-radius:6px;background:rgba(255,255,255,.025);color:var(--secondary);font-size:11px;line-height:17px;white-space:nowrap}
    .pill.ok{color:var(--success);border-color:rgba(114,201,154,.34)}.pill.warn{color:var(--warning);border-color:rgba(232,198,106,.3)}.pill.danger{color:var(--danger);border-color:rgba(240,122,118,.3)}.pill.accent{color:var(--accent);border-color:rgba(111,172,247,.34)}
    .pill .dot{width:6px;height:6px;border-radius:50%;background:var(--success)}.pill.warn .dot{background:var(--warning)}.pill.danger .dot{background:var(--danger)}.pill.accent .dot{background:var(--accent)}.pill.muted .dot{background:var(--muted)}
    .meta{margin:7px 0 0;color:var(--muted);font-size:11px;line-height:17px}
    .workspace{flex:1;min-height:calc(100vh - 150px);display:grid;grid-template-columns:258px minmax(0,1fr) 214px;gap:12px;margin-top:14px}
    .workspace.no-plan{grid-template-columns:minmax(0,1fr) 214px}
    .plan,.main,.context{background:linear-gradient(180deg,rgba(255,255,255,.032),rgba(255,255,255,.018));border:1px solid var(--panel-border);border-radius:14px;box-shadow:var(--panel-shadow);min-height:0}
    .plan{padding:18px 14px 18px 18px;border-right:1px solid var(--panel-border);display:flex;flex-direction:column}
    .rail-head{display:flex;align-items:baseline;justify-content:space-between;gap:12px;margin:0 0 14px}.rail-head .label{margin:0}.rail-head span{color:var(--muted);font-size:11px}
    .label{margin:0 0 8px;color:var(--secondary);font-size:11px;line-height:17px;font-weight:500}
    .progress{display:flex;gap:4px;margin:0 0 10px}.progress span{height:5px;flex:1;border-radius:99px;background:var(--surface2);border:1px solid var(--border)}.progress .done{background:var(--success);border-color:var(--success)}.progress .now{background:var(--accent);border-color:var(--accent)}.progress .removed{border-style:dashed}
    .progress-meta{color:var(--muted);font-size:11px;line-height:17px;margin:0 0 18px}
    .steps{position:relative;margin:0;padding:0;list-style:none}
    .steps:before{content:"";position:absolute;left:18px;top:18px;bottom:18px;width:1px;background:var(--border)}
    .step{position:relative;padding:9px 8px 9px 34px;margin:0 -8px 2px;border-radius:9px;cursor:pointer}
    .step:hover{background:rgba(255,255,255,.025)}
    .step:last-child{padding-bottom:9px}
    .node{position:absolute;left:9px;top:11px;width:17px;height:17px;border:1px solid var(--border);border-radius:50%;background:var(--surface);color:var(--secondary);font:11px/15px var(--mono);text-align:center}
    .step.current{background:var(--accent-wash);box-shadow:inset 2px 0 0 var(--accent),inset 0 0 0 1px rgba(111,172,247,.10)}
    .step.current .node{background:var(--accent);border-color:var(--accent);color:#08111a;box-shadow:0 0 0 4px rgba(111,172,247,.1)}
    .step.accepted .node{background:var(--success);border-color:var(--success);color:#08130d}
    .step-name{color:var(--text);font-size:13px;line-height:19px;font-weight:500}
    .step.current .step-name{font-weight:600}
    .step.accepted .step-name{color:var(--secondary);text-decoration:line-through;text-decoration-color:var(--muted);text-decoration-thickness:1px}
    .step.removed{opacity:.62}.step.removed .step-name{color:var(--muted);text-decoration:line-through;text-decoration-color:var(--border)}
    .step-note{margin-top:2px;color:var(--muted);font-size:11px;line-height:16px}
    .step-state{margin-top:4px;color:var(--muted);font-size:11px;line-height:16px}.step-state.success{color:var(--success)}.step-state.warning{color:var(--warning)}.step-state.danger{color:var(--danger)}.step-state.accent{color:var(--accent)}
    .reading-chip{display:inline-block;margin-left:5px;padding:0 4px;border:1px solid var(--accent);border-radius:4px;color:var(--accent);font:11px/15px var(--sans);text-decoration:none;vertical-align:1px}
    .key-chip{display:inline-block;margin-left:5px;padding:0 4px;border:1px solid var(--warning);border-radius:4px;color:var(--warning);font:11px/15px var(--sans);vertical-align:1px}
    .step.key .node{box-shadow:0 0 0 3px rgba(232,198,106,.12)}
    .step-key{margin-top:2px;color:var(--muted);font-size:11px;line-height:16px}
    .rail-foot{margin-top:auto;padding-top:14px;border-top:1px solid var(--border-soft);color:var(--muted);font-size:11px;line-height:16px}
    .main{padding:28px 36px 26px;border-right:1px solid var(--panel-border);min-width:0;display:flex;flex-direction:column;background:linear-gradient(180deg,rgba(45,116,204,.045),rgba(255,255,255,.018) 140px);box-shadow:inset 0 1px 0 rgba(255,255,255,.035),var(--panel-shadow)}
    .tone-ok .main{background:linear-gradient(180deg,rgba(111,201,154,.055),rgba(255,255,255,.018) 140px);box-shadow:inset 0 1px 0 rgba(111,201,154,.16),var(--panel-shadow)}
    .tone-warn .main{background:linear-gradient(180deg,rgba(232,198,106,.05),rgba(255,255,255,.018) 140px);box-shadow:inset 0 1px 0 rgba(232,198,106,.16),var(--panel-shadow)}
    .tone-danger .main{background:linear-gradient(180deg,rgba(240,122,118,.05),rgba(255,255,255,.018) 140px);box-shadow:inset 0 1px 0 rgba(240,122,118,.16),var(--panel-shadow)}
    .tone-accent .main{background:linear-gradient(180deg,rgba(111,172,247,.06),rgba(255,255,255,.018) 140px);box-shadow:inset 0 1px 0 rgba(111,172,247,.18),var(--panel-shadow)}
    .no-plan .main{border-right:1px solid var(--panel-border)}
    .goal-label{display:flex;align-items:center;gap:8px;margin:0 0 7px;color:var(--secondary);font-size:11px;line-height:17px;font-weight:500}.goal-label:before{content:"";width:18px;height:1px;background:var(--accent);opacity:.85}
    .goal{margin:0 0 28px;font:500 22px/32px var(--serif);letter-spacing:-.018em;text-wrap:pretty;white-space:pre-wrap}
    h2{margin:0 0 9px;font-size:16px;line-height:24px;font-weight:600;letter-spacing:-.006em}
    p{margin:0 0 10px;line-height:24px}p:last-child{margin-bottom:0}
    section{margin:0 0 24px}section:last-child{margin-bottom:0}
    .notice{margin:0 0 20px;padding:9px 12px;border:1px solid var(--border);border-radius:6px;color:var(--secondary);font-size:12px;line-height:18px}
    .context{padding:18px 16px}
    .context-block{margin:0 0 22px;padding:0 0 18px;border-bottom:1px solid var(--border-soft)}.context-block:last-child{border-bottom:0;margin-bottom:0;padding-bottom:0}
    .ctx-row{display:flex;justify-content:space-between;gap:12px;padding:4px 0;color:var(--muted);font-size:11px;line-height:17px}.ctx-row b{color:var(--secondary);font-weight:500;text-align:right}
    .dep-row{display:flex;justify-content:space-between;gap:10px;padding:3px 0;color:var(--secondary);font:11px/17px var(--mono)}.dep-row em{color:var(--muted);font-style:normal;font-family:var(--sans)}
    .context-progress{display:flex;gap:3px;margin:7px 0 6px}.context-progress span{height:4px;flex:1;border-radius:99px;background:var(--surface2);border:1px solid var(--border)}.context-progress .done{background:var(--success);border-color:var(--success)}.context-progress .now{background:var(--accent);border-color:var(--accent)}.context-progress .removed{border-style:dashed}
    .path{display:block;margin:6px 0 5px;padding:3px 6px;border-radius:4px;background:rgba(0,0,0,.18);color:var(--secondary);font:11px/17px var(--mono);overflow-wrap:anywhere}
    .note{color:var(--muted);font-size:11px;line-height:17px}
    .section-head{display:flex;align-items:baseline;justify-content:space-between;gap:12px}.section-head h2{margin-bottom:9px}.section-meta{color:var(--muted);font-size:11px;line-height:17px}
    .checks{margin-top:4px;padding-top:16px;border-top:1px solid var(--border-soft)}
    .checks h2{margin-bottom:6px}.check-list{margin-top:4px;border-top:1px solid var(--border-soft)}
    .check-row{display:grid;grid-template-columns:18px minmax(0,1fr) auto;gap:8px;align-items:baseline;padding:9px 0;border-bottom:1px solid var(--border-soft);font-size:13px;line-height:19px}.check-row:last-child{border-bottom:0}
    .check-mark{color:var(--success);font-size:12px}.check-row.failed .check-mark{color:var(--danger)}
    .check-name{color:var(--text);font-weight:500}.check-detail{color:var(--muted);font-size:11px;line-height:16px}.check-state{color:var(--success);font-size:11px;white-space:nowrap}.check-row.failed .check-state{color:var(--danger)}
    .issues p{padding:8px 10px;border-left:2px solid var(--warning);color:var(--secondary)}
    .group-intent{color:var(--secondary)}.file{margin:12px 0}.file>code{color:var(--secondary);font-size:11px}
    .diff{margin:7px 0 0;padding:10px 12px;border:1px solid var(--border);border-radius:6px;background:rgba(0,0,0,.16);font:12px/19px var(--mono);white-space:pre-wrap;overflow-wrap:anywhere}
    .diff .add{color:var(--success)}.diff .del{color:var(--danger)}.diff .hunk{color:var(--muted)}
    .main ul,.main ol{margin:8px 0 12px;padding-left:22px}.main li{margin:3px 0}
    .main blockquote{margin:12px 0;padding:4px 12px;border-left:2px solid var(--accent);color:var(--secondary)}
    .table-scroll{overflow-x:auto;margin:12px 0;border-top:1px solid var(--border-soft);border-bottom:1px solid var(--border-soft)}.main table{border-collapse:collapse;width:100%;min-width:420px;font-size:12px}.main th,.main td{padding:6px 8px;border-bottom:1px solid var(--border);text-align:left;white-space:nowrap}
    .main pre{padding:10px 12px;border:1px solid var(--border);border-radius:6px;background:rgba(0,0,0,.16);font:12px/19px var(--mono);white-space:pre-wrap;overflow-wrap:anywhere}
    .copy{display:block;width:max-content;margin:2px 0 6px auto;padding:2px 7px;border:1px solid var(--border);border-radius:4px;background:transparent;color:var(--muted);font:11px/16px var(--sans);cursor:pointer}.copy:hover{color:var(--text);border-color:var(--secondary)}
    .doc-foot{display:flex;justify-content:space-between;gap:12px;margin-top:auto;padding-top:14px;border-top:1px solid var(--border-soft);color:var(--muted);font-size:11px;line-height:17px}
    a{color:var(--accent)}
    @media(max-width:1000px){.page{width:calc(100% - 24px)}.workspace{grid-template-columns:230px minmax(0,1fr);min-height:calc(100vh - 140px)}.workspace.no-plan{grid-template-columns:1fr}.context{display:none}.plan{padding-right:14px}.main{padding:24px 26px}.head-right{padding-top:18px}}
    @media(max-width:760px){.page{width:calc(100% - 24px);padding-top:14px;padding-bottom:18px}.head{grid-template-columns:1fr;position:static;padding-bottom:14px}.head-right{padding-top:0}.workspace,.workspace.no-plan{grid-template-columns:1fr;min-height:0;margin-top:12px}.plan{display:none}.main{padding:22px 18px;border:1px solid var(--panel-border);border-radius:14px}h1{font-size:24px;line-height:31px}.goal{font-size:20px;line-height:29px}}
    """
  }

  private static func hex(_ color: NSColor) -> String {
    let c = color.usingColorSpace(.sRGB) ?? color
    return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
  }

  private static func rgba(_ color: NSColor, _ alpha: CGFloat) -> String {
    let c = color.usingColorSpace(.sRGB) ?? color
    return "rgba(\(Int(c.redComponent * 255)),\(Int(c.greenComponent * 255)),\(Int(c.blueComponent * 255)),\(alpha))"
  }

  private static let script = """
  (() => {
    const send = (body) => {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.loop) {
        window.webkit.messageHandlers.loop.postMessage(body);
      }
    };
    const rowAt = (target) => target && target.closest ? target.closest('[data-step-id]') : null;
    const setHeadHeight = () => {
      const head = document.querySelector('.head');
      if (head) document.documentElement.style.setProperty('--head-h', head.offsetHeight + 'px');
    };
    window.addEventListener('resize', setHeadHeight);
    setHeadHeight();
    document.addEventListener('click', (event) => {
      const link = event.target && event.target.closest ? event.target.closest('a') : null;
      if (link) {
        event.preventDefault();
        send({type:'link', href: link.getAttribute('href') || ''});
        return;
      }
      const row = rowAt(event.target);
      if (!row) return;
      event.preventDefault();
      send({type:'step', id: row.dataset.stepId});
    });
    document.addEventListener('keydown', (event) => {
      if (event.key !== 'Enter' && event.key !== ' ') return;
      const row = rowAt(event.target);
      if (!row) return;
      event.preventDefault();
      send({type:'step', id: row.dataset.stepId});
    });
    document.addEventListener('contextmenu', (event) => {
      const row = rowAt(event.target);
      if (!row) return;
      event.preventDefault();
      send({type:'menu', id: row.dataset.stepId, x: event.clientX, y: event.clientY});
    });
    document.querySelectorAll('pre').forEach((pre) => {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'copy';
      button.textContent = 'Copy';
      button.setAttribute('aria-label', 'Copy code');
      button.addEventListener('click', (event) => {
        event.preventDefault();
        event.stopPropagation();
        send({type:'copy', text: pre.innerText || pre.textContent || ''});
        button.textContent = 'Copied';
        setTimeout(() => { button.textContent = 'Copy'; }, 1200);
      });
      pre.parentNode.insertBefore(button, pre);
    });
    window.addEventListener('scroll', () => {
      send({type:'scroll', y: window.scrollY});
    }, {passive:true});
  })();
  """
}

private extension LoopHTMLDocument.DiffLine.Kind {
  var htmlClass: String {
    switch self {
    case .addition: "add"
    case .deletion: "del"
    case .header: "hunk"
    case .context: ""
    }
  }
}

@MainActor
final class LoopHTMLReadingView: NSView, WKScriptMessageHandler, WKNavigationDelegate {
  var onSelectStep: ((UUID) -> Void)?
  var onStepMenu: ((UUID, NSPoint) -> Void)?
  var onOpenLink: ((URL) -> Void)?
  var onEscape: (() -> Void)? {
    didSet { updateEscapeMonitor() }
  }

  private let webView: WKWebView
  private var escapeMonitor: Any?
  private var lastHTML: String?
  private var lastScrollY: Double = 0
  private var pendingScrollY: Double?

  override init(frame frameRect: NSRect) {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.defaultWebpagePreferences.allowsContentJavaScript = true
    webView = WKWebView(frame: .zero, configuration: configuration)
    super.init(frame: frameRect)
    wantsLayer = true
    webView.translatesAutoresizingMaskIntoConstraints = false
    webView.navigationDelegate = self
    webView.allowsBackForwardNavigationGestures = false
    webView.setAccessibilityLabel("Task loop reading")
    webView.allowsMagnification = false
    webView.underPageBackgroundColor = .clear
    webView.setValue(false, forKey: "drawsBackground")
    webView.configuration.userContentController.add(self, name: "loop")
    addSubview(webView)
    NSLayoutConstraint.activate([
      webView.leadingAnchor.constraint(equalTo: leadingAnchor),
      webView.trailingAnchor.constraint(equalTo: trailingAnchor),
      webView.topAnchor.constraint(equalTo: topAnchor),
      webView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window == nil { onEscape = nil }
  }

  deinit {
    webView.configuration.userContentController.removeScriptMessageHandler(forName: "loop")
    webView.navigationDelegate = nil
    webView.stopLoading()
  }

  private func updateEscapeMonitor() {
    guard onEscape != nil else {
      if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
      escapeMonitor = nil
      return
    }
    guard escapeMonitor == nil else { return }
    escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, event.keyCode == 53,
        let responder = NSApp.keyWindow?.firstResponder as? NSView,
        responder === self.webView || responder.isDescendant(of: self.webView)
      else { return event }
      self.onEscape?()
      return nil
    }
  }

  func render(html: String) {
    guard html != lastHTML else { return }
    lastHTML = html
    pendingScrollY = lastScrollY
    webView.loadHTMLString(html, baseURL: nil)
  }

  func clear() {
    lastHTML = nil
    webView.stopLoading()
    webView.loadHTMLString("", baseURL: nil)
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
    if type == "scroll", let y = body["y"] as? Double {
      lastScrollY = y
      return
    }
    if type == "copy", let text = body["text"] as? String {
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      pasteboard.setString(text, forType: .string)
      return
    }
    if type == "link" {
      guard let href = body["href"] as? String,
        let url = URL(string: href),
        let scheme = url.scheme?.lowercased(),
        scheme == "http" || scheme == "https"
      else { return }
      onOpenLink?(url)
      return
    }
    guard let raw = body["id"] as? String, let id = UUID(uuidString: raw) else { return }
    if type == "step" {
      onSelectStep?(id)
    } else if type == "menu" {
      let x = body["x"] as? Double ?? 0
      let y = body["y"] as? Double ?? 0
      onStepMenu?(id, NSPoint(x: x, y: y))
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    if let y = pendingScrollY {
      pendingScrollY = nil
      webView.evaluateJavaScript("window.scrollTo(0, \(y));")
    }
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    let url = navigationAction.request.url
    if url == nil || url?.scheme == "about" || url?.isFileURL == true {
      decisionHandler(.allow)
    } else {
      decisionHandler(.cancel)
    }
  }
}
