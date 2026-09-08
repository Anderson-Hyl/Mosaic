import AppKit
import MosaicCore

enum MarketingID {
  static let payments = UUID(uuidString: "00000000-0000-4000-8000-00000000a101")!
  static let web = UUID(uuidString: "00000000-0000-4000-8000-00000000a102")!
  static let release = UUID(uuidString: "00000000-0000-4000-8000-00000000a103")!

  static let grokPayments = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000b201")!)
  static let gitPayments = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000b202")!)
  static let notePayments = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000b203")!)
  static let webTests = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000b204")!)
  static let grokRelease = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000b205")!)
  static let meetingNote = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000b206")!)
}

enum MarketingRevision {
  static let fixture = "hub-v1"
}

struct MarketingScene {
  let fixtureRoot: URL
  let gitRoot: URL
  let payments: CanvasWorkspace
  let web: CanvasWorkspace
  let release: CanvasWorkspace
  let grokPayments: CanvasNode
  let gitPayments: CanvasNode
  let notePayments: CanvasNode
  let webTests: CanvasNode
  let grokRelease: CanvasNode
  let meetingNote: CanvasNode

  var workspaces: [CanvasWorkspace] { [payments, web, release] }

  var nodes: [CanvasNode] {
    [grokPayments, gitPayments, notePayments, webTests, grokRelease, meetingNote]
  }

  var terminalNodes: [CanvasNode] { [grokPayments, webTests, grokRelease] }

  static func make(fixtureRoot: URL? = nil, compactDiff: Bool = false) throws -> MarketingScene {
    let fixtureRoot = fixtureRoot ?? FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-marketing-\(UUID().uuidString)", isDirectory: true)
    if FileManager.default.fileExists(atPath: fixtureRoot.path) {
      try FileManager.default.removeItem(at: fixtureRoot)
    }
    let gitRoot = fixtureRoot.appendingPathComponent("payments", isDirectory: true)
    let webRoot = fixtureRoot.appendingPathComponent("web", isDirectory: true)
    try FileManager.default.createDirectory(at: gitRoot, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: webRoot, withIntermediateDirectories: true)
    try preparePaymentsRepository(at: gitRoot, compactDiff: compactDiff)

    let payments = CanvasWorkspace(
      id: MarketingID.payments,
      name: "Payments",
      summary: "Retry window",
      directory: gitRoot.path,
      anchor: CanvasPoint(x: -200, y: 0),
      accent: .blue
    )
    let web = CanvasWorkspace(
      id: MarketingID.web,
      name: "Web",
      summary: "Checkout tests",
      directory: webRoot.path,
      anchor: CanvasPoint(x: 620, y: 0),
      accent: .orange
    )
    let release = CanvasWorkspace(
      id: MarketingID.release,
      name: "Release",
      summary: "Cut checklist",
      anchor: CanvasPoint(x: 40, y: 360),
      accent: .green,
      isFolded: true
    )

    let grokPayments = CanvasNode(
      id: MarketingID.grokPayments,
      kind: .terminal,
      title: "grok · payments",
      frame: CanvasRect(x: 20, y: -170, width: 280, height: 190),
      workspaceID: payments.id
    )
    let gitPayments = CanvasNode(
      id: MarketingID.gitPayments,
      kind: .git,
      title: "Git · payments",
      frame: CanvasRect(x: 20, y: 40, width: 300, height: 230),
      content: GitTileConfiguration(
        rootPath: gitRoot.path,
        selectedItem: GitSelection.changed(path: compactDiff ? "Retry.swift" : "RetryPolicy.swift").itemID
      ).contentValue,
      workspaceID: payments.id
    )
    let notePayments = CanvasNode(
      id: MarketingID.notePayments,
      kind: .note,
      title: "Handoff",
      frame: CanvasRect(x: 320, y: -40, width: 180, height: 170),
      content: """
        24h, and duplicates never retry.

        Signed off by Ana on the release call.
        """,
      workspaceID: payments.id
    )
    let webTests = CanvasNode(
      id: MarketingID.webTests,
      kind: .terminal,
      title: "web · tests",
      frame: CanvasRect(x: 860, y: -70, width: 240, height: 200),
      workspaceID: web.id
    )
    let grokRelease = CanvasNode(
      id: MarketingID.grokRelease,
      kind: .terminal,
      title: "grok · release",
      frame: CanvasRect(x: 200, y: 300, width: 220, height: 160),
      workspaceID: release.id
    )
    let meetingNote = CanvasNode(
      id: MarketingID.meetingNote,
      kind: .note,
      title: "Release call",
      frame: CanvasRect(x: -180, y: 330, width: 200, height: 140),
      content: """
        Thursday · Ana

        Needs the retry window before we cut.
        """
    )

    return MarketingScene(
      fixtureRoot: fixtureRoot,
      gitRoot: gitRoot,
      payments: payments,
      web: web,
      release: release,
      grokPayments: grokPayments,
      gitPayments: gitPayments,
      notePayments: notePayments,
      webTests: webTests,
      grokRelease: grokRelease,
      meetingNote: meetingNote
    )
  }

