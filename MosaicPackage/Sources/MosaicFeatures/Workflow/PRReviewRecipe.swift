import Foundation
import MosaicCore

/// Inputs for a `prReview` workstation run after metadata is resolved.
public struct PRReviewParams: Equatable, Sendable {
  public var prNumber: String
  public var prTitle: String
  public var prURL: String?
  public var prBody: String
  public var directoryPath: String
  public var includeWeb: Bool
  public var agent: AgentTool?

  public init(
    prNumber: String,
    prTitle: String,
    prURL: String? = nil,
    prBody: String = "",
    directoryPath: String,
    includeWeb: Bool = true,
    agent: AgentTool? = nil
  ) {
    self.prNumber = prNumber
    self.prTitle = prTitle
    self.prURL = prURL
    self.prBody = prBody
    self.directoryPath = directoryPath
    self.includeWeb = includeWeb
    self.agent = agent
  }
}

/// What the new-PR-review sheet collects before metadata resolution.
public struct PRReviewDraft: Equatable, Sendable {
  public var pr: String
  public var directoryPath: String
  public var includeWeb: Bool
  public var agent: AgentTool?

  public init(
    pr: String,
    directoryPath: String,
    includeWeb: Bool = true,
    agent: AgentTool? = nil
  ) {
    self.pr = pr
    self.directoryPath = directoryPath
    self.includeWeb = includeWeb
    self.agent = agent
  }
}

/// Caller-chosen ids so menu, tests, and MCP can name what was created.
public struct PRReviewRunSpec: Equatable, Sendable {
  public var roomID: UUID
  public var workspaceID: UUID
  public var params: PRReviewParams
  /// Stable recipe slot id → tile id.
  public var slotTileIDs: [String: CanvasNodeID]

  public init(
    roomID: UUID,
    workspaceID: UUID,
    params: PRReviewParams,
    slotTileIDs: [String: CanvasNodeID]
  ) {
    self.roomID = roomID
    self.workspaceID = workspaceID
    self.params = params
    self.slotTileIDs = slotTileIDs
  }
}

public enum SlotPlacement: Equatable, Sendable {
  case workspace
  case free
}

public struct SlotPlan: Equatable, Sendable {
  public var slotId: String
  public var kind: CanvasNodeKind
  public var placement: SlotPlacement
  public var frame: CanvasRect
  public var title: String
  public var content: String
  public var stickyColor: StickyColor?
  public var agent: AgentTool?
  public var shortcutDigit: Int?

  public init(
    slotId: String,
    kind: CanvasNodeKind,
    placement: SlotPlacement,
    frame: CanvasRect,
    title: String,
    content: String = "",
    stickyColor: StickyColor? = nil,
    agent: AgentTool? = nil,
    shortcutDigit: Int? = nil
  ) {
    self.slotId = slotId
    self.kind = kind
    self.placement = placement
    self.frame = frame
    self.title = title
    self.content = content
    self.stickyColor = stickyColor
    self.agent = agent
    self.shortcutDigit = shortcutDigit
  }
}

public struct WorkstationPlan: Equatable, Sendable {
  public var recipeId: String
  public var roomName: String
  public var workspaceName: String
  public var directoryPath: String
  public var workspaceFrame: CanvasRect
  public var slots: [SlotPlan]

  public init(
    recipeId: String,
    roomName: String,
    workspaceName: String,
    directoryPath: String,
    workspaceFrame: CanvasRect,
    slots: [SlotPlan]
  ) {
    self.recipeId = recipeId
    self.roomName = roomName
    self.workspaceName = workspaceName
    self.directoryPath = directoryPath
    self.workspaceFrame = workspaceFrame
    self.slots = slots
  }

  public var requiredSlotIds: [String] {
    slots.map(\.slotId)
  }
}

/// Pure layout and seed content for the first workflow recipe: one-click PR review.
public enum PRReviewRecipe: Sendable {
  public static let recipeId = "prReview"
  public static let workspaceName = "Checkout"
  public static let roomNamePrefix = "PR Review · "

