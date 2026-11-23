import test from "node:test";
import assert from "node:assert/strict";
import { EventEmitter } from "node:events";
import { PassThrough } from "node:stream";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createBridge, createIdleBridge } from "../../MosaicPackage/Sources/MosaicFeatures/Resources/CodexTask/mcp.mjs";

const THREAD = "12345678-1234-1234-1234-123456789abc";
const REVIEW = "abcdefab-1234-1234-1234-123456789abc";
const approved = (plan = "# Plan\n") => JSON.stringify({ hookSpecificOutput: { hookEventName: "PermissionRequest",
  decision: { behavior: "allow", updatedInput: { plan } } } });
const denied = (message) => JSON.stringify({ hookSpecificOutput: { hookEventName: "PermissionRequest",
  decision: { behavior: "deny", message } } });
const tick = () => new Promise((resolve) => setImmediate(resolve));
// The bridge writes files before it spawns, so wait by time, not by ticks.
const waitFor = async (condition) => {
  const deadline = Date.now() + 3000;
  while (!condition() && Date.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 2));
};

class FakeChild extends EventEmitter {
  stdin = new PassThrough();
  stdout = new PassThrough();
  stderr = new PassThrough();
  signals = [];
  finish(output = "", code = 0, signal = null) {
    if (output) this.stdout.write(output);
    this.emit("close", code, signal);
  }
  kill(signal) { this.signals.push(signal); this.finish("", null, signal); return true; }
}

async function fixture(extra = {}) {
  const directory = await mkdtemp(join(tmpdir(), "codex-bridge-"));
  const children = [];
  const calls = [];
  const launch = {
    taskID: "00000000-0000-0000-0000-000000000001", capability: "session-cap", socketPath: "/tmp/none.sock",
    workingDirectory: directory, planDirectory: join(directory, "plans"), plannotator: "/bin/plannotator",
    sessionID: THREAD, ...extra,
  };
  const bridge = createBridge(launch, {
    env: extra.env ?? {},
    spawn: (command, args, options) => {
      const child = new FakeChild();
      child.args = args;
      child.options = options;
      child.input = "";
      child.stdin.setEncoding("utf8");
      child.stdin.on("data", (chunk) => { child.input += chunk; });
      children.push(child);
      return child;
    },
    callMosaic: async (_socket, name, args) => {
      calls.push({ name, args });
      if (name === "mosaic_provider_task_bind") return { confirmed: true, session_file: "/tmp/rollout.jsonl" };
      if (name === "mosaic_prepare_task_review") {
        return { review_id: REVIEW, environment: { MOSAIC_TASK_REVIEW_CAPABILITY: "review-cap" } };
      }
      return { confirmed: true };
    },
  });
  const submit = (id = 7) => bridge.handle({
    id, method: "tools/call",
    params: { name: "mosaic_submit_plan", arguments: { markdown: "# Plan\n" }, _meta: { threadId: THREAD } },
  });
  const names = () => calls.map((call) => call.name);
  return { bridge, children, calls, names, submit, cleanup: () => rm(directory, { recursive: true, force: true }) };
}

async function waitForChild(f) {
  await waitFor(() => f.children.length > 0);
  assert.equal(f.children.length, 1);
}

test("Esc during a review marks it unavailable and approves nothing", async () => {
  const f = await fixture();
  try {
    const reply = f.submit();
    await waitForChild(f);
    f.bridge.cancel(7);
    const { result } = await reply;
    assert.equal(result.isError, true);
    assert.match(result.content[0].text, /cancelled/);
    const unavailable = f.calls.find((call) => call.name === "mosaic_provider_review_unavailable");
    assert.deepEqual(unavailable.args, {
      task_id: "00000000-0000-0000-0000-000000000001", review_id: REVIEW,
      session_capability: "session-cap", review_capability: "review-cap",
    });
    assert.ok(!f.names().includes("mosaic_provider_review_delivered"));
  } finally { await f.cleanup(); }
});