  var paymentsBounds: CanvasRect {
    union(
      Self.hubRect(payments),
      grokPayments.frame,
      gitPayments.frame,
      notePayments.frame
    )
  }

  var sessionDiffBounds: CanvasRect {
    union(grokPayments.frame, gitPayments.frame, notePayments.frame)
  }

  var waitingBounds: CanvasRect {
    union(
      Self.hubRect(payments),
      grokPayments.frame,
      Self.hubRect(release),
      meetingNote.frame
    )
  }

  var overviewFrame: CanvasRect {
    union(
      Self.hubRect(payments),
      Self.hubRect(web),
      Self.hubRect(release),
      meetingNote.frame
    )
  }

  var heroBounds: CanvasRect {
    union(
      Self.hubRect(payments),
      Self.hubRect(web),
      Self.hubRect(release),
      grokPayments.frame,
      gitPayments.frame,
      notePayments.frame,
      webTests.frame,
      meetingNote.frame
    )
  }

  static let lobbyRooms: [LobbyQuickStartRoom] = [
    LobbyQuickStartRoom(id: MarketingID.payments, name: "Payments", tileCount: 3, tint: .blue),
    LobbyQuickStartRoom(id: MarketingID.web, name: "Web", tileCount: 1, tint: .orange),
  ]

  static func hubRect(_ workspace: CanvasWorkspace) -> CanvasRect {
    guard let anchor = workspace.anchor else { return .zero }
    return CanvasRect(x: anchor.x - 40, y: anchor.y - 40, width: 80, height: 80)
  }

  static func viewport(fitting rect: CanvasRect, in size: NSSize, padding: Double) -> CanvasViewport {
    let padded = rect.expanded(by: padding)
    let zoom = min(
      Double(size.width) / max(padded.width, 1),
      Double(size.height) / max(padded.height, 1)
    )
    return CanvasViewport(center: padded.center, zoom: zoom)
  }

  static let committedSource = """
    struct RetryPolicy {
      let window: TimeInterval = 72 * 3600

      func shouldRetry(_ delivery: Delivery) -> Bool {
        delivery.age < window
      }
    }
    """

  static let workingTreeSource = """
    struct RetryPolicy {
      let window: TimeInterval = 24 * 3600

      func shouldRetry(_ delivery: Delivery) -> Bool {
        guard !delivery.isDuplicate else {
          return false
        }
        return delivery.age < window
      }
    }
    """

  static let grokPaymentsScreen = """
    grok> dupes still retry?

    window is 72h, not 24h.
    patch is beside it.

    >
    """

  static let webTestsScreen = """
    ~/web $ swift test
    WebhookTests started

    ok signatureCheck
    ok idempotentRetry
    ok retryWindow24h
    ok replayRejected

    4 tests, 0 failures
    ~/web $
    """

  static let grokReleaseScreen = """
    grok> apply migration 0012?

    [y] apply
    [n] skip
    [d] show the diff

    >
    """

  static func preparePaymentsRepository(at gitRoot: URL, compactDiff: Bool = false) throws {
    let filename = compactDiff ? "Retry.swift" : "RetryPolicy.swift"
    let file = gitRoot.appendingPathComponent(filename)
    let before = compactDiff ? "struct RetryPolicy {\n  let windowHours = 72\n  let retriesDuplicates = true\n}\n" : committedSource
    let after = compactDiff ? "struct RetryPolicy {\n  let windowHours = 24\n  let retriesDuplicates = false\n}\n" : workingTreeSource
    try before.write(to: file, atomically: true, encoding: .utf8)
    try runGit(in: gitRoot, ["-c", "init.defaultBranch=main", "init"])
    try runGit(in: gitRoot, ["-c", "user.name=Mosaic", "-c", "user.email=mosaic@example.com", "add", filename])
    try runGit(
      in: gitRoot,
      [
        "-c", "user.name=Mosaic",
        "-c", "user.email=mosaic@example.com",
        "-c", "commit.gpgsign=false",
        "commit", "-m", "Start with a 72h retry window",
      ]
    )
    try after.write(to: file, atomically: true, encoding: .utf8)
  }

  @discardableResult
  static func runGit(in directory: URL, _ arguments: [String]) throws -> String {
    let process = Process()
    process.currentDirectoryURL = directory
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = arguments
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    var environment = ProcessInfo.processInfo.environment
    environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
    environment["GIT_CONFIG_SYSTEM"] = "/dev/null"
    environment["GIT_AUTHOR_DATE"] = "2026-08-01T12:00:00+0000"
    environment["GIT_COMMITTER_DATE"] = "2026-08-01T12:00:00+0000"
    environment["GIT_AUTHOR_NAME"] = "Mosaic"
    environment["GIT_AUTHOR_EMAIL"] = "mosaic@example.com"
    environment["GIT_COMMITTER_NAME"] = "Mosaic"
    environment["GIT_COMMITTER_EMAIL"] = "mosaic@example.com"
    process.environment = environment
    try process.run()
    process.waitUntilExit()
    let output = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    let error = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    guard process.terminationStatus == 0 else {
      throw MarketingGitError.commandFailed(arguments.joined(separator: " "), error)
    }
    return output
  }

