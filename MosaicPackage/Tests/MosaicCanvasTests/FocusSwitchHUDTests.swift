import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct FocusSwitchHUDTests {
  @Test func theHUDHidesUntilThereAreTwoCards() {
    let hud = FocusSwitchHUD(frame: .zero)
    hud.apply(items: [], theme: .standard)
    #expect(hud.isHidden)
    let one = FocusSwitchHUD.Item(
      id: CanvasNodeID(),
      title: "Shell",
      systemImage: "terminal",
      isSelected: true
    )
    hud.apply(items: [one], theme: .standard)
    #expect(hud.isHidden)
    let two = FocusSwitchHUD.Item(
      id: CanvasNodeID(),
      title: "Notes",
      systemImage: "note.text",
      isSelected: false
    )
    hud.apply(items: [one, two], theme: .standard)
    #expect(!hud.isHidden)
    #expect(hud.items.count == 2)
  }

  @Test func theSelectedCardIsTheAccessibilityValue() {
    let hud = FocusSwitchHUD(frame: .zero)
    let first = CanvasNodeID()
    let second = CanvasNodeID()
    hud.apply(
      items: [
        FocusSwitchHUD.Item(
          id: first, title: "Build", systemImage: "terminal", isSelected: false
        ),
        FocusSwitchHUD.Item(
          id: second, title: "Review", systemImage: "note.text", isSelected: true
        ),
      ],
      theme: .standard
    )
    #expect(hud.accessibilityValue() as? String == "Review")
    #expect(hud.accessibilityLabel() == "Switch tile")
  }
}
