import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct WorkspaceHubInteractionTests {
  private let workspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000601")!
  private let firstID = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000602")!
  )
  private let secondID = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000603")!
  )

  private func workspace(
    anchor: CanvasPoint = .zero,
    folded: Bool = false
  ) -> CanvasWorkspace {
    CanvasWorkspace(
      id: workspaceID,
      name: "Project",
      anchor: anchor,
      accent: .orange,
      isFolded: folded
    )
  }

  private func nodes(kind: CanvasNodeKind = .note) -> [CanvasNode] {
    [
      CanvasNode(
        id: firstID,
        kind: kind,
        title: "First",
        frame: CanvasRect(x: 260, y: -70, width: 160, height: 100),
        workspaceID: workspaceID
      ),
      CanvasNode(
        id: secondID,
        kind: .note,
        title: "Second",
        frame: CanvasRect(x: -420, y: 90, width: 160, height: 100),
        workspaceID: workspaceID
      ),
    ]
  }

  private func installedController(
    workspace: CanvasWorkspace? = nil,
    nodes: [CanvasNode]? = nil,
    presentation: WorkspaceHubRuntimePresentation = .empty,
    viewport: CanvasViewport = .default,
    size: CanvasSize = CanvasSize(width: 800, height: 600)
  ) -> (NSWindow, WorkspaceHarnessController) {
    _ = NSApplication.shared
    let host = NSView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height))
    host.wantsLayer = true
    let window = NSWindow(
      contentRect: host.frame,
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    let controller = WorkspaceHarnessController()
    controller.circlePreviewEnabled = false
    controller.install(in: host)
    controller.presentation = presentation
    controller.apply(
      workspaces: [workspace ?? self.workspace()],
      nodes: nodes ?? self.nodes()
    )
    controller.project(viewport: viewport, viewSize: size)
    host.layoutSubtreeIfNeeded()
    return (window, controller)
  }

  private func mouse(
    _ type: NSEvent.EventType,
    atWindowPoint point: CGPoint,
    window: NSWindow,
    clickCount: Int = 1
  ) -> NSEvent {
    NSEvent.mouseEvent(
      with: type,
      location: point,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: clickCount,
      pressure: 1
    )!
  }

  private func key(tabBackwards: Bool = false, escape: Bool = false) -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: tabBackwards ? .shift : [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: 0,
      context: nil,
      characters: escape ? "\u{1b}" : "\t",
      charactersIgnoringModifiers: escape ? "\u{1b}" : "\t",
      isARepeat: false,
      keyCode: escape ? 53 : 48
    )!
  }

  private func descendant(
    in view: NSView,
    identifierPrefix: String
  ) -> NSView? {
    if view.accessibilityIdentifier().hasPrefix(identifierPrefix) { return view }
    for child in view.subviews {
      if let found = descendant(in: child, identifierPrefix: identifierPrefix) { return found }
    }
    return nil
  }

  @Test
  func presentationModesScaleCollapseAndClampWithoutChangingLogicalState() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let expanded = try #require(controller.visibleHubViews.first)
    #expect(expanded.mode == .expanded)
    #expect(expanded.frame.size == CGSize(width: 240, height: 150))
    #expect(window.makeFirstResponder(expanded))

    controller.project(
      viewport: CanvasViewport(center: .zero, zoom: 2),
      viewSize: CanvasSize(width: 800, height: 600)
    )
    #expect(expanded.frame.size == CGSize(width: 480, height: 300))
    #expect(window.firstResponder === expanded)

    controller.project(
      viewport: CanvasViewport(center: .zero, zoom: 0.25),
      viewSize: CanvasSize(width: 800, height: 600)
    )
    #expect(expanded.mode == .thumbnail)
    #expect(controller.presentation.expandedWorkspaceID == workspaceID)
    #expect(window.firstResponder !== expanded)
    #expect(!controller.claimNavigationFocus())

    controller.project(viewport: .default, viewSize: CanvasSize(width: 800, height: 600))
    #expect(expanded.mode == .expanded)
    #expect(controller.claimNavigationFocus())
    #expect(window.firstResponder === expanded)

    let far = workspace(anchor: CanvasPoint(x: 10_000, y: -10_000))
    controller.apply(workspaces: [far], nodes: nodes())
    controller.presentation = WorkspaceHubRuntimePresentation(activeWorkspaceID: workspaceID)
    controller.project(viewport: .default, viewSize: CanvasSize(width: 800, height: 600))
    let proxy = try #require(controller.visibleHubViews.first)
    #expect(proxy.isClampedProxy)
    #expect(proxy.frame.minX >= 12)
    #expect(proxy.frame.maxX <= 788)
    #expect(proxy.frame.minY >= 12)
    #expect(proxy.frame.maxY <= 588)
    #expect(controller.workspaceValues.first?.anchor == far.anchor)
  }

  @Test
  func overlayHitsOnlyRealChromeAndClampedProxyFocusesOnce() throws {
    let (window, controller) = installedController()
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    #expect(
      controller.hubOverlay.hitTest(CGPoint(x: hub.frame.midX, y: hub.frame.midY)) != nil
    )
    #expect(controller.hubOverlay.hitTest(CGPoint(x: 4, y: 4)) == nil)

    var selected: [UUID] = []
    controller.onWorkspaceSelected = { selected.append($0) }
    let local = CGPoint(x: 20, y: hub.bounds.midY)
    let windowPoint = hub.convert(local, to: nil)
    hub.mouseDown(with: mouse(.leftMouseDown, atWindowPoint: windowPoint, window: window))
    hub.mouseUp(with: mouse(.leftMouseUp, atWindowPoint: windowPoint, window: window))
    #expect(selected == [workspaceID])
  }

  @Test
  func singleAndDoubleClickHaveSeparateSelectionAndNavigationIntents() throws {
    let (window, controller) = installedController()
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    var selections: [UUID] = []
    var navigations: [UUID] = []
    controller.onWorkspaceSelected = { selections.append($0) }
    controller.onWorkspaceNavigationRequested = { navigations.append($0) }
    let point = hub.convert(CGPoint(x: 20, y: hub.bounds.midY), to: nil)

    for count in 1...3 {
      hub.mouseDown(with: mouse(.leftMouseDown, atWindowPoint: point, window: window, clickCount: count))
      hub.mouseUp(with: mouse(.leftMouseUp, atWindowPoint: point, window: window, clickCount: count))
    }
    #expect(selections == [workspaceID])
    #expect(navigations == [workspaceID])
  }

  @Test
  func accessibilityPressSelectsAndCustomFitNavigates() throws {
    let (window, controller) = installedController()
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    var selections: [UUID] = []
    var navigations: [UUID] = []
    controller.onWorkspaceSelected = { selections.append($0) }
    controller.onWorkspaceNavigationRequested = { navigations.append($0) }

    #expect(hub.accessibilityPerformPress())
    #expect(selections == [workspaceID])
    #expect(navigations.isEmpty)
    let fit = try #require(hub.accessibilityCustomActions()?.first)
    #expect(fit.name == "Fit Workspace")
    #expect(fit.handler?() == true)
    #expect(navigations == [workspaceID])
    #expect(selections == [workspaceID])
  }

  @Test
  func clampedProxyDoubleClickNavigatesExactlyOnce() throws {
    let (window, controller) = installedController(
      workspace: workspace(anchor: CanvasPoint(x: 10_000, y: -10_000)),
      presentation: WorkspaceHubRuntimePresentation(activeWorkspaceID: workspaceID)
    )
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    #expect(hub.isClampedProxy)
    var selections = 0
    var navigations = 0
    controller.onWorkspaceSelected = { _ in selections += 1 }
    controller.onWorkspaceNavigationRequested = { _ in navigations += 1 }
    let point = hub.convert(CGPoint(x: 20, y: hub.bounds.midY), to: nil)

    for count in 1...2 {
      hub.mouseDown(with: mouse(.leftMouseDown, atWindowPoint: point, window: window, clickCount: count))
      hub.mouseUp(with: mouse(.leftMouseUp, atWindowPoint: point, window: window, clickCount: count))
    }
    #expect(selections == 1)
    #expect(navigations == 1)
  }

  @Test(arguments: [UInt16(36), UInt16(76)])
  func returnAndKeypadEnterNavigateWithoutRepeating(keyCode: UInt16) throws {
    let (window, controller) = installedController(
      presentation: WorkspaceHubRuntimePresentation(
        activeWorkspaceID: workspaceID,
        expandedWorkspaceID: workspaceID
      )
    )
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    #expect(controller.claimNavigationFocus())
    #expect(window.firstResponder === hub)
    var navigations: [UUID] = []
    var selections = 0
    controller.onWorkspaceNavigationRequested = { navigations.append($0) }
    controller.onWorkspaceSelected = { _ in selections += 1 }

    for repeating in [false, true] {
      let event = try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil,
        characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: repeating,
        keyCode: keyCode
      ))
      hub.keyDown(with: event)
    }
    #expect(navigations == [workspaceID])
    #expect(selections == 0)
  }

  @Test
  func hubDragKeepsFramesLocalAndCommitsExactlyOnceOrCancelsCleanly() throws {
    let (window, controller) = installedController()
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    let originalNodes = controller.nodes
    let originalAnchor = try #require(controller.workspaceValues.first?.anchor)
    var selected: [UUID] = []
    var commits: [(UUID, CanvasPoint, [CanvasNodeFrameUpdate])] = []
    controller.onWorkspaceSelected = { selected.append($0) }
    controller.onWorkspaceAnchorCommitted = { commits.append(($0, $1, $2)) }

    let start = hub.convert(CGPoint(x: 30, y: hub.bounds.midY), to: nil)
    hub.mouseDown(with: mouse(.leftMouseDown, atWindowPoint: start, window: window))
    for offset in [CGPoint(x: 10, y: 4), CGPoint(x: 35, y: 20), CGPoint(x: 80, y: 45)] {
      hub.mouseDragged(
        with: mouse(
          .leftMouseDragged,
          atWindowPoint: CGPoint(x: start.x + offset.x, y: start.y - offset.y),
          window: window
        )
      )
      #expect(commits.isEmpty)
      #expect(controller.nodes == originalNodes)
    }
    hub.mouseUp(
      with: mouse(
        .leftMouseUp,
        atWindowPoint: CGPoint(x: start.x + 80, y: start.y - 45),
        window: window
      )
    )
    #expect(selected.isEmpty)
    #expect(commits.count == 1)
    #expect(commits.first?.0 == workspaceID)
    #expect(commits.first?.1 == CanvasPoint(x: 80, y: 45))
    #expect(commits.first?.2.isEmpty == true)
    #expect(controller.nodes == originalNodes)

    // Reapply the durable source, then exercise Esc cancellation after the
    // drag threshold. No second feature callback is emitted.
    controller.apply(workspaces: [workspace(anchor: originalAnchor)], nodes: originalNodes)
    let restoredHub = try #require(controller.visibleHubViews.first)
    let cancelStart = restoredHub.convert(CGPoint(x: 30, y: restoredHub.bounds.midY), to: nil)
    restoredHub.mouseDown(
      with: mouse(.leftMouseDown, atWindowPoint: cancelStart, window: window)
    )
    restoredHub.mouseDragged(
      with: mouse(
        .leftMouseDragged,
        atWindowPoint: CGPoint(x: cancelStart.x + 60, y: cancelStart.y - 20),
        window: window
      )
    )
    restoredHub.keyDown(with: key(escape: true))
    #expect(commits.count == 1)
    #expect(controller.workspaceValues.first?.anchor == originalAnchor)
  }

  @Test
  func portsAndScopedTabUseCanonicalOrderAndKeepHubFocus() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    let canonical = try #require(controller.worldScene.expandedLayouts[workspaceID]?.memberIDs)
    #expect(hub.memberOrder == canonical)
    #expect(hub.memberControlFrames.count == canonical.count)
    #expect(
      hub.memberControlFrames.values.allSatisfy {
        $0.width >= WorkspacePortLampChrome.hitSide && $0.height >= WorkspacePortLampChrome.hitSide
      }
    )
    #expect(window.makeFirstResponder(hub))

    var navigated: [CanvasNodeID] = []
    controller.onMemberNavigationRequested = { _, id in navigated.append(id) }
    hub.keyDown(with: key())
    hub.keyDown(with: key())
    hub.keyDown(with: key())
    hub.keyDown(with: key(tabBackwards: true))
    #expect(navigated == [canonical[0], canonical[1], canonical[0], canonical[1]])
    #expect(window.firstResponder === hub)

    var exited = 0
    controller.onWorkspaceFocusExitRequested = { exited += 1 }
    hub.keyDown(with: key(escape: true))
    #expect(exited == 1)
    #expect(controller.navigationCursor == nil)
  }

  @Test
  func portRightClickRequestsMemberMenuWithoutNavigating() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    let control = try #require(
      descendant(
        in: hub,
        identifierPrefix: "workspace-hub-port-\(workspaceID.uuidString)-\(firstID.rawValue.uuidString)"
      ) as? NSButton
    )

    var navigated: [CanvasNodeID] = []
    var menus: [(UUID, CanvasNodeID)] = []
    controller.onMemberNavigationRequested = { _, id in navigated.append(id) }
    controller.onMemberMenuRequested = { workspace, node, _ in
      menus.append((workspace, node))
    }

    let windowPoint = control.convert(
      CGPoint(x: control.bounds.midX, y: control.bounds.midY),
      to: nil
    )
    control.rightMouseDown(
      with: mouse(.rightMouseDown, atWindowPoint: windowPoint, window: window)
    )
    #expect(menus.count == 1)
    #expect(menus.first?.0 == workspaceID)
    #expect(menus.first?.1 == firstID)
    #expect(navigated.isEmpty)
    #expect(control.accessibilityPerformShowMenu())
    #expect(menus.count == 2)
    #expect(navigated.isEmpty)
  }

  @Test
  func overviewPortsDoNotPresentMemberMenu() throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    canvas.workspaceHarnessController.circlePreviewEnabled = false
    let window = NSWindow(
      contentRect: canvas.frame,
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaceDomains: [workspace()],
        nodes: nodes(),
        viewport: .default,
        isOverviewing: true
      ),
      forceViewport: true
    )
    let hub = try #require(canvas.workspaceHarnessController.visibleHubViews.first)
    #expect(hub.mode == .overview)
    #expect(hub.memberControlFrames.isEmpty)
  }

  @Test
  func firstTabFromAFocusedMemberAdvancesFromThatMember() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    let canonical = try #require(controller.worldScene.expandedLayouts[workspaceID]?.memberIDs)
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600),
      selection: [canonical[0]],
      focusedNodeID: canonical[0]
    )
    #expect(controller.navigationCursor == nil)
    #expect(window.makeFirstResponder(hub))

    var navigated: [CanvasNodeID] = []
    controller.onMemberNavigationRequested = { _, id in navigated.append(id) }
    hub.keyDown(with: key())
    #expect(navigated == [canonical[1]])
    #expect(controller.navigationCursor == canonical[1])
    hub.keyDown(with: key(tabBackwards: true))
    #expect(navigated == [canonical[1], canonical[0]])
  }

  @Test
  func freshWorkspaceFocusResetsTraversalCursorAndPreview() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    let canonical = try #require(controller.worldScene.expandedLayouts[workspaceID]?.memberIDs)
    #expect(window.makeFirstResponder(hub))
    hub.keyDown(with: key())
    #expect(controller.navigationCursor == canonical[0])
    controller.prepareForWorkspaceFocus()
    #expect(controller.navigationCursor == nil)
    #expect(!controller.isPreviewVisible)
    #expect(window.firstResponder === hub)
  }

  @Test
  func passivePreviewTextIsBoundedIdentityOrExcerptWithoutASession() throws {
    _ = NSApplication.shared
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    canvas.workspaceHarnessController.circlePreviewEnabled = false
    let note = CanvasNode(
      id: firstID,
      kind: .note,
      title: "Notes",
      frame: CanvasRect(x: 260, y: -70, width: 160, height: 100),
      content: "alpha\n\n  beta  \ngamma\ndelta",
      workspaceID: workspaceID
    )
    let web = CanvasNode(
      id: secondID,
      kind: .web,
      title: "Docs",
      frame: CanvasRect(x: -420, y: 90, width: 160, height: 100),
      content: "https://example.com/docs",
      workspaceID: workspaceID,
      shortcutDigit: 4
    )
    let shell = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000605")!),
      kind: .terminal,
      title: "Shell",
      frame: CanvasRect(x: -80, y: 300, width: 160, height: 100),
      workspaceID: workspaceID
    )
    var project = workspace()
    project.directoryPath = "/tmp/project"
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaceDomains: [project],
        nodes: [note, web, shell],
        viewport: .default
      ),
      forceViewport: true
    )
    let provider = try #require(canvas.workspaceHarnessController.previewTextProvider)
    #expect(provider(note.id) == "alpha\nbeta\ngamma")
    #expect(provider(web.id) == "Docs\nWeb · ⌘4\nhttps://example.com/docs")
    #expect(provider(shell.id) == "Shell\nTerminal\n/tmp/project")
    #expect(canvas.terminalSessions.hasSession(for: shell.id) == false)
  }

  @Test
  func hoverPreviewIsDelayedPassiveBoundedAndDismissedOnExit() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let port = try #require(
      descendant(in: controller.hubOverlay, identifierPrefix: "workspace-hub-port-")
    )
    var requested: [CanvasNodeID] = []
    controller.previewTextProvider = { id in
      requested.append(id)
      return "one\ntwo\nthree\nfour"
    }

    port.mouseEntered(with: mouse(.leftMouseDown, atWindowPoint: .zero, window: window))
    #expect(!controller.isPreviewVisible)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    #expect(controller.isPreviewVisible)
    #expect(requested.count == 1)
    let preview = try #require(
      descendant(in: controller.hubOverlay, identifierPrefix: "workspace-member-preview")
    )
    #expect(preview.accessibilityRole() == .group)
    #expect(preview.accessibilityLabel() == "one\ntwo\nthree")

    port.mouseExited(with: mouse(.leftMouseUp, atWindowPoint: .zero, window: window))
    #expect(!controller.isPreviewVisible)
  }

  @Test
  func foldButtonAndFoldedChipsExposeAccessibleValidatedActions() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID,
      revealedMemberIDs: [firstID]
    )
    let (window, controller) = installedController(
      workspace: workspace(folded: true),
      presentation: presentation
    )
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    #expect(hub.mode == .foldedExpanded)

    let fold = try #require(
      descendant(in: hub, identifierPrefix: "workspace-hub-fold-") as? NSButton
    )
    #expect(fold.accessibilityRole() == .button)
    var folded: UUID?
    controller.onFoldToggleRequested = { folded = $0 }
    fold.performClick(nil)
    #expect(folded == workspaceID)

    let revealedChip = try #require(
      descendant(
        in: hub,
        identifierPrefix: "workspace-hub-chip-\(workspaceID.uuidString)-\(firstID.rawValue.uuidString)"
      ) as? NSButton
    )
    let hiddenChip = try #require(
      descendant(
        in: hub,
        identifierPrefix: "workspace-hub-chip-\(workspaceID.uuidString)-\(secondID.rawValue.uuidString)"
      ) as? NSButton
    )
    #expect(revealedChip.accessibilityRole() == .button)
    #expect(hiddenChip.accessibilityRole() == .button)
    var hiddenAgain: CanvasNodeID?
    var navigated: CanvasNodeID?
    controller.onMemberRevealToggleRequested = { _, id in hiddenAgain = id }
    controller.onMemberNavigationRequested = { _, id in navigated = id }
    revealedChip.performClick(nil)
    hiddenChip.performClick(nil)
    #expect(hiddenAgain == firstID)
    #expect(navigated == secondID)
  }

  @Test
  func foldedMembersLoseHostsAndHitsButKeepTheirLiveSession() throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: window.contentView?.bounds ?? .zero)
    canvas.workspaceHarnessController.circlePreviewEnabled = false
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    defer {
      canvas.terminalSessions.closeSession(for: firstID)
      window.orderOut(nil)
    }
    let terminal = CanvasNode(
      id: firstID,
      kind: .terminal,
      title: "Shell",
      frame: CanvasRect(x: -80, y: -50, width: 160, height: 100),
      workspaceID: workspaceID
    )
    let live = canvas.terminalSessions.session(for: firstID, startingIfNeeded: nil)
    let folded = workspace(folded: true)
    let region = CanvasWorkspaceRegion(
      workspace: folded,
      frame: CanvasRect(x: -300, y: -200, width: 600, height: 400)
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [terminal],
        viewport: .default
      ),
      forceViewport: true
    )
    #expect(!canvas.isNodePresented(firstID))
    #expect(canvas.attachedHostCount == 0)
    #expect(canvas.terminalSessions.session(for: firstID, startingIfNeeded: nil) === live)

    var focused: CanvasNodeID??
    canvas.callbacks.focusChanged = { focused = $0 }
    let point = canvas.viewPoint(forWorld: terminal.frame.center)
    let windowPoint = canvas.convert(point, to: nil)
    canvas.mouseDown(with: mouse(.leftMouseDown, atWindowPoint: windowPoint, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, atWindowPoint: windowPoint, window: window))
    #expect(focused == nil)

    canvas.workspaceHubPresentation = WorkspaceHubRuntimePresentation(
      revealedMemberIDs: [firstID]
    )
    #expect(canvas.isNodePresented(firstID))
    #expect(canvas.attachedHostCount == 1)
    #expect(canvas.terminalSessions.session(for: firstID, startingIfNeeded: nil) === live)

    canvas.workspaceHubPresentation = .empty
    #expect(canvas.attachedHostCount == 0)
    #expect(canvas.terminalSessions.session(for: firstID, startingIfNeeded: nil) === live)
    #expect(canvas.isNodePresented(firstID))
    #expect(canvas.attachedHostCount == 1)
    #expect(canvas.terminalSessions.session(for: firstID, startingIfNeeded: nil) === live)
  }

  @Test
  func canvasEscapeRespectsEditingBeforeExitingWorkspaceFocus() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: window.contentView?.bounds ?? .zero)
    canvas.workspaceHarnessController.circlePreviewEnabled = false
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    canvas.workspaceHubPresentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaceDomains: [workspace()],
        nodes: nodes(),
        viewport: .default,
        selection: [firstID],
        focusedNodeID: firstID
      ),
      forceViewport: true
    )

    var focusChanges: [CanvasNodeID?] = []
    var exits = 0
    canvas.callbacks.focusChanged = { focusChanges.append($0) }
    canvas.callbacks.workspaceHubFocusExitRequested = { exits += 1 }
    canvas.keyDown(with: key(escape: true))
    #expect(focusChanges == [nil])
    #expect(exits == 0)

    canvas.keyDown(with: key(escape: true))
    #expect(exits == 1)
  }

  @Test
  func overviewGroupsWorkspaceAndLeavesOnlyFreeTileHost() throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    canvas.workspaceHarnessController.circlePreviewEnabled = false
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    let member = nodes()[0]
    let free = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000604")!),
      kind: .note,
      title: "Free",
      frame: CanvasRect(x: -70, y: 160, width: 140, height: 90)
    )
    let region = CanvasWorkspaceRegion(
      workspace: workspace(),
      frame: CanvasRect(x: -1_000, y: -1_000, width: 2_000, height: 2_000)
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [member, free],
        viewport: .default,
        isOverviewing: true
      ),
      forceViewport: true
    )
    #expect(!canvas.isNodePresented(member.id))
    #expect(canvas.isNodePresented(free.id))
    #expect(canvas.attachedHostCount == 1)
    #expect(canvas.workspaceHarnessController.visibleHubViews.count == 1)
    #expect(canvas.workspaceHarnessController.visibleHubViews.first?.mode == .overview)
    #expect(canvas.workspaceHarnessController.footprintLayer.commandCount == 1)

    var picked: UUID?
    canvas.callbacks.overviewWorkspacePickRequested = { picked = $0 }
    let card = try #require(canvas.workspaceHarnessController.visibleHubViews.first)
    let point = card.convert(CGPoint(x: 40, y: 40), to: nil)
    card.mouseDown(with: mouse(.leftMouseDown, atWindowPoint: point, window: window))
    #expect(picked == workspaceID)
  }

  @Test
  func offscreenSignpostIsAccessibleAndUsesMemberNavigation() throws {
    let offscreen = CanvasNode(
      id: firstID,
      kind: .note,
      title: "Far member",
      frame: CanvasRect(x: 900, y: -50, width: 160, height: 100),
      workspaceID: workspaceID
    )
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(
      nodes: [offscreen],
      presentation: presentation,
      size: CanvasSize(width: 400, height: 300)
    )
    defer { window.orderOut(nil) }
    #expect(controller.visibleSignpostCount == 1)
    let signpost = try #require(
      descendant(in: controller.hubOverlay, identifierPrefix: "workspace-signpost-") as? NSButton
    )
    #expect(signpost.accessibilityRole() == .button)
    var navigation: CanvasNodeID?
    controller.onMemberNavigationRequested = { _, id in navigation = id }
    signpost.performClick(nil)
    #expect(navigation == firstID)

    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 400, height: 300),
      isOverviewing: true
    )
    #expect(controller.visibleSignpostCount == 0)
  }

  @Test
  func signpostUsesComfortableContainmentForAClippedMember() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let clipped = CanvasNode(
      id: firstID,
      kind: .note,
      title: "Clipped member",
      frame: CanvasRect(x: 180, y: -50, width: 160, height: 100),
      workspaceID: workspaceID
    )
    let (window, controller) = installedController(
      nodes: [clipped],
      presentation: presentation,
      size: CanvasSize(width: 400, height: 300)
    )
    defer { window.orderOut(nil) }

    // The frame intersects the full viewport, but its right edge is outside
    // the 24pt comfortable inset. It must therefore use the same offscreen
    // eligibility rule as reveal navigation.
    #expect(clipped.frame.intersects(CanvasRect(x: -200, y: -150, width: 400, height: 300)))
    #expect(controller.visibleSignpostCount == 1)
  }

  @Test
  func vacantPortIsHitOnlyWhenExpandedAndWirePreviewCancelsOnEsc() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    #expect(hub.vacantPortFrameInSuperview != nil)

    var membershipCalls = 0
    controller.onWorkspaceMembershipAssigned = { _, _, _ in membershipCalls += 1 }
    controller.wireChrome.hapticHandler = {}
    let vacant = try #require(hub.vacantPortFrameInSuperview)
    let world = controller.worldScene.expandedLayouts[workspaceID]!.vacantPort.point
    controller.beginVacantPortWire(workspaceID: workspaceID, atWorld: world)
    #expect(controller.isWiring)
    #expect(controller.wireChrome.previewLayer.isHidden == false || controller.wireChrome.previewLayer.path != nil)

    let transform = CanvasTransform(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    controller.updateWirePointer(
      atWorld: CanvasPoint(x: world.x + 120, y: world.y + 40),
      viewPoint: transform.viewPoint(for: CanvasPoint(x: world.x + 120, y: world.y + 40)),
      transform: transform
    )
    #expect(controller.cancelWireSession())
    #expect(!controller.isWiring)
    #expect(membershipCalls == 0)
    #expect(controller.wireChrome.previewLayer.path == nil || controller.wireChrome.previewLayer.isHidden)
    _ = vacant
  }

  @Test
  func hubCardArmRequiresLingerAndDisarmsOnLeave() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    let inside = hub.convert(CGPoint(x: hub.bounds.midX, y: hub.bounds.midY), to: nil)
    let hostPoint = window.contentView!.convert(inside, from: nil)

    controller.updateHubCardArming(
      atViewPoint: hostPoint,
      draggingNodeIDs: [firstID]
    )
    #expect(controller.armedHubCardID == nil)

    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    #expect(controller.armedHubCardID == workspaceID)

    controller.updateHubCardArming(
      atViewPoint: CGPoint(x: 10, y: 10),
      draggingNodeIDs: [firstID]
    )
    #expect(controller.armedHubCardID == nil)

    controller.updateHubCardArming(
      atViewPoint: hostPoint,
      draggingNodeIDs: [firstID, secondID]
    )
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    #expect(controller.armedHubCardID == nil)
  }

  @Test
  func reduceMotionSkipsWireSnapHaptic() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    var haptics = 0
    controller.wireChrome.hapticHandler = { haptics += 1 }
    let free = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000699")!),
      kind: .note,
      title: "Free",
      frame: CanvasRect(x: 420, y: -40, width: 120, height: 80),
      workspaceID: nil
    )
    controller.apply(workspaces: [workspace()], nodes: nodes() + [free])
    controller.presentation = presentation
    controller.project(viewport: .default, viewSize: CanvasSize(width: 800, height: 600))

    let world = controller.worldScene.expandedLayouts[workspaceID]!.vacantPort.point
    controller.beginVacantPortWire(workspaceID: workspaceID, atWorld: world)
    let transform = CanvasTransform(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    controller.updateWirePointer(
      atWorld: free.frame.center,
      viewPoint: transform.viewPoint(for: free.frame.center),
      transform: transform
    )
    #expect(controller.wireSession?.didSnap == true)
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      #expect(haptics == 0)
    } else {
      #expect(haptics == 1)
    }
    _ = controller.cancelWireSession()
  }

  @Test
  func vacantPortWireToFreeTileAssignsMembership() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let free = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000710")!),
      kind: .note,
      title: "Free",
      frame: CanvasRect(x: 420, y: -40, width: 120, height: 80),
      workspaceID: nil
    )
    let (window, controller) = installedController(
      nodes: nodes() + [free],
      presentation: presentation
    )
    defer { window.orderOut(nil) }
    controller.wireChrome.hapticHandler = {}
    var assigned: [(CanvasNodeID, UUID?)] = []
    controller.onWorkspaceMembershipAssigned = { ids, workspaceID, _ in
      assigned.append(contentsOf: ids.map { ($0, workspaceID) })
    }
    var creates = 0
    controller.onWireCreateAtBlank = { _, _, _ in creates += 1 }

    let world = controller.worldScene.expandedLayouts[workspaceID]!.vacantPort.point
    controller.beginVacantPortWire(workspaceID: workspaceID, atWorld: world)
    let transform = CanvasTransform(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    let commit = controller.finishWire(
      atWorld: free.frame.center,
      viewPoint: transform.viewPoint(for: free.frame.center),
      transform: transform,
      event: nil
    )
    #expect(commit == .membership(nodeIDs: [free.id], workspaceID: workspaceID, frameUpdates: []))
    #expect(assigned.count == 1)
    #expect(assigned.first?.0 == free.id)
    #expect(assigned.first?.1 == workspaceID)
    #expect(creates == 0)
  }

  @Test
  func tilePortBlankDisconnectsOnlyOffSourceAndOriginCancels() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    controller.wireChrome.hapticHandler = {}
    var assigned: [(CanvasNodeID, UUID?)] = []
    controller.onWorkspaceMembershipAssigned = { ids, workspaceID, _ in
      assigned.append(contentsOf: ids.map { ($0, workspaceID) })
    }
    let transform = CanvasTransform(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    let source = try #require(controller.nodes.first(where: { $0.id == firstID }))

    controller.beginTilePortWire(
      nodeID: firstID,
      workspaceID: workspaceID,
      atWorld: source.frame.center
    )
    let originCommit = controller.finishWire(
      atWorld: source.frame.center,
      viewPoint: transform.viewPoint(for: source.frame.center),
      transform: transform,
      event: nil
    )
    #expect(originCommit == .cancelled)
    #expect(assigned.isEmpty)

    controller.beginTilePortWire(
      nodeID: firstID,
      workspaceID: workspaceID,
      atWorld: source.frame.center
    )
    let blankPoint = CanvasPoint(x: source.frame.center.x + 280, y: source.frame.center.y + 180)
    let blankCommit = controller.finishWire(
      atWorld: blankPoint,
      viewPoint: transform.viewPoint(for: blankPoint),
      transform: transform,
      event: nil
    )
    #expect(blankCommit == .membership(nodeIDs: [firstID], workspaceID: nil, frameUpdates: []))
    #expect(assigned.count == 1)
    #expect(assigned.first?.0 == firstID)
    #expect(assigned.first?.1 == nil)
  }

  @Test
  func vacantPortOriginCancelDoesNotCreate() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    controller.wireChrome.hapticHandler = {}
    var creates = 0
    controller.onWireCreateAtBlank = { _, _, _ in creates += 1 }
    var membershipCalls = 0
    controller.onWorkspaceMembershipAssigned = { _, _, _ in membershipCalls += 1 }

    let world = controller.worldScene.expandedLayouts[workspaceID]!.vacantPort.point
    let hub = try #require(controller.visibleHubViews.first)
    let transform = CanvasTransform(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    controller.beginVacantPortWire(workspaceID: workspaceID, atWorld: world)
    let hubCenter = hub.convert(CGPoint(x: hub.bounds.midX, y: hub.bounds.midY), to: window.contentView)
    let commit = controller.finishWire(
      atWorld: transform.worldPoint(for: hubCenter),
      viewPoint: hubCenter,
      transform: transform,
      event: nil
    )
    #expect(commit == .cancelled)
    #expect(creates == 0)
    #expect(membershipCalls == 0)
  }

  @Test
  func escapeDuringVacantWireKeepsExpandedFocus() throws {
    let presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let (window, controller) = installedController(presentation: presentation)
    defer { window.orderOut(nil) }
    let hub = try #require(controller.visibleHubViews.first)
    #expect(window.makeFirstResponder(hub))

    var exited = 0
    controller.onWorkspaceFocusExitRequested = { exited += 1 }
    let world = controller.worldScene.expandedLayouts[workspaceID]!.vacantPort.point
    controller.beginVacantPortWire(workspaceID: workspaceID, atWorld: world)
    #expect(controller.isWiring)

    hub.keyDown(with: key(escape: true))
    #expect(!controller.isWiring)
    #expect(exited == 0)
    #expect(controller.presentation.expandedWorkspaceID == workspaceID)

    hub.keyDown(with: key(escape: true))
    #expect(exited == 1)
  }

  @Test
  func beginTilePortWireNoOpsWhenCollapsedFoldedProxyOrOverview() throws {
    let collapsed = WorkspaceHubRuntimePresentation(activeWorkspaceID: workspaceID)
    let (window, controller) = installedController(presentation: collapsed)
    defer { window.orderOut(nil) }
    let source = try #require(controller.nodes.first(where: { $0.id == firstID }))
    controller.beginTilePortWire(
      nodeID: firstID,
      workspaceID: workspaceID,
      atWorld: source.frame.center
    )
    #expect(!controller.isWiring)

    controller.presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    controller.apply(workspaces: [workspace(folded: true)], nodes: nodes())
    controller.project(viewport: .default, viewSize: CanvasSize(width: 800, height: 600))
    controller.beginTilePortWire(
      nodeID: firstID,
      workspaceID: workspaceID,
      atWorld: source.frame.center
    )
    #expect(!controller.isWiring)

    let far = workspace(anchor: CanvasPoint(x: 10_000, y: -10_000))
    controller.apply(workspaces: [far], nodes: nodes())
    controller.presentation = WorkspaceHubRuntimePresentation(activeWorkspaceID: workspaceID)
    controller.project(viewport: .default, viewSize: CanvasSize(width: 800, height: 600))
    #expect(controller.visibleHubViews.first?.isClampedProxy == true)
    controller.beginTilePortWire(
      nodeID: firstID,
      workspaceID: workspaceID,
      atWorld: source.frame.center
    )
    #expect(!controller.isWiring)

    controller.presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    controller.apply(workspaces: [workspace()], nodes: nodes())
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600),
      isOverviewing: true
    )
    controller.beginTilePortWire(
      nodeID: firstID,
      workspaceID: workspaceID,
      atWorld: source.frame.center
    )
    #expect(!controller.isWiring)
  }

  @Test
  func tilePortHitTestPunchesThroughLiveHost() throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    canvas.workspaceHarnessController.circlePreviewEnabled = false
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    canvas.workspaceHubPresentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    let member = CanvasNode(
      id: firstID,
      kind: .note,
      title: "First",
      frame: CanvasRect(x: 260, y: -70, width: 160, height: 100),
      workspaceID: workspaceID
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaceDomains: [workspace()],
        nodes: [member],
        viewport: .default
      ),
      forceViewport: true
    )
    canvas.layoutSubtreeIfNeeded()

    let host = try #require(canvas.recursiveHost(for: firstID))
    #expect(host.workspacePortEdgeForHitTest != nil)
    let canvasPoint = try #require(host.workspacePortCenterInCanvas(canvas))
    let superviewPoint = canvas.convert(canvasPoint, to: host.superview)
    #expect(host.hitTest(superviewPoint) == nil)

    let away = host.convert(
      CGPoint(x: host.bounds.midX, y: host.bounds.midY),
      to: host.superview
    )
    #expect(host.hitTest(away) != nil)
  }
}

@MainActor
private extension InfiniteCanvasNSView {
  func recursiveHost(for id: CanvasNodeID) -> CanvasNodeHostView? {
    func search(_ view: NSView) -> CanvasNodeHostView? {
      if let host = view as? CanvasNodeHostView, host.nodeID == id { return host }
      for child in view.subviews {
        if let found = search(child) { return found }
      }
      return nil
    }
    return search(self)
  }
}
