import Foundation

/// One declarative description of a blocking-MCP Task provider: how it is
/// launched and resumed, where its session id comes from, how the Mosaic MCP
/// bridge reaches it, where its session file lives and what Mosaic checks in
/// it. Runtimes read these values instead of hard-coding them per provider.
/// Behavior that cannot be data (session-file parsing, the managed Grok config
/// block) stays in code and is named here.
public struct TaskProviderDescriptor: Equatable, Sendable {
  /// One word of a launch command. Literals are fixed, shell-safe words and
  /// are emitted as they are; every other token is shell-quoted when rendered.
  public enum Token: Equatable, Sendable {
    case literal(String)
    case sessionID
    case prompt
    /// The per-launch MCP config file (`.perLaunchConfigFile` providers).
    case mcpConfigFile
    /// Each allowed tool, as its own word.
    case allowedTools
    /// A template with `{bridgeTOML}` (the bridge path as a TOML string) and
    /// `{timeoutSeconds}` substituted.
    case template(String)
  }

  public enum MCPInjection: Equatable, Sendable {
    /// Flags on the launch command (`codex -c mcp_servers.…`).
    case commandLine
    /// A JSON file written per launch and passed on the command line (Claude).
    case perLaunchConfigFile
    /// A marked block in a project file, removed when the owner exits (Grok).
    case managedProjectBlock(relativePath: String)
    /// One `mosaic` entry in the agent's global settings file, written once
    /// (after a backup) and idle without a launch file in the environment (Kiro).
    case globalSettingsEntry(path: String)
    /// The user registered the `mosaic` server (with `--optional-launch`) in the
    /// CLI once; Mosaic only exports the launch-file variable and writes nothing
    /// to the CLI's settings (any other MCP-capable CLI).
    case userRegistered
  }

  public enum IDEvidence: Equatable, Sendable {
    /// Mosaic chose the id; the bridge reports the launch file's id.
    case launchFile
    /// The agent chose it; the bridge reports the tool call's `_meta.threadId`.
    case toolCallThreadID
    /// The agent chose it and reports nothing; Mosaic reads the session lock
    /// owned by the bridge's ancestor process (Kiro).
    case sessionLock
    /// Mosaic minted the id; the CLI never sees it. The bridge reports the launch
    /// file's id and nothing can confirm it against a session of the CLI (generic).
    case mosaicMinted
  }

  public enum SessionFileRule: Equatable, Sendable {
    /// `~/.codex/sessions/**/rollout-*-<id>.jsonl`
    case codexRollout
    /// `~/.grok/sessions/<encoded cwd>/<id>/summary.json`
    case grokSummary
    /// `<config dir>/projects/<slug>/<id>.jsonl`
    case claudeTranscript
    /// `~/.kiro/sessions/<first 16 hex of sha256(realpath cwd)>/<id>/session.json`
    case kiroSession
    /// No session file is known or read. Mosaic records a placeholder that is not
    /// a path, so a reviewed plan is tied to this launch and nothing more.
    case none
  }

  /// Whether a reviewer can ask the owner a question while a review is open.
  public enum AskCapability: Equatable, Sendable {
    case unsupported
    /// Answered through a tool round trip from the blocking call.
    case toolRoundTrip
    /// Answered in a forked headless copy of the session.
    case forkedCopy
  }

  public var tool: AgentTool
  public var executable: String
  public var freshLaunch: [Token]
  public var resumeLaunch: [Token]
  /// Environment the launch script exports besides the launch-file variable.
  public var launchEnvironment: [String: String]
  public var idEvidence: IDEvidence
  public var mcpInjection: MCPInjection
  public var sessionFileRule: SessionFileRule
  /// What Mosaic requires inside the session file before it binds.
  public var validatedFields: [String]
  public var toolTimeoutSeconds: Int
  /// Prefix the agent puts before an MCP tool name (`mcp__mosaic__`).
  public var toolNamePrefix: String
  public var askCapability: AskCapability
  /// How a `.forkedCopy` ask is answered. Nil unless `askCapability == .forkedCopy`.
  public var forkedAsk: ForkedAsk? = nil

