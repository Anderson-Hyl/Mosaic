import Foundation
import MosaicMCP

/// Adapter-neutral execution input. Providers translate wire names here;
/// task ownership, phases and revocation stay in MosaicAgentServer.
struct LoopAgentEvent: Sendable {
  enum Kind: Sendable { case sessionStarted, sessionEnded, userRequest, beforeOperation, operationFinished, operationFailed, turnFinished, turnCancelled, turnFailed, other }
  enum Operation: Sendable { case read, status, reply, plan, record, edit, command, unknown }
  var kind: Kind
  var sessionID: String
  var requestID = ""
  var text = ""
  var directory = ""
  var operation: Operation = .unknown
  var operationID = ""
  var operationName = ""
  var command = ""
  var output = ""
  var exitCode: Int?
  var finishReason = ""
  var retryingStop = false
  var isSubagent = false
}

enum GrokLoopAdapter {
  static func decode(_ event: JSONValue) -> LoopAgentEvent {
    let name = event["toolName"]?.stringValue ?? ""
    let kind: LoopAgentEvent.Kind = switch event["hookEventName"]?.stringValue {
    case "session_start": .sessionStarted
    case "session_end": .sessionEnded
    case "user_prompt_submit": .userRequest
    case "pre_tool_use": .beforeOperation
    case "post_tool_use": .operationFinished
    case "post_tool_use_failure": .operationFailed
    case "stop": .turnFinished
    case "stop_cancelled": .turnCancelled
    case "stop_failure": .turnFailed
    default: .other
    }
    let result = event["toolResult"] ?? [:]
    return LoopAgentEvent(kind: kind,
      sessionID: (event["sessionId"]?.stringValue ?? "").lowercased(),
      requestID: event["promptId"]?.stringValue ?? "",
      text: event["prompt"]?.stringValue ?? event["userPrompt"]?.stringValue ?? "",
      directory: event["cwd"]?.stringValue ?? "",
      operation: operation(name), operationID: event["toolUseId"]?.stringValue ?? "", operationName: name,
      command: event["toolInput"]?["command"]?.stringValue ?? "",
      output: result["output_for_prompt"]?.stringValue ?? result["output"]?.stringValue ?? result.encodedString(),
      exitCode: (result["exit_code"] ?? result["exitCode"])?.numberValue.flatMap { $0.isFinite ? Int(exactly: $0) : nil },
      finishReason: event["reason"]?.stringValue ?? "", retryingStop: event["stopHookActive"]?.boolValue == true,
      isSubagent: event["subagentType"] != nil)
  }

  static func operation(_ name: String) -> LoopAgentEvent.Operation {
    if name == "mosaic_loop_reply" || name.hasSuffix("__mosaic_loop_reply") { return .reply }
    if name == "mosaic_loop_status" || name.hasSuffix("__mosaic_loop_status") { return .status }
    if name == "mosaic_loop_plan" || name.hasSuffix("__mosaic_loop_plan") { return .plan }
    if ["mosaic_loop_change", "mosaic_loop_check"].contains(where: { name == $0 || name.hasSuffix("__" + $0) }) { return .record }
    if ["read_file", "list_dir", "grep", "todo_write", "search_tool", "ask_user_question", "web_fetch"].contains(name) { return .read }
    if name == "search_replace" { return .edit }
    if name == "run_terminal_command" { return .command }
    return .unknown
  }
}
