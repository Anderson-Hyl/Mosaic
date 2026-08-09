import Darwin
import Foundation
import MosaicMCP

// stdio ↔ Unix-socket proxy. Agents launch this as an ordinary stdio MCP
// server (`claude mcp add mosaic -- mosaic-mcp`); the real server lives
// inside the running Mosaic app, which is the single writer of canvas state.

let bundleIdentifier = "com.stareraadaspace.mosaic"
let socketPath = MCPEndpoint.socketPath()

func connectToSocket(_ path: String) -> Int32? {
  let fd = socket(AF_UNIX, SOCK_STREAM, 0)
  guard fd >= 0 else { return nil }
  var address = sockaddr_un()
  address.sun_family = sa_family_t(AF_UNIX)
  let capacity = MemoryLayout.size(ofValue: address.sun_path) - 1
  let pathBytes = Array(path.utf8)
  guard pathBytes.count <= capacity else {
    close(fd)
    return nil
  }
  withUnsafeMutableBytes(of: &address.sun_path) { raw in
    raw.copyBytes(from: pathBytes)
  }
  let size = socklen_t(MemoryLayout<sockaddr_un>.size)
  let connected = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      Darwin.connect(fd, $0, size)
    }
  }
  guard connected == 0 else {
    close(fd)
    return nil
  }
  var one: Int32 = 1
  setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
  return fd
}

/// `open` launches the app when it is not running and is a no-op otherwise;
/// `-g` keeps it from stealing focus mid-conversation. Only reached when
/// `MOSAIC_MCP_LAUNCH=1` asks for it.
func launchApp() {
  let open = Process()
  open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
  open.arguments = ["-g", "-b", bundleIdentifier]
  do {
    try open.run()
    open.waitUntilExit()
  } catch {
    // Fall through to the retry loop; the user may launch the app by hand.
  }
}

/// Copies bytes until EOF or a dead peer, then ends the whole process: when
/// either side hangs up, the session is over.
func pump(from source: Int32, to destination: Int32) -> Never {
  var buffer = [UInt8](repeating: 0, count: 65_536)
  while true {
    let count = read(source, &buffer, buffer.count)
    if count < 0, errno == EINTR { continue }
    guard count > 0 else { exit(0) }
    var offset = 0
    while offset < count {
      let written = buffer[offset..<count].withUnsafeBytes { raw in
        write(destination, raw.baseAddress, raw.count)
      }
      if written < 0, errno == EINTR { continue }
      guard written > 0 else { exit(0) }
      offset += written
    }
  }
}

var connection = connectToSocket(socketPath)
// Opt-in, not opt-out. Launching on demand reads as helpful until you quit
// Mosaic: the socket dies, this process exits, the agent's client restarts it
// as a failed server, and the app the user just closed comes straight back.
// The scripted tour is the case that actually wants it, and it can say so.
if connection == nil, ProcessInfo.processInfo.environment["MOSAIC_MCP_LAUNCH"] == "1" {
  launchApp()
  let deadline = Date().addingTimeInterval(15)
  while connection == nil, Date() < deadline {
    usleep(200_000)
    connection = connectToSocket(socketPath)
  }
}

guard let connection else {
  FileHandle.standardError.write(
    Data(
      """
      mosaic-mcp: could not reach Mosaic at \(socketPath).
      Open Mosaic, then retry. Set MOSAIC_MCP_LAUNCH=1 to have this launch it.

      """.utf8
    )
  )
  exit(1)
}

Thread.detachNewThread {
  pump(from: 0, to: connection)
}
pump(from: connection, to: 1)
