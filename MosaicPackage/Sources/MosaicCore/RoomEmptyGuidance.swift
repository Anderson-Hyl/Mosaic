import Foundation

public enum RoomEmptyGuidance {
  public static let headline = "This room is empty"
  public static let situation = "This room is ready, and nothing is on the canvas yet."
  public static let nextStep =
    "Drop a folder, paste, or create a Terminal, Agent, Note, Web, or Worktree — the same actions as ⌘N."

  public static func shouldShow(
    isLobby: Bool,
    nodeCount: Int,
    workspaceCount: Int,
    isPresentingMaximize: Bool = false,
    isOverviewing: Bool = false
  ) -> Bool {
    !isLobby
      && nodeCount == 0
      && workspaceCount == 0
      && !isPresentingMaximize
      && !isOverviewing
  }
}
