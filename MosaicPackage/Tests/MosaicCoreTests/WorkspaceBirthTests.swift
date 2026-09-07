import Foundation
import Testing

@testable import MosaicCore

@Suite
struct WorkspaceBirthTests {
  @Test
  func hubFramePrefersLeftTopAligned() throws {
    let selection = [
      CanvasRect(x: 200, y: 100, width: 120, height: 80),
      CanvasRect(x: 340, y: 140, width: 120, height: 80),
    ]
    let frame = try #require(WorkspaceBirth.hubFrame(selection: selection))
    let union = selection[0].union(selection[1])
    #expect(frame.maxX == union.minX - ExpandedWorkspaceLayout.frontColumnGutter)
    #expect(frame.minY == union.minY)
    #expect(frame.size == ExpandedWorkspaceLayout.minimumSize)
  }

  @Test
  func hubFrameFallsBackWhenLeftIsOccupied() throws {
    let selection = [CanvasRect(x: 200, y: 100, width: 100, height: 80)]
    let left = CanvasRect(
      x: 200 - ExpandedWorkspaceLayout.frontColumnGutter - ExpandedWorkspaceLayout.minimumSize.width,
      y: 100,
      width: ExpandedWorkspaceLayout.minimumSize.width,
      height: ExpandedWorkspaceLayout.minimumSize.height
    )
    let frame = try #require(
      WorkspaceBirth.hubFrame(selection: selection, occupied: [left])
    )
    let union = selection[0]
    #expect(frame.minX == union.minX)
    #expect(frame.maxY == union.minY - ExpandedWorkspaceLayout.frontColumnGutter)
  }
}
