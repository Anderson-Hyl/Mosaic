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
      var claimed: [CanvasRect] = []
      var nodes: [CanvasNode] = []
      for (index, image) in images.enumerated() {
        let cascade = Double(index) * CanvasFeature.multiDropCascade
        let frame = CanvasFeature.freeFrame(
          size: image.tileSize(),
          near: CanvasPoint(x: cascade, y: cascade),
          avoiding: claimed
        )
        claimed.append(frame)
        nodes.append(
          CanvasNode(
            id: CanvasNodeID(rawValue: UUID(index)),
            kind: .image,
            title: image.title,
            frame: frame,
            content: image.path
          )
        )
      }
      $0.nodes = IdentifiedArray(uniqueElements: nodes)
      $0.selection = Set($0.nodes.map(\.id))
      $0.focusedNodeID = $0.nodes.last?.id
    }
  }

  @Test func anImageDroppedNearAWorkspaceUsesFreeFrame() async {
    let region = CanvasWorkspacePresentation(
      id: UUID(100),
      name: "Shots",
      frame: CanvasRect(x: 0, y: 0, width: 800, height: 600),
      layout: .quadrants
    )
    let store = makeStore(workspaces: [region])
    let image = card("wide", width: 1600, height: 400)
    let point = CanvasPoint(x: 200, y: 200)
    let frame = CanvasFeature.freeFrame(
      size: image.tileSize(),
      near: point,
      avoiding: []
    )

    await store.send(.filesDropped([image], at: point)) {
      let node = CanvasNode(
        id: CanvasNodeID(rawValue: UUID(0)),
        kind: .image,
        title: "wide",
        frame: frame,
        content: image.path,
        workspaceID: nil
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
      var claimed: [CanvasRect] = []
      var nodes: [CanvasNode] = []
      for (index, file) in files.enumerated() {
        let cascade = Double(index) * CanvasFeature.multiDropCascade
        let center = CanvasPoint(x: cascade, y: cascade)
        let frame = CanvasFeature.freeFrame(size: file.tileSize(), near: center, avoiding: claimed)
        claimed.append(frame)
        nodes.append(
          CanvasNode(
            id: CanvasNodeID(rawValue: UUID(index)),
            kind: file.kind,
            title: file.title,
            frame: frame,
            content: file.path
          )
        )
      }
      $0.nodes = IdentifiedArray(uniqueElements: nodes)
      $0.selection = Set($0.nodes.map(\.id))
      $0.focusedNodeID = $0.nodes.last?.id
    }
    #expect(store.state.nodes.first?.kind == .code)
    #expect(store.state.nodes.last?.kind == .image)
  }
}
