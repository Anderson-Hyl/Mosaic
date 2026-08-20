import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCanvas
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// Layouts turn a region into slots, and a tile dropped in takes one.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct WorkspaceLayoutTests {
  private let region = CanvasRect(x: 0, y: 0, width: 640, height: 480)

  @Test
  func freeformImposesNothing() {
    #expect(WorkspaceLayout.freeform.grid == nil)
    #expect(WorkspaceLayout.freeform.slots(in: region).isEmpty)
    #expect(WorkspaceLayout.freeform.slotCount == 0)
  }

  @Test
  func eachLayoutProducesItsSlotCount() {
    let expected: [WorkspaceLayout: Int] = [
      .fill: 1,
      .halves: 2, .halvesVertical: 2,
      .thirds: 3, .thirdsVertical: 3,
      .quadrants: 4, .grid3x2: 6, .grid2x3: 6, .grid3x3: 9,
    ]
    for (layout, count) in expected {
      #expect(layout.slotCount == count, "\(layout.title) should have \(count) slots")
      #expect(
        layout.slots(in: region).count == count,
        "\(layout.title) laid out \(layout.slots(in: region).count) slots"
      )
    }
  }

  /// Slots stay inside the region and leave room for its title.
  @Test
  func slotsFitInsideTheRegion() {
    for layout in WorkspaceLayout.allCases where layout != .freeform {
      for slot in layout.slots(in: region) {
        #expect(slot.minX >= region.minX, "\(layout.title) slot escapes on the left")
        #expect(slot.maxX <= region.maxX + 0.001, "\(layout.title) slot escapes on the right")
        #expect(
          slot.minY > region.minY,
          "\(layout.title) slot would sit under the region's title"
        )
        #expect(slot.maxY <= region.maxY + 0.001, "\(layout.title) slot escapes the bottom")
      }
    }
  }

  /// Halves are side by side; the vertical variant stacks them.
  @Test
  func orientationDiffersBetweenTheVariants() {
    let horizontal = WorkspaceLayout.halves.slots(in: region)
    #expect(horizontal[0].minX < horizontal[1].minX)
    #expect(abs(horizontal[0].minY - horizontal[1].minY) < 0.001)

    let vertical = WorkspaceLayout.halvesVertical.slots(in: region)
    #expect(vertical[0].minY < vertical[1].minY)
    #expect(abs(vertical[0].minX - vertical[1].minX) < 0.001)
  }

  /// A drop takes the nearest slot, and prefers one nobody is in.
  @Test
  func dropTakesTheNearestFreeSlot() {
    let layout = WorkspaceLayout.quadrants
    let slots = layout.slots(in: region)
    let bottomRight = try! #require(slots.last)

    // Dropped near the bottom-right, with the top-left already taken.
    let dropped = CanvasRect(
      x: bottomRight.midX - 20,
      y: bottomRight.midY - 20,
      width: 40,
      height: 40
    )
    let chosen = layout.slot(forDropAt: dropped, in: region, occupied: [slots[0]])
    #expect(chosen == bottomRight)

    // Dropped on an occupied slot: it should be sent to a free one instead.
    let onTopOfTaken = CanvasRect(x: slots[0].midX, y: slots[0].midY, width: 10, height: 10)
    let avoided = layout.slot(forDropAt: onTopOfTaken, in: region, occupied: [slots[0]])
    #expect(avoided != slots[0], "a busy slot should not silently stack tiles")
  }

  /// Picking a layout re-flows the tiles already inside the region.
  @Test
  func changingLayoutReflowsExistingTiles() async throws {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let workspaceID = try #require(store.state.activeWorkspaceID)
    let framesBefore = store.state.canvas.nodes.map(\.frame)

    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .quadrants)))

    let regionFrame = try #require(
      store.state.canvas.workspaces.first { $0.id == workspaceID }?.frame
    )
    let slots = WorkspaceLayout.quadrants.slots(in: regionFrame)
    let inside = store.state.canvas.nodes.filter { regionFrame.contains($0.frame.center) }

    #expect(!inside.isEmpty)
    for node in inside {
      #expect(
        slots.contains { $0 == node.frame },
        "\(node.title) should have snapped to a quadrant"
      )
    }
    #expect(
      store.state.canvas.nodes.map(\.frame) != framesBefore,
      "the re-flow actually moved something"
    )
  }

  @Test
  func fillIsASingleSlotThatCoversTheContentArea() {
    let slots = WorkspaceLayout.fill.slots(in: region)
    #expect(slots.count == 1)
    let slot = slots[0]
    #expect(slot.minX > region.minX)
    #expect(slot.maxX < region.maxX + 0.001)
    #expect(slot.minY > region.minY)
    #expect(slot.maxY < region.maxY + 0.001)
  }

  @Test
  func fillPromotesToAGridThatFitsTheTileCount() {
    #expect(WorkspaceLayout.filling(tileCount: 0) == .fill)
    #expect(WorkspaceLayout.filling(tileCount: 1) == .fill)
    #expect(WorkspaceLayout.filling(tileCount: 2) == .halves)
    #expect(WorkspaceLayout.filling(tileCount: 3) == .thirds)
    #expect(WorkspaceLayout.filling(tileCount: 4) == .quadrants)
    #expect(WorkspaceLayout.filling(tileCount: 6) == .grid3x2)
    #expect(WorkspaceLayout.filling(tileCount: 9) == .grid3x3)
    #expect(WorkspaceLayout.fill.adopting(occupied: 1, incoming: 1) == .halves)
    #expect(WorkspaceLayout.halves.adopting(occupied: 1, incoming: 1) == .halves)
  }

  @Test
  func pickingFillWithOneTileSnapsItToTheSlot() async throws {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let workspaceID = try #require(store.state.activeWorkspaceID)
    let regionFrame = try #require(
      store.state.canvas.workspaces.first { $0.id == workspaceID }?.frame
    )
    let extras = store.state.canvas.nodes.filter { regionFrame.contains($0.frame.center) }
    for node in extras.dropFirst() {
      await store.send(
        .canvas(
          .nodesMoved([
            CanvasNodeFrameUpdate(
              id: node.id,
              frame: node.frame.offset(by: CanvasPoint(x: 2_000, y: 0))
            )
          ])
        )
      )
    }

    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .fill)))
    #expect(store.state.canvas.workspaces.first { $0.id == workspaceID }?.layout == .fill)
    let inside = store.state.canvas.nodes.filter { regionFrame.contains($0.frame.center) }
    #expect(inside.count == 1)
    #expect(inside.first?.frame == WorkspaceLayout.fill.slots(in: regionFrame).first)
  }

  @Test
  func pickingFillWithSeveralTilesPromotesToAFittingGrid() async throws {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let workspaceID = try #require(store.state.activeWorkspaceID)
    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .fill)))
    #expect(
      store.state.canvas.workspaces.first { $0.id == workspaceID }?.layout == .halves,
      "the seed puts two panel tiles in the region"
    )
  }

  @Test
  func creatingASecondTileInFillPromotesToHalves() async throws {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let workspaceID = try #require(store.state.activeWorkspaceID)
    let regionFrame = try #require(
      store.state.canvas.workspaces.first { $0.id == workspaceID }?.frame
    )
    let extras = store.state.canvas.nodes.filter { regionFrame.contains($0.frame.center) }
    for node in extras.dropFirst() {
      await store.send(
        .canvas(
          .nodesMoved([
            CanvasNodeFrameUpdate(
              id: node.id,
              frame: node.frame.offset(by: CanvasPoint(x: 2_000, y: 0))
            )
          ])
        )
      )
    }
    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .fill)))
    #expect(store.state.canvas.workspaces.first { $0.id == workspaceID }?.layout == .fill)

    await store.send(.canvas(.createTile(kind: .note, at: regionFrame.center)))
    #expect(store.state.canvas.workspaces.first { $0.id == workspaceID }?.layout == .halves)
    let slots = WorkspaceLayout.halves.slots(in: regionFrame)
    let inside = store.state.canvas.nodes.filter { regionFrame.contains($0.frame.center) }
    #expect(inside.count == 2)
    for node in inside {
      #expect(slots.contains(node.frame))
    }
  }

  /// Free tiles are left alone by a layout change.
  @Test
  func changingLayoutLeavesFreeTilesAlone() async throws {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let workspaceID = try #require(store.state.activeWorkspaceID)
    let regionFrame = try #require(
      store.state.canvas.workspaces.first { $0.id == workspaceID }?.frame
    )
    let freeBefore = store.state.canvas.nodes
      .filter { !regionFrame.contains($0.frame.center) }
      .map { ($0.id, $0.frame) }
    #expect(!freeBefore.isEmpty, "the seed leaves tiles outside the region")

    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .grid3x3)))

    for (id, frame) in freeBefore {
      #expect(
        store.state.canvas.nodes[id: id]?.frame == frame,
        "a tile outside the region must not be re-flowed"
      )
    }
  }
}
