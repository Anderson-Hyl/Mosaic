import Foundation
import MosaicCore

/// Where the app's MCP listener lives on disk. The app (server) and the
/// stdio shim (client) both derive the path here so they can never disagree.
///
/// The folder comes from `MosaicSupport`, so a Debug build listens beside its
/// own database rather than in the installed app's folder. Two builds sharing
/// one socket path would mean whichever launched last owns the name, and an
/// agent would drive whichever app that happened to be.
public enum MCPEndpoint {
  public static let environmentVariable = "MOSAIC_MCP_SOCKET"

  public static func socketPath(
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> String {
    if let override = environment[environmentVariable], !override.isEmpty {
      return override
    }
    let support =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(
        "Library/Application Support"
      )
    return
      support
      .appendingPathComponent(MosaicSupport.folderName, isDirectory: true)
      .appendingPathComponent("mcp.sock", isDirectory: false)
      .path
  }
}
