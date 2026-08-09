import Foundation

/// Where the app's MCP listener lives on disk. The app (server) and the
/// stdio shim (client) both derive the path here so they can never disagree.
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
    return support.appendingPathComponent("Mosaic/mcp.sock", isDirectory: false).path
  }
}
