import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// A selected tile must read as selected — a full-strength accent border — at
/// every render tier and for every tile kind. The placeholder kinds (web,
/// agent, placeholder) once ignored selection entirely, and thumbnails did too.
@MainActor
@Suite(.serialized)
struct SelectionBorderTests {
  private let node = CanvasNode(
    kind: .note,
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
  )

  @Test func noteSelectionShowsTheAccentAtEveryNonLiveTier() {
    let view = NoteNodeView(node: node, tier: .preview, theme: .standard)
    for tier in [NodeRenderTier.thumbnail, .preview] {
      view.apply(node: node, tier: tier, theme: .standard, isSelected: false)
      let unselectedColor = view.layer?.borderColor
      #expect(view.layer?.borderWidth == 1)

      view.apply(node: node, tier: tier, theme: .standard, isSelected: true)
      #expect(view.layer?.borderWidth == 2, "selection reads at full strength in \(tier)")
      #expect(
        view.layer?.borderColor != unselectedColor,
        "the selected border is the accent, not the resting border, in \(tier)"
      )
    }
  }

  @Test func placeholderSelectionShowsTheAccent() {
    let placeholder = CanvasNode(
      kind: .web,
      title: "Web",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let view = PlaceholderNodeView(frame: .zero)
    for tier in [NodeRenderTier.thumbnail, .preview] {
      view.apply(node: placeholder, tier: tier, theme: .standard, isSelected: false)
      let unselectedColor = view.layer?.borderColor
      #expect(view.layer?.borderWidth == 1)

      view.apply(node: placeholder, tier: tier, theme: .standard, isSelected: true)
      #expect(view.layer?.borderWidth == 2, "selection reads at full strength in \(tier)")
      #expect(view.layer?.borderColor != unselectedColor)
    }
  }
}
