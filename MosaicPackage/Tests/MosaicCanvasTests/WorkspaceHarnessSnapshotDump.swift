import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Opt-in visual review for the two deterministic harness room shapes. The
/// renderer remains structurally tested without a display; these PNGs are
/// intentionally generated only when `MOSAIC_DUMP_WORKSPACE_HARNESS` is set.
@MainActor
@Suite(.serialized)
struct WorkspaceHarnessSnapshotDump {
  @Test
  func dumpHarnessRooms() throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_DUMP_WORKSPACE_HARNESS"] else {
      return
    }
    try FileManager.default.createDirectory(
      at: URL(fileURLWithPath: directory, isDirectory: true),
      withIntermediateDirectories: true
    )

    for (appearanceName, appearance) in [
      ("dark", NSAppearance(named: .darkAqua)!),
      ("light", NSAppearance(named: .aqua)!),
    ] {
      _ = NSApplication.shared
      NSApp.appearance = appearance
      for room in roomDefinitions {
        for shape in [WorkspaceWireRouter.Shape.circuit, .curve] {
          let size = NSSize(width: 1_400, height: 900)
          let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
          )
          window.isReleasedWhenClosed = false
          window.appearance = appearance

          let workspace = CanvasWorkspaceNSView(frame: NSRect(origin: .zero, size: size))
          window.contentView = workspace
          window.makeKeyAndOrderFront(nil)
          workspace.canvasView.workspaceHarnessController.wireShapeOverride = shape

          let free = CanvasNode(
            kind: .note, title: "Free",
            frame: CanvasRect(x: 40, y: -520, width: 160, height: 100))
          let snapshot = CanvasSceneSnapshot(
            workspaces: room.workspaces,
            nodes: room.nodes + [free],
            viewport: CanvasViewport(center: .zero, zoom: 0.72),
            backgroundStyle: .grid
          )
          workspace.apply(snapshot: snapshot, forceViewport: true)
          if let waitingNode = room.nodes.first {
            workspace.canvasView.terminalSessions.attention.bell(for: waitingNode.id)
          }
          let preview = workspace.canvasView.workspaceHarnessController.circlePreview
          if let item = preview.items.first,
            let handle = WorkspaceCirclePreviewView.connectionHandle(for: item)
          {
            preview.updateHover(at: CGPoint(x: item.circle.midX, y: item.circle.midY))
            _ = preview.beginConnectionPreview(at: CGPoint(x: handle.midX, y: handle.midY))
            let candidate = workspace.canvasView.circleConnectionCandidate(
              at: workspace.canvasView.viewPoint(forWorld: free.frame.center))
            preview.updateConnectionPreview(
              at: workspace.canvasView.viewPoint(forWorld: free.frame.center), candidate: candidate)
          }
          window.layoutIfNeeded()
          workspace.layoutSubtreeIfNeeded()

          guard let representation = workspace.bitmapImageRepForCachingDisplay(in: workspace.bounds) else {
            window.orderOut(nil)
            continue
          }
          workspace.cacheDisplay(in: workspace.bounds, to: representation)
          guard let png = representation.representation(using: .png, properties: [:]) else {
            window.orderOut(nil)
            continue
          }
          let shapeName = shape == .circuit ? "circuit" : "curve"
          let path = "\(directory)/harness-\(room.name)-\(shapeName)-\(appearanceName).png"
          try png.write(to: URL(fileURLWithPath: path))
          print("wrote \(path)")
          window.orderOut(nil)
        }
      }
    }
  }

  private struct RoomDefinition {
    var name: String
    var workspaces: [CanvasWorkspaceRegion]
    var nodes: [CanvasNode]
  }

  private var roomDefinitions: [RoomDefinition] {
    [makeRoom(name: "3x12", workspaceCount: 3, tilesPerWorkspace: 4),
     makeRoom(name: "4x20", workspaceCount: 4, tilesPerWorkspace: 5)]
  }

  private func makeRoom(
    name: String,
    workspaceCount: Int,
    tilesPerWorkspace: Int
  ) -> RoomDefinition {
    let anchors: [CanvasPoint] = workspaceCount == 3
      ? [CanvasPoint(x: -700, y: 0), CanvasPoint(x: 0, y: 0), CanvasPoint(x: 700, y: 0)]
      : [
        CanvasPoint(x: -600, y: -420),
        CanvasPoint(x: 600, y: -420),
        CanvasPoint(x: -600, y: 420),
        CanvasPoint(x: 600, y: 420),
      ]
    let offsets: [CanvasPoint] = tilesPerWorkspace == 4
      ? [
        CanvasPoint(x: 280, y: -240),
        CanvasPoint(x: 280, y: -80),
        CanvasPoint(x: 280, y: 80),
        CanvasPoint(x: 280, y: 240),
      ]
      : [
        CanvasPoint(x: 280, y: -240),
        CanvasPoint(x: 280, y: -100),
        CanvasPoint(x: 280, y: 40),
        CanvasPoint(x: 500, y: -170),
        CanvasPoint(x: 500, y: -30),
      ]
    let workspaceIDs = (0..<workspaceCount).map { index in
      UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", 31_000 + index + workspaceCount))!
    }
    let workspaces = workspaceIDs.enumerated().map { index, id in
      CanvasWorkspaceRegion(
        id: id,
        name: "Workspace \(index + 1)",
        anchor: anchors[index],
        accent: WorkspaceAccent.allCases[index % WorkspaceAccent.allCases.count]
      )
    }
    var nodes: [CanvasNode] = []
    for workspaceIndex in 0..<workspaceCount {
      for tileIndex in 0..<tilesPerWorkspace {
        let anchor = anchors[workspaceIndex]
        let offset = offsets[tileIndex]
        let tileID = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", workspaceIndex * 100 + tileIndex + workspaceCount * 10_000 + 1))!
        nodes.append(
          CanvasNode(
            id: CanvasNodeID(rawValue: tileID),
            kind: .note,
            title: "W\(workspaceIndex + 1) · T\(tileIndex + 1)",
            frame: CanvasRect(
              x: anchor.x + offset.x,
              y: anchor.y + offset.y,
              width: tilesPerWorkspace == 4 ? 180 : 170,
              height: tilesPerWorkspace == 4 ? 140 : 120
            ),
            content: "Workspace harness preview",
            workspaceID: workspaces[workspaceIndex].id
          )
        )
      }
    }
    return RoomDefinition(name: name, workspaces: workspaces, nodes: nodes)
  }
}