  private func union(_ rects: CanvasRect...) -> CanvasRect {
    rects.reduce(into: CanvasRect.zero) { $0 = $0.union($1) }
  }
}

enum MarketingGitError: Error {
  case commandFailed(String, String)
}

enum MarketingShot: String, CaseIterable {
  case heroHubs = "hero-hubs"
  case hubMembership = "hub-membership"
  case hubFolded = "hub-folded"
  case attentionWaiting = "attention-waiting"
  case overview = "overview"
  case sessionDiff = "session-diff"
  case lobby = "lobby"
  case tileMaximized = "tile-maximized"
  case tourGround = "tour-ground"
  case tourWaiting = "tour-waiting"
  case tourBeside = "tour-beside"
  case tourGlance = "tour-glance"

  var usage: String {
    switch self {
    case .tourGround, .tourWaiting, .tourBeside, .tourGlance: "tour"
    default: "web"
    }
  }

  var logicalSize: NSSize {
    switch self {
    case .heroHubs: NSSize(width: 1440, height: 900)
    case .tourGround, .tourWaiting, .tourBeside, .tourGlance: NSSize(width: 660, height: 412)
    default: NSSize(width: 1080, height: 720)
    }
  }

  var scale: CGFloat { 2 }

  var padding: Double {
    switch self {
    case .heroHubs: 48
    case .hubMembership, .hubFolded: 36
    case .attentionWaiting, .sessionDiff: 28
    case .overview: 24
    case .tourGround, .tourWaiting, .tourBeside, .tourGlance: 8
    case .lobby, .tileMaximized: 0
    }
  }

  var showsMinimap: Bool { self == .heroHubs }

  var showsSoundtrack: Bool {
    switch self {
    case .heroHubs, .attentionWaiting, .overview: true
    default: false
    }
  }

  var showsNavigationChrome: Bool {
    switch self {
    case .tourGround, .tourWaiting, .tourBeside, .tourGlance: false
    default: true
    }
  }

  var isLobby: Bool { self == .lobby }

  var isOverviewing: Bool { self == .overview || self == .tourGlance }

  var foldsPayments: Bool { self == .hubFolded }

  var maximizedNodeID: CanvasNodeID? {
    self == .tileMaximized ? MarketingID.gitPayments : nil
  }

  var expandedWorkspaceID: UUID? {
    switch self {
    case .heroHubs, .hubMembership, .hubFolded, .attentionWaiting, .sessionDiff,
      .tourGround, .tourWaiting:
      MarketingID.payments
    case .overview, .tourBeside, .tourGlance, .lobby, .tileMaximized:
      nil
    }
  }

  var roomName: String { isLobby ? "Lobby" : "Mosaic" }

  var selection: Set<CanvasNodeID> {
    if let maximizedNodeID { return [maximizedNodeID] }
    return []
  }

  func workspaces(in scene: MarketingScene) -> [CanvasWorkspace] {
    if let tourWorkspaces { return tourWorkspaces }
    if isLobby { return [] }
    if foldsPayments {
      var payments = scene.payments
      payments.isFolded = true
      return [payments, scene.web, scene.release]
    }
    return scene.workspaces
  }

  func nodes(in scene: MarketingScene) -> [CanvasNode] {
    if let tour = tourNodes(in: scene) { return tour }
    return isLobby ? [] : scene.nodes
  }

  func framingRect(in scene: MarketingScene) -> CanvasRect {
    switch self {
    case .heroHubs: scene.heroBounds
    case .hubMembership, .hubFolded: scene.paymentsBounds
    case .attentionWaiting: scene.waitingBounds
    case .sessionDiff: scene.sessionDiffBounds
    case .overview: scene.overviewFrame
    case .tourGround, .tourWaiting, .tourBeside, .tourGlance:
      CanvasRect(x: -330, y: -206, width: 660, height: 412)
    case .lobby, .tileMaximized: .zero
    }
  }

  func viewport(in scene: MarketingScene) -> CanvasViewport {
    if isTour { return CanvasViewport(center: .zero, zoom: 1) }
    if isLobby || maximizedNodeID != nil { return .default }
    return MarketingScene.viewport(
      fitting: framingRect(in: scene),
      in: logicalSize,
      padding: padding
    ).clamped()
  }

  func attentionReports() -> [(id: CanvasNodeID, report: TileAttentionReport, note: String?)] {
    switch self {
    case .attentionWaiting, .tourWaiting:
      [
        (MarketingID.grokPayments, .waiting, "retry window?"),
        (MarketingID.grokRelease, .waiting, "apply migration 0012?"),
      ]
    case .overview:
      [
        (MarketingID.grokPayments, .waiting, "retry window?"),
        (MarketingID.grokRelease, .failed, nil),
      ]
    case .tourGlance:
      [(MarketingID.grokPayments, .waiting, "retry window?")]
    default:
      []
    }
  }

  func waitingTitles(in scene: MarketingScene) -> [String] {
    attentionReports().compactMap { item in
      guard item.report == .waiting else { return nil }
      return scene.nodes.first { $0.id == item.id }?.title
    }
  }
}
