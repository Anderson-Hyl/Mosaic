import Testing

@testable import MosaicCore

struct TaskProviderDescriptorTests {
  private let quote = { (value: String) in AgentLaunch.shellQuoted(value)! }

  @Test func grokLaunchAndResumeWords() {
    let values = TaskProviderDescriptor.Values(sessionID: "abc", prompt: "hi")
    #expect(TaskProviderDescriptor.grok.words(recovering: false, values: values, quote: quote) == ["-s", "abc", "'hi'"])
    #expect(TaskProviderDescriptor.grok.words(recovering: true, values: values, quote: quote) == ["-r", "abc", "'hi'"])
  }

  @Test func claudeLaunchWordsPutThePromptFirstAndAllowOnlyTheMosaicTools() {
    let values = TaskProviderDescriptor.Values(sessionID: "abc", prompt: "hi", mcpConfigFile: "/tmp/x.json")
    #expect(
      TaskProviderDescriptor.claude.words(recovering: true, values: values, quote: quote) == [
        "'hi'", "--resume", "abc", "--mcp-config", "'/tmp/x.json'", "--allowedTools",
        "'mcp__mosaic__mosaic_task_bind'", "'mcp__mosaic__mosaic_submit_plan'",
      ])
    #expect(TaskProviderDescriptor.claude.launchEnvironmentPairs.map { $0.0 + "=" + $0.1 } == ["MCP_TOOL_TIMEOUT=86400000"])
  }

  @Test func codexFlagsCarryTheBridgeAndTimeoutAndResumeUsesTheID() {
    let values = TaskProviderDescriptor.Values(sessionID: "abc", prompt: "hi", bridgeTOML: "\"/b.mjs\"")
    let fresh = TaskProviderDescriptor.codex.words(recovering: false, values: values, quote: quote)
    #expect(fresh.first == "-c" && fresh.last == "'hi'" && !fresh.contains("resume"))
    #expect(fresh.contains("'mcp_servers.mosaic.args=[\"/b.mjs\"]'"))
    #expect(fresh.contains("'mcp_servers.mosaic.tool_timeout_sec=86400'"))
    #expect(TaskProviderDescriptor.codex.words(recovering: true, values: values, quote: quote).prefix(2) == ["resume", "abc"])
  }

  @Test func everyBlockingProviderHasADescriptorAndPiHasNone() {
    for tool in [AgentTool.codex, .grok, .claude] {
      #expect(TaskProviderDescriptor.descriptor(for: tool)?.tool == tool)
      #expect(tool.taskCapability?.reviewTransport == .blockingMCP)
    }
    #expect(TaskProviderDescriptor.descriptor(for: .pi) == nil)
  }
}