test("Plannotator exiting without a decision marks the review unavailable", async () => {
  const f = await fixture();
  try {
    const reply = f.submit();
    await waitForChild(f);
    f.children[0].finish("", 1);
    const { result } = await reply;
    assert.equal(result.isError, true);
    assert.match(result.content[0].text, /Nothing was approved/);
    assert.ok(f.names().includes("mosaic_provider_review_unavailable"));
    assert.ok(!f.names().includes("mosaic_provider_review_delivered"));
  } finally { await f.cleanup(); }
});

test("Plannotator output without an explicit decision marks the review unavailable", async () => {
  const f = await fixture();
  try {
    const reply = f.submit();
    await waitForChild(f);
    f.children[0].finish(denied("  "), 0);
    const { result } = await reply;
    assert.equal(result.isError, true);
    assert.ok(f.names().includes("mosaic_provider_review_unavailable"));
    assert.ok(!f.names().includes("mosaic_provider_review_delivered"));
  } finally { await f.cleanup(); }
});

test("Codex closing the transport kills the child and reports the review unavailable before exit", async () => {
  const f = await fixture();
  try {
    const reply = f.submit();
    await waitForChild(f);
    await f.bridge.shutdown(2000);
    assert.deepEqual(f.children[0].signals, ["SIGTERM"]);
    assert.ok(f.names().includes("mosaic_provider_review_unavailable"));
    assert.ok(!f.names().includes("mosaic_provider_review_delivered"));
    await reply;
  } finally { await f.cleanup(); }
});

test("a decision is delivered and never reported unavailable", async () => {
  const f = await fixture();
  try {
    const reply = f.submit();
    await waitForChild(f);
    f.children[0].finish(approved(), 0);
    const { result } = await reply;
    assert.notEqual(result.isError, true);
    assert.deepEqual(f.children[0].args, []);
    assert.deepEqual(JSON.parse(f.children[0].input), { tool_input: { plan: "# Plan\n" }, permission_mode: "default" });
    assert.ok(f.names().includes("mosaic_provider_review_delivered"));
    assert.ok(!f.names().includes("mosaic_provider_review_unavailable"));
  } finally { await f.cleanup(); }
});

test("feedback is returned as changes requested and delivered", async () => {
  const f = await fixture();
  try {
    const reply = f.submit();
    await waitForChild(f);
    f.children[0].finish(denied("Split step 2."), 0);
    const { result } = await reply;
    assert.notEqual(result.isError, true);
    assert.match(result.content[0].text, /Split step 2\./);
    const delivered = f.calls.find((call) => call.name === "mosaic_provider_review_delivered");
    assert.equal(delivered.args.decision, "changes_requested");
    assert.ok(!f.names().includes("mosaic_provider_review_unavailable"));
  } finally { await f.cleanup(); }
});

test("an approval of a different plan snapshot is not accepted", async () => {
  const f = await fixture();
  try {
    const reply = f.submit();
    await waitForChild(f);
    f.children[0].finish(approved("# Other\n"), 0);
    const { result } = await reply;
    assert.equal(result.isError, true);
    assert.ok(f.names().includes("mosaic_provider_review_unavailable"));
    assert.ok(!f.names().includes("mosaic_provider_review_delivered"));
  } finally { await f.cleanup(); }
});

test("a Grok launch binds to the id Mosaic chose and ignores tool metadata", async () => {
  const f = await fixture({ provider: "grok" });
  try {
    const tools = await f.bridge.handle({ id: 1, method: "tools/list" });
    assert.match(tools.result.tools[0].description, /Grok/);
    // Grok sends no _meta.threadId; the first review binds implicitly.
    const reply = f.bridge.handle({
      id: 9, method: "tools/call", params: { name: "mosaic_submit_plan", arguments: { markdown: "# Plan\n" } },
    });
    await waitForChild(f);
    f.bridge.cancel(9);
    await reply;
    const bind = f.calls.find((call) => call.name === "mosaic_provider_task_bind");
    assert.equal(bind.args.session_id, THREAD);
  } finally { await f.cleanup(); }
});

