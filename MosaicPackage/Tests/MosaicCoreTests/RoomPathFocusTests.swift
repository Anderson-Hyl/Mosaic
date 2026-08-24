import Foundation
import Testing

@testable import MosaicCore

@MainActor
@Test
func pathFocusPrefersAWorkspaceRelativeName() {
  let focus = RoomPathFocus.make(
    path: "/Users/me/src/App.swift",
    relativeTo: ["/Users/me", "/Users/me/other"],
    sourceTileID: CanvasNodeID()
  )
  #expect(focus?.displayName == "src/App.swift")
  #expect(focus?.path == "/Users/me/src/App.swift")
}

@MainActor
@Test
func pathFocusFallsBackToTheLastComponentOutsideKnownRoots() {
  #expect(
    RoomPathFocus.displayName(for: "/tmp/scratch.txt", relativeTo: ["/Users/me"])
      == "scratch.txt"
  )
}

@MainActor
@Test
func pathFocusIgnoresBlankPaths() {
  #expect(RoomPathFocus.make(path: "  ", relativeTo: ["/tmp"]) == nil)
}
