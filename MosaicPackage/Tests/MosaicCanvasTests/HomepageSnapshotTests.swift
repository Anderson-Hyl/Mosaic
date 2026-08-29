import AppKit
import MosaicComponents
import MosaicCore
import SnapshotTesting
import SwiftTerm
import Testing

@testable import MosaicCanvas

/// Marketing-site stills. Record with `SNAPSHOT_TESTING_RECORD=all`.
@MainActor
@Suite(.serialized)
struct HomepageSnapshotTests {
  @Test func attentionPill() {
    let pill = AttentionPillView(frame: .zero)
    pill.apply(count: 2, titles: ["Grok", "Tests"], theme: .standard)
    let (window, hosted) = Self.host(pill, size: NSSize(width: 168, height: 28))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "attention-pill")
  }

  @Test func noteTile() {
    let node = CanvasNode(
      kind: .note,
      title: "Note · 周六上午",
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 168),
      content: "外面在下雨。\n先把 MusicKit 的合并看完。"
    )
    let view = NoteNodeView(node: node, tier: .preview, theme: .standard)
    view.apply(node: node, tier: .preview, theme: .standard, isSelected: false)
    let (window, hosted) = Self.host(view, size: NSSize(width: 320, height: 168))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "tile-note")
  }

  @Test func glanceWaiting() {
    let node = CanvasNode(
      kind: .terminal,
      title: "Tests · focused",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let attention = TileAttentionStore()
    attention.now = { Date(timeIntervalSince1970: 1_700_000_000) }
    attention.report(.waiting, for: node.id, note: "waiting on you")
    let view = GlanceNodeView(frame: .zero)
    view.apply(node: node, theme: .standard, attention: attention)
    let (window, hosted) = Self.host(view, size: NSSize(width: 240, height: 160))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "glance-waiting")
  }

  @Test func glanceFailed() {
    let node = CanvasNode(
      kind: .terminal,
      title: "Focused tests",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let attention = TileAttentionStore()
    attention.processExited(for: node.id, exitCode: 65)
    let view = GlanceNodeView(frame: .zero)
    view.apply(node: node, theme: .standard, attention: attention)
    let (window, hosted) = Self.host(view, size: NSSize(width: 240, height: 160))
    defer { window.orderOut(nil) }
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "glance-failed")
  }

  @Test func lobbyQuickStart() {
    let mosaic = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
    let tour = UUID(uuidString: "00000000-0000-0000-0000-0000000000C2")!
    let music = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!
    let size = NSSize(width: 960, height: 560)
    let (window, workspace) = Self.hostWorkspace(size: size)
    defer { window.orderOut(nil) }

    workspace.isLobby = true
    workspace.roomName = "Lobby"
    workspace.applyQuickStart(
      rooms: [
        LobbyQuickStartRoom(
          id: mosaic, name: "Mosaic", tileCount: 6, hasFolder: true, tint: .blue),
        LobbyQuickStartRoom(
          id: tour, name: "Tour", tileCount: 3, hasFolder: true, tint: .orange),
        LobbyQuickStartRoom(
          id: music, name: "Music", tileCount: 2, hasFolder: false, tint: .pink),
      ]
    )
    workspace.apply(
      snapshot: CanvasSceneSnapshot(backgroundStyle: .grid),
      forceViewport: true
    )
    window.layoutIfNeeded()
    workspace.layoutSubtreeIfNeeded()
    Self.spinDisplay(window)
    assertSnapshot(of: workspace, as: Self.image(size: size), named: "lobby")
  }

  @Test func gitTile() throws {
    let repo = try Self.makeGitFixture()
    defer { try? FileManager.default.removeItem(at: repo) }

    let node = CanvasNode(
      kind: .git,
      title: "Git",
      frame: CanvasRect(x: 0, y: 0, width: 520, height: 340),
      content: GitTileConfiguration(
        rootPath: repo.path,
        selectedItem: "changed:RoomStore.swift"
      ).contentValue,
      shortcutDigit: 2
    )
    let view = GitNodeView(node: node, tier: .preview, theme: .standard)
    let (window, hosted) = Self.host(view, size: NSSize(width: 520, height: 340), key: true)
    defer { window.orderOut(nil) }
    view.apply(node: node, tier: .preview, theme: .standard, isSelected: false)
    window.layoutIfNeeded()
    hosted.layoutSubtreeIfNeeded()
    assertSnapshot(of: hosted, as: Self.image(size: hosted.bounds.size), named: "tile-git")
  }

  @Test func terminalTile() async throws {
    let repo = try Self.makeGitFixture()
    defer { try? FileManager.default.removeItem(at: repo) }
    let sessions = Self.shell(in: repo)
    defer { sessions.closeAll() }

    let node = CanvasNode(
      kind: .terminal,
      title: "Grok",
      frame: CanvasRect(x: 0, y: 0, width: 480, height: 280),
      shortcutDigit: 1
    )
    let view = TerminalNodeView(
      node: node,
      tier: .live,
      theme: .standard,
      sessions: sessions
    )
    let (window, hosted) = Self.host(view, size: NSSize(width: 480, height: 280), key: true)
    defer { window.orderOut(nil) }
    view.apply(node: node, tier: .live, theme: .standard, isSelected: true)
    window.layoutIfNeeded()
    hosted.layoutSubtreeIfNeeded()
    await Self.fillTerminal(sessions: sessions, nodeID: node.id) {
      window.layoutIfNeeded()
      hosted.layoutSubtreeIfNeeded()
    }
    sessions.attention.report(.waiting, for: node.id, note: "waiting on you")
    view.apply(node: node, tier: .live, theme: .standard, isSelected: true)
    Self.spinDisplay(window)
    assertSnapshot(of: Self.paint(hosted), as: Self.image(), named: "tile-terminal")
  }

  @Test func canvasStrands() async throws {
    let repo = try Self.makeGitFixture()
    defer { try? FileManager.default.removeItem(at: repo) }
    let sessions = Self.shell(in: repo)
    defer { sessions.closeAll() }

    let size = NSSize(width: 960, height: 560)
    let (window, workspace) = Self.hostWorkspace(size: size, sessions: sessions)
    defer { window.orderOut(nil) }

    let region = CanvasWorkspaceRegion(
      id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!,
      name: "Mosaic",
      summary: "One canvas",
      directoryPath: repo.path,
      frame: CanvasRect(x: -450, y: -210, width: 840, height: 410),
      accent: .blue
    )
    let agent = CanvasNode(
      kind: .terminal,
      title: "Grok",
      frame: CanvasRect(x: -420, y: -30, width: 400, height: 250),
      shortcutDigit: 1
    )
    let git = CanvasNode(
      kind: .git,
      title: "Git",
      frame: CanvasRect(x: -10, y: -70, width: 360, height: 270),
      content: GitTileConfiguration(
        rootPath: repo.path,
        selectedItem: "changed:RoomStore.swift"
      ).contentValue,
      shortcutDigit: 2
    )
    let note = CanvasNode(
      kind: .note,
      title: "Note · 周六上午",
      frame: CanvasRect(x: -400, y: -180, width: 250, height: 120),
      content: "外面在下雨。\n先把 MusicKit 的合并看完。"
    )

    workspace.roomName = "Mosaic"
    workspace.applyAttention(count: 2, titles: ["Grok", "Tests"])
    workspace.applySoundtrackTransport(
      soundtrack: RoomSoundtrack(
        kind: .album,
        id: "album.helplessness",
        title: "Helplessness Blues",
        artistName: "Fleet Foxes",
        url: URL(string: "https://music.apple.com/us/album/album.helplessness")!
      ),
      artwork: Self.albumArt(),
      phase: .playing
    )
    workspace.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [agent, git, note],
        selection: [agent.id],
        focusedNodeID: agent.id,
        backgroundStyle: .grid
      ),
      forceViewport: true
    )
    window.layoutIfNeeded()
    workspace.layoutSubtreeIfNeeded()
    await Self.fillTerminal(sessions: sessions, nodeID: agent.id) {
      window.layoutIfNeeded()
      workspace.layoutSubtreeIfNeeded()
    }
    sessions.attention.report(.waiting, for: agent.id, note: "waiting on you")
    Self.spinDisplay(window)
    assertSnapshot(of: Self.paint(workspace), as: Self.image(), named: "canvas-strands")
  }

  @Test func workspaceMaximized() async throws {
    try await Self.withFilledStrands { window, workspace, scene in
      workspace.apply(
        snapshot: scene.snapshot(maximizedRegionID: scene.region.id),
        forceViewport: true
      )
      Self.spinDisplay(window)
      assertSnapshot(of: Self.paint(workspace), as: Self.image(), named: "workspace-maximized")
    }
  }

  @Test func tileMaximized() async throws {
    try await Self.withFilledStrands { window, workspace, scene in
      workspace.apply(
        snapshot: scene.snapshot(maximizedNodeID: scene.git.id),
        forceViewport: true
      )
      Self.spinDisplay(window)
      assertSnapshot(of: Self.paint(workspace), as: Self.image(), named: "tile-maximized")
    }
  }

  @Test func canvasOverview() async throws {
    try await Self.withFilledStrands { window, workspace, scene in
      workspace.apply(
        snapshot: scene.snapshot(isOverviewing: true),
        forceViewport: true
      )
      Self.spinDisplay(window)
      assertSnapshot(of: Self.paint(workspace), as: Self.image(), named: "canvas-overview")
    }
  }

  private struct StrandsScene {
    var region: CanvasWorkspaceRegion
    var agent: CanvasNode
    var git: CanvasNode
    var note: CanvasNode

    func snapshot(
      maximizedNodeID: CanvasNodeID? = nil,
      maximizedRegionID: UUID? = nil,
      isOverviewing: Bool = false
    ) -> CanvasSceneSnapshot {
      CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [agent, git, note],
        selection: [agent.id],
        focusedNodeID: agent.id,
        maximizedNodeID: maximizedNodeID,
        maximizedRegionID: maximizedRegionID,
        backgroundStyle: .grid,
        isOverviewing: isOverviewing
      )
    }
  }

  private static func withFilledStrands(
    _ body: @MainActor (NSWindow, CanvasWorkspaceNSView, StrandsScene) async throws -> Void
  ) async throws {
    let repo = try makeGitFixture()
    defer { try? FileManager.default.removeItem(at: repo) }
    let sessions = shell(in: repo)
    defer { sessions.closeAll() }
    let size = NSSize(width: 960, height: 560)
    let (window, workspace) = hostWorkspace(size: size, sessions: sessions)
    defer { window.orderOut(nil) }

    let scene = StrandsScene(
      region: CanvasWorkspaceRegion(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!,
        name: "Mosaic",
        summary: "One canvas",
        directoryPath: repo.path,
        frame: CanvasRect(x: -450, y: -210, width: 840, height: 410),
        accent: .blue
      ),
      agent: CanvasNode(
        kind: .terminal,
        title: "Grok",
        frame: CanvasRect(x: -420, y: -30, width: 400, height: 250),
        shortcutDigit: 1
      ),
      git: CanvasNode(
        kind: .git,
        title: "Git",
        frame: CanvasRect(x: -10, y: -70, width: 360, height: 270),
        content: GitTileConfiguration(
          rootPath: repo.path,
          selectedItem: "changed:RoomStore.swift"
        ).contentValue,
        shortcutDigit: 2
      ),
      note: CanvasNode(
        kind: .note,
        title: "Note · 周六上午",
        frame: CanvasRect(x: -400, y: -180, width: 250, height: 120),
        content: "外面在下雨。\n先把 MusicKit 的合并看完。"
      )
    )

    workspace.roomName = "Mosaic"
    workspace.applyAttention(count: 2, titles: ["Grok", "Tests"])
    workspace.applySoundtrackTransport(
      soundtrack: RoomSoundtrack(
        kind: .album,
        id: "album.helplessness",
        title: "Helplessness Blues",
        artistName: "Fleet Foxes",
        url: URL(string: "https://music.apple.com/us/album/album.helplessness")!
      ),
      artwork: albumArt(),
      phase: .playing
    )
    workspace.apply(snapshot: scene.snapshot(), forceViewport: true)
    window.layoutIfNeeded()
    workspace.layoutSubtreeIfNeeded()
    await fillTerminal(sessions: sessions, nodeID: scene.agent.id) {
      window.layoutIfNeeded()
      workspace.layoutSubtreeIfNeeded()
    }
    sessions.attention.report(.waiting, for: scene.agent.id, note: "waiting on you")
    try await body(window, workspace, scene)
  }

  private static func image(size: NSSize) -> Snapshotting<NSView, NSImage> {
    .image(precision: 0.98, perceptualPrecision: 0.98, size: size)
  }

  private static func image() -> Snapshotting<NSImage, NSImage> {
    .image(precision: 0.98, perceptualPrecision: 0.98)
  }

  /// SwiftTerm's glyph rasterizer only paints when it is the lock-focus view.
  /// Snapshot the chrome first, then stamp each terminal's own draw on top.
  private static func paint(_ view: NSView) -> NSImage {
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    let bounds = view.bounds
    guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else {
      return NSImage(size: bounds.size)
    }
    view.cacheDisplay(in: bounds, to: rep)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    for terminal in terminals(in: view) {
      guard let superview = terminal.superview else { continue }
      let terminalImage = NSImage(size: terminal.bounds.size)
      terminalImage.lockFocus()
      terminal.draw(terminal.bounds)
      terminalImage.unlockFocus()
      let rect = view.convert(terminal.frame, from: superview)
      terminalImage.draw(
        in: rect,
        from: NSRect(origin: .zero, size: terminal.bounds.size),
        operation: .sourceOver,
        fraction: 1
      )
    }
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: bounds.size)
    image.addRepresentation(rep)
    return image
  }

  private static func host(
    _ view: NSView,
    size: NSSize,
    key: Bool = false
  ) -> (NSWindow, NSView) {
    prepareApp()
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)!
    window.backgroundColor = MosaicPalette.color(MosaicPalette.slate950)
    view.wantsLayer = true
    view.frame = NSRect(origin: .zero, size: size)
    window.contentView = view
    if key {
      window.makeKeyAndOrderFront(nil)
    }
    window.layoutIfNeeded()
    view.layoutSubtreeIfNeeded()
    return (window, view)
  }

  private static func hostWorkspace(
    size: NSSize,
    sessions: TerminalSessionStore = TerminalSessionStore()
  ) -> (NSWindow, CanvasWorkspaceNSView) {
    prepareApp()
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)!
    window.backgroundColor = MosaicPalette.color(MosaicPalette.slate950)
    let workspace = CanvasWorkspaceNSView(
      frame: NSRect(origin: .zero, size: size),
      terminalSessions: sessions
    )
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    workspace.layoutSubtreeIfNeeded()
    return (window, workspace)
  }

  private static func prepareApp() {
    _ = NSApplication.shared
    NSApp.appearance = NSAppearance(named: .darkAqua)!
  }

  private static func shell(in repo: URL) -> TerminalSessionStore {
    TerminalSessionStore(
      configuration: .init(
        executable: "/bin/sleep",
        arguments: ["60"],
        workingDirectory: repo.path
      )
    )
  }

  private static func spinDisplay(_ window: NSWindow) {
    window.layoutIfNeeded()
    window.contentView?.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.15))
    window.displayIfNeeded()
  }

  private static func fillTerminal(
    sessions: TerminalSessionStore,
    nodeID: CanvasNodeID,
    layout: () -> Void
  ) async {
    let deadline = Date(timeIntervalSinceNow: 8)
    var terminal: LocalProcessTerminalView?
    while Date() < deadline {
      layout()
      if let session = sessions.session(for: nodeID) {
        let engine = session.getTerminal()
        if engine.cols >= 40, engine.rows >= 8 {
          terminal = session
          break
        }
      }
      try? await Task.sleep(for: .milliseconds(50))
    }
    guard let terminal else { return }
    let script = [
      "● mosaic_overview",
      "  Mosaic · 1 workspace · 3 tiles",
      "",
      "● mosaic_create_tile kind=git",
      "  Git · bound to Mosaic",
    ].joined(separator: "\r\n") + "\r\n"
    terminal.feed(text: "\u{001b}[2J\u{001b}[H" + script)
    while Date() < deadline {
      if screenText(of: terminal).contains("bound to Mosaic") { break }
      try? await Task.sleep(for: .milliseconds(50))
    }
    try? await Task.sleep(for: .milliseconds(200))
    terminal.needsDisplay = true
    layout()
  }

  private static func terminals(in view: NSView) -> [LocalProcessTerminalView] {
    var found: [LocalProcessTerminalView] = []
    if let terminal = view as? LocalProcessTerminalView {
      found.append(terminal)
    }
    for child in view.subviews {
      found.append(contentsOf: terminals(in: child))
    }
    return found
  }

  private static func screenText(of terminal: LocalProcessTerminalView) -> String {
    let engine = terminal.getTerminal()
    return (0..<engine.rows)
      .compactMap { engine.getLine(row: $0)?.translateToString(trimRight: true) }
      .joined(separator: "\n")
  }

  private static func albumArt() -> NSImage {
    let size = NSSize(width: 64, height: 64)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor(srgbRed: 0.75, green: 0.24, blue: 0.28, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
    image.unlockFocus()
    return image
  }

  private static func makeGitFixture() throws -> URL {
    let repo = URL(fileURLWithPath: "/tmp/Mosaic")
    if FileManager.default.fileExists(atPath: repo.path) {
      try FileManager.default.removeItem(at: repo)
    }
    try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    let file = repo.appendingPathComponent("RoomStore.swift")
    try """
      func loadRoom(_ id: UUID) throws -> Room {
        let handle = try openDatabase()
        return try handle.read(id)
      }

      """.write(to: file, atomically: true, encoding: .utf8)
    try git(repo, "init", "-b", "main")
    try git(repo, "config", "user.name", "Mosaic")
    try git(repo, "config", "user.email", "mosaic@example.com")
    try git(repo, "config", "commit.gpgsign", "false")
    try git(repo, "add", "RoomStore.swift")
    try git(repo, "commit", "-m", "Load the room from SQLite.")
    try """
      func loadRoom(_ id: UUID) throws -> Room {
        let handle = try openDatabase()
        let room = try handle.read(id)
        restoreWorkspaces(in: room)
        return room
      }

      """.write(to: file, atomically: true, encoding: .utf8)
    return repo
  }

  private static func git(_ repo: URL, _ args: String...) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", repo.path] + args
    process.environment = [
      "GIT_CONFIG_NOSYSTEM": "1",
      "HOME": repo.path,
    ]
    let stderr = Pipe()
    process.standardOutput = Pipe()
    process.standardError = stderr
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      let detail =
        String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
        ?? "exit \(process.terminationStatus)"
      throw GitInspectError(detail)
    }
  }
}
