import AppKit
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

  init(
    shot: MarketingShot,
    appearance appearanceName: NSAppearance.Name,
    scene: MarketingScene
  ) throws {
    self.shot = shot
    self.appearanceName = appearanceName
    self.scene = scene
    self.scale = shot.scale

    _ = NSApplication.shared
    let appearance = try requireAppearance(appearanceName)
    NSApp.appearance = appearance

    let size = shot.logicalSize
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
    workspace.roomName = "Mosaic"
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)
  }

  func tearDown() {
    sessions.closeAll()
    window.orderOut(nil)
  }

  func show() async throws {
    let presentedTerminals = scene.terminalNodes.filter { node in
      if shot == .tourGround { return node.workspaceID == scene.payments.id }
      guard let workspaceID = node.workspaceID,
        let workspace = scene.workspaces.first(where: { $0.id == workspaceID })
      else { return true }
      return !workspace.isFolded
    }
    for node in presentedTerminals {
      sessions.session(
        for: node.id,
        initialSize: CGSize(width: node.frame.width - 16, height: node.frame.height - 44),
        workingDirectory: workingDirectory(for: node),
        startingIfNeeded: nil
      )
    }

    let snapshot = CanvasSceneSnapshot(
      workspaceDomains: scene.workspaces,
      nodes: scene.nodes,
      viewport: shot.viewport(in: scene),
      backgroundStyle: .grid
    )
    workspace.apply(snapshot: snapshot, forceViewport: true)
    workspace.canvasView.workspaceHubPresentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: shot.expandedWorkspaceID,
      expandedWorkspaceID: shot.expandedWorkspaceID
    )
    applyChrome()
    settle()

    for node in presentedTerminals {
      try await waitUntil("terminal \(node.title)") {
        sessions.hasSession(for: node.id) && sessions.session(for: node.id)?.superview != nil
      }
    }

    if presentedTerminals.contains(where: { $0.id == scene.grokPayments.id }) {
      try await paint(MarketingScene.grokPaymentsScreen, into: scene.grokPayments.id)
    }
    if presentedTerminals.contains(where: { $0.id == scene.webTests.id }) {
      try await paint(MarketingScene.webTestsScreen, into: scene.webTests.id)
    }

    try await waitUntil("git snapshot") {
      guard let git = gitView(), let snapshot = git.snapshotForTesting else { return false }
      return snapshot.error == nil && !snapshot.statusLines.isEmpty
    }
    try await waitUntil("git diff preview") {
      gitPreviewContainsDiff()
    }
    applyChrome()
    settle()
  }

  private func applyChrome() {
    workspace.minimapView.isHidden = !shot.showsMinimap
    if !shot.showsMinimap {
      workspace.soundtrackTransport.isHidden = true
    }
  }

  func image() throws -> NSImage {
    settle()
    let size = shot.logicalSize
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
      var frame = terminal.convert(terminal.bounds, to: workspace)
      if workspace.isFlipped {
        frame.origin.y = size.height - frame.maxY
      }
      try draw(terminal, into: frame)
    }
    NSGraphicsContext.restoreGraphicsState()

    let image = NSImage(size: size)
    image.addRepresentation(canvasRep)
    return image
  }

  func recordSnapshot(named name: String, file: StaticString = #filePath, testName: String = #function, line: UInt = #line)
    throws
  {
    let captured = try image()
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
    assertSnapshot(of: captured, as: .image, named: name, file: file, testName: testName, line: line)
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

  private func draw(_ view: NSView, into rect: NSRect) throws {
    let bounds = view.bounds
    let rep = try bitmap(size: bounds.size, scale: scale)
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