  public static let workspaceFrame = CanvasRect(x: -40, y: -220, width: 720, height: 480)

  public static let slotFiles = "files"
  public static let slotReview = "review"
  public static let slotTests = "testsShell"
  public static let slotGit = "gitShell"
  public static let slotBlockers = "blockers"
  public static let slotNits = "nits"
  public static let slotPraise = "praise"
  public static let slotPRPage = "prPage"
  public static let slotReviewer = "reviewer"

  /// Slot ids that every successful run always creates.
  public static let requiredSlotIds: [String] = [
    slotFiles, slotReview, slotTests, slotGit, slotBlockers, slotNits, slotPraise,
  ]

  public static func plan(params: PRReviewParams) -> WorkstationPlan {
    let directory = (params.directoryPath as NSString).standardizingPath
    let roomName = roomName(number: params.prNumber, title: params.prTitle)
    let ws = workspaceFrame
    let pad = 16.0
    let titleInset = WorkspaceLayout.titleInset
    let gap = 12.0
    let colW = (ws.width - pad * 2 - gap) / 2
    let row1H = 260.0
    let row2H = max(140.0, ws.height - titleInset - pad * 2 - gap - row1H)
    let left = ws.minX + pad
    let right = ws.minX + pad + colW + gap
    let top = ws.minY + titleInset + pad
    let bottom = top + row1H + gap

    var slots: [SlotPlan] = [
      SlotPlan(
        slotId: slotFiles,
        kind: .files,
        placement: .workspace,
        frame: CanvasRect(x: left, y: top, width: colW, height: row1H),
        title: "Files"
      ),
      SlotPlan(
        slotId: slotReview,
        kind: .note,
        placement: .workspace,
        frame: CanvasRect(x: right, y: top, width: colW, height: row1H),
        title: "Review",
        content: reviewNoteBody(params: params),
        shortcutDigit: 1
      ),
      SlotPlan(
        slotId: slotTests,
        kind: .terminal,
        placement: .workspace,
        frame: CanvasRect(x: left, y: bottom, width: colW, height: row2H),
        title: "Tests",
        shortcutDigit: 2
      ),
      SlotPlan(
        slotId: slotGit,
        kind: .terminal,
        placement: .workspace,
        frame: CanvasRect(x: right, y: bottom, width: colW, height: row2H),
        title: "Git"
      ),
    ]

    let stickySize = CanvasSize(width: 200, height: 160)
    let freeX = ws.maxX + 40
    let freeY = ws.minY
    let stickyGap = 16.0
    let stickySpecs: [(String, String, StickyColor)] = [
      (slotBlockers, "Blockers", .yellow),
      (slotNits, "Nits", .pink),
      (slotPraise, "Praise", .green),
    ]
    for (index, spec) in stickySpecs.enumerated() {
      slots.append(
        SlotPlan(
          slotId: spec.0,
          kind: .sticky,
          placement: .free,
          frame: CanvasRect(
            x: freeX,
            y: freeY + Double(index) * (stickySize.height + stickyGap),
            width: stickySize.width,
            height: stickySize.height
          ),
          title: spec.1,
          content: "\(spec.1)\n\n",
          stickyColor: spec.2
        )
      )
    }

    if params.includeWeb, let url = params.prURL, !url.isEmpty {
      let webY = freeY + Double(stickySpecs.count) * (stickySize.height + stickyGap)
      slots.append(
        SlotPlan(
          slotId: slotPRPage,
          kind: .web,
          placement: .free,
          frame: CanvasRect(x: freeX, y: webY, width: 280, height: 220),
          title: "PR",
          content: url,
          shortcutDigit: 3
        )
      )
    }

    if let agent = params.agent {
      slots.append(
        SlotPlan(
          slotId: slotReviewer,
          kind: .agent,
          placement: .free,
          frame: CanvasRect(
            x: ws.minX,
            y: ws.maxY + 32,
            width: 320,
            height: 220
          ),
          title: agent.title,
          content: agent.rawValue,
          agent: agent
        )
      )
    }

    return WorkstationPlan(
      recipeId: recipeId,
      roomName: roomName,
      workspaceName: workspaceName,
      directoryPath: directory,
      workspaceFrame: ws,
      slots: slots
    )
  }

