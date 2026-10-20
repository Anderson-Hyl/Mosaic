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
    var patch: LoopPatch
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
    let projection = LoopStepProjection.reading(task) ?? LoopStepProjection.current(task)
    let attempt = task.attempts.indices.contains(task.selectedAttempt)
      ? task.attempts[task.selectedAttempt] : nil
    let status = makeStatus(task: task, role: role, projection: projection, attempt: attempt)
    let title = role == .doc ? (revision.title ?? revision.stepTitle) : (projection?.name ?? revision.stepTitle)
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
    if attempt != nil {
      meta.append("Attempt \(task.selectedAttempt + 1)")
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
    if role != .doc, projection?.isHistory == true {
      let history = "Viewing attempt \(task.selectedAttempt + 1). The current attempt is \(task.attempts.count). Feedback refers to the version you are reading."
      banner = [banner, history].compactMap { $0 }.joined(separator: " ")
    }

    let checks = (attempt?.checks ?? []).map { check in
      let passed = check.verdict == "Passed" && check.exitCode == 0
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
            DiffFile(path: file.path, patch: LoopPatch(file.patch))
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
      planMeta: role == .doc ? "\(LoopStepProjection.rows(task, display: display).count) steps" : (attempt?.snapshot.label.split(separator: " · ").first.map(String.init) ?? "No snapshot"),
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
      let judgment = projection?.visibleJudgment ?? "Awaiting review"
      let passed = judgment == LoopStepProjection.accepted || judgment == LoopStepProjection.checksPassed
      return Status(
        title: sentenceCase(judgment),
        detail: task.failure ?? "Waiting for you to review this step.",
        tone: passed ? "success" : "warning"
      )
    case .completed:
      return Status(title: task.phase.title, detail: task.phase.detail, tone: "success")
    case .stopping, .executionUnknown, .paused:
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
    let statusMeta = doc.meta.joined(separator: " · ")
    let footLeft = role == .doc ? doc.planMeta : (doc.snapshotLabel ?? "No snapshot")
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
    <main class="page role-\(role.rawValue) tone-\(pillClass)">
      <header class="head">
        <div>
          <p class="crumb">\(LoopHTMLText.escape(doc.eyebrow))</p>
          <h1>\(LoopHTMLText.escape(doc.title))</h1>
          \(statusMeta.isEmpty ? "" : "<p class=\"meta\">\(LoopHTMLText.escape(statusMeta))</p>")
        </div>
        <div class="head-right">
          <span class="pill \(pillClass)"><span class="dot"></span>\(LoopHTMLText.escape(doc.status.title))</span>
        </div>
      </header>
      <div class="workspace\(hasPlan ? "" : " no-plan")">
        \(hasPlan ? planRail(doc) : "")
        <article class="main">
          \(doc.banner.map { "<div class=notice>\(LoopHTMLText.escape($0))</div>" } ?? "")
          \(body)
          \(doc.issues.isEmpty ? "" : issues(doc.issues))
          <footer class="doc-foot">\(LoopHTMLText.escape(footLeft))\(doc.source.map { "<code class=path>" + LoopHTMLText.escape($0) + "</code>" } ?? "")</footer>
        </article>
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
    if let acceptance = doc.acceptance, !acceptance.isEmpty {
      out += "<section><h2>Acceptance</h2>\(LoopHTMLText.markdown(acceptance))</section>"
    }
    if let understanding = doc.understanding, !understanding.isEmpty {
      out += "<details class=understanding><summary>Understanding and rationale</summary><div>\(LoopHTMLText.markdown(understanding))</div></details>"
    }
    return out
  }

  private static func planRail(_ doc: LoopHTMLDocument) -> String {
    var out = """
    <aside class="plan" aria-label="Plan navigation">
      <div class="rail-head"><p class="label">Plan</p><span>\(LoopHTMLText.escape(doc.planMeta))</span></div>
      <ol class="steps">
    """
    for row in doc.plan {
      out += planRow(row)
    }
    out += "</ol>"
    if !doc.dependencies.isEmpty {
      out += "<details class=dependencies><summary>Dependencies</summary>"
      for edge in doc.dependencies {
        out += "<div class=dep-row>\(edge.from) → \(edge.to)<span>\(LoopHTMLText.escape(edge.source == "userCorrection" ? "corrected" : "plan"))</span></div>"
      }
      out += "</details>"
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
    var out = "<section class=change id=change><h2>Change</h2>"
    if let prompt = doc.codePrompt, !prompt.isEmpty {
      out += "<div class=intent>\(LoopHTMLText.markdown(prompt))</div>"
    }
    let files = doc.groups.flatMap(\.files)
    if files.isEmpty {
      out += "<p class=muted>This attempt has no diff to show.</p>"
    } else {
      let links = files.enumerated().map { index, file in
        "<a href=\"#file-\(index)\">\(LoopHTMLText.escape(file.path))</a>"
      }.joined()
      out += "<nav class=file-nav aria-label=\"Changed files\">\(links)</nav>"
    }
    var index = 0
    for group in doc.groups {
      out += "<div class=group><h3>\(LoopHTMLText.escape(group.title))</h3>"
      if !group.intent.isEmpty {
        out += "<div class=group-intent>\(LoopHTMLText.markdown(group.intent))</div>"
      }
      for file in group.files {
        out += """
        <div class=file id="file-\(index)">
          <div class=file-head><code>\(LoopHTMLText.escape(file.path))</code><span class=diff-stat><span class=add>+\(file.patch.additions)</span> <span class=del>−\(file.patch.deletions)</span></span><button type=button class=copy-patch data-patch="\(Data(file.patch.raw.utf8).base64EncodedString())" aria-label="Copy full patch for \(LoopHTMLText.escape(file.path))">Copy patch</button></div>
          <div class=diff-scroll tabindex=0 aria-label="Diff for \(LoopHTMLText.escape(file.path))"><div class=diff>
        """
        for line in file.patch.lines {
          out += "<div class=\"diff-row \(line.kind.htmlClass)\"><span class=ln aria-label=\"Old line\">\(line.oldNumber.map(String.init) ?? "")</span><span class=ln aria-label=\"New line\">\(line.newNumber.map(String.init) ?? "")</span><span class=sign>\(line.marker)</span><code class=source>\(LoopHTMLText.escape(line.source))</code></div>"
        }
        if file.patch.lines.isEmpty { out += "<p class=muted>Empty patch</p>" }
        out += "</div></div></div>"
        index += 1
      }
      out += "</div>"
    }
    out += "</section>"
    out += checksSection(doc.checks, heading: "Verification")
    return out
  }

  private static func verificationBody(_ doc: LoopHTMLDocument) -> String {
    var out = ""
    if let acceptance = doc.acceptance, !acceptance.isEmpty {
      out += "<section><h2>Acceptance</h2>\(LoopHTMLText.markdown(acceptance))</section>"
    }
    out += checksSection(doc.checks)
    if let code = doc.codePrompt, !code.isEmpty {
      out += "<section><h2>Attempt</h2>\(LoopHTMLText.markdown(code))</section>"
    }
    return out
  }

  private static func checksSection(_ checks: [LoopHTMLDocument.CheckRow], heading: String = "Verification") -> String {
    let passed = checks.filter(\.passed).count
    let summary = "\(passed) passed" + (checks.count == passed ? "" : " · \(checks.count - passed) not passed")
    guard !checks.isEmpty else {
      return "<section class=checks id=verification><h2>\(heading)</h2><p class=muted>No checks recorded for this attempt. This change has not been verified.</p></section>"
    }
    var out = "<section class=checks id=verification><div class=section-head><h2>\(heading)</h2><span class=section-meta>\(summary)</span></div><div class=check-list>"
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
    return """
    :root{color-scheme:light dark;--surface:\(hex(c.background));--surface2:\(hex(c.controlTrack));--border:\(hex(c.border));--border-soft:\(hex(c.subtleBorder));--text:\(hex(c.text));--secondary:\(hex(c.grayText));--muted:\(hex(c.tertiaryText));--accent:\(hex(c.accent));--success:\(hex(c.success));--warning:\(hex(c.warning));--danger:\(hex(c.danger));--add-wash:\(rgba(c.success, theme.alphaHover));--del-wash:\(rgba(c.danger, theme.alphaHover));--accent-wash:\(rgba(c.accent, theme.alphaSubtle));--hover:\(rgba(c.accent, theme.alphaHover));--mono:"SFMono-Regular","SF Mono",Menlo,monospace;--sans:-apple-system,BlinkMacSystemFont,"SF Pro Text","Helvetica Neue",sans-serif;--caption:\(theme.fontSizeCaption)px;--body:\(theme.fontSizeHeadline)px;--title:\(theme.fontSizeTitle)px;--goal:\(theme.fontSizeDisplay)px;--radius:\(theme.cornerRadiusSmall)px}
    *{box-sizing:border-box}html,body{margin:0;min-height:100%;background:var(--surface);color:var(--text);font:var(--body)/22px var(--sans);-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}
    .page{width:min(1080px,calc(100% - 48px));margin:0 auto;padding:24px 0 32px}
    .head{display:flex;align-items:flex-start;justify-content:space-between;gap:24px;padding:0 0 16px;border-bottom:1px solid var(--border-soft);background:var(--surface)}
    .crumb{margin:0 0 4px;color:var(--muted);font-size:var(--caption);line-height:17px}h1{margin:0;font:600 var(--title)/24px var(--sans)}
    .head-right{padding-top:2px;flex-shrink:0}.pill{display:inline-flex;align-items:center;gap:6px;color:var(--secondary);font-size:var(--caption);line-height:18px}
    .pill.ok{color:var(--success)}.pill.warn{color:var(--warning)}.pill.danger{color:var(--danger)}.pill.accent{color:var(--accent)}.dot{width:6px;height:6px;border-radius:50%;background:currentColor}
    .meta{margin:4px 0 0;color:var(--muted);font-size:var(--caption);line-height:17px}
    .workspace{display:grid;grid-template-columns:224px minmax(0,1fr);gap:32px;margin-top:24px;align-items:start}.workspace.no-plan{display:block}
    .main{min-width:0;width:100%;max-width:680px;margin:0 auto}.role-code .main{max-width:100%}
    .plan{position:sticky;top:16px;max-height:calc(100vh - 32px);overflow-y:auto;padding-right:16px;border-right:1px solid var(--border-soft)}
    .rail-head{display:flex;align-items:baseline;justify-content:space-between;gap:8px;margin-bottom:12px}.rail-head p{margin:0}.rail-head span,.label{color:var(--muted);font-size:var(--caption);line-height:17px}
    .steps{margin:0;padding:0;list-style:none}.step{position:relative;padding:8px 6px 8px 30px;margin-bottom:4px;border-radius:var(--radius);cursor:pointer}.step:hover{background:var(--hover)}.step:focus-visible{outline:2px solid var(--accent);outline-offset:1px}
    .node{position:absolute;left:4px;top:9px;color:var(--muted);font:var(--caption)/20px var(--mono)}.step.current,.step.reading{background:var(--accent-wash)}.step.current .node{color:var(--accent)}
    .step-name{font-weight:500;line-height:20px}.step.accepted .step-name{color:var(--secondary)}.step.removed .step-name{color:var(--muted);text-decoration:line-through}
    .step-note,.step-key,.step-state{margin-top:3px;color:var(--muted);font-size:var(--caption);line-height:17px}.step-state.success{color:var(--success)}.step-state.warning{color:var(--warning)}.step-state.danger{color:var(--danger)}.step-state.accent{color:var(--accent)}
    .reading-chip,.key-chip{display:inline-block;margin-left:5px;padding:0 4px;border:1px solid currentColor;border-radius:\(theme.cornerRadiusNested)px;color:var(--accent);font:var(--caption)/16px var(--sans)}.key-chip{color:var(--warning)}
    .dependencies{margin-top:16px;color:var(--muted);font-size:var(--caption)}.dep-row{display:flex;justify-content:space-between;gap:12px;padding:3px 0;font-family:var(--mono)}
    .goal-label{margin:0 0 8px;color:var(--muted);font-size:var(--caption);font-weight:500}.goal{margin:0 0 24px;font:500 var(--goal)/32px var(--sans);white-space:pre-wrap;overflow-wrap:anywhere}
    h2{margin:0 0 10px;font:600 var(--title)/24px var(--sans)}h3{margin:0 0 8px;font:600 var(--body)/22px var(--sans)}p{margin:0 0 12px}p:last-child{margin-bottom:0}section{margin:0 0 28px}.muted{color:var(--muted)}
    .notice{margin:0 0 20px;padding:10px 12px;border-left:2px solid var(--warning);background:var(--accent-wash);color:var(--secondary)}
    .understanding{margin:24px 0}.understanding summary{font-weight:500;color:var(--secondary);cursor:pointer}.understanding>div{padding-top:12px}details>summary:focus-visible{outline:2px solid var(--accent)}
    .path{display:block;margin-top:6px;overflow-wrap:anywhere;font:var(--caption)/18px var(--mono)}
    .section-head{display:flex;align-items:baseline;justify-content:space-between;gap:12px}.section-meta{color:var(--muted);font-size:var(--caption)}
    .checks{padding-top:20px;border-top:1px solid var(--border-soft);scroll-margin-top:16px}.check-row{display:grid;grid-template-columns:18px minmax(0,1fr) auto;gap:8px;align-items:baseline;padding:12px 0;border-bottom:1px solid var(--border-soft)}
    .check-mark,.check-state{color:var(--success)}.check-row.failed .check-mark,.check-row.failed .check-state{color:var(--warning)}.check-state{font-size:var(--caption);white-space:nowrap}.check-name{font-weight:500}.check-detail{margin-top:4px;color:var(--secondary);font:var(--body)/20px var(--mono);white-space:pre-wrap;overflow-wrap:anywhere}
    .issues p{padding:8px 12px;border-left:2px solid var(--warning);color:var(--secondary)}
    .file-nav{display:flex;flex-direction:column;gap:4px;margin:16px 0 24px;font:var(--body)/20px var(--mono)}.file-nav a{overflow-wrap:anywhere}.group{margin-top:24px}.group-intent,.intent{color:var(--secondary)}
    .file{margin:16px 0 24px;border:1px solid var(--border);border-radius:var(--radius);overflow:hidden;scroll-margin-top:16px}.file-head{display:flex;align-items:center;gap:12px;padding:10px 12px;background:var(--surface2);border-bottom:1px solid var(--border-soft)}.file-head>code{min-width:0;overflow-wrap:anywhere;font:var(--body)/20px var(--mono)}.diff-stat{margin-left:auto;white-space:nowrap;font:var(--caption)/18px var(--mono)}
    .add{color:var(--success)}.del{color:var(--danger)}.diff-scroll{overflow:auto;max-height:640px;background:var(--surface)}.diff{display:table;width:max-content;min-width:100%;padding:6px 0;font:var(--body)/20px var(--mono);tab-size:4;font-variant-ligatures:none}.diff-row{display:table-row;color:var(--text)}.diff-row.add{background:var(--add-wash)}.diff-row.del{background:var(--del-wash)}.diff-row.hunk{background:var(--accent-wash);color:var(--accent)}.diff-row.metadata{color:var(--muted)}
    .diff-row>span,.diff-row>code{display:table-cell;vertical-align:top}.ln{min-width:4ch;padding:0 8px;color:var(--muted);text-align:right;user-select:none}.sign{min-width:2ch;text-align:center;user-select:none}.diff-row.add .sign{color:var(--success)}.diff-row.del .sign{color:var(--danger)}.source{padding:0 16px 0 8px;white-space:pre;font:inherit;tab-size:4}
    .main ul,.main ol{margin:8px 0 12px;padding-left:24px}.main li{margin:4px 0}.main blockquote{margin:12px 0;padding:4px 12px;border-left:2px solid var(--accent);color:var(--secondary)}
    .table-scroll{overflow-x:auto;margin:12px 0;border-top:1px solid var(--border-soft);border-bottom:1px solid var(--border-soft)}.main table{border-collapse:collapse;min-width:100%}.main th,.main td{padding:8px 10px;border-bottom:1px solid var(--border-soft);text-align:left;white-space:nowrap}
    .main pre{overflow:auto;margin:12px 0;padding:12px;border:1px solid var(--border);border-radius:var(--radius);background:var(--surface2);font:var(--body)/20px var(--mono);white-space:pre;tab-size:4}.main :not(pre)>code{font-family:var(--mono)}
    .copy,.copy-patch{flex-shrink:0;padding:2px 7px;border:1px solid var(--border);border-radius:\(theme.cornerRadiusNested)px;background:var(--surface);color:var(--secondary);font:var(--caption)/18px var(--sans);cursor:pointer}.copy{display:block;margin:0 0 6px auto}.copy:hover,.copy-patch:hover{color:var(--text);border-color:var(--secondary)}
    .doc-foot{margin-top:32px;padding-top:12px;border-top:1px solid var(--border-soft);color:var(--muted);font-size:var(--caption);line-height:18px}a{color:var(--accent)}
    @media(max-width:800px){.workspace{grid-template-columns:180px minmax(0,1fr);gap:24px}.page{width:calc(100% - 32px)}}
    @media(max-width:640px){.head{display:block}.head-right{margin-top:8px}.workspace{display:block}.plan{position:static;max-height:240px;margin-bottom:24px;padding:0 0 12px;border-right:0;border-bottom:1px solid var(--border-soft)}.file-head{flex-wrap:wrap}.diff-stat{margin-left:0}}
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
        const href = link.getAttribute('href') || '';
        if (href.startsWith('#')) {
          const target = document.getElementById(href.slice(1));
          if (target) target.scrollIntoView({block:'start'});
        } else {
          send({type:'link', href});
        }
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
    document.querySelectorAll('.copy-patch').forEach((button) => {
      button.addEventListener('click', (event) => {
        event.preventDefault();
        event.stopPropagation();
        const bytes = Uint8Array.from(atob(button.dataset.patch), (c) => c.charCodeAt(0));
        send({type:'copy', text:new TextDecoder().decode(bytes)});
        button.textContent = 'Copied';
        setTimeout(() => { button.textContent = 'Copy patch'; }, 1200);
      });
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
        send({type:'copy', text: pre.textContent || ''});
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

private extension LoopPatchLine.Kind {
  var htmlClass: String {
    switch self {
    case .addition: "add"
    case .deletion: "del"
    case .hunk: "hunk"
    case .metadata: "metadata"
    case .context: "context"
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
