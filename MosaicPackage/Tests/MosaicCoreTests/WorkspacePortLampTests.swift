import Testing

@testable import MosaicCore

@Suite
struct WorkspacePortLampTests {
  @Test func priorityIsWaitingOverLaggingExitedRunningIdle() {
    #expect(
      WorkspacePortLamp.resolve(status: .waiting, isDirectoryLagging: true) == .waiting
    )
    #expect(
      WorkspacePortLamp.resolve(status: .running, isDirectoryLagging: true) == .lagging
    )
    #expect(
      WorkspacePortLamp.resolve(status: .succeeded, isDirectoryLagging: false) == .exited
    )
    #expect(
      WorkspacePortLamp.resolve(status: .failed, isDirectoryLagging: false) == .exited
    )
    #expect(
      WorkspacePortLamp.resolve(status: .running, isDirectoryLagging: false) == .running
    )
    #expect(
      WorkspacePortLamp.resolve(status: .quiet, isDirectoryLagging: false) == .idle
    )
  }

  @Test func nonProcessTilesStayIdleUnlessLaggingOrWaiting() {
    #expect(
      WorkspacePortLamp.resolve(
        status: .running,
        isDirectoryLagging: false,
        kind: .files
      ) == .idle
    )
    #expect(
      WorkspacePortLamp.resolve(
        status: .quiet,
        isDirectoryLagging: true,
        kind: .git
      ) == .lagging
    )
    #expect(
      WorkspacePortLamp.resolve(
        status: .waiting,
        isDirectoryLagging: false,
        kind: .note
      ) == .waiting
    )
  }
}
