import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCanvas
import MosaicCore
import MosaicMCP
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// The MCP tools as an agent meets them: arguments in, payload out. Driven
/// against a live store, since the payload shape — not the reducer — is what
/// the agent contracts with.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct AgentToolTests {
  private struct Harness {
    let store: StoreOf<AppFeature>
    let tools: [MCPTool]
    let fakeTerminal: FakeTerminalRuntime
    let fakeWindow: FakeWindowRuntime
    let attention: TileAttentionStore

    func tool(_ name: String) throws -> MCPTool {
      try #require(tools.first { $0.name == name })
    }

    func call(_ name: String, _ arguments: JSONValue = .object([:])) async throws -> JSONValue {
      try await tool(name).handler(arguments)
    }
  }

  /// Pure in-memory window runtime for tool tests. Never opens an `SCStream`,
  /// and never needs Screen Recording permission.
  @MainActor
  final class FakeWindowRuntime {
    var sources: [WindowStreamSource] = [
      WindowStreamSource(
        id: 501,
        bundleIdentifier: "com.apple.dt.Xcode",
        applicationName: "Xcode",
        windowTitle: "Mosaic.xcodeproj",
        width: 1600,
        height: 1000,
        processIdentifier: 4242
      )
    ]
    /// Set to make listing fail the way a refused TCC grant does.
    var listingFails = false
    var bound: [CanvasNodeID: WindowStreamSource] = [:]
    var unbound: [CanvasNodeID] = []
    var closed: [CanvasNodeID] = []

    func client() -> WindowRuntimeClient {
      WindowRuntimeClient(
        listSources: { [self] in
          if listingFails { throw WindowRuntimeUnavailable() }
          return sources
        },
        bind: { [self] id, source in bound[id] = source },
        unbind: { [self] id in
          bound.removeValue(forKey: id)
          unbound.append(id)
        },
        close: { [self] id in
          bound.removeValue(forKey: id)
          closed.append(id)
        },
        focusSource: { [self] id in bound[id] != nil },
        status: { [self] id in bound[id] == nil ? .unbound : .streaming }
      )
    }
  }

  /// Pure in-memory terminal runtime for tool tests. Never touches a PTY.
  @MainActor
  final class FakeTerminalRuntime {
    struct Session {
      var running: Bool = true
      var screen: String = ""
      var workingDirectory: String?
      var startedCount = 0
      /// What a *fresh* shell was entered into — nil for a plain terminal.
      var startupCommand: String?
    }

    var sessions: [CanvasNodeID: Session] = [:]
    var lastSent: (id: CanvasNodeID, text: String, submit: Bool)?
    var closed: [CanvasNodeID] = []

    func client() -> TerminalRuntimeClient {
      TerminalRuntimeClient(
        start: { [self] id, directory, startupCommand in
          if var existing = sessions[id] {
            existing.startedCount += 1
            sessions[id] = existing
            return TerminalSessionStore.StartResult(
              started: false,
              reused: true,
              isRunning: existing.running,
              workingDirectory: existing.workingDirectory ?? directory
            )
          }
          sessions[id] = Session(
            workingDirectory: directory,
            startedCount: 1,
            startupCommand: startupCommand
          )
          return TerminalSessionStore.StartResult(
            started: true,
            reused: false,
            isRunning: true,
            workingDirectory: directory
          )
        },
        send: { [self] id, text, submit in
          guard var session = sessions[id] else {
            throw TerminalSessionStore.RuntimeError.notStarted
          }
          guard session.running else {
            throw TerminalSessionStore.RuntimeError.notRunning
          }
          let inputBytes = text.utf8.count
          guard inputBytes <= TerminalSessionStore.maxInputBytes else {
            throw TerminalSessionStore.RuntimeError.inputTooLarge(
              byteCount: inputBytes,
              limit: TerminalSessionStore.maxInputBytes
            )
          }
          lastSent = (id, text, submit)
          if submit {
            session.screen += text + "\n"
          } else {
            session.screen += text
          }
          sessions[id] = session
          let payload = submit ? text + "\r" : text
          return TerminalSessionStore.SendResult(
            byteCount: payload.utf8.count,
            submitted: submit
          )
        },
        read: { [self] id, maxBytes in
          guard maxBytes > 0, maxBytes <= TerminalSessionStore.maxReadBytes else {
            throw TerminalSessionStore.RuntimeError.invalidReadBound(
              requested: maxBytes,
              hardMax: TerminalSessionStore.maxReadBytes
            )
          }
          guard let session = sessions[id] else {
            throw TerminalSessionStore.RuntimeError.notStarted
          }
          let (text, truncated) = TerminalSessionStore.utf8Suffix(
            session.screen,
            maxBytes: maxBytes
          )
          return TerminalSessionStore.ReadResult(
            text: text,
            isRunning: session.running,
            truncated: truncated,
            byteCount: text.utf8.count
          )
        },
        close: { [self] id in
          sessions.removeValue(forKey: id)
          closed.append(id)
        },
        isRunning: { [self] id in
          sessions[id]?.running ?? false
        },
        hasSession: { [self] id in
          sessions[id] != nil
        }
      )
    }
  }

  /// Seeds the demo room and opens a store on it, the way the app does after
  /// launch — tools only ever run against a loaded room. Pass `roomLoaded:
  /// false` to exercise the create-then-bind failure path.
  private func makeHarness(
    roomLoaded: Bool = true,
    catalog: MusicCatalogClient = .unavailable
  ) async throws -> Harness {
    let store: StoreOf<AppFeature>
    if roomLoaded {
      let snapshot = try await RoomStore.seedDemoRoom()
      let outline = try await RoomStore.loadOutline()
      store = Store(
        initialState: AppFeature.State(
          phase: .ready,
          canvas: CanvasFeature.State(
            nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
            workspaces: snapshot.workspacePresentations,
            viewport: snapshot.viewport,
            backgroundStyle: snapshot.backgroundStyle
          ),
          roomID: snapshot.roomID,
          roomName: snapshot.roomName,
          isLobby: snapshot.isLobby,
          activeWorkspaceID: snapshot.workspaceID,
          activeWorkspaceDirectory: snapshot.workspaceDirectory,
          roomDirectory: snapshot.roomDirectory,
          outline: outline
        )
      ) {
        AppFeature()
      }
    } else {
      store = Store(initialState: AppFeature.State()) {
        AppFeature()
      }
    }
    let fake = FakeTerminalRuntime()
    let fakeWindow = FakeWindowRuntime()
    let attention = TileAttentionStore()
    let tools = MosaicAgentServer(
      store: store,
      terminalRuntime: fake.client(),
      windowRuntime: fakeWindow.client(),
      catalog: catalog,
      attention: attention
    ).makeTools()
    return Harness(
      store: store,
      tools: tools,
      fakeTerminal: fake,
      fakeWindow: fakeWindow,
      attention: attention
    )
  }

  // MARK: - mosaic_read_canvas

  /// A tile's chord is part of what the tile *is*; an agent reading the canvas
  /// has to see it, or it cannot tell an assigned digit from a free one.
  @Test
  func readCanvasReportsEachTilesCameraShortcut() async throws {
    let harness = try await makeHarness()
    let assigned = try #require(harness.store.canvas.nodes.first?.id)
    let bare = try #require(harness.store.canvas.nodes.dropFirst().first?.id)
    harness.store.send(.canvas(.setTileShortcut(assigned, digit: 4)))

    let payload = try await harness.call("mosaic_read_canvas")

    let tiles = try #require(payload["tiles"]?.arrayValue)
    let assignedTile = try #require(
      tiles.first { $0["id"]?.stringValue == assigned.rawValue.uuidString }
    )
    let bareTile = try #require(tiles.first { $0["id"]?.stringValue == bare.rawValue.uuidString })
    #expect(assignedTile["shortcut_digit"]?.numberValue == 4)
    #expect(bareTile["shortcut_digit"] == .null)
  }

  @Test
  func readCanvasReportsTheSharedPathFocus() async throws {
    let harness = try await makeHarness()
    let source = try #require(harness.store.canvas.nodes.first?.id)
    let payload = try await harness.call("mosaic_read_canvas")
    #expect(payload["presentation"]?["focus_path"] == .null)

    harness.store.send(.pathFocusSet(path: "/tmp/App.swift", source: source))
    let focused = try await harness.call("mosaic_read_canvas")
    #expect(focused["presentation"]?["focus_path"]?.stringValue == "/tmp/App.swift")
    #expect(focused["presentation"]?["focus_path_display"]?.stringValue == "App.swift")
  }

  // MARK: - mosaic_focus_tile

  @Test
  func focusTileMovesTheCameraAndReportsWhereItWent() async throws {
    let harness = try await makeHarness()
    let node = try #require(harness.store.canvas.nodes.last)

    let payload = try await harness.call(
      "mosaic_focus_tile",
      ["tile_id": .string(node.id.rawValue.uuidString)]
    )

    #expect(payload["mode"]?.stringValue == "camera")
    #expect(payload["frame"]?["x"]?.numberValue == node.frame.origin.x)
    #expect(harness.store.canvas.viewport.center == node.frame.center)
    #expect(harness.store.canvas.selection == [node.id])
    #expect(harness.store.canvas.focusedNodeID == node.id)
  }

  /// While the user is looking at something fullscreen there is no canvas
  /// camera to move, so the tile is brought up instead — and the payload says
  /// so, since "I moved the camera" would be a lie the agent might repeat.
  @Test
  func focusTileMaximizesWhileFullscreenAndSaysSo() async throws {
    let harness = try await makeHarness()
    let workspaceID = try #require(harness.store.activeWorkspaceID)
    let node = try #require(harness.store.canvas.nodes.first)
    harness.store.send(.canvas(.toggleRegionMaximized(workspaceID)))
    try #require(harness.store.canvas.isPresentingMaximize)

    let payload = try await harness.call(
      "mosaic_focus_tile",
      ["tile_id": .string(node.id.rawValue.uuidString)]
    )

    #expect(payload["mode"]?.stringValue == "maximized")
    #expect(harness.store.canvas.maximizedNodeID == node.id)
  }

  @Test
  func focusTileRejectsATileThatIsNotOnTheCanvas() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_focus_tile",
        ["tile_id": .string(UUID(999).uuidString)]
      )
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_focus_tile", ["tile_id": "not-a-uuid"])
    }
  }

  // MARK: - mosaic_pop_out_tile

  @Test
  func popOutTileOpensARunningTerminalInItsOwnWindowAndReturnsIt() async throws {
    let harness = try await makeHarness()
    let node = try #require(harness.store.canvas.nodes.first { $0.kind == .terminal })
    let id = JSONValue.string(node.id.rawValue.uuidString)

    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_pop_out_tile", ["tile_id": id])
    }
    #expect(harness.store.poppedOutTiles.isEmpty, "a tile with no running session stays")

    harness.fakeTerminal.sessions[node.id] = .init()
    let out = try await harness.call("mosaic_pop_out_tile", ["tile_id": id, "always_on_top": .bool(true)])
    #expect(out["popped_out"]?.boolValue == true)
    #expect(out["always_on_top"]?.boolValue == true)
    #expect(harness.store.canvas.poppedOutTileIDs == [node.id])

    let canvas = try await harness.call("mosaic_read_canvas")
    let tile = try #require(
      canvas["tiles"]?.arrayValue?.first { $0["id"]?.stringValue == node.id.rawValue.uuidString }
    )
    #expect(tile["popped_out"]?.boolValue == true)

    let back = try await harness.call("mosaic_pop_out_tile", ["tile_id": id, "popped_out": .bool(false)])
    #expect(back["popped_out"]?.boolValue == false)
    #expect(harness.store.poppedOutTiles.isEmpty)
  }

  @Test
  func presentAndFocusOnAPoppedOutTileRaiseItsWindow() async throws {
    let harness = try await makeHarness()
    let node = try #require(harness.store.canvas.nodes.first { $0.kind == .terminal })
    let id = JSONValue.string(node.id.rawValue.uuidString)
    harness.fakeTerminal.sessions[node.id] = .init()
    _ = try await harness.call("mosaic_pop_out_tile", ["tile_id": id])

    let presented = try await harness.call("mosaic_present", ["tile_id": id])
    #expect(presented["mode"]?.stringValue == "window")
    #expect(harness.store.canvas.maximizedNodeID == nil)
    #expect(harness.store.popOutFocusRequest?.tileID == node.id)

    let focused = try await harness.call("mosaic_focus_tile", ["tile_id": id])
    #expect(focused["mode"]?.stringValue == "window")

    // Already out: only the level changes.
    let pinned = try await harness.call("mosaic_pop_out_tile", ["tile_id": id, "always_on_top": .bool(true)])
    #expect(pinned["popped_out"]?.boolValue == true)
    #expect(pinned["always_on_top"]?.boolValue == true)
  }

  @Test
  func popOutTileRejectsATaskOwner() async throws {
    let harness = try await makeHarness()
    let node = try #require(harness.store.canvas.nodes.first { $0.kind == .terminal })
    harness.fakeTerminal.sessions[node.id] = .init()
    harness.store.send(.tasksLoaded([
      MosaicTask(title: "T", goal: "G", sourceTileID: node.id, sessionTileID: node.id)
    ]))
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_pop_out_tile", ["tile_id": .string(node.id.rawValue.uuidString)]
      )
    }
    #expect(harness.store.poppedOutTiles.isEmpty)
  }

  @Test
  func deletingAnAgentTileClosesItsSession() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call(
      "mosaic_create_tile", ["kind": "agent", "agent": "codex", "title": "Agent"]
    )
    let raw = try #require(created["tile_id"]?.stringValue)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: raw)))
    harness.fakeTerminal.sessions[id] = .init()
    _ = try await harness.call("mosaic_delete_tile", ["tile_id": .string(raw)])
    #expect(harness.fakeTerminal.closed.contains(id))
  }

  @Test
  func popOutTileRejectsATileWithoutATerminal() async throws {
    let harness = try await makeHarness()
    let note = try #require(harness.store.canvas.nodes.first { $0.kind == .note })
    harness.fakeTerminal.sessions[note.id] = .init()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_pop_out_tile", ["tile_id": .string(note.id.rawValue.uuidString)]
      )
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_pop_out_tile", ["tile_id": .string(UUID().uuidString)]
      )
    }
  }

  // MARK: - mosaic_set_tile_status

  @Test
  func setTileStatusWritesRuntimeAttentionAndReadCanvasReportsIt() async throws {
    let harness = try await makeHarness()
    let node = try #require(harness.store.canvas.nodes.first { $0.kind == .terminal })

    let payload = try await harness.call(
      "mosaic_set_tile_status",
      [
        "tile_id": .string(node.id.rawValue.uuidString),
        "status": "waiting",
        "note": "Allow?",
      ]
    )
    #expect(payload["status"]?.stringValue == "waiting")
    #expect(payload["status_note"]?.stringValue == "Allow?")
    #expect(harness.attention.status(for: node.id) == .waiting)

    let canvas = try await harness.call("mosaic_read_canvas")
    let tiles = try #require(canvas["tiles"]?.arrayValue)
    let tile = try #require(
      tiles.first { $0["id"]?.stringValue == node.id.rawValue.uuidString }
    )
    #expect(tile["status"]?.stringValue == "waiting")
    #expect(tile["status_note"]?.stringValue == "Allow?")

    _ = try await harness.call(
      "mosaic_set_tile_status",
      [
        "tile_id": .string(node.id.rawValue.uuidString),
        "status": "clear",
      ]
    )
    #expect(harness.attention.status(for: node.id) == .quiet)
  }

  @Test
  func setTileStatusRejectsANoteTile() async throws {
    let harness = try await makeHarness()
    let note = try #require(harness.store.canvas.nodes.first { $0.kind == .note })
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_set_tile_status",
        [
          "tile_id": .string(note.id.rawValue.uuidString),
          "status": "waiting",
        ]
      )
    }
  }

  @Test
  func readCanvasOmitsStatusOnTilesThatDoNotCarryAProcess() async throws {
    let harness = try await makeHarness()
    let note = try #require(harness.store.canvas.nodes.first { $0.kind == .note })
    let canvas = try await harness.call("mosaic_read_canvas")
    let tiles = try #require(canvas["tiles"]?.arrayValue)
    let tile = try #require(
      tiles.first { $0["id"]?.stringValue == note.id.rawValue.uuidString }
    )
    #expect(tile["status"] == nil)
  }

  // MARK: - mosaic_set_tile_shortcut

  @Test
  func setTileShortcutAssignsAndNamesTheTileItTookTheDigitFrom() async throws {
    let harness = try await makeHarness()
    let first = try #require(harness.store.canvas.nodes.first?.id)
    let second = try #require(harness.store.canvas.nodes.dropFirst().first?.id)

    let assigned = try await harness.call(
      "mosaic_set_tile_shortcut",
      ["tile_id": .string(first.rawValue.uuidString), "digit": 3]
    )
    #expect(assigned["shortcut_digit"]?.numberValue == 3)
    #expect(assigned["replaced_tile_id"] == .null)

    let stolen = try await harness.call(
      "mosaic_set_tile_shortcut",
      ["tile_id": .string(second.rawValue.uuidString), "digit": 3]
    )
    // One chord, one tile: the agent is told whose digit it just took, so it
    // can report the trade rather than silently rebinding the user's keys.
    #expect(stolen["replaced_tile_id"]?.stringValue == first.rawValue.uuidString)
    #expect(harness.store.canvas.nodes[id: first]?.shortcutDigit == nil)
    #expect(harness.store.canvas.nodes[id: second]?.shortcutDigit == 3)
  }

  @Test
  func setTileShortcutRemovesWhenTheDigitIsOmitted() async throws {
    let harness = try await makeHarness()
    let id = try #require(harness.store.canvas.nodes.first?.id)
    harness.store.send(.canvas(.setTileShortcut(id, digit: 8)))

    let payload = try await harness.call(
      "mosaic_set_tile_shortcut",
      ["tile_id": .string(id.rawValue.uuidString)]
    )

    #expect(payload["shortcut_digit"] == .null)
    #expect(harness.store.canvas.nodes[id: id]?.shortcutDigit == nil)
  }

  @Test
  func setTileShortcutRejectsDigitsThatAreNotChords() async throws {
    let harness = try await makeHarness()
    let id = try #require(harness.store.canvas.nodes.first?.id)

    for digit: JSONValue in [0, 10, 2.5, "3"] {
      await #expect(throws: MCPToolFailure.self) {
        _ = try await harness.call(
          "mosaic_set_tile_shortcut",
          ["tile_id": .string(id.rawValue.uuidString), "digit": digit]
        )
      }
    }
    #expect(harness.store.canvas.nodes[id: id]?.shortcutDigit == nil)
  }

  // MARK: - mosaic_create_tile

  /// The agent that had to guess the tile kinds from whatever happened to be
  /// on the canvas is what the schema enum prevents — and every kind it lists
  /// has to actually work.
  @Test
  func createTileCoversEveryKindAndAdvertisesThemInItsSchema() async throws {
    let harness = try await makeHarness()
    let schema = try harness.tool("mosaic_create_tile").inputSchema
    let kindEnum = try #require(schema["properties"]?["kind"]?["enum"]?.arrayValue)
    #expect(
      Set(kindEnum.compactMap(\.stringValue)) == Set(CanvasNodeKind.allCases.map(\.rawValue))
    )

    for kind in CanvasNodeKind.allCases {
      let payload = try await harness.call("mosaic_create_tile", ["kind": .string(kind.rawValue)])
      let id = try #require(payload["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
      let node = try #require(harness.store.canvas.nodes[id: CanvasNodeID(rawValue: id)])
      #expect(node.kind == kind)
      #expect(!node.title.isEmpty, "an unnamed tile still gets its kind's default title")
    }
  }

  /// An agent tile is a terminal that enters a CLI, and which one is the whole
  /// difference. Without this the surface could only make toolless shells while
  /// the right-click menu made real ones.
  @Test
  func createTileGivesAnAgentTileItsTool() async throws {
    let harness = try await makeHarness()
    let schema = try harness.tool("mosaic_create_tile").inputSchema
    let agentEnum = try #require(schema["properties"]?["agent"]?["enum"]?.arrayValue)
    #expect(Set(agentEnum.compactMap(\.stringValue)) == Set(AgentTool.tileChoices.map(\.rawValue)))
    #expect(!agentEnum.compactMap(\.stringValue).contains("kiro"))

    let payload = try await harness.call(
      "mosaic_create_tile",
      ["kind": "agent", "agent": "claude"]
    )
    let id = try #require(payload["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let node = try #require(harness.store.canvas.nodes[id: CanvasNodeID(rawValue: id)])
    #expect(node.agentTool == .claude)

    let canvas = try await harness.call("mosaic_read_canvas")
    let tile = try #require(
      canvas["tiles"]?.arrayValue?
        .first { $0["id"]?.stringValue == id.uuidString }
    )
    #expect(tile["agent"]?.stringValue == "claude", "readable back under the name it was set with")
    #expect(tile["session_id"]?.stringValue == id.uuidString)
  }

  /// The runtime tools have to reach an agent tile too — it is the same view
  /// and the same PTY, and it is the tile an agent most wants to drive. A
  /// fresh shell is entered into the CLI; reusing a running one types nothing,
  /// or every start call would send `claude` into a session already in it.
  @Test
  func startTerminalEntersAnAgentTilesCLIOnceAndReportsIt() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call(
      "mosaic_create_tile",
      ["kind": "agent", "agent": "grok"]
    )
    let tileID = try #require(created["tile_id"]?.stringValue)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: tileID)))

    let started = try await harness.call("mosaic_start_terminal", ["tile_id": .string(tileID)])
    #expect(started["started"]?.boolValue == true)
    #expect(started["agent"]?.stringValue == "grok")
    let command = try #require(harness.fakeTerminal.sessions[id]?.startupCommand)
    #expect(command.hasPrefix("grok"))
    #expect(!command.contains("--session-id"))
    #expect(started["resumed"]?.boolValue == false)

    let again = try await harness.call("mosaic_start_terminal", ["tile_id": .string(tileID)])
    #expect(again["reused"]?.boolValue == true)
    #expect(
      harness.fakeTerminal.sessions[id]?.startupCommand == command,
      "reuse must not enter the CLI a second time"
    )
  }

  /// The tool belongs to agent tiles, and a terminal that quietly accepted one
  /// would report a tile that runs something it does not run.
  @Test
  func createTileRefusesAnAgentToolOnEveryOtherKind() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_create_tile", ["kind": "terminal", "agent": "claude"])
    }
  }

  @Test
  func createTileRejectsAKindThatDoesNotExist() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_create_tile", ["kind": "spreadsheet"])
    }
  }

  @Test
  func createTileAdvertisesUrlAndWindowId() async throws {
    let harness = try await makeHarness()
    let properties = try harness.tool("mosaic_create_tile").inputSchema["properties"]
    #expect(properties?["url"]?["type"]?.stringValue == "string")
    #expect(properties?["window_id"]?["type"]?.stringValue == "integer")
  }

  @Test
  func createTileBindsAWebPageInOneShot() async throws {
    let harness = try await makeHarness()
    let address = try #require(WebAddress("example.com/docs"))
    let payload = try await harness.call(
      "mosaic_create_tile",
      ["kind": "web", "url": "example.com/docs"]
    )
    let id = try #require(payload["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let node = try #require(harness.store.canvas.nodes[id: CanvasNodeID(rawValue: id)])
    #expect(payload["homepage"]?.stringValue == address.contentValue)
    #expect(payload["host"]?.stringValue == "example.com")
    #expect(payload["title"]?.stringValue == "example.com")
    #expect(node.kind == .web)
    #expect(node.content == address.contentValue)
    #expect(node.title == "example.com")
  }

  @Test
  func createTileBindsAWindowInOneShotAndReportsItStreaming() async throws {
    let harness = try await makeHarness()
    let payload = try await harness.call(
      "mosaic_create_tile",
      ["kind": "windowStream", "window_id": .number(501)]
    )
    let id = CanvasNodeID(
      rawValue: try #require(payload["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    )
    #expect(payload["app"]?.stringValue == "Xcode")
    #expect(payload["bundle_id"]?.stringValue == "com.apple.dt.Xcode")
    #expect(payload["window_title"]?.stringValue == "Mosaic.xcodeproj")
    #expect(payload["status"]?.stringValue == "streaming")
    #expect(payload["title"]?.stringValue == "Xcode")
    #expect(harness.fakeWindow.bound[id]?.id == 501)
    let node = try #require(harness.store.canvas.nodes[id: id])
    #expect(
      WindowStreamBinding(content: node.content)?.bundleIdentifier == "com.apple.dt.Xcode"
    )
  }

  @Test
  func createTileHonorsATitleOnABoundSurface() async throws {
    let harness = try await makeHarness()
    let payload = try await harness.call(
      "mosaic_create_tile",
      ["kind": "web", "url": "https://example.com", "title": "Docs"]
    )
    #expect(payload["title"]?.stringValue == "Docs")
    #expect(payload["host"]?.stringValue == "example.com")
  }

  @Test
  func createTileRefusesUrlOnEveryOtherKind() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_create_tile",
        ["kind": "note", "url": "https://example.com"]
      )
    }
  }

  @Test
  func createTileRefusesWindowIdOnEveryOtherKind() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_create_tile",
        ["kind": "web", "window_id": .number(501)]
      )
    }
  }

  @Test
  func createTileRefusesUrlAndWindowIdTogether() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_create_tile",
        ["kind": "web", "url": "https://example.com", "window_id": .number(501)]
      )
    }
  }

  @Test
  func createTileRejectsAnIllegalUrl() async throws {
    let harness = try await makeHarness()
    let before = harness.store.canvas.nodes.count
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_create_tile",
        ["kind": "web", "url": "javascript:alert(1)"]
      )
    }
    #expect(harness.store.canvas.nodes.count == before)
  }

  @Test
  func createTileDoesNotBindWhenCreateFails() async throws {
    let harness = try await makeHarness(roomLoaded: false)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_create_tile",
        ["kind": "windowStream", "window_id": .number(501)]
      )
    }
    #expect(harness.fakeWindow.bound.isEmpty)
    #expect(harness.store.canvas.nodes.isEmpty)
  }

  /// Only a note has a body. Quietly accepting content for a terminal would
  /// tell the agent it stored something nothing renders.
  @Test
  func updateTileRefusesContentForKindsWithoutABody() async throws {
    let harness = try await makeHarness()
    let terminal = try #require(harness.store.canvas.nodes.first { $0.kind == .terminal })

    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_update_tile",
        ["tile_id": .string(terminal.id.rawValue.uuidString), "content": "echo hi"]
      )
    }
    let renamed = try await harness.call(
      "mosaic_update_tile",
      ["tile_id": .string(terminal.id.rawValue.uuidString), "title": "Build"]
    )
    #expect(renamed["tile_id"]?.stringValue == terminal.id.rawValue.uuidString)
    #expect(harness.store.canvas.nodes[id: terminal.id]?.title == "Build")
  }

  // MARK: - Rooms

  /// The gap the owner hit: an agent could not make a room at all. Creating one
  /// opens it, and the tool waits for that rather than handing back a room id
  /// the very next call would be told is not loaded.
  @Test
  func createRoomOpensItAndReportsWhatToBuildIn() async throws {
    let harness = try await makeHarness()
    let before = try #require(harness.store.roomID)

    let payload = try await harness.call(
      "mosaic_create_room",
      ["name": "Gallery", "workspace_name": "Kinds"]
    )

    #expect(payload["opened"] == .bool(true))
    let roomID = try #require(payload["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let workspaceID = try #require(
      payload["workspace_id"]?.stringValue.flatMap(UUID.init(uuidString:))
    )
    #expect(roomID != before)
    #expect(harness.store.roomID == roomID)
    // Reported ids have to be usable straight away — that is the whole point
    // of choosing them up front.
    let region = try #require(harness.store.canvas.workspaces.first { $0.id == workspaceID })
    #expect(!region.frame.isEmpty)
    let tile = try await harness.call(
      "mosaic_create_tile",
      ["kind": "note", "workspace_id": .string(workspaceID.uuidString), "title": "Inside"]
    )
    #expect(tile["workspace_id"]?.stringValue == workspaceID.uuidString)
  }

  /// Creating without opening still has to wait until the room exists in the
  /// outline — otherwise the agent cannot open it on the next call.
  @Test
  func createRoomWithoutOpeningWaitsForTheOutline() async throws {
    let harness = try await makeHarness()
    let before = try #require(harness.store.roomID)

    let payload = try await harness.call(
      "mosaic_create_room",
      ["name": "Archive", "open": false]
    )

    #expect(payload["opened"] == .bool(false))
    let roomID = try #require(payload["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let workspaceID = try #require(
      payload["workspace_id"]?.stringValue.flatMap(UUID.init(uuidString:))
    )
    #expect(harness.store.roomID == before, "the canvas did not switch")
    #expect(
      harness.store.outline.contains { room in
        room.id == roomID && room.workspaces.contains { $0.id == workspaceID }
      },
      "the tool waited until the room was discoverable"
    )
  }

  @Test
  func openRoomSwitchesTheCanvasBackAndForth() async throws {
    let harness = try await makeHarness()
    let first = try #require(harness.store.roomID)
    let created = try await harness.call("mosaic_create_room", ["name": "Second"])
    let second = try #require(created["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    try #require(harness.store.roomID == second)

    let payload = try await harness.call(
      "mosaic_open_room",
      ["room_id": .string(first.uuidString)]
    )

    #expect(payload["opened"] == .bool(true))
    #expect(harness.store.roomID == first)
    #expect(!harness.store.canvas.nodes.isEmpty, "the demo room's tiles came back")
  }

  /// Switching workspaces inside the loaded room is the same tool as opening
  /// another room — and it has to wait for the focus, not only the room id.
  @Test
  func openRoomSwitchesWorkspacesInsideTheLoadedRoom() async throws {
    let harness = try await makeHarness()
    let roomID = try #require(harness.store.roomID)
    let firstWorkspace = try #require(harness.store.activeWorkspaceID)
    // Defaults to the loaded room — the harness does not ship an outline, so
    // an explicit room_id would be rejected before the switch is tested.
    let created = try await harness.call("mosaic_create_workspace", ["name": "Side"])
    let secondWorkspace = try #require(
      created["workspace_id"]?.stringValue.flatMap(UUID.init(uuidString:))
    )
    try #require(created["placed_on_canvas"] == .bool(true))

    let payload = try await harness.call(
      "mosaic_open_room",
      [
        "room_id": .string(roomID.uuidString),
        "workspace_id": .string(secondWorkspace.uuidString),
      ]
    )

    #expect(payload["opened"] == .bool(true))
    #expect(payload["workspace_id"]?.stringValue == secondWorkspace.uuidString)
    #expect(harness.store.roomID == roomID)
    #expect(harness.store.activeWorkspaceID == secondWorkspace)
    #expect(harness.store.activeWorkspaceID != firstWorkspace)
  }

  /// A workspace created while its room is off-screen starts unplaced (zero
  /// frame). Opening that room must place it so the sidebar row is navigable
  /// and can hold tiles.
  @Test
  func openRoomPlacesAPreviouslyUnplacedWorkspace() async throws {
    let harness = try await makeHarness()
    let home = try #require(harness.store.roomID)

    let other = try await harness.call(
      "mosaic_create_room",
      ["name": "Unplaced Host", "open": false]
    )
    let otherRoom = try #require(other["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let unplaced = try await harness.call(
      "mosaic_create_workspace",
      ["name": "Ghost", "room_id": .string(otherRoom.uuidString)]
    )
    let workspaceID = try #require(
      unplaced["workspace_id"]?.stringValue.flatMap(UUID.init(uuidString:))
    )
    #expect(unplaced["placed_on_canvas"] == .bool(false))
    try #require(harness.store.roomID == home)

    let payload = try await harness.call(
      "mosaic_open_room",
      [
        "room_id": .string(otherRoom.uuidString),
        "workspace_id": .string(workspaceID.uuidString),
      ]
    )

    #expect(payload["opened"] == .bool(true))
    #expect(harness.store.roomID == otherRoom)
    #expect(harness.store.activeWorkspaceID == workspaceID)
    let region = try #require(
      harness.store.canvas.workspaces.first { $0.id == workspaceID },
      "opening the room places the ghost so it is on the canvas"
    )
    #expect(!region.frame.isEmpty)
  }

  /// Free-tile-only rooms are valid. Emptying every workspace must not make
  /// the room unopenable through the agent surface.
  @Test
  func openRoomWorksWhenTheRoomHasOnlyFreeTiles() async throws {
    let harness = try await makeHarness()
    let home = try #require(harness.store.roomID)
    let homeWorkspace = try #require(harness.store.activeWorkspaceID)

    let created = try await harness.call(
      "mosaic_create_room",
      ["name": "Free Only", "open": true]
    )
    let freeRoom = try #require(created["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let starter = try #require(
      created["workspace_id"]?.stringValue.flatMap(UUID.init(uuidString:))
    )

    // Drop a free note, then remove every workspace so only free tiles remain.
    let note = try await harness.call(
      "mosaic_create_tile",
      ["kind": "note", "title": "Loose", "content": "no region"]
    )
    let noteID = try #require(note["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    // Move outside any region (starter is on the origin).
    _ = try await harness.call(
      "mosaic_move_tile",
      [
        "tile_id": .string(noteID.uuidString),
        "x": .number(2_000),
        "y": .number(2_000),
      ]
    )
    _ = try await harness.call(
      "mosaic_delete_workspace",
      ["workspace_id": .string(starter.uuidString), "delete_tiles": false]
    )
    #expect(harness.store.canvas.workspaces.isEmpty)
    #expect(harness.store.canvas.nodes.contains { $0.id.rawValue == noteID })

    // Leave and come back — previously this failed with "no workspace to activate".
    _ = try await harness.call(
      "mosaic_open_room",
      [
        "room_id": .string(home.uuidString),
        "workspace_id": .string(homeWorkspace.uuidString),
      ]
    )
    try #require(harness.store.roomID == home)

    let reopened = try await harness.call(
      "mosaic_open_room",
      ["room_id": .string(freeRoom.uuidString)]
    )
    #expect(reopened["opened"] == .bool(true))
    #expect(reopened["workspace_id"] == .null)
    #expect(harness.store.roomID == freeRoom)
    #expect(harness.store.activeWorkspaceID == nil)
    #expect(harness.store.canvas.workspaces.isEmpty)
    #expect(
      harness.store.canvas.nodes.contains { $0.id.rawValue == noteID },
      "the free tile is still on the canvas"
    )
  }

  // MARK: - Workspaces

  /// A workspace created in a room that is not on screen joins the outline,
  /// never the loaded canvas — the tool must not wait three seconds for a
  /// placement that will never come.
  @Test
  func createWorkspaceInAnUnloadedRoomJoinsTheOutlineOnly() async throws {
    let harness = try await makeHarness()
    let loaded = try #require(harness.store.roomID)
    let other = try await harness.call(
      "mosaic_create_room",
      ["name": "Elsewhere", "open": false]
    )
    let otherRoom = try #require(other["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    try #require(harness.store.roomID == loaded)

    let payload = try await harness.call(
      "mosaic_create_workspace",
      [
        "name": "Offscreen",
        "room_id": .string(otherRoom.uuidString),
      ]
    )

    let workspaceID = try #require(
      payload["workspace_id"]?.stringValue.flatMap(UUID.init(uuidString:))
    )
    #expect(payload["placed_on_canvas"] == .bool(false))
    #expect(payload["room_id"]?.stringValue == otherRoom.uuidString)
    #expect(harness.store.canvas.workspaces.contains { $0.id == workspaceID } == false)
    #expect(
      harness.store.outline
        .first { $0.id == otherRoom }?
        .workspaces.contains { $0.id == workspaceID } == true
    )
  }

  /// Updating a workspace's active identity does not reclassify or relocate
  /// tiles: explicit membership remains the durable fact, independent of the
  /// legacy presentation rectangle (which MCP no longer mutates).
  @Test
  func updateWorkspaceLeavesItsTilesIndependentOfPresentation() async throws {
    let harness = try await makeHarness()
    let region = try #require(harness.store.canvas.workspaces.first)
    let inside = harness.store.canvas.nodes.filter { $0.workspaceID == region.id }
    try #require(!inside.isEmpty)
    let summary = "Updated without moving members"

    _ = try await harness.call(
      "mosaic_update_workspace",
      [
        "workspace_id": .string(region.id.uuidString),
        "summary": .string(summary),
      ]
    )

    let updated = try #require(harness.store.canvas.workspaces.first { $0.id == region.id })
    #expect(updated.summary == summary)
    for node in inside {
      let moved = try #require(harness.store.canvas.nodes[id: node.id])
      #expect(moved.workspaceID == region.id)
      #expect(moved.frame == node.frame, "workspace identity updates do not move its tiles")
    }
  }

  @Test
  func deleteWorkspaceReportsWhatHappenedToTheTiles() async throws {
    let harness = try await makeHarness()
    let region = try #require(harness.store.canvas.workspaces.first)
    let contained = harness.store.canvas.nodes.filter { $0.workspaceID == region.id }.count
    try #require(contained > 0)

    let payload = try await harness.call(
      "mosaic_delete_workspace",
      ["workspace_id": .string(region.id.uuidString)]
    )

    #expect(payload["freed_tile_count"]?.numberValue == Double(contained))
    #expect(payload["deleted_tile_count"]?.numberValue == 0)
    #expect(harness.store.canvas.nodes.count >= contained)
  }

  @Test
  func readCanvasReportsFoldAndHiddenMembership() async throws {
    let harness = try await makeHarness()
    let workspace = try #require(harness.store.canvas.workspaces.first)
    let member = try #require(harness.store.canvas.nodes.first { $0.workspaceID == workspace.id })

    let before = try await harness.call("mosaic_read_canvas")
    let beforeWorkspaces = try #require(before["workspaces"]?.arrayValue)
    let beforeRow = try #require(
      beforeWorkspaces.first { $0["id"]?.stringValue == workspace.id.uuidString }
    )
    #expect(beforeRow["is_folded"]?.boolValue == false)
    let beforeTiles = try #require(before["tiles"]?.arrayValue)
    let beforeTile = try #require(
      beforeTiles.first { $0["id"]?.stringValue == member.id.rawValue.uuidString }
    )
    #expect(beforeTile["hidden"]?.boolValue == false)
    #expect(beforeTile["workspace_id"]?.stringValue == workspace.id.uuidString)

    _ = try await harness.call(
      "mosaic_update_workspace",
      [
        "workspace_id": .string(workspace.id.uuidString),
        "is_folded": .bool(true),
      ]
    )
    #expect(harness.store.canvas.workspaces.first { $0.id == workspace.id }?.isFolded == true)

    let after = try await harness.call("mosaic_read_canvas")
    let afterWorkspaces = try #require(after["workspaces"]?.arrayValue)
    let afterRow = try #require(
      afterWorkspaces.first { $0["id"]?.stringValue == workspace.id.uuidString }
    )
    #expect(afterRow["is_folded"]?.boolValue == true)
    let afterTiles = try #require(after["tiles"]?.arrayValue)
    let afterTile = try #require(
      afterTiles.first { $0["id"]?.stringValue == member.id.rawValue.uuidString }
    )
    #expect(afterTile["hidden"]?.boolValue == true)

    let overview = try await harness.call("mosaic_overview")
    let rooms = try #require(overview["rooms"]?.arrayValue)
    let room = try #require(
      rooms.first { $0["id"]?.stringValue == harness.store.roomID?.uuidString }
    )
    let overviewWorkspace = try #require(
      room["workspaces"]?.arrayValue?.first {
        $0["id"]?.stringValue == workspace.id.uuidString
      }
    )
    #expect(overviewWorkspace["is_folded"]?.boolValue == true)
  }

  @Test
  func setTileWorkspaceConnectsDisconnectsAndReplugsAtomically() async throws {
    let harness = try await makeHarness()
    let workspaceA = try #require(harness.store.canvas.workspaces.first)
    let member = try #require(
      harness.store.canvas.nodes.first { $0.workspaceID == workspaceA.id }
    )
    let createdFree = try await harness.call(
      "mosaic_create_tile",
      ["kind": "note", "title": "Loose"]
    )
    let freeID = CanvasNodeID(
      rawValue: try #require(createdFree["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    )
    let free = try #require(harness.store.canvas.nodes[id: freeID])

    let connected = try await harness.call(
      "mosaic_set_tile_workspace",
      [
        "tile_ids": [.string(freeID.rawValue.uuidString)],
        "workspace_id": .string(workspaceA.id.uuidString),
      ]
    )
    #expect(connected["workspace_id"]?.stringValue == workspaceA.id.uuidString)
    let connectedTiles = try #require(connected["tiles"]?.arrayValue)
    #expect(connectedTiles.count == 1)
    #expect(connectedTiles[0]["old_workspace_id"] == .null)
    #expect(connectedTiles[0]["workspace_id"]?.stringValue == workspaceA.id.uuidString)
    #expect(harness.store.canvas.nodes[id: free.id]?.workspaceID == workspaceA.id)
    #expect(harness.store.canvas.nodes[id: free.id]?.frame == free.frame)

    let missing = UUID()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_set_tile_workspace",
        [
          "tile_ids": [
            .string(free.id.rawValue.uuidString),
            .string(missing.uuidString),
          ],
          "workspace_id": .string(workspaceA.id.uuidString),
        ]
      )
    }
    #expect(harness.store.canvas.nodes[id: free.id]?.workspaceID == workspaceA.id)

    let disconnected = try await harness.call(
      "mosaic_set_tile_workspace",
      ["tile_ids": [.string(free.id.rawValue.uuidString)]]
    )
    #expect(disconnected["workspace_id"] == .null)
    #expect(harness.store.canvas.nodes[id: free.id]?.workspaceID == nil)
  }

  @Test
  func setWorkspaceShortcutAssignsAndClears() async throws {
    let harness = try await makeHarness()
    let workspace = try #require(harness.store.canvas.workspaces.first)
    let assigned = try await harness.call(
      "mosaic_set_workspace_shortcut",
      [
        "workspace_id": .string(workspace.id.uuidString),
        "digit": .number(3),
      ]
    )
    #expect(assigned["shortcut_digit"]?.numberValue == 3)
    #expect(harness.store.canvas.workspaces.first?.shortcutDigit == 3)

    let cleared = try await harness.call(
      "mosaic_set_workspace_shortcut",
      ["workspace_id": .string(workspace.id.uuidString)]
    )
    #expect(cleared["shortcut_digit"] == .null)
    #expect(harness.store.canvas.workspaces.first?.shortcutDigit == nil)
  }

  @Test
  func presentWorkspaceIdFocusesHarnessInsteadOfFullscreen() async throws {
    let harness = try await makeHarness()
    let workspace = try #require(harness.store.canvas.workspaces.first)
    let payload = try await harness.call(
      "mosaic_present",
      ["workspace_id": .string(workspace.id.uuidString)]
    )
    #expect(payload["mode"]?.stringValue == "harness")
    #expect(payload["workspace_id"]?.stringValue == workspace.id.uuidString)
    #expect(payload["maximized_workspace_id"] == .null)
    #expect(harness.store.canvas.maximizedRegionID == nil)
    #expect(harness.store.canvas.maximizedNodeID == nil)
    #expect(harness.store.activeWorkspaceID == workspace.id)
  }

  // MARK: - Presentation

  /// The point of the presentation tools: an agent can put things on screen and
  /// read back what the user is looking at, without a screenshot.
  @Test
  func presentationToolsDriveTheWindowAndReadBackThroughReadCanvas() async throws {
    let harness = try await makeHarness()
    let region = try #require(harness.store.canvas.workspaces.first)
    let node = try #require(harness.store.canvas.nodes.first)

    _ = try await harness.call("mosaic_select_tiles", ["tile_ids": [.string(node.id.rawValue.uuidString)]])
    _ = try await harness.call("mosaic_set_background_style", ["style": "dots"])
    _ = try await harness.call("mosaic_set_camera", ["zoom": 2])
    _ = try await harness.call(
      "mosaic_present",
      ["tile_id": .string(node.id.rawValue.uuidString)]
    )

    let canvas = try await harness.call("mosaic_read_canvas")
    let presentation = try #require(canvas["presentation"])
    #expect(presentation["maximized_workspace_id"]?.stringValue == nil)
    #expect(presentation["maximized_tile_id"]?.stringValue == node.id.rawValue.uuidString)
    #expect(presentation["background_style"]?.stringValue == "dots")
    let selected = try #require(presentation["selected_tile_ids"]?.arrayValue)
    #expect(selected.compactMap(\.stringValue) == [node.id.rawValue.uuidString])
    #expect(harness.store.canvas.viewport.zoom == 2)

    _ = try await harness.call("mosaic_present")
    #expect(!harness.store.canvas.isPresentingMaximize)
  }

  @Test
  func lockToolLocksAndDoesNotOfferUnlock() async throws {
    let harness = try await makeHarness()
    #expect(harness.tools.contains { $0.name == "mosaic_unlock" } == false)
    let payload = try await harness.call("mosaic_lock")
    #expect(payload["locked"]?.boolValue == true)
    #expect(harness.store.isAppLocked)
  }

  /// Interpolation frames update the live camera; only a settled frame writes
  /// the room's saved viewport. `read_canvas` always reports the latest.
  @Test
  func setCameraTransientFramesDoNotPersistButReadCanvasSeesThem() async throws {
    let harness = try await makeHarness()
    let roomID = try #require(harness.store.roomID)
    let workspaceID = try #require(harness.store.activeWorkspaceID)
    let before = harness.store.canvas.viewport

    let mid = try await harness.call(
      "mosaic_set_camera",
      [
        "center_x": .number(111),
        "center_y": .number(222),
        "zoom": .number(1.75),
        "settled": false,
      ]
    )
    #expect(mid["settled"] == .bool(false))
    #expect(harness.store.canvas.viewport.center.x == 111)
    #expect(harness.store.canvas.viewport.center.y == 222)
    #expect(harness.store.canvas.viewport.zoom == 1.75)

    let live = try await harness.call("mosaic_read_canvas")
    #expect(live["viewport"]?["center_x"]?.numberValue == 111)
    #expect(live["viewport"]?["zoom"]?.numberValue == 1.75)

    // Give any accidental persist a moment, then reload: the saved camera
    // must still be the pre-transient one.
    try await Task.sleep(for: .milliseconds(150))
    let reloaded = try await RoomStore.activateWorkspace(
      roomID: roomID,
      workspaceID: workspaceID
    )
    #expect(reloaded.viewport.center == before.center)
    #expect(reloaded.viewport.zoom == before.zoom)

    let final = try await harness.call(
      "mosaic_set_camera",
      [
        "center_x": .number(333),
        "center_y": .number(444),
        "zoom": .number(2.25),
        "settled": true,
      ]
    )
    #expect(final["settled"] == .bool(true))
    var saved: RoomSnapshot?
    for _ in 0..<50 {
      try await Task.sleep(for: .milliseconds(20))
      let snap = try await RoomStore.activateWorkspace(
        roomID: roomID,
        workspaceID: workspaceID
      )
      if snap.viewport.center.x == 333, snap.viewport.zoom == 2.25 {
        saved = snap
        break
      }
    }
    let persisted = try #require(saved, "settled camera should reach the database")
    #expect(persisted.viewport.center.y == 444)
  }

  @Test
  func presentRefusesTwoTargetsAtOnce() async throws {
    let harness = try await makeHarness()
    let region = try #require(harness.store.canvas.workspaces.first)
    let node = try #require(harness.store.canvas.nodes.first)

    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_present",
        [
          "tile_id": .string(node.id.rawValue.uuidString),
          "workspace_id": .string(region.id.uuidString),
        ]
      )
    }
  }

  /// One history, shared with the user — the agent undoes its own edit here,
  /// but ⌘Z would have reached the same step.
  @Test
  func undoStepsBackOverAnAgentEditAndRedoRestoresIt() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_undo")
    }

    let created = try await harness.call("mosaic_create_tile", ["kind": "note", "title": "Draft"])
    let id = CanvasNodeID(
      rawValue: try #require(created["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    )

    _ = try await harness.call("mosaic_undo")
    #expect(harness.store.canvas.nodes[id: id] == nil)

    _ = try await harness.call("mosaic_redo")
    #expect(harness.store.canvas.nodes[id: id] != nil)
  }

  // MARK: - Terminal runtime tools

  @Test
  func startTerminalRejectsWrongKind() async throws {
    let harness = try await makeHarness()
    let note = try await harness.call("mosaic_create_tile", ["kind": "note", "title": "N"])
    let id = try #require(note["tile_id"]?.stringValue)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_start_terminal", ["tile_id": .string(id)])
    }
  }

  @Test
  func sendAndReadRequireStartedSession() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call(
      "mosaic_create_tile",
      ["kind": "terminal", "title": "Shell"]
    )
    let id = try #require(created["tile_id"]?.stringValue)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_send_terminal_input",
        ["tile_id": .string(id), "text": .string("hi")]
      )
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_read_terminal", ["tile_id": .string(id)])
    }
  }

  @Test
  func startTerminalIsIdempotentAndCanFocus() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call(
      "mosaic_create_tile",
      ["kind": "terminal", "title": "Shell"]
    )
    let idString = try #require(created["tile_id"]?.stringValue)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: idString)))

    let first = try await harness.call(
      "mosaic_start_terminal",
      ["tile_id": .string(idString), "focus": .bool(true)]
    )
    #expect(first["started"] == .bool(true))
    #expect(first["reused"] == .bool(false))
    #expect(first["is_running"] == .bool(true))
    #expect(first["ready_for_input"] == .bool(true))
    #expect(first["focus_mode"] == .string("camera"))
    #expect(harness.store.canvas.focusedNodeID == id)

    let second = try await harness.call(
      "mosaic_start_terminal",
      ["tile_id": .string(idString), "focus": .bool(false)]
    )
    #expect(second["started"] == .bool(false))
    #expect(second["reused"] == .bool(true))
    #expect(second["focus_mode"] == .null)
    #expect(harness.fakeTerminal.sessions[id]?.startedCount == 2)
  }

  @Test
  func sendTerminalInputSubmitSemanticsAndSizeCap() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call(
      "mosaic_create_tile",
      ["kind": "terminal", "title": "Shell"]
    )
    let idString = try #require(created["tile_id"]?.stringValue)
    _ = try await harness.call("mosaic_start_terminal", ["tile_id": .string(idString)])

    let sent = try await harness.call(
      "mosaic_send_terminal_input",
      [
        "tile_id": .string(idString),
        "text": .string("echo hi"),
        "submit": .bool(true),
      ]
    )
    // "echo hi" (7) + CR (1) — never echo the content itself.
    #expect(sent["byte_count"] == .number(8))
    #expect(sent["submitted"] == .bool(true))
    #expect(sent["text"] == nil)
    #expect(harness.fakeTerminal.lastSent?.text == "echo hi")
    #expect(harness.fakeTerminal.lastSent?.submit == true)

    let huge = String(repeating: "a", count: TerminalSessionStore.maxInputBytes + 1)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_send_terminal_input",
        ["tile_id": .string(idString), "text": .string(huge)]
      )
    }
  }

  @Test
  func readTerminalBoundedTruncatedAndWaitMarker() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call(
      "mosaic_create_tile",
      ["kind": "terminal", "title": "Shell"]
    )
    let idString = try #require(created["tile_id"]?.stringValue)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: idString)))
    _ = try await harness.call("mosaic_start_terminal", ["tile_id": .string(idString)])

    harness.fakeTerminal.sessions[id]?.screen = String(repeating: "x", count: 100)
    let truncated = try await harness.call(
      "mosaic_read_terminal",
      ["tile_id": .string(idString), "max_bytes": .number(16)]
    )
    #expect(truncated["truncated"] == .bool(true))
    #expect(truncated["byte_count"] == .number(16))
    #expect(truncated["matched"] == .null)

    harness.fakeTerminal.sessions[id]?.screen = "hello MOSAIC_MARKER world"
    let matched = try await harness.call(
      "mosaic_read_terminal",
      [
        "tile_id": .string(idString),
        "wait_for": .string("MOSAIC_MARKER"),
        "timeout_ms": .number(200),
      ]
    )
    #expect(matched["matched"] == .bool(true))
    #expect(matched["text"]?.stringValue?.contains("MOSAIC_MARKER") == true)

    harness.fakeTerminal.sessions[id]?.screen = "nothing here"
    let timedOut = try await harness.call(
      "mosaic_read_terminal",
      [
        "tile_id": .string(idString),
        "wait_for": .string("NEVER_SHOWS"),
        "timeout_ms": .number(80),
      ]
    )
    #expect(timedOut["matched"] == .bool(false))
  }

  @Test
  func readTerminalRejectsFractionalAndOutOfRangeBounds() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call(
      "mosaic_create_tile",
      ["kind": "terminal", "title": "Shell"]
    )
    let idString = try #require(created["tile_id"]?.stringValue)
    _ = try await harness.call("mosaic_start_terminal", ["tile_id": .string(idString)])

    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_read_terminal",
        ["tile_id": .string(idString), "max_bytes": .number(16.5)]
      )
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_read_terminal",
        ["tile_id": .string(idString), "timeout_ms": .number(100.5)]
      )
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_read_terminal",
        ["tile_id": .string(idString), "max_bytes": .number(0)]
      )
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_read_terminal",
        [
          "tile_id": .string(idString),
          "max_bytes": .number(Double(TerminalSessionStore.maxReadBytes + 1)),
        ]
      )
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_read_terminal",
        ["tile_id": .string(idString), "timeout_ms": .number(10_001)]
      )
    }
  }

  @Test
  func deleteTerminalTileClosesRuntime() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call(
      "mosaic_create_tile",
      ["kind": "terminal", "title": "Shell"]
    )
    let idString = try #require(created["tile_id"]?.stringValue)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: idString)))
    _ = try await harness.call("mosaic_start_terminal", ["tile_id": .string(idString)])
    #expect(harness.fakeTerminal.sessions[id] != nil)

    _ = try await harness.call("mosaic_delete_tile", ["tile_id": .string(idString)])
    #expect(harness.fakeTerminal.sessions[id] == nil)
    #expect(harness.fakeTerminal.closed.contains(id))
  }

  // MARK: - Window runtime

  /// Creates a windowStream tile the way an agent would, and hands back its id.
  private func makeWindowTile(_ harness: Harness) async throws -> String {
    let created = try await harness.call(
      "mosaic_create_tile",
      ["kind": "windowStream", "title": "Window"]
    )
    return try #require(created["tile_id"]?.stringValue)
  }

  @Test
  func listWindowsReportsWhatCanBeShown() async throws {
    let harness = try await makeHarness()
    let payload = try await harness.call("mosaic_list_windows")
    let windows = try #require(payload["windows"]?.arrayValue)
    #expect(windows.count == 1)
    #expect(windows.first?["app"]?.stringValue == "Xcode")
    #expect(windows.first?["window_id"]?.numberValue == 501)
  }

  @Test
  func listWindowsSaysWhatToFixWhenPermissionIsMissing() async throws {
    let harness = try await makeHarness()
    harness.fakeWindow.listingFails = true
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_list_windows")
    }
  }

  @Test
  func bindingAWindowStoresItOnTheTileAndOpensTheStream() async throws {
    let harness = try await makeHarness()
    let idString = try await makeWindowTile(harness)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: idString)))

    let payload = try await harness.call(
      "mosaic_bind_window",
      ["tile_id": .string(idString), "window_id": .number(501)]
    )

    #expect(payload["app"]?.stringValue == "Xcode")
    #expect(payload["status"]?.stringValue == "streaming")
    #expect(harness.fakeWindow.bound[id]?.id == 501)
    let node = try #require(harness.store.canvas.nodes[id: id])
    #expect(
      WindowStreamBinding(content: node.content)?.bundleIdentifier == "com.apple.dt.Xcode",
      "the durable binding has to survive on the tile, not just in the runtime"
    )
  }

  @Test
  func bindingRejectsATileThatIsNotAWindow() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call("mosaic_create_tile", ["kind": "note", "title": "Note"])
    let idString = try #require(created["tile_id"]?.stringValue)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_bind_window",
        ["tile_id": .string(idString), "window_id": .number(501)]
      )
    }
  }

  @Test
  func bindingRejectsAWindowThatHasSinceClosed() async throws {
    let harness = try await makeHarness()
    let idString = try await makeWindowTile(harness)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_bind_window",
        ["tile_id": .string(idString), "window_id": .number(999)]
      )
    }
  }

  @Test
  func unbindingClearsTheTileAndStopsTheStream() async throws {
    let harness = try await makeHarness()
    let idString = try await makeWindowTile(harness)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: idString)))
    _ = try await harness.call(
      "mosaic_bind_window",
      ["tile_id": .string(idString), "window_id": .number(501)]
    )

    let payload = try await harness.call(
      "mosaic_unbind_window",
      ["tile_id": .string(idString)]
    )

    #expect(payload["status"]?.stringValue == "unbound")
    #expect(harness.fakeWindow.unbound.contains(id))
    #expect(harness.store.canvas.nodes[id: id]?.content.isEmpty == true)
  }

  @Test
  func readCanvasSpellsOutWhatAWindowTileIsShowing() async throws {
    let harness = try await makeHarness()
    let idString = try await makeWindowTile(harness)

    var payload = try await harness.call("mosaic_read_canvas")
    var tile = try #require(
      payload["tiles"]?.arrayValue?.first { $0["id"]?.stringValue == idString }
    )
    #expect(tile["window"]?["bound"]?.boolValue == false)
    #expect(tile["window"]?["status"]?.stringValue == "unbound")

    _ = try await harness.call(
      "mosaic_bind_window",
      ["tile_id": .string(idString), "window_id": .number(501)]
    )
    payload = try await harness.call("mosaic_read_canvas")
    tile = try #require(
      payload["tiles"]?.arrayValue?.first { $0["id"]?.stringValue == idString }
    )
    #expect(tile["window"]?["bound"]?.boolValue == true)
    #expect(tile["window"]?["app"]?.stringValue == "Xcode")
    #expect(tile["window"]?["status"]?.stringValue == "streaming")
  }

  @Test
  func otherKindsCarryNoWindowBlock() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call("mosaic_create_tile", ["kind": "note", "title": "Note"])
    let idString = try #require(created["tile_id"]?.stringValue)

    let payload = try await harness.call("mosaic_read_canvas")
    let tile = try #require(
      payload["tiles"]?.arrayValue?.first { $0["id"]?.stringValue == idString }
    )
    #expect(tile["window"] == nil)
    #expect(tile["web"] == nil)
  }

  @Test
  func readCanvasSpellsOutAWebTilesHomepage() async throws {
    let harness = try await makeHarness()
    let empty = try await harness.call("mosaic_create_tile", ["kind": "web"])
    let emptyID = try #require(empty["tile_id"]?.stringValue)

    var payload = try await harness.call("mosaic_read_canvas")
    var tile = try #require(
      payload["tiles"]?.arrayValue?.first { $0["id"]?.stringValue == emptyID }
    )
    #expect(tile["web"]?["bound"]?.boolValue == false)
    #expect(tile["web"]?["homepage"] == .null)
    #expect(tile["web"]?["host"] == .null)

    let bound = try await harness.call(
      "mosaic_create_tile",
      ["kind": "web", "url": "https://example.com/docs"]
    )
    let boundID = try #require(bound["tile_id"]?.stringValue)
    payload = try await harness.call("mosaic_read_canvas")
    tile = try #require(
      payload["tiles"]?.arrayValue?.first { $0["id"]?.stringValue == boundID }
    )
    #expect(tile["web"]?["bound"]?.boolValue == true)
    #expect(tile["web"]?["homepage"]?.stringValue == "https://example.com/docs")
    #expect(tile["web"]?["host"]?.stringValue == "example.com")
  }

  @Test
  func setWebAddressRewritesTheHomepage() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call("mosaic_create_tile", ["kind": "web"])
    let idString = try #require(created["tile_id"]?.stringValue)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: idString)))
    let address = try #require(WebAddress("example.com/docs"))

    let payload = try await harness.call(
      "mosaic_set_web_address",
      ["tile_id": .string(idString), "url": "example.com/docs"]
    )
    #expect(payload["homepage"]?.stringValue == address.contentValue)
    #expect(payload["host"]?.stringValue == "example.com")
    #expect(harness.store.canvas.nodes[id: id]?.content == address.contentValue)
    #expect(harness.store.canvas.nodes[id: id]?.title == "example.com")
  }

  @Test
  func setWebAddressRejectsATileThatIsNotWeb() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call("mosaic_create_tile", ["kind": "note", "title": "Note"])
    let idString = try #require(created["tile_id"]?.stringValue)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_set_web_address",
        ["tile_id": .string(idString), "url": "https://example.com"]
      )
    }
  }

  @Test
  func setWebAddressRejectsAnIllegalUrl() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call("mosaic_create_tile", ["kind": "web"])
    let idString = try #require(created["tile_id"]?.stringValue)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_set_web_address",
        ["tile_id": .string(idString), "url": "javascript:alert(1)"]
      )
    }
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: idString)))
    #expect(harness.store.canvas.nodes[id: id]?.content.isEmpty == true)
  }

  @Test
  func deletingAWindowTileStopsItsCapture() async throws {
    let harness = try await makeHarness()
    let idString = try await makeWindowTile(harness)
    let id = CanvasNodeID(rawValue: try #require(UUID(uuidString: idString)))
    _ = try await harness.call(
      "mosaic_bind_window",
      ["tile_id": .string(idString), "window_id": .number(501)]
    )

    _ = try await harness.call("mosaic_delete_tile", ["tile_id": .string(idString)])
    #expect(harness.fakeWindow.closed.contains(id))
  }

  @Test
  func updateRoomPinsAndOverviewReportsIt() async throws {
    let harness = try await makeHarness()
    let roomID = try #require(harness.store.roomID)
    let payload = try await harness.call("mosaic_update_room", ["tint": "orange"])
    #expect(payload["room_id"]?.stringValue == roomID.uuidString)
    #expect(payload["pinned"] == .bool(true))
    #expect(payload["tint"] == .string("orange"))

    let overview = try await harness.call("mosaic_overview")
    let rooms = try #require(overview["rooms"]?.arrayValue)
    let room = try #require(
      rooms.first { $0["id"]?.stringValue == roomID.uuidString }
    )
    #expect(room["pinned"] == .bool(true))
    #expect(room["tint"] == .string("orange"))

    let cleared = try await harness.call("mosaic_update_room", ["tint": "none"])
    #expect(cleared["pinned"] == .bool(false))
    #expect(cleared["tint"] == .null)
  }

  @Test
  func updateRoomRefusesLobbyNameAndDirectory() async throws {
    let harness = try await makeHarness()
    let lobby = try #require(harness.store.outline.first { $0.isLobby })
    _ = try await harness.call(
      "mosaic_open_room",
      ["room_id": .string(lobby.id.uuidString)]
    )
    #expect(harness.store.roomID == lobby.id)

    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_update_room", ["name": "Kitchen"])
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_update_room", ["directory": "/tmp"])
    }
    #expect(harness.store.roomName == Room.lobbyName)
    #expect(harness.store.roomDirectory == nil)
  }

  @Test
  func deleteRoomRemovesAnUnopenedRoom() async throws {
    let harness = try await makeHarness()
    let loaded = try #require(harness.store.roomID)
    let created = try await harness.call(
      "mosaic_create_room",
      ["name": "Disposable", "open": false]
    )
    let roomID = try #require(created["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let payload = try await harness.call(
      "mosaic_delete_room",
      ["room_id": .string(roomID.uuidString)]
    )
    #expect(payload["room_id"]?.stringValue == roomID.uuidString)
    #expect(payload["name"]?.stringValue == "Disposable")
    #expect(payload["deleted_tile_count"] == .number(0))
    #expect(!harness.store.outline.contains { $0.id == roomID })
    #expect(harness.store.roomID == loaded)
  }

  @Test
  func deleteRoomSwitchesAwayWhenTheLoadedRoomGoes() async throws {
    let harness = try await makeHarness()
    let created = try await harness.call("mosaic_create_room", ["name": "Gone"])
    let roomID = try #require(created["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    #expect(harness.store.roomID == roomID)
    _ = try await harness.call(
      "mosaic_delete_room",
      ["room_id": .string(roomID.uuidString)]
    )
    #expect(harness.store.roomID != roomID)
    #expect(harness.store.roomID != nil)
    #expect(!harness.store.outline.contains { $0.id == roomID })
  }

  @Test
  func deleteRoomClosesTerminalsInThatRoomOnly() async throws {
    let harness = try await makeHarness()
    let keep = try await harness.call(
      "mosaic_create_tile",
      ["kind": "terminal", "title": "Keep"]
    )
    let keepID = CanvasNodeID(
      rawValue: try #require(keep["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    )
    _ = try await harness.call(
      "mosaic_start_terminal",
      ["tile_id": .string(keepID.rawValue.uuidString)]
    )
    let created = try await harness.call("mosaic_create_room", ["name": "Temp"])
    let tempID = try #require(created["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let doomed = try await harness.call(
      "mosaic_create_tile",
      ["kind": "terminal", "title": "Doomed"]
    )
    let doomedID = CanvasNodeID(
      rawValue: try #require(doomed["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    )
    _ = try await harness.call(
      "mosaic_start_terminal",
      ["tile_id": .string(doomedID.rawValue.uuidString)]
    )
    #expect(harness.fakeTerminal.sessions[keepID] != nil)
    #expect(harness.fakeTerminal.sessions[doomedID] != nil)

    _ = try await harness.call(
      "mosaic_delete_room",
      ["room_id": .string(tempID.uuidString)]
    )
    #expect(harness.fakeTerminal.closed.contains(doomedID))
    #expect(harness.fakeTerminal.sessions[doomedID] == nil)
    #expect(harness.fakeTerminal.sessions[keepID] != nil)
    #expect(!harness.fakeTerminal.closed.contains(keepID))
  }

  @Test
  func deleteRoomRefusesTheLobbyAndUnknownIds() async throws {
    let harness = try await makeHarness()
    let lobby = try #require(harness.store.outline.first { $0.isLobby })
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_delete_room",
        ["room_id": .string(lobby.id.uuidString)]
      )
    }
    #expect(harness.store.outline.contains { $0.id == lobby.id })
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_delete_room",
        ["room_id": .string(UUID().uuidString)]
      )
    }
  }

  // MARK: - soundtrack

  @Test
  func setRoomSoundtrackBindsACatalogSongAndReadCanvasReportsIt() async throws {
    let song = CatalogSongHit.fixture()
    let harness = try await makeHarness(catalog: .fake(songs: [song.id: song]))

    let payload = try await harness.call(
      "mosaic_set_soundtrack",
      ["catalog_id": .string(song.id)]
    )
    #expect(payload["soundtrack"]?["id"]?.stringValue == song.id)
    #expect(payload["soundtrack"]?["title"]?.stringValue == song.title)
    #expect(harness.store.soundtrack?.id == song.id)

    let canvas = try await harness.call("mosaic_read_canvas")
    #expect(canvas["soundtrack"]?["id"]?.stringValue == song.id)

    let overview = try await harness.call("mosaic_overview")
    #expect(overview["soundtrack"]?["id"]?.stringValue == song.id)
  }

  @Test
  func setRoomSoundtrackClearsWithAnEmptyCatalogId() async throws {
    let song = CatalogSongHit.fixture()
    let harness = try await makeHarness(catalog: .fake(songs: [song.id: song]))
    _ = try await harness.call(
      "mosaic_set_soundtrack",
      ["catalog_id": .string(song.id)]
    )

    let payload = try await harness.call(
      "mosaic_set_soundtrack",
      ["catalog_id": ""]
    )
    #expect(payload["soundtrack"] == .null)
    #expect(harness.store.soundtrack == nil)
  }

  @Test
  func setRoomSoundtrackRejectsAnUnknownCatalogId() async throws {
    let harness = try await makeHarness(catalog: .fake())
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_set_soundtrack",
        ["catalog_id": "missing.song"]
      )
    }
    #expect(harness.store.soundtrack == nil)
  }

  @Test
  func setSoundtrackBindsAnAlbumWhenKindIsAlbum() async throws {
    let song = CatalogSongHit.fixture()
    let harness = try await makeHarness(catalog: .fake(songs: [song.id: song]))
    let payload = try await harness.call(
      "mosaic_set_soundtrack",
      [
        "catalog_id": .string(song.id),
        "kind": "album",
      ]
    )
    #expect(payload["soundtrack"]?["kind"]?.stringValue == "album")
    #expect(harness.store.soundtrack?.kind == .album)
  }

  @Test
  func listSoundtracksResolvesRecentlyAddedAlbumsToCatalogSongs() async throws {
    let song = CatalogSongHit.fixture()
    let album = SoundtrackPick(
      id: "album.1",
      kind: .album,
      title: "Helplessness Blues",
      artistName: "Fleet Foxes"
    )
    let harness = try await makeHarness(
      catalog: .fake(songs: [song.id: song], picks: [album])
    )

    let payload = try await harness.call("mosaic_list_soundtracks")
    let items = try #require(payload["items"]?.arrayValue)
    #expect(items.count == 1)
    #expect(items[0]["kind"]?.stringValue == "album")
    #expect(items[0]["title"]?.stringValue == "Helplessness Blues")
    #expect(items[0]["catalog_id"]?.stringValue != nil)
  }

  @Test
  func listSoundtracksFailsWhenAppleMusicIsDenied() async throws {
    let harness = try await makeHarness(catalog: .fake(status: .denied))
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_list_soundtracks")
    }
  }
}