test("a Claude launch binds to the chosen id and reports its config directory", async () => {
  const f = await fixture({ provider: "claude", env: { CLAUDE_CONFIG_DIR: "/shell/claude" } });
  try {
    const tools = await f.bridge.handle({ id: 1, method: "tools/list" });
    assert.match(tools.result.tools[0].description, /Claude/);
    const reply = await f.bridge.handle({ id: 2, method: "tools/call", params: { name: "mosaic_task_bind", arguments: {} } });
    assert.equal(reply.result.isError, false);
    const bind = f.calls.find((call) => call.name === "mosaic_provider_task_bind");
    assert.equal(bind.args.session_id, THREAD);
    assert.equal(bind.args.config_dir, "/shell/claude");
  } finally { await f.cleanup(); }
});

test("a generic launch binds to the id Mosaic minted and sends no config dir", async () => {
  const f = await fixture({ provider: "generic", env: { CLAUDE_CONFIG_DIR: "/shell/claude" } });
  try {
    const tools = await f.bridge.handle({ id: 1, method: "tools/list" });
    assert.match(tools.result.tools[0].description, /CLI/);
    const reply = await f.bridge.handle({ id: 2, method: "tools/call", params: { name: "mosaic_task_bind", arguments: {} } });
    assert.equal(reply.result.isError, false);
    const bind = f.calls.find((call) => call.name === "mosaic_provider_task_bind");
    assert.equal(bind.args.session_id, THREAD);
    assert.equal(bind.args.config_dir, undefined);
  } finally { await f.cleanup(); }
});

test("a Kiro launch binds by reporting its own pid, never a session id", async () => {
  const calls = [];
  const bridge = createBridge({
    provider: "kiro", taskID: "00000000-0000-0000-0000-000000000001", capability: "session-cap",
    socketPath: "/tmp/none.sock", workingDirectory: "/tmp", planDirectory: "/tmp/plans",
    plannotator: "/bin/plannotator", sessionID: null,
  }, {
    env: {}, pid: 4242,
    callMosaic: async (_socket, name, args) => {
      calls.push({ name, args });
      return { confirmed: true, session_file: "/tmp/session.json", session_id: THREAD };
    },
  });
  const tools = await bridge.handle({ id: 1, method: "tools/list" });
  assert.match(tools.result.tools[0].description, /Kiro/);
  const reply = await bridge.handle({ id: 2, method: "tools/call", params: { name: "mosaic_task_bind", arguments: {} } });
  assert.equal(reply.result.isError, false);
  assert.match(reply.result.content[0].text, new RegExp(THREAD));
  assert.deepEqual(calls[0].args, { task_id: "00000000-0000-0000-0000-000000000001", capability: "session-cap", bridge_pid: 4242 });
  assert.equal(calls[0].args.session_id, undefined);
});

test("a resumed Kiro launch refuses a different session than the one it names", async () => {
  const bridge = createBridge({
    provider: "kiro", taskID: "t", capability: "c", socketPath: "/tmp/none.sock", workingDirectory: "/tmp",
    planDirectory: "/tmp/plans", plannotator: "/bin/plannotator", sessionID: REVIEW,
  }, { env: {}, callMosaic: async () => ({ confirmed: true, session_file: "/tmp/session.json", session_id: THREAD }) });
  const reply = await bridge.handle({ id: 2, method: "tools/call", params: { name: "mosaic_task_bind", arguments: {} } });
  assert.equal(reply.result.isError, true);
  assert.match(reply.result.content[0].text, /different Kiro session/);
});

test("without a launch file the global server lists no tools", async () => {
  const bridge = createIdleBridge();
  const init = await bridge.handle({ id: 1, method: "initialize", params: { protocolVersion: "2025-06-18" } });
  assert.equal(init.result.protocolVersion, "2025-06-18");
  const tools = await bridge.handle({ id: 2, method: "tools/list" });
  assert.deepEqual(tools.result.tools, []);
});

// ---- Ask during review: a forked, read-only headless copy answers ----
import { createForkHub, FORK_ASK_SUFFIX, runPullBridge } from "../../MosaicPackage/Sources/MosaicFeatures/Resources/PiTask/session-bridge.mjs";

