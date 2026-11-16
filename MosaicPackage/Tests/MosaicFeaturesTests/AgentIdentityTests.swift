import AppKit
import ComposableArchitecture
import CustomDump
import MosaicCanvas
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicFeatures

@MainActor @Suite(.serialized) struct AgentIdentityTests {
  @Test func identityPickerIsModalAndCancellationCreatesNothing() async {
    var state = AppFeature.State()
    state.roomID = UUID()
    let store = TestStore(initialState: state) { AppFeature() }
    await store.send(.agentIdentityRequested(at: .zero)) {
      $0.agentIdentityPlacement = .zero
      $0.canvas.suspendsTaskInputFocus = true
    }
    #expect(store.state.isModalSheetPresented)
    await store.send(.newItemTapped(at: .zero))
    await store.send(.agentIdentityCancelled) {
      $0.agentIdentityPlacement = nil
      $0.canvas.suspendsTaskInputFocus = false
    }
    #expect(!store.state.isModalSheetPresented)
  }

  @Test func creationDiscoveryAndDuplicationKeepTheChosenIdentity() throws {
    let profile = AgentProfile.examples[1]
    let content = AgentTileConfiguration(tool: .claude, profile: profile).contentValue
    let store = Store(initialState: CanvasFeature.State(nodes: [], viewport: .default)) {
      CanvasFeature()
    } withDependencies: { $0.uuid = .incrementing }
    store.send(.createTile(kind: .agent, at: .zero, content: content))
    let original = try #require(store.nodes.first)
    expectNoDifference(original.title, "Reviewer")
    expectNoDifference(original.agentConfiguration?.profile, profile)
    let session = UUID()
    store.send(.bindHostedAgent(original.id, AgentTileConfiguration(tool: .claude, sessionID: session)))
    expectNoDifference(store.nodes[id: original.id]?.agentConfiguration?.profile, profile)
    expectNoDifference(store.nodes[id: original.id]?.agentConfiguration?.sessionID, session)
    store.send(.cloneTile(original.id, edge: .right))
    let clone = try #require(store.nodes.last)
    #expect(clone.id != original.id)
    expectNoDifference(clone.agentConfiguration?.profile, profile)
    #expect(clone.agentConfiguration?.sessionID == nil)
  }

  @Test func claudeMenuOpensIdentityChoiceBeforeCreatingATile() {
    let store = Store(initialState: CanvasFeature.State(nodes: [], viewport: .default)) { CanvasFeature() }
    let controller = CanvasWorkspaceViewController(store: store, terminalSessions: TerminalSessionStore())
    var choice: CanvasPoint?
    controller.onChooseAgentIdentity = { choice = $0 }
    controller.handleCreateMenuSelection("mosaic.agent.claude", at: CanvasPoint(x: 50, y: 100))
    expectNoDifference(choice, CanvasPoint(x: 50, y: 100))
    #expect(store.nodes.isEmpty)
  }

