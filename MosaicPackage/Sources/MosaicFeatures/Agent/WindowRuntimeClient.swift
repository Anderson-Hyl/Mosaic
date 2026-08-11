import Foundation
import MosaicCanvas
import MosaicCore

/// Closure-based façade over `WindowStreamSessionStore` for the agent surface.
///
/// The same shape as `TerminalRuntimeClient`, and for the same reason: the
/// capture pipeline stays in the store, and tools only get the bounded
/// semantic operations. What is deliberately *not* here is anything that
/// injects input back into the captured app — an agent binds a window and
/// raises it, it does not click through the picture. See
/// `Documentation/Mosaic · Window Stream Investigation.md`.
@MainActor
public struct WindowRuntimeClient {
  public var listSources: @MainActor () async throws -> [WindowStreamSource]
  public var bind: @MainActor (_ id: CanvasNodeID, _ source: WindowStreamSource) -> Void
  public var unbind: @MainActor (_ id: CanvasNodeID) -> Void
  public var close: @MainActor (_ id: CanvasNodeID) -> Void
  public var focusSource: @MainActor (_ id: CanvasNodeID) -> Bool
  public var status: @MainActor (_ id: CanvasNodeID) -> WindowStreamSessionStore.Status
  public var stats: @MainActor (_ id: CanvasNodeID) -> WindowStreamSessionStore.Stats

  public init(
    listSources: @escaping @MainActor () async throws -> [WindowStreamSource],
    bind: @escaping @MainActor (_ id: CanvasNodeID, _ source: WindowStreamSource) -> Void,
    unbind: @escaping @MainActor (_ id: CanvasNodeID) -> Void,
    close: @escaping @MainActor (_ id: CanvasNodeID) -> Void,
    focusSource: @escaping @MainActor (_ id: CanvasNodeID) -> Bool,
    status: @escaping @MainActor (_ id: CanvasNodeID) -> WindowStreamSessionStore.Status,
    stats: @escaping @MainActor (_ id: CanvasNodeID) -> WindowStreamSessionStore.Stats = { _ in
      WindowStreamSessionStore.Stats()
    }
  ) {
    self.listSources = listSources
    self.bind = bind
    self.unbind = unbind
    self.close = close
    self.focusSource = focusSource
    self.status = status
    self.stats = stats
  }

  /// Live wiring used by the running app: one shared store.
  public static func live(_ store: WindowStreamSessionStore) -> WindowRuntimeClient {
    WindowRuntimeClient(
      listSources: { try await store.availableSources(forceRefresh: true) },
      bind: { id, source in store.bind(id, to: source) },
      unbind: { id in store.unbind(id) },
      close: { id in store.close(id) },
      focusSource: { id in store.focusSource(for: id) },
      status: { id in store.status(for: id) },
      stats: { id in store.stats(for: id) }
    )
  }

  /// Default for tests and previews: nothing is capturable, and nothing that
  /// would need a real window silently pretends to have worked.
  public static let unavailable = WindowRuntimeClient(
    listSources: { throw WindowRuntimeUnavailable() },
    bind: { _, _ in },
    unbind: { _ in },
    close: { _ in },
    focusSource: { _ in false },
    status: { _ in .unbound }
  )
}

/// Thrown by `WindowRuntimeClient.unavailable` — there is no capture store
/// wired up, which is a wiring bug rather than a permission problem.
public struct WindowRuntimeUnavailable: Error {}

extension WindowStreamSessionStore.Status {
  /// One machine-readable word per state, for the agent surface. The tile's
  /// own copy is written for a person; this is written for a tool.
  public var agentDescription: String {
    switch self {
    case .unbound: "unbound"
    case .connecting: "connecting"
    case .streaming: "streaming"
    case .frozen: "frozen"
    case .paused: "paused"
    case .noFrames: "no_frames"
    case .sourceMissing: "source_missing"
    case .denied: "screen_recording_denied"
    case .failed: "failed"
    }
  }
}