const FORK = {
  kind: "forkedCopy", host: "claude-code", executable: "/bin/claude", sessionID: THREAD,
  arguments: ["{prompt}", "--resume", "{sessionID}", "--fork-session", "--output-format", "stream-json",
    "--tools", "Read,Grep,Glob", "--permission-mode", "dontAsk", "--strict-mcp-config"],
};
const streamLine = (event) => `${JSON.stringify(event)}\n`;
const delta = (text) => streamLine({ type: "stream_event", event: { type: "content_block_delta", delta: { type: "text_delta", text } } });

function forkFixture() {
  const calls = [];
  const events = { deltas: [], tools: [], done: [], errors: [] };
  const sink = {
    delta: (t) => events.deltas.push(t), tool: (n) => events.tools.push(n),
    done: (a) => events.done.push(a), error: (c, m) => events.errors.push([c, m]),
  };
  const hub = createForkHub({
    fork: FORK, cwd: "/work", env: { A: "1" },
    spawnProcess: (command, args, options) => {
      const child = new FakeChild();
      child.stdout.setEncoding("utf8");
      calls.push({ command, args, options, child });
      return child;
    },
  });
  return { hub, calls, events, sink };
}

test("an ask runs a read-only forked headless copy and streams its answer", async () => {
  const f = forkFixture();
  f.hub.ask({ askId: "a1", text: "What did you decide?" }, f.sink, new AbortController().signal);
  assert.equal(f.hub.status(), "busy");
  const { command, args, options, child } = f.calls[0];
  assert.equal(command, "/bin/claude");
  assert.equal(args[0], `What did you decide?${FORK_ASK_SUFFIX}`);
  assert.deepEqual(args.slice(1, 4), ["--resume", THREAD, "--fork-session"]);
  assert.equal(args[args.indexOf("--tools") + 1], "Read,Grep,Glob");
  assert.ok(args.includes("--strict-mcp-config") && args.includes("dontAsk"));
  assert.equal(options.cwd, "/work");
  assert.equal(options.stdio[0], "ignore");
  child.stdout.write(streamLine({ type: "system", subtype: "init" }));
  child.stdout.write(streamLine({ type: "stream_event", event: { type: "message_start" } }));
  child.stdout.write(delta("Hello"));
  child.stdout.write(streamLine({ type: "stream_event", event: { type: "content_block_start", content_block: { type: "tool_use", name: "Read" } } }));
  child.stdout.write(streamLine({ type: "stream_event", event: { type: "message_start" } }));
  child.stdout.write(delta("world") .slice(0, 20));
  child.stdout.write(delta("world").slice(20));
  child.stdout.write(streamLine({ type: "result", subtype: "success", is_error: false, result: "Hello world" }));
  await tick();
  child.finish("", 0);
  assert.deepEqual(f.events.deltas, ["Hello", "\n\nworld"]);
  assert.deepEqual(f.events.tools, ["Read"]);
  assert.deepEqual(f.events.done, ["Hello\n\nworld"]);
  assert.equal(f.hub.status(), "ready");
});

test("a forked copy that fails reports the failure and a second ask while busy is refused", async () => {
  const f = forkFixture();
  f.hub.ask({ askId: "a1", text: "q" }, f.sink, new AbortController().signal);
  const second = { ...f.events, errors: [] };
  f.hub.ask({ askId: "a2", text: "q" }, { ...f.sink, error: (c) => second.errors.push(c) }, new AbortController().signal);
  assert.deepEqual(second.errors, ["busy"]);
  f.calls[0].child.stdout.write(streamLine({ type: "result", subtype: "error_during_execution", is_error: true, result: "no session" }));
  await tick();
  f.calls[0].child.finish("", 1);
  assert.equal(f.events.errors[0][0], "failed");
  assert.match(f.events.errors[0][1], /no session/);
});

test("cancelling an ask ends the forked copy", async () => {
  const f = forkFixture();
  const controller = new AbortController();
  f.hub.ask({ askId: "a1", text: "q" }, f.sink, controller.signal);
  controller.abort();
  assert.deepEqual(f.calls[0].child.signals, ["SIGTERM"]);
  assert.deepEqual(f.events.errors, [["aborted", undefined]]);
  assert.equal(f.hub.status(), "ready");
});