  /// A read-only headless fork of the session that answers one question.
  public struct ForkedAsk: Equatable, Sendable {
    /// The host name Plannotator's session bridge accepts for this provider
    /// (only `pi`, `claude-code` and `opencode` are accepted).
    public var bridgeHost: String
    /// Words after the executable. `.prompt` and `.sessionID` stay placeholders
    /// the bridge fills in; fork words are passed without a shell.
    public var launch: [Token]
    /// The stream dialect the bridge parses: `claude`, `grok`, `codex` or `kiro`.
    public var streamFormat: String
    /// The CLI cannot fork a session: the bridge copies the session directory to
    /// a new id, resumes the copy and deletes it afterwards (Kiro).
    public var copiesSession: Bool

    public init(bridgeHost: String, streamFormat: String, copiesSession: Bool = false, launch: [Token]) {
      self.bridgeHost = bridgeHost
      self.streamFormat = streamFormat
      self.copiesSession = copiesSession
      self.launch = launch
    }
  }

  /// The launch-file description of the forked ask, for the bridge.
  public func forkedAskPayload(executable path: String) -> [String: Any]? {
    guard askCapability == .forkedCopy, let forkedAsk else { return nil }
    let words = forkedAsk.launch.map { token -> String in
      switch token {
      case .literal(let text): text
      case .sessionID: "{sessionID}"
      case .prompt: "{prompt}"
      // A template here carries `{prompt}` / `{sessionID}` for the bridge to fill.
      case .template(let text): text
      case .mcpConfigFile, .allowedTools: ""
      }
    }
    var payload: [String: Any] = [
      "kind": "forkedCopy", "host": forkedAsk.bridgeHost, "format": forkedAsk.streamFormat,
      "executable": path, "arguments": words,
    ]
    if forkedAsk.copiesSession { payload["copySession"] = true }
    return payload
  }

  /// Whether Mosaic can start this provider's conversation again after it
  /// ended: it needs resume words and a session file it can validate.
  public var supportsRecovery: Bool { !resumeLaunch.isEmpty && sessionFileRule != .none }

  public static let launchFileVariable = "MOSAIC_TASK_LAUNCH_FILE"
  public static let bindTool = "mosaic_task_bind"
  /// Closes the prompt of Continue in Task, which resumes a live conversation
  /// that usually has nothing pending. "Continue where it stopped" (Reconnect
  /// Task's wording) sent agents off exploring on their own there.
  public static let continueGuidance = "If this conversation has an unfinished request from the user, continue it. Otherwise do not explore, read files or start any work: reply in one short sentence that the Task is connected, then wait for the user's next message."
  public static let submitPlanTool = "mosaic_submit_plan"
  public static let submitExplanationTool = "mosaic_submit_explanation"

  public static func explainGuidance(tool name: String) -> String {
    "When a round of code changes is in the working tree, you may call \(name) with flowchart JSON (title, summary, views of steps). Each step has text, tone changed or unchanged or inferred, and source refs of path, startLine and endLine. Mosaic freezes git diff HEAD, checks those lines against the files, and opens a page beside this Task. Do not send HTML. The call returns when the page is open."
  }

  public func toolName(_ name: String) -> String { toolNamePrefix + name }
  /// The tools Mosaic pre-allows, where the agent has an allow list.
  public var allowedTools: [String] {
    [toolName(Self.bindTool), toolName(Self.submitPlanTool), toolName(Self.submitExplanationTool)]
  }

  public struct Values: Sendable {
    public var sessionID: String?
    public var prompt: String
    public var mcpConfigFile: String?
    public var bridgeTOML: String

    public init(sessionID: String?, prompt: String, mcpConfigFile: String? = nil, bridgeTOML: String = "") {
      self.sessionID = sessionID
      self.prompt = prompt
      self.mcpConfigFile = mcpConfigFile
      self.bridgeTOML = bridgeTOML
    }
  }

  /// The words after the executable, already quoted by `quote`.
  public func words(recovering: Bool, values: Values, quote: (String) -> String) -> [String] {
    (recovering ? resumeLaunch : freshLaunch).flatMap { token -> [String] in
      switch token {
      case .literal(let text): [text]
      case .sessionID: [values.sessionID ?? ""]
      case .prompt: [quote(values.prompt)]
      case .mcpConfigFile: [quote(values.mcpConfigFile ?? "")]
      case .allowedTools: allowedTools.map(quote)
      case .template(let text):
        [quote(text.replacingOccurrences(of: "{bridgeTOML}", with: values.bridgeTOML)
          .replacingOccurrences(of: "{timeoutSeconds}", with: String(toolTimeoutSeconds)))]
      }
    }
  }

