import AppKit
import MosaicComponents
import MosaicCore
import SnapshotTesting

@testable import MosaicCanvas

enum MarketingCaptureError: Error, CustomStringConvertible {
  case timeout(String)
  case failed(String)
  case missingBitmap
  case missingPNG

  var description: String {
    switch self {
    case .timeout(let reason): "timed out waiting for \(reason)"
    case .failed(let reason): reason
    case .missingBitmap: "missing bitmap"
    case .missingPNG: "missing png"
    }
  }
}

@MainActor
final class MarketingCapture {
  nonisolated static var isEnabled: Bool {
    ProcessInfo.processInfo.environment["MOSAIC_MARKETING_ASSETS"] != nil
  }

  nonisolated static var isLegacyTourEnabled: Bool {
    ProcessInfo.processInfo.environment["MOSAIC_TOUR_IMAGES"] != nil
  }

  nonisolated static var stagingDirectory: URL? {
    guard let path = ProcessInfo.processInfo.environment["MOSAIC_MARKETING_STAGING"], !path.isEmpty
    else { return nil }
    return URL(fileURLWithPath: path, isDirectory: true)
  }

  let scene: MarketingScene
  let shot: MarketingShot
  let appearanceName: NSAppearance.Name
  let workspace: CanvasWorkspaceNSView
  private let window: NSWindow
  private let sessions: TerminalSessionStore
  private let scale: CGFloat
  private let captureSize: NSSize

