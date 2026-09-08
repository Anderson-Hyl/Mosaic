import AppKit
import MosaicCore

/// Tour artwork has its own camera and staging. At 660pt, a crop of the
/// website's full room makes the content illegible and cuts neighbouring hubs.
/// These are still native canvas tiles, memberships and attention projections.
extension MarketingShot {
  var isTour: Bool { usage == "tour" }

  var tourWorkspaces: [CanvasWorkspace]? {
    switch self {
    case .tourGround:
      [tourHub(id: MarketingID.payments, name: "Payments", x: 106, y: 206, accent: .blue)]
    case .tourWaiting:
      [
        tourHub(id: MarketingID.payments, name: "Payments", x: 106, y: 158, accent: .blue),
        tourHub(
          id: MarketingID.release, name: "Release", x: 106, y: 310, accent: .green, folded: true),
      ]
    case .tourBeside, .tourGlance: []
    default: nil
    }
  }

  func tourNodes(in scene: MarketingScene) -> [CanvasNode]? {
    switch self {
    case .tourGround:
      var note = tourTile(scene.notePayments, x: 232, y: 236, width: 384, height: 134)
      note.content = "24 hours. No duplicate retries.\n\nAgreed with Ana · ready to ship."
      return [
        tourTile(scene.grokPayments, x: 232, y: 42, width: 384, height: 172),
        note,
      ]
    case .tourWaiting:
      return [
        tourTile(scene.grokPayments, x: 232, y: 80, width: 384, height: 188),
        // The second ask remains in its folded hub, just as in the live app.
        tourTile(scene.grokRelease, x: 232, y: 290, width: 384, height: 90),
      ]
    case .tourBeside:
      var conversation = tourTile(scene.grokPayments, x: 32, y: 32, width: 384, height: 172)
      conversation.workspaceID = nil
      var diff = tourTile(scene.gitPayments, x: 32, y: 110, width: 592, height: 232)
      diff.workspaceID = nil
      var note = tourTile(scene.notePayments, x: 32, y: 248, width: 208, height: 120)
      note.workspaceID = nil
      note.content = "24h approved.\nReady to ship."
      return [conversation, diff, note]
    case .tourGlance:
      let sources = [scene.grokPayments, scene.gitPayments, scene.meetingNote, scene.grokRelease]
      // Native overview source is captured at 440×288 before being placed on
      // the artboard. This is its camera, not a resized full-room screenshot.
      let origins: [(Double, Double)] = [(130, 96), (346, 96), (130, 216), (346, 216)]
      return zip(sources, origins).map { source, origin in
        var node = tourTile(source, x: origin.0, y: origin.1, width: 184, height: 90)
        node.workspaceID = nil
        return node
      }
    default: return nil
    }
  }

  var tourPaymentsScreen: String {
    if self == .tourBeside {
      return """
        grok> shorten the retry window

        72h → 24h. No duplicate retries.
        The patch is ready for review.

        """
    }
    if self == .tourWaiting {
      return """
        grok> one decision before I continue

        Use a 24-hour retry window?
        Duplicates will be skipped.

        [y] apply   [d] inspect the diff

        >
        """
    }
    return """
      grok> tighten the retry policy

      Updated the window to 24 hours.
      Duplicate deliveries are skipped.

      Ready for your review.
      """
  }

  private func tourTile(_ source: CanvasNode, x: Double, y: Double, width: Double, height: Double)
    -> CanvasNode
  {
    var node = source
    node.frame = CanvasRect(x: x - 330, y: y - 206, width: width, height: height)
    return node
  }

  private func tourHub(
    id: UUID, name: String, x: Double, y: Double, accent: WorkspaceAccent, folded: Bool = false
  ) -> CanvasWorkspace {
    CanvasWorkspace(
      id: id, name: name, anchor: CanvasPoint(x: x - 330, y: y - 206),
      accent: accent, isFolded: folded
    )
  }
}