  /// `NAME=value` pairs the launch script exports, in a stable order. Fixed,
  /// shell-safe values only: the script writes them unquoted.
  public var launchEnvironmentPairs: [(String, String)] { launchEnvironment.sorted { $0.key < $1.key } }

  static let sharedTimeout = 86400
}

extension TaskProviderDescriptor {
  public static let codex = TaskProviderDescriptor(
    tool: .codex, executable: "codex",
    freshLaunch: codexFlags + [.prompt],
    resumeLaunch: [.literal("resume"), .sessionID] + codexFlags + [.prompt],
    launchEnvironment: [:],
    idEvidence: .toolCallThreadID, mcpInjection: .commandLine, sessionFileRule: .codexRollout,
    validatedFields: ["session_meta.id", "session_meta.cwd"],
    toolTimeoutSeconds: sharedTimeout, toolNamePrefix: "", askCapability: .forkedCopy,
    forkedAsk: ForkedAsk(
      // Plannotator's bridge accepts only pi, claude-code and opencode, so the page may say Claude Code.
      bridgeHost: "claude-code", streamFormat: "codex",
      // Options first and `--` before the id: the question may start with a dash.
      // Read-only sandbox and no approvals; --ignore-user-config and the disabled
      // features drop the user's MCP servers and connectors (Gmail, GitHub, Drive...),
      // which run outside the sandbox; --ephemeral leaves no fork rollout behind.
      launch: [.literal("exec"), .literal("fork"), .literal("--json"), .literal("--ephemeral"),
        .literal("--ignore-user-config"), .literal("--skip-git-repo-check"),
        .literal("-c"), .literal("sandbox_mode=\"read-only\""),
        .literal("-c"), .literal("approval_policy=\"never\"")]
        + codexForkDisabledFeatures.flatMap { [Token.literal("--disable"), Token.literal($0)] }
        + [.literal("--"), .sessionID, .prompt]))

  private static let codexForkDisabledFeatures = [
    "apps", "plugins", "multi_agent", "browser_use", "browser_use_external", "computer_use",
    "image_generation", "goals", "memories",
  ]

  public static let grok = TaskProviderDescriptor(
    tool: .grok, executable: "grok",
    freshLaunch: [.literal("-s"), .sessionID, .prompt],
    resumeLaunch: [.literal("-r"), .sessionID, .prompt],
    launchEnvironment: [:],
    idEvidence: .launchFile, mcpInjection: .managedProjectBlock(relativePath: ".grok/config.toml"),
    sessionFileRule: .grokSummary, validatedFields: ["info.id", "info.cwd"],
    toolTimeoutSeconds: sharedTimeout, toolNamePrefix: "mosaic__", askCapability: .forkedCopy,
    forkedAsk: ForkedAsk(
      bridgeHost: "claude-code", streamFormat: "grok",
      // Read tools only: `use_tool` and `search_tool` are removed because they
      // reach MCP servers and the shell past --tools. Anything else is denied, never asked.
      launch: [.template("--resume={sessionID}"), .literal("--fork-session"),
        .template("--single={prompt}"), .literal("--output-format"), .literal("streaming-json"),
        .literal("--tools"), .literal("read_file,grep,list_dir"),
        .literal("--disallowed-tools"),
        .literal("use_tool,search_tool,run_terminal_command,write,search_replace,spawn_subagent,web_fetch,web_search"),
        .literal("--no-subagents"), .literal("--permission-mode"), .literal("dontAsk")]))