test("the pull bridge polls with the requested modes", async () => {
  const bodies = [];
  const controller = new AbortController();
  await runPullBridge({
    baseUrl: "http://127.0.0.1:5555/", token: "t".repeat(40), signal: controller.signal,
    hub: { status: () => "ready", ask() {}, interrupt() {} }, modes: { turn: false, transient: true },
    fetchImpl: async (_url, init) => {
      bodies.push(JSON.parse(init.body));
      return { ok: true, json: async () => ({ commands: [], closing: true }), body: null };
    },
  });
  assert.deepEqual(bodies[0].modes, { turn: false, transient: true });
});

test("a Claude review with a forked-copy ask opens the bridge in transient mode and bridges the fork", async () => {
  const directory = await mkdtemp(join(tmpdir(), "codex-bridge-ask-"));
  const children = [];
  const pulls = [];
  const launch = {
    provider: "claude", taskID: "00000000-0000-0000-0000-000000000001", capability: "session-cap", socketPath: "/tmp/none.sock",
    workingDirectory: directory, planDirectory: join(directory, "plans"), plannotator: "/bin/plannotator",
    sessionID: THREAD, ask: { kind: "forkedCopy", host: "claude-code", executable: "/bin/claude", arguments: FORK.arguments },
  };
  const bridge = createBridge(launch, {
    env: { PLANNOTATOR_SESSION_BRIDGE_TOKEN: "inherited" },
    spawn: (command, args, options) => {
      const child = new FakeChild();
      child.command = command; child.options = options;
      children.push(child);
      return child;
    },
    runPullBridge: (options) => { pulls.push(options); return new Promise(() => {}); },
    callMosaic: async (_socket, name) => {
      if (name === "mosaic_provider_task_bind") return { confirmed: true, session_file: "/tmp/x.jsonl" };
      if (name === "mosaic_prepare_task_review") return { review_id: REVIEW, environment: { MOSAIC_TASK_REVIEW_CAPABILITY: "cap" } };
      return { confirmed: true };
    },
  });
  try {
    const reply = bridge.handle({ id: 9, method: "tools/call", params: { name: "mosaic_submit_plan", arguments: { markdown: "# Plan\n" } } });
    await waitFor(() => children.length > 0);
    const review = children[0];
    const env = review.options.env;
    assert.equal(env.PLANNOTATOR_SESSION_BRIDGE_HOST, "claude-code");
    assert.equal(env.PLANNOTATOR_SESSION_BRIDGE_MODES, "transient");
    assert.ok(env.PLANNOTATOR_SESSION_BRIDGE_TOKEN.length >= 32 && env.PLANNOTATOR_SESSION_BRIDGE_TOKEN !== "inherited");
    review.stderr.write("\n  Plannotator session ready: http://localhost:5599\n");
    await tick();
    assert.equal(pulls.length, 1);
    assert.equal(pulls[0].baseUrl, "http://localhost:5599");
    assert.equal(pulls[0].token, env.PLANNOTATOR_SESSION_BRIDGE_TOKEN);
    assert.deepEqual(pulls[0].modes, { turn: false, transient: true });
    review.finish(denied("change it"), 0);
    const { result } = await reply;
    assert.equal(result.isError, false);
    assert.equal(pulls[0].signal.aborted, true);
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
});

test("a provider without a forked-copy ask opens no session bridge", async () => {
  const f = await fixture();
  try {
    const reply = f.submit();
    await waitForChild(f);
    const env = f.children[0].options?.env ?? {};
    assert.equal(env.PLANNOTATOR_SESSION_BRIDGE_TOKEN, undefined);
    f.children[0].finish(approved(), 0);
    await reply;
  } finally { await f.cleanup(); }
});

// ---- Grok and Codex forks: their own stream dialects ----
function dialectFixture(format) {
  const f = forkFixture();
  const calls = [];
  const events = { deltas: [], tools: [], done: [], errors: [] };
  const sink = {
    delta: (t) => events.deltas.push(t), tool: (n) => events.tools.push(n),
    done: (a) => events.done.push(a), error: (c, m) => events.errors.push([c, m]),
  };
  const hub = createForkHub({
    fork: { ...FORK, format, arguments: ["{prompt}", "{sessionID}"] }, cwd: "/work", env: {},
    spawnProcess: (command, args) => { const child = new FakeChild(); child.stdout.setEncoding("utf8"); calls.push({ command, args, child }); return child; },
  });
  return { hub, calls, events, sink };
}

test("a Grok fork streams text deltas and tool calls and ends on end_turn", async () => {
  const f = dialectFixture("grok");
  f.hub.ask({ askId: "a", text: "q" }, f.sink, new AbortController().signal);
  assert.match(f.calls[0].args[0], /read_file, grep, list_dir/);
  const out = (event) => f.calls[0].child.stdout.write(streamLine(event));
  out({ type: "available_commands", tools: [] });
  out({ type: "thought", data: "hidden" });
  out({ type: "text", data: "It is " });
  out({ type: "text", data: "ZEBRA-7." });
  out({ type: "tool_call", toolName: "read_file", status: "pending" });
  out({ type: "tool_call_update", toolCallId: "x", status: "completed" });
  out({ type: "text", data: "notes say PINEAPPLE-42" });
  out({ type: "end", stopReason: "end_turn" });
  await tick();
  f.calls[0].child.finish("", 0);
  assert.deepEqual(f.events.deltas, ["It is ", "ZEBRA-7.", "\n\nnotes say PINEAPPLE-42"]);
  assert.deepEqual(f.events.tools, ["read_file"]);
  assert.deepEqual(f.events.done, ["It is ZEBRA-7.\n\nnotes say PINEAPPLE-42"]);
});

test("a Grok fork whose turn was cancelled by a denied tool is a failure", async () => {
  const f = dialectFixture("grok");
  f.hub.ask({ askId: "a", text: "q" }, f.sink, new AbortController().signal);
  f.calls[0].child.stdout.write(streamLine({ type: "end", stopReason: "cancelled" }));
  await tick();
  f.calls[0].child.finish("", 0);
  assert.equal(f.events.errors[0][0], "failed");
  assert.match(f.events.errors[0][1], /cancelled/);
});

test("a Codex fork turns whole agent messages into deltas and ignores warning items", async () => {
  const f = dialectFixture("codex");
  f.hub.ask({ askId: "a", text: "q" }, f.sink, new AbortController().signal);
  assert.match(f.calls[0].args[0], /sandbox rejects writes/);
  const out = (event) => f.calls[0].child.stdout.write(streamLine(event));
  out({ type: "thread.started", thread_id: "t" });
  out({ type: "item.completed", item: { type: "error", message: "ignoring a setting" } });
  out({ type: "item.completed", item: { type: "agent_message", text: "Reading." } });
  out({ type: "item.started", item: { type: "command_execution", command: "cat notes.txt" } });
  out({ type: "item.completed", item: { type: "command_execution", command: "cat notes.txt" } });
  out({ type: "item.completed", item: { type: "agent_message", text: "PINEAPPLE-42" } });
  out({ type: "turn.completed" });
  await tick();
  f.calls[0].child.finish("", 0);
  assert.deepEqual(f.events.deltas, ["Reading.", "\n\nPINEAPPLE-42"]);
  assert.deepEqual(f.events.tools, ["shell"]);
  assert.deepEqual(f.events.done, ["Reading.\n\nPINEAPPLE-42"]);
  assert.deepEqual(f.events.errors, []);
});

test("a Codex fork that exits without finishing a turn reports stderr", async () => {
  const f = dialectFixture("codex");
  f.hub.ask({ askId: "a", text: "q" }, f.sink, new AbortController().signal);
  f.calls[0].child.stderr.write("Error: thread not loaded");
  await tick();
  f.calls[0].child.finish("", 1);
  assert.equal(f.events.errors[0][0], "failed");
  assert.match(f.events.errors[0][1], /thread not loaded/);
});

test("a Codex review bridges the fork with the thread id adopted at bind", async () => {
  const directory = await mkdtemp(join(tmpdir(), "codex-bridge-fork-"));
  const children = [];
  const pulls = [];
  const launch = {
    taskID: "00000000-0000-0000-0000-000000000001", capability: "cap", socketPath: "/tmp/none.sock",
    workingDirectory: directory, planDirectory: join(directory, "plans"), plannotator: "/bin/plannotator",
    sessionID: null, ask: { kind: "forkedCopy", host: "claude-code", format: "codex", executable: "/bin/codex", arguments: ["{sessionID}"] },
  };
  const bridge = createBridge(launch, {
    env: {},
    spawn: (command, args, options) => { const child = new FakeChild(); child.options = options; children.push(child); return child; },
    runPullBridge: (options) => { pulls.push(options); return new Promise(() => {}); },
    callMosaic: async (_socket, name) => {
      if (name === "mosaic_provider_task_bind") return { confirmed: true, session_file: "/tmp/x.jsonl" };
      if (name === "mosaic_prepare_task_review") return { review_id: REVIEW, environment: { MOSAIC_TASK_REVIEW_CAPABILITY: "cap" } };
      return { confirmed: true };
    },
  });
  try {
    await bridge.handle({ id: 1, method: "tools/call", params: { name: "mosaic_task_bind", arguments: {}, _meta: { threadId: THREAD } } });
    const reply = bridge.handle({ id: 2, method: "tools/call", params: { name: "mosaic_submit_plan", arguments: { markdown: "# Plan\n" }, _meta: { threadId: THREAD } } });
    await waitFor(() => children.length > 0);
    assert.equal(children[0].options.env.PLANNOTATOR_SESSION_BRIDGE_MODES, "transient");
    children[0].stderr.write("\n  Plannotator session ready: http://localhost:5598\n");
    await tick();
    assert.equal(pulls.length, 1);
    children[0].finish(denied("change it"), 0);
    await reply;
  } finally { await rm(directory, { recursive: true, force: true }); }
});

test("submit explanation asks Mosaic to open the frozen page and does not start a review", async () => {
  const directory = await mkdtemp(join(tmpdir(), "codex-bridge-explain-"));
  const calls = [];
  const launch = {
    taskID: "00000000-0000-0000-0000-000000000001", capability: "session-cap", socketPath: "/tmp/none.sock",
    workingDirectory: directory, planDirectory: join(directory, "plans"), plannotator: "/bin/plannotator",
    sessionID: THREAD,
  };
  const bridge = createBridge(launch, {
    env: {},
    callMosaic: async (_socket, name, args) => {
      calls.push({ name, args });
      if (name === "mosaic_provider_task_bind") return { confirmed: true, session_file: "/tmp/rollout.jsonl" };
      if (name === "mosaic_open_explanation") return { tile_id: "tile", url: "http://127.0.0.1:9/charts/abc" };
      return { confirmed: true };
    },
  });
  try {
    const listed = await bridge.handle({ id: 1, method: "tools/list" });
    assert.ok(listed.result.tools.some((tool) => tool.name === "mosaic_submit_explanation"));
    const reply = await bridge.handle({
      id: 2, method: "tools/call",
      params: {
        name: "mosaic_submit_explanation",
        arguments: { chart: { title: "Wake", summary: "The scan joins the old walk.", views: [] } },
        _meta: { threadId: THREAD },
      },
    });
    const opened = calls.find((call) => call.name === "mosaic_open_explanation");
    assert.equal(opened.args.task_id, launch.taskID);
    assert.equal(opened.args.session_capability, "session-cap");
    assert.equal(JSON.parse(opened.args.chart).title, "Wake");
    assert.equal(calls.some((call) => call.name === "mosaic_prepare_task_review"), false);
    assert.match(reply.result.content[0].text, /Opened an explanation page beside this task: http:\/\/127\.0\.0\.1:9\/charts\/abc/);
    assert.match(reply.result.content[0].text, /not a runtime trace/);
    assert.equal(reply.result.isError, false);
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
});
