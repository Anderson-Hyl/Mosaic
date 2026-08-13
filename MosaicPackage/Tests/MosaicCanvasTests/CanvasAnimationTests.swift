import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Focused view-level checks for snapshot-driven animation. Duration is
/// injected to zero so tests never sleep on Core Animation.
@MainActor
@Suite
struct CanvasAnimationTests {
  private func makeCanvas() -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    canvas.sceneAnimationDuration = 0
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    return (window, canvas)
  }

  private func note(at x: Double, y: Double = 0) -> CanvasNode {
    CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: x, y: y, width: 160, height: 120)
    )
  }

  @Test
  func modelInsertsAndRemovesEndWithExactGeometry() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    let a = note(at: -80)
    let b = note(at: 120)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [a],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    #expect(canvas.currentSnapshot.nodes.map(\.id) == [a.id])

    // sceneAnimationDuration stays 0 (set in makeCanvas) — model still exact.
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [a, b],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(Set(canvas.currentSnapshot.nodes.map(\.id)) == [a.id, b.id])

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [b],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.currentSnapshot.nodes.map(\.id) == [b.id])
    #expect(canvas.currentSnapshot.nodes[0].frame == b.frame)
  }

  @Test
  func frameMoveEndsOnExactWorldFrame() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    var node = note(at: -80)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )

    node.frame = CanvasRect(x: 40, y: 30, width: 160, height: 120)
    // Zero duration: final geometry is exact without waiting on Core Animation.
    #expect(canvas.sceneAnimationDuration == 0)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.currentSnapshot.nodes[0].frame == node.frame)
  }

  @Test
  func forceViewportSkipsAnimationPathButKeepsModel() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    let a = note(at: -80)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    #expect(canvas.sceneAnimationDuration == 0)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [a],
        viewport: CanvasViewport(center: CanvasPoint(x: 10, y: 10), zoom: 1.5)
      ),
      forceViewport: true
    )
    #expect(canvas.currentSnapshot.nodes.map(\.id) == [a.id])
    #expect(canvas.currentSnapshot.viewport.zoom == 1.5)
  }

  @Test
  func replacingTheWholeSceneDropsOutgoingHostsImmediately() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }
    canvas.sceneAnimationDuration = 0.22

    let outgoing = note(at: -80)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [outgoing],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    #expect(canvas.attachedHostCount == 1)

    let incoming = note(at: 120)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [incoming],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.attachedHostCount == 1)
    #expect(canvas.departingHostCount == 0)
  }

  @Test
  func emptyingTheCanvasDoesNotLeaveAGhostHost() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }
    canvas.sceneAnimationDuration = 0.22

    let outgoing = note(at: -80)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [outgoing],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.attachedHostCount == 0)
    #expect(canvas.departingHostCount == 0)
  }

  @Test
  func aLaterRoomSwitchPurgesATileThatWasStillFadingOut() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }
    canvas.sceneAnimationDuration = 0.22

    let keep = note(at: -80)
    let doomed = note(at: 120)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [keep, doomed],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [keep],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.departingHostCount == 1)

    let nextRoom = note(at: 400)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [nextRoom],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.attachedHostCount == 1)
    #expect(canvas.departingHostCount == 0)
  }

  @Test
  func aCameraMoveDropsAHostThatWasStillFadingOut() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }
    canvas.sceneAnimationDuration = 0.22

    let keep = note(at: -80)
    let doomed = note(at: 120)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [keep, doomed],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [keep],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.departingHostCount == 1)

    canvas.syncCameraHostsForTesting()
    #expect(canvas.departingHostCount == 0)
  }

  @Test
  func utf8SuffixPreservesCodePointBoundary() {
    // "café" is 5 UTF-8 bytes (é = C3 A9). A 4-byte tail must start at a
    // code-point boundary → "afé" (4 bytes), never a lone continuation byte.
    let text = "café"
    #expect(Array(text.utf8) == [0x63, 0x61, 0x66, 0xC3, 0xA9])
    let (suffix, truncated) = TerminalSessionStore.utf8Suffix(text, maxBytes: 4)
    #expect(truncated)
    #expect(suffix == "afé")
    #expect(Array(suffix.utf8) == [0x61, 0x66, 0xC3, 0xA9])

    let (whole, notTruncated) = TerminalSessionStore.utf8Suffix(text, maxBytes: 5)
    #expect(!notTruncated)
    #expect(whole == text)
  }

  /// Zero-duration stepped marquee still walks the real gesture path and
  /// requests a workspace draft for the sketched frame (grown to the region
  /// minimum when the sketch is small).
  @Test
  func demoCommandDragRequestsWorkspaceDraftWithExactFrame() async throws {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )

    var drafted: CanvasRect?
    canvas.callbacks.workspaceDraftRequested = { rect in
      drafted = rect
    }

    let start = CanvasPoint(x: 100, y: 100)
    let end = CanvasPoint(x: 400, y: 320)
    let ok = await canvas.demoSynthesizeCommandDragMarquee(
      from: start,
      to: end,
      duration: 0,
      dragSteps: 2
    )
    #expect(ok)
    let rect = try #require(drafted)
    #expect(rect.minX == 100)
    #expect(rect.minY == 100)
    #expect(rect.width == 300)
    #expect(rect.height == 220)
  }
}
