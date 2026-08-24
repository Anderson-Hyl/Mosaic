import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct CurrentRoomPillTests {
  @Test
  func anUnpinnedRoomHidesThePin() {
    let pill = CurrentRoomPill(frame: .zero)
    pill.title = "Lab"
    pill.tint = nil
    #expect(pill.showsPinForTesting == false)
  }

  @Test
  func aPinnedRoomShowsThePin() {
    let pill = CurrentRoomPill(frame: .zero)
    pill.title = "Lab"
    pill.tint = WorkspaceAccent.orange.rgba
    #expect(pill.showsPinForTesting == true)
    pill.tint = nil
    #expect(pill.showsPinForTesting == false)
  }

  @Test
  func plateMatchesControlHeight() {
    let pill = CurrentRoomPill(frame: .zero)
    pill.title = "Lab"
    pill.translatesAutoresizingMaskIntoConstraints = false
    #expect(abs(pill.fittingSize.height - MosaicTheme.standard.controlHeight) < 0.5)
  }
}
