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
          isReading: display.readingStepID == row.id
        )
      }
    }

    var banner: String?
    if task.selectedRevision != task.activeRevision {
      banner = "Viewing plan v\(task.selectedRevision + 1). The adopted plan is v\(task.activeRevision + 1)."
    } else if task.abandoned {
      banner = "Plan abandoned. The code was not rolled back."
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
      acceptance: role == .doc ? revision.acceptance : nil,
      plan: plan,
      planMeta: "\(plan.count) steps",
      issues: role == .doc ? task.unresolvedIssues.map(\.text) : [],
      banner: banner,
      source: role == .doc ? task.directory : nil,
      codePrompt: role == .code ? attempt?.prompt : nil,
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
    let hasRail = role == .doc && !doc.plan.isEmpty
    let statusMeta = doc.meta.filter { !$0.hasPrefix("Plan v") }.joined(separator: " · ")
    let mainClass = hasRail ? "" : " single"
    let rail = hasRail ? railView(doc) : ""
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
    <div class="canvas">
      <article class="sheet">
        <header class="sheet-head">
          <div><p class="eyebrow">\(LoopHTMLText.escape(doc.eyebrow))</p><h1>\(LoopHTMLText.escape(doc.title))</h1></div>
          <span class="plan-pill">\(LoopHTMLText.escape(doc.badge))</span>
        </header>
        <div class="statusbar \(doc.status.tone)">
          <div class="statusline"><span class="dot"></span><strong>\(LoopHTMLText.escape(doc.status.title))</strong><span class="sep">·</span><span>\(LoopHTMLText.escape(doc.status.detail))</span></div>
          \(statusMeta.isEmpty ? "" : "<div class=\"statusmeta\">\(LoopHTMLText.escape(statusMeta))</div>")
        </div>
        <div class="sheet-main\(mainClass)">
          <main class="article">
            \(doc.banner.map { "<div class=notice>\(LoopHTMLText.escape($0))</div>" } ?? "")
            \(body)
            \(doc.issues.isEmpty ? "" : issues(doc.issues))
          </main>
          \(rail)
        </div>
      </article>
    </div>
    <script>\(script)</script>
    </body>
    </html>
    """
  }

  private static func docBody(_ doc: LoopHTMLDocument) -> String {
    var out = ""
    if let goal = doc.goal {
      out += """
      <section class="goal-block">
        <p class="label">Goal</p>
        <p class="lead">\(LoopHTMLText.escape(goal))</p>
      </section>
      """
    }
    if let understanding = doc.understanding, !understanding.isEmpty {
      out += "<section><h2>Understanding</h2>\(LoopHTMLText.markdown(understanding))</section>"
    }
    if let acceptance = doc.acceptance, !acceptance.isEmpty {
      out += "<section><h2>Acceptance</h2>\(LoopHTMLText.markdown(acceptance))</section>"
    }
    if !doc.plan.isEmpty {
      out += """
      <section class="plan">
        <div class="section-head"><h2>Plan</h2><span>\(LoopHTMLText.escape(doc.planMeta))</span></div>
        <div class="timeline">
      """
      for row in doc.plan {
        out += planRow(row)
      }
      out += "</div></section>"
    }
    return out
  }

  private static func railView(_ doc: LoopHTMLDocument) -> String {
    let accepted = doc.plan.filter { $0.state == .accepted }.count
    let current = doc.plan.filter { $0.state == .current }.count
    let removed = doc.plan.filter { $0.state == .removed }.count
    let open = doc.plan.filter { $0.state == .notStarted || $0.state == .checksPassed }.count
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
    var meta = "\(current) current · \(open) open"
    if accepted > 0 { meta = "\(accepted) accepted · " + meta }
    if removed > 0 { meta += " · \(removed) removed" }
    var out = """
    <aside class="rail">
      <div class="rail-block">
        <p class="label">Progress</p>
        <div class="segments">\(segmentHTML)</div>
        <div class="rail-meta">\(LoopHTMLText.escape(meta))</div>
      </div>
      <div class="rail-block">
        <p class="label">This step</p>
        <div class="rail-row"><span>Status</span><b>\(LoopHTMLText.escape(doc.status.title))</b></div>
        \(doc.attemptNumber.map { "<div class=rail-row><span>Attempt</span><b>\($0)</b></div>" } ?? "")
        \(doc.snapshotLabel.map { label in
          let short = label.split(separator: " · ").first.map(String.init) ?? label
          return "<div class=rail-row><span>Snapshot</span><b>\(LoopHTMLText.escape(short))</b></div>"
        } ?? "")
      </div>
    """
    if let source = doc.source, !source.isEmpty {
      out += """
      <div class="rail-block">
        <p class="label">Source</p>
        <code class="path">\(LoopHTMLText.escape(source))</code>
        <p class="rail-note">Bound at creation.</p>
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
    let note = row.note.map { "<div class=note>\(LoopHTMLText.escape($0))</div>" } ?? ""
    let reading = row.isReading ? "<span class=reading-chip>Reading</span>" : ""
    let readingClass = row.isReading ? " reading" : ""
    return """
    <div class="step-row \(stateClass)\(readingClass)" data-step-id="\(row.id.uuidString)" tabindex="0" role="button">
      <span class="node">\(number)</span>
      <div class="step-copy"><div class="name">\(LoopHTMLText.escape(row.name))\(reading)</div>\(note)</div>
      <span class="state \(statusClass)">\(LoopHTMLText.escape(sentenceCase(row.status.isEmpty ? "Not started" : row.status)))</span>
    </div>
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
    var out = "<section class=checks><h2>Checks</h2><div class=check-list>"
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
    let panel = hex(c.background)
    let raised = hex(c.controlSurface)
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
    :root{color-scheme:light dark;--canvas:\(canvas);--panel:\(panel);--raised:\(raised);--border:\(border);--border-soft:\(borderSoft);--text:\(text);--secondary:\(secondary);--muted:\(muted);--accent:\(accent);--success:\(success);--warning:\(warning);--danger:\(danger);--mono:"SFMono-Regular","SF Mono",Menlo,monospace;--sans:-apple-system,BlinkMacSystemFont,"SF Pro Text","Helvetica Neue",sans-serif}
    *{box-sizing:border-box}html,body{margin:0;min-height:100%;background:radial-gradient(900px 420px at 50% -10%,rgba(45,116,204,.09),transparent 60%),var(--canvas);color:var(--text);font:15px/25px var(--sans);-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}
    .canvas{min-height:100vh;padding:30px 28px 46px;position:relative}
    .canvas:after{content:"";position:fixed;left:0;right:0;bottom:0;height:26px;pointer-events:none;background:linear-gradient(to bottom,transparent,var(--canvas))}
    .sheet{width:min(1040px,100%);margin:0 auto;background:var(--panel);border:1px solid var(--border);border-radius:14px;box-shadow:0 24px 70px rgba(0,0,0,.34);overflow:hidden}
    .sheet-head{display:flex;align-items:flex-start;justify-content:space-between;gap:24px;padding:26px 32px 22px}
    .eyebrow{margin:0 0 7px;color:var(--muted);font-size:11px;line-height:16px;font-weight:500;letter-spacing:.02em}
    h1{margin:0;font-size:26px;line-height:32px;font-weight:650;letter-spacing:-.022em}
    .plan-pill{flex:0 0 auto;margin-top:2px;padding:3px 8px;border:1px solid var(--border);border-radius:5px;color:var(--secondary);font-size:11px;line-height:16px;white-space:nowrap}
    .statusbar{display:flex;align-items:center;gap:14px;padding:12px 32px;border-top:1px solid var(--border-soft);border-bottom:1px solid var(--border-soft);background:rgba(111,172,247,.035)}
    .statusline{display:flex;align-items:center;flex-wrap:wrap;gap:7px;min-width:0;color:var(--text);font-size:13px;line-height:19px}
    .dot{width:7px;height:7px;border-radius:50%;background:var(--success);box-shadow:0 0 0 3px rgba(114,201,154,.12);flex:0 0 auto}
    .statusline strong{color:var(--success);font-weight:600}
    .statusbar.warning strong{color:var(--warning)}.statusbar.danger strong{color:var(--danger)}.statusbar.accent strong{color:var(--accent)}.statusbar.muted strong{color:var(--secondary)}
    .statusbar.warning .dot{background:var(--warning)}.statusbar.danger .dot{background:var(--danger)}.statusbar.accent .dot{background:var(--accent)}.statusbar.muted .dot{background:var(--muted)}
    .statusline .sep{color:var(--muted)}
    .statusmeta{margin-left:auto;color:var(--muted);font-size:11px;line-height:17px;white-space:nowrap}
    .sheet-main{display:grid;grid-template-columns:680px 200px;gap:36px;padding:30px 32px 38px}
    .sheet-main.single{grid-template-columns:minmax(0,760px);justify-content:center}
    .article{min-width:0}
    section{margin:0 0 28px}section:last-child{margin-bottom:0}
    .label{margin:0 0 7px;color:var(--secondary);font-size:11px;line-height:17px;font-weight:500}
    .lead{margin:0;font-size:23px;line-height:34px;font-weight:500;letter-spacing:-.016em;text-wrap:pretty;white-space:pre-wrap}
    h2{margin:0 0 10px;font-size:17px;line-height:26px;font-weight:600;letter-spacing:-.008em}
    p{margin:0 0 10px;color:var(--text)}p:last-child{margin-bottom:0}
    .notice{margin:0 0 20px;padding:9px 12px;border:1px solid var(--border);border-radius:6px;color:var(--secondary);font-size:12px;line-height:18px}
    .section-head{display:flex;align-items:baseline;justify-content:space-between;gap:16px;margin-bottom:12px}.section-head h2{margin:0}.section-head span{color:var(--muted);font-size:11px}
    .timeline{position:relative;padding-left:28px}
    .timeline:before{content:"";position:absolute;left:7px;top:14px;bottom:14px;width:1px;background:var(--border)}
    .step-row{position:relative;display:grid;grid-template-columns:minmax(0,1fr) auto;gap:16px;align-items:start;padding:11px 0;border-bottom:1px solid var(--border-soft);cursor:pointer}
    .step-row:last-child{border-bottom:0}
    .node{position:absolute;left:-28px;top:13px;width:16px;height:16px;border-radius:50%;border:1px solid var(--border);background:var(--panel);color:var(--secondary);font:11px/14px var(--mono);text-align:center}
    .step-row.current .node{background:var(--accent);border-color:var(--accent);color:#08111a;box-shadow:0 0 0 4px rgba(111,172,247,.12)}
    .step-row.accepted .node{background:var(--success);border-color:var(--success);color:#08130d}
    .step-copy{min-width:0}
    .name{font-size:15px;line-height:22px;font-weight:500;color:var(--text)}
    .note{margin-top:3px;color:var(--muted);font-size:11px;line-height:17px}
    .state{padding-top:2px;color:var(--muted);font-size:11px;line-height:18px;white-space:nowrap}
    .state.success{color:var(--success)}.state.warning{color:var(--warning)}.state.danger{color:var(--danger)}.state.accent{color:var(--accent)}
    .step-row.accepted .name{color:var(--secondary);text-decoration:line-through;text-decoration-color:var(--muted);text-decoration-thickness:1px}
    .step-row.removed{opacity:.62}.step-row.removed .name{color:var(--muted);text-decoration:line-through;text-decoration-color:var(--border)}
    .reading-chip{display:inline-block;margin-left:6px;padding:0 5px;border:1px solid var(--accent);border-radius:4px;color:var(--accent);font-size:11px;line-height:16px;vertical-align:1px;text-decoration:none}
    .rail{min-width:0;border-left:1px solid var(--border-soft);padding-left:22px}
    .rail-block{padding:0 0 20px;margin:0 0 20px;border-bottom:1px solid var(--border-soft)}
    .rail-block:last-child{border-bottom:0;margin-bottom:0;padding-bottom:0}
    .rail-block .label{margin-bottom:9px}
    .segments{display:flex;gap:5px;margin:12px 0 8px}.segments span{height:5px;flex:1;border-radius:99px;background:var(--raised);border:1px solid var(--border)}
    .segments .done{background:var(--success);border-color:var(--success)}.segments .now{background:var(--accent);border-color:var(--accent)}.segments .removed{border-style:dashed}
    .rail-meta{color:var(--muted);font-size:11px;line-height:17px}
    .rail-row{display:flex;justify-content:space-between;gap:12px;padding:4px 0;color:var(--muted);font-size:11px;line-height:17px}.rail-row b{color:var(--secondary);font-weight:500;text-align:right}
    .path{display:block;margin:7px 0 6px;padding:3px 6px;border-radius:4px;background:var(--raised);color:var(--secondary);font:11px/17px var(--mono);overflow-wrap:anywhere}
    .rail-note{color:var(--muted);font-size:11px;line-height:17px}
    .source{display:none}
    .group-intent{color:var(--secondary)}.file{margin:12px 0}.file>code{color:var(--secondary);font-size:11px}
    .diff{margin:7px 0 0;padding:10px 12px;border:1px solid var(--border);border-radius:6px;background:rgba(0,0,0,.16);font:12px/19px var(--mono);white-space:pre-wrap;overflow-wrap:anywhere}
    .diff .add{color:var(--success)}.diff .del{color:var(--danger)}.diff .hunk{color:var(--muted)}
    .check-list{margin-top:10px;border-top:1px solid var(--border)}
    .check-row{display:grid;grid-template-columns:20px minmax(0,1fr) auto;gap:0 8px;align-items:baseline;padding:9px 0;border-bottom:1px solid var(--border)}
    .check-mark{color:var(--success);font-size:12px}.check-row.failed .check-mark{color:var(--danger)}
    .check-name{color:var(--text);font-size:13px;line-height:18px}.check-detail{color:var(--muted);font-size:11px;line-height:17px}.check-state{color:var(--success);font-size:11px;white-space:nowrap}.check-row.failed .check-state{color:var(--danger)}
    .issues p{padding:8px 10px;border-left:2px solid var(--warning);color:var(--secondary)}
    .loop ul,.loop ol,.article ul,.article ol{margin:8px 0 12px;padding-left:22px}
    .article li{margin:3px 0}
    .article blockquote{margin:12px 0;padding:4px 12px;border-left:2px solid var(--accent);color:var(--secondary)}
    .article table{border-collapse:collapse;width:100%;font-size:12px}
    .article th,.article td{padding:6px 8px;border-bottom:1px solid var(--border);text-align:left}
    .article pre{padding:10px 12px;border:1px solid var(--border);border-radius:6px;background:rgba(0,0,0,.16);font:12px/19px var(--mono);white-space:pre-wrap;overflow-wrap:anywhere}
    a{color:var(--accent)}
    @media(max-width:900px){.canvas{padding:16px}.sheet-main{grid-template-columns:1fr}.rail{display:none}.sheet-head{padding:22px 22px 18px}.statusbar{padding:11px 22px;flex-wrap:wrap}.statusmeta{margin-left:0}.sheet-main{padding:24px 22px 28px}.lead{font-size:20px;line-height:30px}h1{font-size:23px;line-height:30px}}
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
