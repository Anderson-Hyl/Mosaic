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
    spawn: (command, args) => {
      const child = new FakeChild();
      child.args = args;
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
  for (let i = 0; i < 50 && f.children.length === 0; i++) await tick();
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
