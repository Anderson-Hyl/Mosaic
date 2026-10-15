import Foundation
import MosaicMCP
import Testing
@testable import MosaicFeatures

struct ACPConnectionTests {
  private func peer() throws -> URL {
    let script = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-acp-peer-\(UUID()).py")
    try #"""
    import sys,json
    held=None
    def emit(value):
        print(json.dumps(dict(jsonrpc='2.0',**value)),flush=True)
    for line in sys.stdin:
        v=json.loads(line)
        m=v.get('method')
        if m=='hold': held=v
        elif m=='echo':
            emit(dict(id=v['id'],result=v['params']))
            if held:
                emit(dict(id=held['id'],result={'released':True}))
                held=None
        elif m=='permission':
            held=v
            emit(dict(id='permission-1',method='session/request_permission',params={}))
        elif v.get('id')=='permission-1':
            emit(dict(id=held['id'],result=v.get('result',{})))
            held=None
        elif m=='exit_after_reply':
            emit(dict(id=v['id'],result={'last':True}))
            sys.exit(0)
        elif m=='exit': sys.exit(0)
        elif m=='malformed':
            print('not json',flush=True)
        elif m=='initialize':
            emit(dict(id=v['id'],result={'protocolVersion':1}))
    """#.write(to: script, atomically: true, encoding: .utf8)
    return script
  }

  @Test func matchesOutOfOrderRepliesAndHandlesBidirectionalPermission() async throws {
    let script = try peer(); defer { try? FileManager.default.removeItem(at: script) }
    let connection = ACPConnection()
    try await connection.start(executable: "/usr/bin/python3", arguments: [script.path], directory: "/tmp",
      environment: ProcessInfo.processInfo.environment) { method, _, _ in
        if method == "session/request_permission" { return ["outcome": ["outcome": "cancelled"]] }
        return [:]
      }
    async let held = connection.request("hold", [:])
    // The first request has a deterministic wire acknowledgement via a
    // subsequent echo; no provider/model inference is involved.
    try await Task.sleep(for: .milliseconds(30))
    let echo = try await connection.request("echo", ["value": 7])
    #expect(echo["value"]?.numberValue == 7)
    #expect(try await held["released"]?.boolValue == true)
    let permission = try await connection.request("permission", [:])
    #expect(permission["outcome"]?["outcome"]?.stringValue == "cancelled")
    await connection.close()
  }

  @Test func eofDeliversLastReplyAndFailsPendingRequests() async throws {
    let script = try peer(); defer { try? FileManager.default.removeItem(at: script) }
    let connection = ACPConnection()
    try await connection.start(executable: "/usr/bin/python3", arguments: [script.path], directory: "/tmp",
      environment: ProcessInfo.processInfo.environment) { _, _, _ in [:] }
    let result = try await connection.request("exit_after_reply", [:])
    #expect(result["last"]?.boolValue == true)
    await #expect(throws: ACPFailure.self) { _ = try await connection.request("echo", [:], timeout: 1) }
    await connection.close()
  }

  @Test func timeoutAndMalformedOutputDoNotBecomeSuccessfulResponses() async throws {
    let script = try peer(); defer { try? FileManager.default.removeItem(at: script) }
    let connection = ACPConnection()
    try await connection.start(executable: "/usr/bin/python3", arguments: [script.path], directory: "/tmp",
      environment: ProcessInfo.processInfo.environment) { _, _, _ in [:] }
    await #expect(throws: ACPFailure.self) { _ = try await connection.request("hold", [:], timeout: 0.05) }
    await #expect(throws: ACPFailure.self) { _ = try await connection.request("malformed", [:], timeout: 1) }
    await connection.close()
  }
}