  init(
    shot: MarketingShot,
    appearance appearanceName: NSAppearance.Name,
    scene: MarketingScene,
    size: NSSize? = nil
  ) throws {
    self.shot = shot
    self.appearanceName = appearanceName
    self.scene = scene
    self.scale = shot.scale
    self.captureSize = size ?? shot.logicalSize

    _ = NSApplication.shared
    let appearance = try requireAppearance(appearanceName)
    NSApp.appearance = appearance

    let size = captureSize
    window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = appearance

    sessions = TerminalSessionStore(
      configuration: .init(
        executable: "/bin/sh",
        arguments: ["-i"],
        workingDirectory: scene.gitRoot.path
      )
    )
    workspace = CanvasWorkspaceNSView(
      frame: NSRect(origin: .zero, size: size),
      terminalSessions: sessions
    )
    workspace.canvasView.sceneAnimationDuration = 0
    workspace.navigationIsInWindowToolbar = !shot.showsNavigationChrome
    workspace.roomName = "Mosaic"
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)
  }

  func tearDown() {
    sessions.closeAll()
    window.orderOut(nil)
  }

  func show() async throws {
    let workspaces = shot.workspaces(in: scene)
    let nodes = shot.nodes(in: scene)
    let presentedTerminals = nodes.filter { $0.kind == .terminal && isPresented($0, workspaces: workspaces) }

    for node in presentedTerminals {
      let size: CGSize
      if shot.maximizedNodeID == node.id {
        size = CGSize(width: shot.logicalSize.width - 16, height: shot.logicalSize.height - 82)
      } else {
        size = CGSize(width: node.frame.width - 16, height: node.frame.height - 44)
      }
      sessions.session(
        for: node.id,
        initialSize: size,
        workingDirectory: workingDirectory(for: node),
        startingIfNeeded: nil
      )
    }

    for item in shot.attentionReports() {
      sessions.attention.report(item.report, for: item.id, note: item.note)
    }

    workspace.roomName = shot.roomName
    if shot.isLobby {
      workspace.applyQuickStart(rooms: MarketingScene.lobbyRooms)
    }
    workspace.isLobby = shot.isLobby
    workspace.canvasView.workspaceHubPresentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: shot.expandedWorkspaceID,
      expandedWorkspaceID: shot.expandedWorkspaceID
    )

    let waiting = shot.waitingTitles(in: scene)
    workspace.applyAttention(count: waiting.count, titles: waiting)

    workspace.apply(
      snapshot: CanvasSceneSnapshot(
        workspaceDomains: workspaces,
        nodes: nodes,
        viewport: shot.viewport(in: scene),
        selection: shot.selection,
        focusedNodeID: shot.maximizedNodeID,
        maximizedNodeID: shot.maximizedNodeID,
        backgroundStyle: shot.isTour ? .blank : .grid,
        isOverviewing: shot.isOverviewing
      ),
      forceViewport: true
    )
    applyChrome()
    settle()

    if shot.isLobby {
      try await waitUntil("lobby quick start") {
        workspace.isQuickStartVisibleForTesting
      }
      try await waitUntil("lobby overlay layout") {
        let overlay = workspace.quickStartViewForTesting()
        overlay.layoutSubtreeIfNeeded()
        return overlay.bounds.width > 400 && overlay.bounds.height > 280
      }
      applyChrome()
      settle()
      return
    }

    for node in presentedTerminals {
      try await waitUntil("terminal \(node.title)") {
        sessions.hasSession(for: node.id) && sessions.session(for: node.id)?.superview != nil
      }
    }

    if presentedTerminals.contains(where: { $0.id == scene.grokPayments.id }) {
      try await paint(shot.isTour ? shot.tourPaymentsScreen : MarketingScene.grokPaymentsScreen, into: scene.grokPayments.id)
    }
    if presentedTerminals.contains(where: { $0.id == scene.webTests.id }) {
      try await paint(MarketingScene.webTestsScreen, into: scene.webTests.id)
    }
    if presentedTerminals.contains(where: { $0.id == scene.grokRelease.id }) {
      try await paint(MarketingScene.grokReleaseScreen, into: scene.grokRelease.id)
    }

    if let git = nodes.first(where: { $0.id == scene.gitPayments.id }), isPresented(git, workspaces: workspaces) {
      try await waitUntil("git snapshot") {
        guard let git = gitView(), let snapshot = git.snapshotForTesting else { return false }
        return snapshot.error == nil && !snapshot.statusLines.isEmpty
      }
      try await waitUntil("git diff preview") {
        gitPreviewContainsDiff()
      }
    }

    if !waiting.isEmpty {
      try await waitUntil("waiting pill") {
        !workspace.attentionPill.isHidden && workspace.attentionPill.count == waiting.count
      }
      try await Task.sleep(for: .milliseconds(800))
    }

    applyChrome()
    settle()
  }

  private func isPresented(_ node: CanvasNode, workspaces: [CanvasWorkspace]) -> Bool {
    if shot.isLobby || shot.isOverviewing { return false }
    if let maximized = shot.maximizedNodeID { return node.id == maximized }
    if let workspaceID = node.workspaceID,
      let workspace = workspaces.first(where: { $0.id == workspaceID }),
      workspace.isFolded
    {
      return false
    }
    let visible = shot.viewport(in: scene).visibleWorldRect(
      viewSize: CanvasSize(
        width: Double(shot.logicalSize.width),
        height: Double(shot.logicalSize.height)
      )
    ).expanded(by: 48)
    return node.frame.intersects(visible)
  }

  private func applyChrome() {
    workspace.minimapView.isHidden = !shot.showsMinimap || shot.maximizedNodeID != nil
    if !shot.showsSoundtrack {
      workspace.soundtrackTransport.isHidden = true
    }
    if !shot.showsNavigationChrome {
      workspace.chromeView.isHidden = true
      workspace.lobbyButton.isHidden = true
      workspace.jumpPaletteButton.isHidden = true
      workspace.roomPill.isHidden = true
    }
  }

  func image() throws -> NSImage {
    settle()
    let size = captureSize
    let canvasRep = try bitmap(size: size, scale: scale)
    guard let context = NSGraphicsContext(bitmapImageRep: canvasRep) else {
      throw MarketingCaptureError.missingBitmap
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .none
    try draw(workspace, into: NSRect(origin: .zero, size: size))
    for id in sessions.activeSessionIDs {
      guard let terminal = sessions.session(for: id),
        terminal.superview != nil,
        terminal.window === window
      else { continue }
      try draw(terminal, into: viewFrame(of: terminal, in: size))
    }
    if shot.isLobby, workspace.isQuickStartVisibleForTesting {
      try drawLayerBackedDescendants(of: workspace.quickStartViewForTesting(), in: size)
    }
    NSGraphicsContext.restoreGraphicsState()

    let image = NSImage(size: size)
    image.addRepresentation(canvasRep)
    return image
  }

  func recordSnapshot(captured: NSImage? = nil, named name: String, file: StaticString = #filePath, testName: String = #function, line: UInt = #line)
    throws
  {
    let captured = try captured ?? image()
    guard let rep = captured.representations.compactMap({ $0 as? NSBitmapImageRep }).first else {
      throw MarketingCaptureError.missingBitmap
    }
    let expectedWidth = Int((shot.logicalSize.width * scale).rounded())
    let expectedHeight = Int((shot.logicalSize.height * scale).rounded())
    if rep.pixelsWide != expectedWidth || rep.pixelsHigh != expectedHeight {
      throw MarketingCaptureError.failed(
        "pixel size \(rep.pixelsWide)×\(rep.pixelsHigh), expected \(expectedWidth)×\(expectedHeight)"
      )
    }
    assertSnapshot(
      of: captured,
      as: .image(precision: 0.99, perceptualPrecision: 0.98),
      named: name,
      file: file,
      testName: testName,
      line: line
    )
    try Self.writeStaging(captured, name: name, testName: testName)
  }

  static func writeStaging(_ image: NSImage, name: String, testName: String) throws {
    guard let directory = stagingDirectory else { return }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let function = testName.replacingOccurrences(of: "()", with: "")
    let url = directory.appendingPathComponent("\(function).\(name).png")
    try pngData(from: image).write(to: url)
  }

  static func pngData(from image: NSImage) throws -> Data {
    let rep =
      image.representations.compactMap { $0 as? NSBitmapImageRep }.first
      ?? image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }
    guard let rep, let data = rep.representation(using: .png, properties: [:]) else {
      throw MarketingCaptureError.missingPNG
    }
    return data
  }

  /// Capture the native view itself, not the surrounding canvas. This keeps
  /// independently staged Tour panels sharp without baking a second canvas in.
  func tileImage(_ node: CanvasNode) throws -> NSImage {
    guard let view = workspace.canvasView.nodeContentView(tileTitle: node.title) else {
      throw MarketingCaptureError.failed("missing Tour tile \(node.title)")
    }
    return try detailImage(view, terminalID: node.id)
  }

  func gitDetailImage() throws -> NSImage {
    guard let git = gitView(),
      let stack = descendants(of: git, as: NSStackView.self).first(where: { stack in
        stack.arrangedSubviews.contains { ($0 as? NSScrollView)?.documentView is NSTextView }
      }) else {
      throw MarketingCaptureError.failed("missing native Git preview")
    }
    return try detailImage(stack)
  }

  private func detailImage(_ view: NSView, terminalID: CanvasNodeID? = nil) throws -> NSImage {
    settle()
    let size = view.bounds.size
    let rep = try bitmap(size: size, scale: scale)
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { throw MarketingCaptureError.missingBitmap }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    try draw(view, into: NSRect(origin: .zero, size: size))
    if let terminalID, let terminal = sessions.session(for: terminalID), terminal.superview != nil {
      var frame = terminal.convert(terminal.bounds, to: view)
      if view.isFlipped { frame.origin.y = size.height - frame.maxY }
      try draw(terminal, into: frame)
    }
    let image = NSImage(size: size)
    image.addRepresentation(rep)
    return image
  }

  private func paint(_ screen: String, into node: CanvasNodeID) async throws {
    guard let terminal = sessions.session(for: node) else { return }
    try await Task.sleep(for: .milliseconds(400))
    terminal.feed(
      text: "\u{1b}[?25l\u{1b}[2J\u{1b}[H"
        + screen.replacingOccurrences(of: "\n", with: "\r\n")
    )
    try await Task.sleep(for: .milliseconds(250))
    terminal.needsDisplay = true
    terminal.display()
    settle()
  }

  private func workingDirectory(for node: CanvasNode) -> String? {
    node.workspaceID.flatMap { id in
      scene.workspaces.first { $0.id == id }?.directoryPath
    }
  }

  private func gitView() -> GitNodeView? {
    workspace.canvasView.nodeContentView(tileTitle: scene.gitPayments.title) as? GitNodeView
  }

  private func gitPreviewContainsDiff() -> Bool {
    guard let git = gitView() else { return false }
    return descendants(of: git, as: NSTextView.self).contains { view in
      view.string.contains("24") && (view.string.contains("+") || view.string.contains("window"))
    }
  }

  private func descendants<T: NSView>(of root: NSView, as type: T.Type) -> [T] {
    var found: [T] = []
    var queue: [NSView] = [root]
    while let view = queue.first {
      queue.removeFirst()
      if let match = view as? T { found.append(match) }
      queue.append(contentsOf: view.subviews)
    }
    return found
  }

  private func waitUntil(_ description: String, timeout: Duration = .seconds(8), _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(50))
      settle()
    }
    if !condition() {
      throw MarketingCaptureError.timeout(description)
    }
  }

  private func settle() {
    window.layoutIfNeeded()
    workspace.layoutSubtreeIfNeeded()
    workspace.canvasView.layoutSubtreeIfNeeded()
    workspace.displayIfNeeded()
    workspace.canvasView.displayIfNeeded()
  }

  private func bitmap(size: NSSize, scale: CGFloat) throws -> NSBitmapImageRep {
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int((size.width * scale).rounded()),
        pixelsHigh: Int((size.height * scale).rounded()),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
      )
    else { throw MarketingCaptureError.missingBitmap }
    rep.size = size
    return rep
  }

  private func viewFrame(of view: NSView, in size: NSSize) -> NSRect {
    var frame = view.convert(view.bounds, to: workspace)
    if workspace.isFlipped {
      frame.origin.y = size.height - frame.maxY
    }
    return frame
  }

  private func drawLayerBackedDescendants(of root: NSView, in size: NSSize) throws {
    var queue = root.subviews
    while let view = queue.first {
      queue.removeFirst()
      queue.append(contentsOf: view.subviews)
      guard !view.isHidden, view.bounds.width > 1, view.bounds.height > 1 else { continue }
      let name = String(describing: type(of: view))
      let composite =
        view is MosaicButton
        || name.contains("LobbyKeycap")
        || name.contains("LobbyHint")
      guard composite else { continue }
      try draw(view, into: viewFrame(of: view, in: size), clear: true)
    }
  }

  private func draw(_ view: NSView, into rect: NSRect, clear: Bool = false) throws {
    let bounds = view.bounds
    let rep = try bitmap(size: bounds.size, scale: scale)
    if clear {
      guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        throw MarketingCaptureError.missingBitmap
      }
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = context
      NSColor.clear.setFill()
      NSRect(origin: .zero, size: bounds.size).fill()
      NSGraphicsContext.restoreGraphicsState()
    }
    view.cacheDisplay(in: bounds, to: rep)
    rep.draw(in: rect)
  }
}

private func requireAppearance(_ name: NSAppearance.Name) throws -> NSAppearance {
  guard let appearance = NSAppearance(named: name) else {
    throw MarketingCaptureError.failed("missing appearance \(name.rawValue)")
  }
  return appearance
}
