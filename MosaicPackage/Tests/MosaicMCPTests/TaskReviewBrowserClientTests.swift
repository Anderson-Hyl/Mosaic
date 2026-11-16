import Foundation
import MosaicCore
import Testing

@testable import MosaicMCP

private let browserReviewID = UUID(uuidString: "57E9AC47-2319-4270-9CE7-9EB139309C97")!
private let browserCapability = "opaque-review-capability"
private let browserReviewURL =
  "http://127.0.0.1:54321/review/%2f?token=a%2fb%2B%25&repeat=1&repeat=2#part%2f"

private func browserEnvironment(socketPath: String = "/unused/mosaic-browser.sock") -> [String: String] {
  [
    MCPEndpoint.environmentVariable: socketPath,
    TaskReviewRoute.capabilityEnvironment: browserCapability,
    TaskReviewRoute.launchEnvironment: browserReviewID.uuidString,
  ]
}

private actor BrowserReviewArguments {
  var value: JSONValue?

  func record(_ value: JSONValue) {
    self.value = value
  }
}

@Suite
struct TaskReviewBrowserClientTests {
  @Test(arguments: [[], [browserReviewURL, browserReviewURL]])
  func requiresExactlyOneURL(arguments: [String]) {
    #expect(throws: TaskReviewBrowserClientError.usage) {
      _ = try TaskReviewBrowserClient(arguments: arguments, environment: browserEnvironment())
    }
  }

  @Test(arguments: [
    MCPEndpoint.environmentVariable,
    TaskReviewRoute.capabilityEnvironment,
    TaskReviewRoute.launchEnvironment,
  ])
  func requiresExplicitEnvironment(name: String) {
    var missing = browserEnvironment()
    missing[name] = nil
    #expect(throws: TaskReviewBrowserClientError.missingEnvironment(name)) {
      _ = try TaskReviewBrowserClient(arguments: [browserReviewURL], environment: missing)
    }
    var empty = browserEnvironment()
    empty[name] = ""
    #expect(throws: TaskReviewBrowserClientError.missingEnvironment(name)) {
      _ = try TaskReviewBrowserClient(arguments: [browserReviewURL], environment: empty)
    }
  }

  @Test
  func rejectsInvalidReviewID() {
    var environment = browserEnvironment()
    environment[TaskReviewRoute.launchEnvironment] = "not-a-uuid"
    #expect(throws: TaskReviewBrowserClientError.invalidReviewID) {
      _ = try TaskReviewBrowserClient(arguments: [browserReviewURL], environment: environment)
    }
  }

  @Test(arguments: [
    "https://127.0.0.1:54321/review",
    "http://example.com:54321/review",
    "http://127.0.0.1/review",
    "http://127.0.0.1:54321/review path",
  ])
  func rejectsUntrustedURLs(url: String) {
    #expect(throws: TaskReviewBrowserClientError.invalidReviewURL) {
      _ = try TaskReviewBrowserClient(arguments: [url], environment: browserEnvironment())
    }
  }

  @Test(arguments: [String(repeating: "x", count: 200), "/tmp/mosaic\0.sock"])
  func rejectsInvalidSocketPath(path: String) {
    #expect(throws: TaskReviewBrowserClientError.invalidSocketPath) {
      _ = try TaskReviewBrowserClient(
        arguments: [browserReviewURL], environment: browserEnvironment(socketPath: path)
      )
    }
  }

  @Test
  func sendsTheOpaqueURLAndTaskCapabilityToTheSpecifiedSocket() async throws {
    let path = "/tmp/mosaic-browser-\(UUID().uuidString.prefix(8)).sock"
    let received = BrowserReviewArguments()
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Browser test", version: "0"),
      tools: [
        MCPTool(
          name: TaskReviewRoute.toolName,
          description: "Records the review route.",
          inputSchema: ["type": "object"]
        ) { arguments in
          await received.record(arguments)
          return ["opened": true]
        }
      ]
    )
    try server.start()
    defer { server.stop() }

    let client = try TaskReviewBrowserClient(
      arguments: [browserReviewURL], environment: browserEnvironment(socketPath: path)
    )
    try client.openReview()

    #expect(await received.value == [
      "capability": .string(browserCapability),
      "review_id": .string(browserReviewID.uuidString),
      "url": .string(browserReviewURL),
    ])
  }

  @Test
  func rejectsToolFailureWithoutEchoingServerText() throws {
    let path = "/tmp/mosaic-browser-\(UUID().uuidString.prefix(8)).sock"
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Browser test", version: "0"),
      tools: [
        MCPTool(
          name: TaskReviewRoute.toolName,
          description: "Rejects this review.",
          inputSchema: ["type": "object"]
        ) { _ in
          throw MCPToolFailure(browserReviewURL + " " + browserCapability)
        }
      ]
    )
    try server.start()
    defer { server.stop() }

    let client = try TaskReviewBrowserClient(
      arguments: [browserReviewURL], environment: browserEnvironment(socketPath: path)
    )
    do {
      try client.openReview()
      Issue.record("Expected a tool failure")
    } catch {
      #expect(error as? TaskReviewBrowserClientError == .reviewRejected)
      #expect(!error.localizedDescription.contains(browserReviewURL))
      #expect(!error.localizedDescription.contains(browserCapability))
    }
  }

  @Test
  func rejectsJSONRPCFailure() throws {
    let path = "/tmp/mosaic-browser-\(UUID().uuidString.prefix(8)).sock"
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Browser test", version: "0"),
      tools: []
    )
    try server.start()
    defer { server.stop() }

    let client = try TaskReviewBrowserClient(
      arguments: [browserReviewURL], environment: browserEnvironment(socketPath: path)
    )
    #expect(throws: TaskReviewBrowserClientError.rpcRejected) {
      try client.openReview()
    }
  }

  @Test
  func reportsAStoppedAppWithoutLaunchingAnything() throws {
    let path = "/tmp/mosaic-browser-\(UUID().uuidString.prefix(8)).sock"
    let client = try TaskReviewBrowserClient(
      arguments: [browserReviewURL], environment: browserEnvironment(socketPath: path)
    )
    #expect(throws: TaskReviewBrowserClientError.connectionFailed) {
      try client.openReview()
    }
    #expect(!FileManager.default.fileExists(atPath: path))
  }
}
