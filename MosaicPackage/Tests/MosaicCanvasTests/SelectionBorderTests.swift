import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Selected = 2px accent. Dark plates also take the 12% wash; light keeps
/// the white paper. Live/focused uses the same plate chrome; the outer halo
/// is a CALayer on the host so zoom does not add a second NSView into the
/// scaled content tree.
@MainActor
@Suite(.serialized)
struct SelectionBorderTests {
  private let node = CanvasNode(
    kind: .note,
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
  )

  private func layer(named name: String, from view: NSView) -> CALayer? {
    func search(_ layer: CALayer?) -> CALayer? {
      guard let layer else { return nil }
      if layer.name == name { return layer }
      return layer.sublayers?.lazy.compactMap(search).first
    }
    return search(view.layer)
  }

  @Test func noteSelectionShowsTheAccentAtEveryNonLiveTier() {
    let view = NoteNodeView(node: node, tier: .preview, theme: .standard)
    view.appearance = NSAppearance(named: .darkAqua)
    for tier in [NodeRenderTier.thumbnail, .preview] {
      view.apply(node: node, tier: tier, theme: .standard, isSelected: false)
      let unselectedColor = view.layer?.borderColor
      let unselectedFill = view.layer?.backgroundColor
      #expect(view.layer?.borderWidth == 1)

      view.apply(node: node, tier: tier, theme: .standard, isSelected: true)
      #expect(view.layer?.borderWidth == 2, "selection reads at full strength in \(tier)")
      #expect(
        view.layer?.borderColor != unselectedColor,
        "the selected border is the accent, not the resting border, in \(tier)"
      )
      #expect(
        view.layer?.backgroundColor != unselectedFill,
        "selected tiles carry the 12% plate wash in \(tier) dark"
      )
    }
  }

  @Test func lightSelectionKeepsTheWhitePlate() {
    let view = NoteNodeView(node: node, tier: .preview, theme: .standard)
    view.appearance = NSAppearance(named: .aqua)
    view.apply(node: node, tier: .preview, theme: .standard, isSelected: false)
    let unselectedFill = view.layer?.backgroundColor
    view.apply(node: node, tier: .preview, theme: .standard, isSelected: true)
    #expect(view.layer?.borderWidth == 2)
    #expect(
      view.layer?.backgroundColor == unselectedFill,
      "light selected tiles keep the white paper; the 2px ring speaks selection"
    )
  }

  @Test func liveFocusUsesSelectedChromeEvenWhenUnselected() {
    let view = NoteNodeView(node: node, tier: .preview, theme: .standard)
    view.apply(node: node, tier: .preview, theme: .standard, isSelected: false)
    #expect(view.layer?.borderWidth == 1)

    view.apply(node: node, tier: .live, theme: .standard, isSelected: false)
    #expect(view.layer?.borderWidth == 2)
    #expect(
      layer(named: MosaicSelectionChrome.haloLayerName, from: view) == nil,
      "the focus halo is not clipped inside the tile"
    )
  }

  @Test func hostDrawsTheFocusHaloOnlyWhenLive() {
    let factory = DefaultCanvasNodeContentFactory()
    let host = CanvasNodeHostView(node: node, tier: .preview, contentFactory: factory)
    host.frame = NSRect(x: 0, y: 0, width: 240, height: 160)
    host.update(node: node, tier: .preview, isSelected: true, zoom: 1)
    #expect(host.focusHaloLayer == nil)

    host.update(node: node, tier: .live, isSelected: true, zoom: 1)
    let halo = host.focusHaloLayer
    #expect(halo != nil)
    #expect(halo?.borderWidth == MosaicSelectionChrome.haloSpread)
    #expect(
      halo?.cornerRadius
        == MosaicTheme.standard.cornerRadiusMedium + MosaicSelectionChrome.haloSpread,
      "halo outer radius is tile radius + spread so the rings nest"
    )

    host.update(node: node, tier: .preview, isSelected: true, zoom: 1)
    #expect(host.focusHaloLayer == nil)
  }

  @Test func textTilePlateUsesTheSameRadiusAsTheHalo() {
    let text = CanvasNode(
      kind: .text,
      title: "Text",
      frame: CanvasRect(x: 0, y: 0, width: 180, height: 38),
      content: "Like the wind!"
    )
    let view = TextNodeView(node: text, tier: .live, theme: .standard)
    #expect(view.layer?.cornerRadius == MosaicTheme.standard.cornerRadiusMedium)

    let factory = DefaultCanvasNodeContentFactory()
    let host = CanvasNodeHostView(node: text, tier: .live, contentFactory: factory)
    host.frame = NSRect(x: 0, y: 0, width: 180, height: 38)
    host.update(node: text, tier: .live, isSelected: true, zoom: 1)
    #expect(
      host.focusHaloLayer?.cornerRadius
        == MosaicTheme.standard.cornerRadiusMedium + MosaicSelectionChrome.haloSpread
    )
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