  public static let claude = TaskProviderDescriptor(
    tool: .claude, executable: "claude",
    // The prompt comes first: --mcp-config and --allowedTools take several values.
    freshLaunch: [.prompt, .literal("--session-id"), .sessionID, .literal("--mcp-config"), .mcpConfigFile,
      .literal("--allowedTools"), .allowedTools],
    resumeLaunch: [.prompt, .literal("--resume"), .sessionID, .literal("--mcp-config"), .mcpConfigFile,
      .literal("--allowedTools"), .allowedTools],
    launchEnvironment: ["MCP_TOOL_TIMEOUT": String(sharedTimeout * 1000)],
    idEvidence: .launchFile, mcpInjection: .perLaunchConfigFile, sessionFileRule: .claudeTranscript,
    validatedFields: ["sessionId", "cwd"],
    toolTimeoutSeconds: sharedTimeout, toolNamePrefix: "mcp__mosaic__", askCapability: .forkedCopy,
    forkedAsk: ForkedAsk(
      bridgeHost: "claude-code", streamFormat: "claude",
      // Read, search and nothing else, no MCP servers (so no Mosaic bridge in
      // the fork), and anything outside the allowed tools is denied, never asked.
      launch: [.prompt, .literal("--resume"), .sessionID, .literal("--fork-session"),
        .literal("--output-format"), .literal("stream-json"), .literal("--verbose"),
        .literal("--include-partial-messages"), .literal("--tools"), .literal("Read,Grep,Glob"),
        .literal("--permission-mode"), .literal("dontAsk"), .literal("--strict-mcp-config")]))

  /// Kiro takes no id at launch and gives its MCP server none. The trust
  /// flags apply to this launch only; `@mosaic` is the server's tool prefix.
  public static let kiro = TaskProviderDescriptor(
    tool: .kiro, executable: "kiro-cli",
    freshLaunch: kiroFlags + [.prompt],
    resumeLaunch: kiroFlags + [.literal("--resume-id"), .sessionID, .prompt],
    launchEnvironment: [:],
    idEvidence: .sessionLock, mcpInjection: .globalSettingsEntry(path: ".kiro/settings/mcp.json"),
    sessionFileRule: .kiroSession, validatedFields: ["id", "workspacePaths", ".lock.pid"],
    toolTimeoutSeconds: sharedTimeout, toolNamePrefix: "@mosaic/", askCapability: .forkedCopy,
    forkedAsk: ForkedAsk(
      bridgeHost: "claude-code", streamFormat: "kiro", copiesSession: true,
      // v3 only: v2 cannot load a v3 session copy. Read tools only (never fs_write,
      // code or an @server, which on v3 would trust more than they name); anything
      // else is refused at once, not asked.
      launch: [.literal("chat"), .literal("--no-interactive"), .literal("--agent-engine"), .literal("v3"),
        .literal("--trust-workspace"), .literal("--trust-tools=fs_read,grep,glob"),
        .literal("--output-format"), .literal("stream-json"),
        .literal("--resume-id"), .sessionID, .prompt]))

  /// Any other MCP-capable CLI the user names: degraded on purpose. Mosaic mints
  /// the Task's id, writes nothing to the CLI, validates no session and cannot
  /// resume (`resumeLaunch` is empty); the user registered `mosaic` in the CLI.
  /// The tool-name prefix is unknown, so instructions name the bare tool and
  /// say a prefix may be shown. A dedicated provider replaces this for a CLI
  /// that earns one; nothing here assumes a particular CLI.
  public static func generic(_ command: GenericTaskCommand) -> TaskProviderDescriptor {
    TaskProviderDescriptor(
      tool: .generic, executable: command.executable,
      freshLaunch: command.arguments, resumeLaunch: [],
      launchEnvironment: [:],
      idEvidence: .mosaicMinted, mcpInjection: .userRegistered, sessionFileRule: .none,
      validatedFields: [],
      toolTimeoutSeconds: sharedTimeout, toolNamePrefix: "", askCapability: .unsupported)
  }

  private static let kiroFlags: [Token] = [
    .literal("chat"), .literal("--trust-workspace"), .literal("--trust-tools=@mosaic"),
  ]

  private static let codexFlags: [Token] = [
    "mcp_servers.mosaic.command=\"node\"",
    "mcp_servers.mosaic.args=[{bridgeTOML}]",
    "mcp_servers.mosaic.env_vars=[\"\(launchFileVariable)\"]",
    "mcp_servers.mosaic.tool_timeout_sec={timeoutSeconds}",
  ].flatMap { [Token.literal("-c"), Token.template($0)] }

  /// Nil for tools with no fixed descriptor: Pi uses its extension, and a
  /// generic CLI's descriptor is built from the command the user named.
  public static func descriptor(for tool: AgentTool) -> TaskProviderDescriptor? {
    switch tool {
    case .codex: .codex
    case .grok: .grok
    case .claude: .claude
    case .kiro: .kiro
    case .pi, .prime, .generic: nil
    }
  }
}
