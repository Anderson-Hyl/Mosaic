import Foundation
import MosaicCanvas
import MosaicCore

/// Closure-based façade over `TerminalSessionStore` for the agent surface.
///
/// PTY ownership stays in the store; this client only exposes the bounded
/// semantic operations tools need. The default is deliberately unavailable so
/// previews, feature tests that do not exercise terminals, and backward
/// construction of `MosaicAgentServer` stay honest about missing wiring.
@MainActor
public struct TerminalRuntimeClient {
  public var start:
    @MainActor (_ id: CanvasNodeID, _ workingDirectory: String?, _ startupCommand: String?) ->
      TerminalSessionStore.StartResult
  public var send:
    @MainActor (_ id: CanvasNodeID, _ text: String, _ submit: Bool) throws
      -> TerminalSessionStore.SendResult
  public var read:
    @MainActor (_ id: CanvasNodeID, _ maxBytes: Int) throws -> TerminalSessionStore.ReadResult
  public var close: @MainActor (_ id: CanvasNodeID) -> Void
  public var isRunning: @MainActor (_ id: CanvasNodeID) -> Bool
  public var hasSession: @MainActor (_ id: CanvasNodeID) -> Bool
  public var sendLoopInput: @MainActor (_ id: CanvasNodeID, _ sessionID: String, _ text: String, _ submit: Bool) throws -> TerminalSessionStore.SendResult = { _, _, _, _ in
    throw TerminalSessionStore.RuntimeError.agentSessionChanged
  }

  public init(
    start: @escaping @MainActor (
      _ id: CanvasNodeID, _ workingDirectory: String?, _ startupCommand: String?
    ) -> TerminalSessionStore.StartResult,
    send: @escaping @MainActor (_ id: CanvasNodeID, _ text: String, _ submit: Bool) throws ->
      TerminalSessionStore.SendResult,
    read: @escaping @MainActor (_ id: CanvasNodeID, _ maxBytes: Int) throws ->
      TerminalSessionStore.ReadResult,
    close: @escaping @MainActor (_ id: CanvasNodeID) -> Void,
    isRunning: @escaping @MainActor (_ id: CanvasNodeID) -> Bool,
    hasSession: @escaping @MainActor (_ id: CanvasNodeID) -> Bool
  ) {
    self.start = start
    self.send = send
    self.read = read
    self.close = close
    self.isRunning = isRunning
    self.hasSession = hasSession
  }

  /// Live wiring used by the running app: one shared `TerminalSessionStore`.
  public static func live(_ store: TerminalSessionStore) -> TerminalRuntimeClient {
    var client = TerminalRuntimeClient(
      start: { id, directory, startupCommand in
        store.startOrReuse(
          for: id,
          workingDirectory: directory,
          startupCommand: startupCommand
        )
      },
      send: { id, text, submit in
        try store.sendInput(for: id, text: text, submit: submit)
      },
      read: { id, maxBytes in
        try store.readScreen(for: id, maxBytes: maxBytes)
      },
      close: { id in
        store.closeSession(for: id)
      },
      isRunning: { id in
        store.isRunning(id)
      },
      hasSession: { id in
        store.hasSession(for: id)
      }
    )
    client.sendLoopInput = { id, session, text, submit in
      try store.sendGrokLoopInput(for: id, sessionID: session, text: text, submit: submit)
    }
    return client
  }

  /// Default for tests/previews: every operation fails closed.
  public static let unavailable = TerminalRuntimeClient(
    start: { _, _, _ in
      TerminalSessionStore.StartResult(
        started: false,
        reused: false,
        isRunning: false,
        workingDirectory: nil
      )
    },
    send: { _, _, _ in
      throw TerminalSessionStore.RuntimeError.notStarted
    },
    read: { _, _ in
      throw TerminalSessionStore.RuntimeError.notStarted
    },
    close: { _ in },
    isRunning: { _ in false },
    hasSession: { _ in false }
  )
}