  public static func roomName(number: String, title: String) -> String {
    let base = "\(roomNamePrefix)\(number)"
    let fallback = "PR \(number)"
    guard title != fallback, !title.isEmpty else { return base }
    let slug = title
      .lowercased()
      .replacingOccurrences(of: #"[^\w\-]+"#, with: "-", options: .regularExpression)
      .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    let clipped = String(slug.prefix(40)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    guard !clipped.isEmpty else { return base }
    return "\(base) · \(clipped)"
  }

  public static func reviewNoteBody(params: PRReviewParams) -> String {
    var body =
      """
      # PR \(params.prNumber) — \(params.prTitle)

      ## Summary


      ## Blockers


      ## Nits


      ## Test plan

      - [ ]
      """
    let excerpt = params.prBody.trimmingCharacters(in: .whitespacesAndNewlines)
    if !excerpt.isEmpty {
      let clipped = excerpt.count > 400 ? String(excerpt.prefix(400)) + "…" : excerpt
      body += "\n\n---\n_PR description (truncated)_\n\n\(clipped)\n"
    }
    return body
  }

  /// Pull a PR number from a bare number, `owner/repo#n`, or a GitHub URL.
  public static func parsePRNumber(_ raw: String) -> String? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let match = trimmed.range(of: #"/pull/(\d+)"#, options: .regularExpression) {
      let slice = trimmed[match]
      if let digits = slice.range(of: #"\d+"#, options: .regularExpression) {
        return String(slice[digits])
      }
    }
    if let match = trimmed.range(of: #"#?(\d+)\s*$"#, options: .regularExpression) {
      let slice = trimmed[match]
      if let digits = slice.range(of: #"\d+"#, options: .regularExpression) {
        return String(slice[digits])
      }
    }
    return trimmed
  }

  /// Assign tile ids for every slot in a plan (or a fixed set of required + optional).
  public static func makeSlotTileIDs(
    for plan: WorkstationPlan,
    uuid: () -> UUID
  ) -> [String: CanvasNodeID] {
    var map: [String: CanvasNodeID] = [:]
    for slot in plan.slots {
      map[slot.slotId] = CanvasNodeID(rawValue: uuid())
    }
    return map
  }
}

/// Best-effort `gh pr view` metadata. Never throws for missing `gh` or network.
public enum PRReviewGitHub: Sendable {
  public struct Meta: Equatable, Sendable {
    public var number: String
    public var title: String
    public var url: String?
    public var body: String

    public init(number: String, title: String, url: String? = nil, body: String = "") {
      self.number = number
      self.title = title
      self.url = url
      self.body = body
    }
  }

  public static func fetchMeta(pr: String, directory: String) -> Meta {
    var meta = Meta(number: pr, title: "PR \(pr)")
    guard let gh = which("gh") else { return meta }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: gh)
    process.arguments = ["pr", "view", pr, "--json", "number,title,url,body"]
    process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      return meta
    }
    guard process.terminationStatus == 0 else { return meta }
    let data = stdout.fileHandleForReading.readDataToEndOfFile()
    guard
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return meta }
    if let number = object["number"] {
      meta.number = "\(number)"
    }
    if let title = object["title"] as? String, !title.isEmpty {
      meta.title = title
    }
    if let url = object["url"] as? String, !url.isEmpty {
      meta.url = url
    }
    if let body = object["body"] as? String {
      meta.body = String(body.prefix(1_200))
    }
    return meta
  }

  private static func which(_ name: String) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
    process.arguments = [name]
    let stdout = Pipe()
    process.standardOutput = stdout
    process.standardError = Pipe()
    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      return nil
    }
    guard process.terminationStatus == 0 else { return nil }
    let data = stdout.fileHandleForReading.readDataToEndOfFile()
    let path = String(data: data, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let path, !path.isEmpty else { return nil }
    return path
  }
}