  @Test func pickerSelectsReusesRegeneratesAndCancelsDrafts() throws {
    _ = NSApplication.shared
    var submitted: AgentProfile?
    var cancelled = false
    let picker = AgentIdentityPickerViewController(theme: .standard, profiles: AgentProfile.examples,
      onSubmit: { submitted = $0 }, onCancel: { cancelled = true })
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 900),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = picker
    picker.view.frame = NSRect(x: 0, y: 0, width: 900, height: 900)
    window.layoutIfNeeded()
    picker.view.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }
    let face = picker.draftFaceForTesting
    expectNoDifference(face.profile, AgentProfile.examples[0])
    #expect(face.bounds.width > 0 && face.bounds.height > 0)
    try export(picker.view, named: "identity-builder")
    // Working instructions stay folded until asked for, and unfolding must not
    // drop what the draft already carries.
    let instructionsScroll = try #require(descendants(picker.view).compactMap { $0 as? NSScrollView }
      .first { $0.documentView is NSTextView })
    #expect(instructionsScroll.isHidden)
    let toggle = try #require(descendants(picker.view).compactMap { $0 as? MosaicButton }
      .first { $0.title.contains("Working instructions") })
    toggle.onActivate?()
    picker.view.layoutSubtreeIfNeeded()
    #expect(!instructionsScroll.isHidden)
    #expect((instructionsScroll.documentView as? NSTextView)?.string == AgentProfile.examples[0].instructions)
    try export(picker.view, named: "identity-instructions")
    toggle.onActivate?()
    picker.view.layoutSubtreeIfNeeded()
    #expect(instructionsScroll.isHidden)
    try chooseIdentity(1, in: picker)
    expectNoDifference(face.profile, AgentProfile.examples[1])
    picker.view.layoutSubtreeIfNeeded()
    try export(picker.view, named: "identity-reviewer")
    picker.confirmButton?.onActivate?()
    expectNoDifference(submitted, AgentProfile.examples[1])
    submitted = nil
    try chooseIdentity(AgentProfile.examples.count, in: picker)
    #expect(picker.confirmButton?.isEnabled == false)
    let fresh = try #require(face.profile)
    #expect(!AgentProfile.examples.contains { $0.id == fresh.id })
    let shuffle = try #require(descendants(picker.view).compactMap { $0 as? MosaicButton }
      .first { $0.title == "Shuffle" })
    shuffle.onActivate?()
    expectNoDifference(face.profile?.id, fresh.id)
    #expect(face.profile?.avatarSeed != fresh.avatarSeed)
    // The seed is the face's only input, so it is a field and not a label:
    // typing one draws that face.
    let seedField = picker.seedFieldForTesting
    seedField.insertCharacters("amber-123")
    expectNoDifference(face.profile?.avatarSeed, seedField.value)
    #expect(seedField.value.contains("amber-123"))
    // The seed that generated the face is legible, not hidden.
    let seedText = try #require(descendants(picker.view).compactMap { $0 as? NSTextField }
      .first { $0.stringValue == seedField.value && $0.isEditable })
    #expect(seedText.font?.fontDescriptor.symbolicTraits.contains(.monoSpace) == true)
    picker.cancel()
    #expect(cancelled)
    #expect(submitted == nil)
  }

  private func descendants(_ view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants($0) }
  }

  /// Saved identities are pills, so choosing one is choosing a capsule.
  private func chooseIdentity(_ index: Int, in picker: AgentIdentityPickerViewController) throws {
    let pills = descendants(picker.view).compactMap { $0 as? AgentIdentityPill }
    let pill = try #require(pills.first { $0.tag == index })
    pill.sendAction(pill.action, to: pill.target)
  }

  @Test func legacyPickerUsesCurrentArtworkAndOnlyOutsideClicksDismiss() throws {
    _ = NSApplication.shared
    let raw = #"{"id":"00000000-0000-4000-8000-000000000101","name":"Builder","instructions":"Build","avatarSeed":"hello","avatarRecipe":1}"#
    let old = try JSONDecoder().decode(AgentProfile.self, from: Data(raw.utf8))
    var submitted: AgentProfile?
    var cancelled = false
    let picker = AgentIdentityPickerViewController(theme: .standard, profiles: [old],
      onSubmit: { submitted = $0 }, onCancel: { cancelled = true })
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 900, height: 800),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = picker
    picker.view.frame = .init(x: 0, y: 0, width: 900, height: 800)
    window.layoutIfNeeded()
    picker.view.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }
    let face = picker.draftFaceForTesting
    expectNoDifference(face.profile, old)
    #expect(!descendants(picker.view).compactMap { $0 as? MosaicButton }
      .contains { $0.title == "Update artwork" })
    let host = try #require(picker.view as? MosaicSheetHostView)
    let panel = try #require(host.panel)
    let targets = [
      face.convert(NSPoint(x: face.bounds.midX, y: face.bounds.midY), to: host),
      panel.convert(NSPoint(x: 8, y: panel.bounds.midY), to: host),
    ]
    for target in targets {
      let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
        location: host.convert(target, to: nil), modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
      let hit = try #require(host.hitTest(host.convert(target, to: host.superview)))
      hit.mouseDown(with: event)
      #expect(!cancelled)
      #expect(submitted == nil)
    }
    try export(picker.view, named: "identity-current")
    let outside = NSPoint(x: 8, y: 8)
    let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
      location: host.convert(outside, to: nil), modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    try #require(host.hitTest(host.convert(outside, to: host.superview))).mouseDown(with: event)
    #expect(cancelled)
    #expect(submitted == nil)
  }

  @Test func tilePickerLoadsItsSnapshotAndAppliesStyleAndColor() throws {
    _ = NSApplication.shared
    var snapshot = AgentProfile.examples[0]
    snapshot.name = "My research"
    snapshot.faceStyle = .cat
    snapshot.color = .orange
    let node = CanvasNode(kind: .note, title: "Notes", frame: .zero, content: "Keep this", profile: snapshot)
    var submitted: AgentProfile?
    let picker = AgentIdentityPickerViewController(theme: .standard, profiles: AgentProfile.examples,
      tile: node, onSubmit: { submitted = $0 }, onCancel: {})
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 800),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = picker
    picker.view.frame = NSRect(x: 0, y: 0, width: 900, height: 800)
    window.layoutIfNeeded()
    picker.view.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }
    let face = picker.draftFaceForTesting
    expectNoDifference(face.profile, snapshot)
    // A face is chosen on the picture: the well is the control. Six families
    // stand in one lineup at the draft's seed, and exactly one is current.
    let cards = descendants(picker.view).compactMap { $0 as? AgentFaceCard }
    #expect(cards.count == RobotFaceStyle.allCases.count)
    #expect(cards.filter { $0.state == .on }.count == 1)
    let satellite = try #require(cards.first { $0.caption == "Satellite" })
    satellite.sendAction(satellite.action, to: satellite.target)
    let teal = try #require(descendants(picker.view).compactMap { $0 as? AccentSwatchButton }
      .first { $0.accent == .teal })
    teal.sendAction(teal.action, to: teal.target)
    picker.confirmButton?.onActivate?()
    snapshot.faceStyle = .satellite
    snapshot.color = .teal
    expectNoDifference(submitted, snapshot)
    #expect(descendants(picker.view).compactMap { $0 as? NSTextView }.isEmpty)
    window.layoutIfNeeded()
    picker.view.layoutSubtreeIfNeeded()
    try export(picker.view, named: "tile-profile-picker")
  }

  /// The sheet's chrome follows the appearance; a profile's color does not, so
  /// the same identity reads the same in both. Opt into PNGs with
  /// `MOSAIC_IDENTITY_PREVIEW_DIR`.
  @Test func pickerKeepsIdentityColorsInBothAppearances() throws {
    _ = NSApplication.shared
    for name in [NSAppearance.Name.darkAqua, .aqua] {
      let appearance = try #require(NSAppearance(named: name))
      let picker = AgentIdentityPickerViewController(theme: .standard, profiles: AgentProfile.examples,
        onSubmit: { _ in }, onCancel: {})
      let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 900),
        styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = appearance
      window.contentViewController = picker
      picker.view.frame = NSRect(x: 0, y: 0, width: 900, height: 900)
      window.layoutIfNeeded()
      picker.view.layoutSubtreeIfNeeded()
      defer { window.orderOut(nil) }
      #expect(picker.draftFaceForTesting.profile == AgentProfile.examples[0])
      try export(picker.view, named: "identity-\(name.rawValue)")
    }
  }

  private func export(_ view: NSView, named name: String) throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_IDENTITY_PREVIEW_DIR"] else { return }
    let url = URL(fileURLWithPath: directory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    try #require(rep.representation(using: .png, properties: [:]))
      .write(to: url.appendingPathComponent(name + ".png"))
  }
}