extension CatalogSongHit {
  fileprivate static func fixture() -> CatalogSongHit {
    CatalogSongHit(
      id: "448545206",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/helplessness-blues/448545206")!
    )
  }
}

extension MusicCatalogClient {
  fileprivate static func fake(
    songs: [String: CatalogSongHit] = [:],
    picks: [SoundtrackPick] = [],
    status: MusicCatalogStatus = .authorized
  ) -> MusicCatalogClient {
    MusicCatalogClient(
      requestAuthorization: { status },
      search: { _ in [] },
      resolve: { hit in
        songs[hit.id] ?? hit
      },
      recentlyAdded: { picks },
      browse: { _, _ in SoundtrackBrowsePage(items: picks) },
      resolvePick: { pick in
        if pick.kind == .song, let song = songs[pick.id], let soundtrack = song.soundtrack() {
          return soundtrack
        }
        if pick.kind != .song, let first = songs.values.first, let soundtrack = first.soundtrack()
        {
          return RoomSoundtrack(
            kind: pick.kind,
            id: first.id,
            title: pick.title.isEmpty ? first.title : pick.title,
            artistName: pick.artistName.isEmpty ? first.artistName : pick.artistName,
            url: soundtrack.url,
            artworkURL: first.artworkURL
          )
        }
        throw MusicCatalogClientError.notFound
      }
    )
  }
}
