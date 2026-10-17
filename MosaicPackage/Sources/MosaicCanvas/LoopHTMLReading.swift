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
    <div class="status \(doc.status.tone)">
      <div class="status-title">\(LoopHTMLText.escape(doc.status.title))</div>
      <div class="status-detail">\(LoopHTMLText.escape(doc.status.detail))</div>
      <div class="status-meta">\(LoopHTMLText.escape(doc.meta.joined(separator: " · ")))</div>
    </div>
    <main class="loop">
      \(doc.banner.map { "<div class=notice>\(LoopHTMLText.escape($0))</div>" } ?? "")
      \(body)
      \(doc.issues.isEmpty ? "" : issues(doc.issues))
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
      <section class="goal-block">
        <p class="kicker">Goal</p>
        <p class="goal-text">\(LoopHTMLText.escape(goal))</p>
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
        <div class="section-head"><h2>Plan</h2><span class="section-meta">\(LoopHTMLText.escape(doc.planMeta))</span></div>
        <ol class="plan-list">
      """
      for row in doc.plan {
        out += planRow(row)
      }
      out += "</ol></section>"
    }
    if let source = doc.source, !source.isEmpty {
      out += """
      <section class="source">
        <div class="source-line"><span>Source</span><code>\(LoopHTMLText.escape(source))</code></div>
        <p class="source-note">Bound at creation.</p>
      </section>
      """
    }
    return out
  }

  private static func sentenceCase(_ value: String) -> String {
    guard let first = value.first else { return value }
    return first.uppercased() + value.dropFirst()
  }

  private static func planRow(_ row: LoopHTMLDocument.PlanRow) -> String {
    let number = row.number.map { "\($0)" } ?? "—"
    let stateClass = row.state.rawValue
    let statusClass: String
    switch row.state {
    case .accepted, .checksPassed: statusClass = "success"
    case .needsReview, .recheck, .blocked: statusClass = "warning"
    case .failed: statusClass = "danger"
    case .current: statusClass = row.status.lowercased().contains("checks passed") ? "success" : "accent"
    default: statusClass = "muted"
    }
    let note = row.note.map { "<div class=row-note>\(LoopHTMLText.escape($0))</div>" } ?? ""
    let reading = row.isReading ? "<span class=reading-chip>Reading</span>" : ""
    let readingClass = row.isReading ? " reading" : ""
    return """
    <li class="row \(stateClass)\(readingClass)" data-step-id="\(row.id.uuidString)" tabindex="0" role="button">
      <span class="row-number">\(number)</span>
      <div class="row-main"><div class="row-name">\(LoopHTMLText.escape(row.name))\(reading)</div>\(note)</div>
      <span class="row-state \(statusClass)">\(LoopHTMLText.escape(sentenceCase(row.status.isEmpty ? "Not started" : row.status)))</span>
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
    let background = hex(c.background)
    let text = hex(c.text)
    let secondary = hex(c.grayText)
    let muted = hex(c.tertiaryText)
    let border = hex(c.border)
    let raised = hex(c.controlSurface)
    let accent = hex(c.accent)
    let success = hex(c.success)
    let warning = hex(c.warning)
    let danger = hex(c.danger)
    let wash = rgba(c.accent, 0.09)
    return """
    :root{color-scheme:light dark;--bg:\(background);--text:\(text);--secondary:\(secondary);--muted:\(muted);--border:\(border);--raised:\(raised);--accent:\(accent);--success:\(success);--warning:\(warning);--danger:\(danger);--wash:\(wash)}
    *{box-sizing:border-box}html,body{margin:0;padding:0;background:transparent;color:var(--text);font:14px/23px -apple-system,BlinkMacSystemFont,"SF Pro Text","Helvetica Neue",sans-serif;-webkit-font-smoothing:antialiased}
    .status{padding:12px 26px 13px;background:var(--wash);border-bottom:1px solid var(--border)}
    .status.success .status-title,.status-title{font-size:13px;line-height:20px;font-weight:600;color:var(--success)}
    .status.warning .status-title{color:var(--warning)}.status.danger .status-title{color:var(--danger)}.status.accent .status-title{color:var(--accent)}.status.muted .status-title{color:var(--secondary)}
    .status-detail{margin-top:3px;color:var(--secondary);font-size:11px;line-height:17px}
    .status-meta{margin-top:2px;color:var(--muted);font-size:11px;line-height:17px}
    .loop{max-width:680px;margin:0 auto;padding:28px 24px 36px}
    .notice{margin:0 0 20px;padding:9px 12px;border:1px solid var(--border);border-radius:6px;color:var(--secondary);font-size:12px;line-height:18px}
    .goal-block{margin:0 0 28px}.kicker{margin:0 0 6px;color:var(--secondary);font-size:11px;font-weight:600}
    .goal-text{margin:0;color:var(--text);font-size:18px;line-height:28px;font-weight:500;letter-spacing:-.012em;white-space:pre-wrap;text-wrap:pretty}
    section{margin:0 0 26px}h2{margin:0 0 8px;color:var(--text);font-size:16px;line-height:24px;font-weight:600;letter-spacing:-.008em}
    p{margin:0 0 10px}p:last-child{margin-bottom:0}.muted{color:var(--muted)}
    .section-head{display:flex;align-items:baseline;justify-content:space-between;gap:16px;margin-bottom:8px}.section-head h2{margin:0}.section-meta{color:var(--muted);font-size:11px;white-space:nowrap}
    .plan-list{list-style:none;margin:0;padding:0;border-top:1px solid var(--border)}
    .row{display:grid;grid-template-columns:24px minmax(0,1fr) auto;gap:0 12px;align-items:start;padding:10px 0;border-bottom:1px solid var(--border);cursor:pointer}
    .row:hover{background:rgba(255,255,255,.025)}
    .row-number{padding-top:1px;color:var(--muted);font:11px/20px "SF Mono",Menlo,monospace;text-align:right}
    .row-name{color:var(--text);font-size:14px;line-height:22px;font-weight:500}
    .reading-chip{display:inline-block;margin-left:6px;padding:0 5px;border:1px solid var(--accent);border-radius:4px;color:var(--accent);font-size:11px;line-height:16px;vertical-align:1px;text-decoration:none}
    .row.reading .row-name{font-weight:600}
    .row-note{margin-top:2px;color:var(--muted);font-size:11px;line-height:17px}
    .row-state{padding-top:2px;color:var(--muted);font-size:11px;line-height:18px;white-space:nowrap}
    .row.accepted .row-name{color:var(--secondary);text-decoration:line-through;text-decoration-color:var(--muted);text-decoration-thickness:1px}.row.accepted .row-number,.row.accepted .row-state{color:var(--success)}
    .row.removed{opacity:.68}.row.removed .row-name{color:var(--muted);text-decoration:line-through;text-decoration-color:var(--border)}
    .row.current{margin:0 -10px;padding-left:10px;padding-right:10px;border-left:2px solid var(--accent);background:rgba(111,173,247,.05)}
    .row.current .row-number,.row-state.accent{color:var(--accent)}
    .row-state.success{color:var(--success)}.row-state.warning{color:var(--warning)}.row-state.danger{color:var(--danger)}
    .source{margin-top:28px;padding-top:14px;border-top:1px solid var(--border)}.source-line{display:flex;align-items:baseline;flex-wrap:wrap;gap:8px;color:var(--muted);font-size:11px}.source code{color:var(--secondary);background:var(--raised);border-radius:4px;padding:1px 5px}.source-note{margin:6px 0 0;color:var(--muted);font-size:11px}
    .group-intent{color:var(--secondary)}.file{margin:12px 0}.file>code{color:var(--secondary);font-size:11px}
    .diff{margin:7px 0 0;padding:10px 12px;border:1px solid var(--border);border-radius:6px;background:rgba(0,0,0,.16);font:12px/19px "SF Mono",Menlo,monospace;white-space:pre-wrap;overflow-wrap:anywhere}
    .diff .add{color:var(--success)}.diff .del{color:var(--danger)}.diff .hunk{color:var(--muted)}
    .check-list{margin-top:10px;border-top:1px solid var(--border)}
    .check-row{display:grid;grid-template-columns:20px minmax(0,1fr) auto;gap:0 8px;align-items:baseline;padding:9px 0;border-bottom:1px solid var(--border)}
    .check-mark{color:var(--success);font-size:12px}.check-row.failed .check-mark{color:var(--danger)}
    .check-name{color:var(--text);font-size:13px;line-height:18px}.check-detail{color:var(--muted);font-size:11px;line-height:17px}.check-state{color:var(--success);font-size:11px;white-space:nowrap}.check-row.failed .check-state{color:var(--danger)}
    .issues p{padding:8px 10px;border-left:2px solid var(--warning);color:var(--secondary)}
    .loop ul,.loop ol{margin:8px 0 12px;padding-left:22px}
    .loop li{margin:3px 0}
    .loop blockquote{margin:12px 0;padding:4px 12px;border-left:2px solid var(--accent);color:var(--secondary)}
    .loop table{border-collapse:collapse;width:100%;font-size:12px}
    .loop th,.loop td{padding:6px 8px;border-bottom:1px solid var(--border);text-align:left}
    .loop pre{padding:10px 12px;border:1px solid var(--border);border-radius:6px;background:rgba(0,0,0,.16);font:12px/19px "SF Mono",Menlo,monospace;white-space:pre-wrap;overflow-wrap:anywhere}
    a{color:var(--accent)}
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
