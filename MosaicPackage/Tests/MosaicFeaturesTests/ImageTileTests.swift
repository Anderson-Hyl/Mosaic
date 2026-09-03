import ComposableArchitecture
import Foundation
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

/// A dropped image becomes an ordinary tile: it lands where it was dropped, at
/// its own proportions, and obeys whatever region it falls into.
@MainActor
@Suite
struct ImageTileTests {
  private func card(_ name: String, width: Double, height: Double) -> DroppedFile {
    .image(
      path: "/tmp/\(name).png",
      title: name,
      pixelSize: CanvasSize(width: width, height: height)
    )
  }

  private func makeStore(
    workspaces: [CanvasWorkspacePresentation] = []
  ) -> TestStore<CanvasFeature.State, CanvasFeature.Action> {
    TestStore(
      initialState: CanvasFeature.State(nodes: [], workspaces: workspaces, viewport: .default)
    ) {
      CanvasFeature()
    } withDependencies: {
      $0.uuid = .incrementing
    }
  }

  @Test func aDroppedImageBecomesATileWhereItLanded() async {
    let store = makeStore()
    let image = card("hero", width: 1200, height: 800)
    let point = CanvasPoint(x: 120, y: -60)

    await store.send(.filesDropped([image], at: point)) {
      let size = image.tileSize()
      let node = CanvasNode(
        id: CanvasNodeID(rawValue: UUID(0)),
        kind: .image,
        title: "hero",
        frame: CanvasRect(
          origin: CanvasPoint(x: point.x - size.width / 2, y: point.y - size.height / 2),
          size: size
        ),
        content: image.path
      )
      $0.nodes = [node]
      $0.selection = [node.id]
      $0.focusedNodeID = node.id
    }
  }

  @Test func severalImagesAtOnceCascadeInsteadOfStacking() async {
    let store = makeStore()
    let images = [
      card("one", width: 600, height: 400),
      card("two", width: 600, height: 400),
      card("three", width: 600, height: 400),
    ]

    await store.send(.filesDropped(images, at: .zero)) {
      $0.nodes = IdentifiedArray(
        uniqueElements: images.enumerated().map { index, image in
          let size = image.tileSize()
          let cascade = Double(index) * CanvasFeature.multiDropCascade
          return CanvasNode(
            id: CanvasNodeID(rawValue: UUID(index)),
            kind: .image,
            title: image.title,
            frame: CanvasRect(
              origin: CanvasPoint(
                x: cascade - size.width / 2,
                y: cascade - size.height / 2
              ),
              size: size
            ),
            content: image.path
          )
        }
      )
      $0.selection = Set($0.nodes.map(\.id))
      $0.focusedNodeID = $0.nodes.last?.id
    }
  }

  /// Dropped into a laid-out workspace, an image takes a slot like any tile —
  /// the arrangement is the region's, not the file's.
  @Test func anImageDroppedIntoALaidOutRegionTakesASlot() async {
    let region = CanvasWorkspacePresentation(
      id: UUID(100),
      name: "Shots",
      frame: CanvasRect(x: 0, y: 0, width: 800, height: 600),
      layout: .quadrants
    )
    let store = makeStore(workspaces: [region])
    let image = card("wide", width: 1600, height: 400)

    await store.send(.filesDropped([image], at: CanvasPoint(x: 200, y: 200))) {
      let slot = region.layout.slot(
        forDropAt: CanvasRect(
          origin: CanvasPoint(
            x: 200 - image.tileSize().width / 2,
            y: 200 - image.tileSize().height / 2
          ),
          size: image.tileSize()
        ),
        in: region.frame,
        occupied: []
      )
      let node = CanvasNode(
        id: CanvasNodeID(rawValue: UUID(0)),
        kind: .image,
        title: "wide",
        frame: slot ?? .zero,
        content: image.path,
        workspaceID: region.id
      )
      $0.nodes = [node]
      $0.selection = [node.id]
      $0.focusedNodeID = node.id
    }
  }

  @Test func anEmptyDropChangesNothing() async {
    let store = makeStore()
    await store.send(.filesDropped([], at: .zero))
  }

  /// One drop can mix kinds — a screenshot and the file it is about.
  @Test func aCodeFileAndAnImageCanArriveTogether() async {
    let store = makeStore()
    let files: [DroppedFile] = [
      .code(path: "/tmp/CanvasFeature.swift", title: "CanvasFeature.swift"),
      card("shot", width: 1200, height: 800),
    ]

    await store.send(.filesDropped(files, at: .zero)) {
      $0.nodes = IdentifiedArray(
        uniqueElements: files.enumerated().map { index, file in
          let size = file.tileSize()
          let cascade = Double(index) * CanvasFeature.multiDropCascade
          return CanvasNode(
            id: CanvasNodeID(rawValue: UUID(index)),
            kind: file.kind,
            title: file.title,
            frame: CanvasRect(
              origin: CanvasPoint(
                x: cascade - size.width / 2,
                y: cascade - size.height / 2
              ),
              size: size
            ),
            content: file.path
          )
        }
      )
      $0.selection = Set($0.nodes.map(\.id))
      $0.focusedNodeID = $0.nodes.last?.id
    }
    #expect(store.state.nodes.first?.kind == .code)
    #expect(store.state.nodes.last?.kind == .image)
  }
}
