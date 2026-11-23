import test from "node:test";
import assert from "node:assert/strict";
import { EventEmitter, once } from "node:events";
import { PassThrough } from "node:stream";
import { createServer } from "node:net";
import { mkdtemp, mkdir, readFile, writeFile, rm, access } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { registerPiTask, acquireSessionLock, parseDecision, RESULT_MESSAGE_TYPE, sha256 } from "../../MosaicPackage/Sources/MosaicFeatures/Resources/PiTask/extension.mjs";
import { createQuestionHub, runPullBridge, ASK_MESSAGE_TYPE, loopbackOrigin } from "../../MosaicPackage/Sources/MosaicFeatures/Resources/PiTask/session-bridge.mjs";
import { callMosaic } from "../../MosaicPackage/Sources/MosaicFeatures/Resources/PiTask/native-client.mjs";

const tick = () => new Promise((resolve) => setImmediate(resolve));
const ID = "12345678-1234-1234-1234-123456789abc";
const approval = (text) => ({ hookSpecificOutput: { hookEventName: "PermissionRequest", decision: { behavior: "allow", updatedInput: { plan: text } } } });
const denial = (feedback) => ({ hookSpecificOutput: { hookEventName: "PermissionRequest", decision: { behavior: "deny", message: feedback } } });

class FakePi {
  handlers = new Map();
  tools = new Map();
  messages = [];
  goals = [];
  messageEvents = new EventEmitter();
  on(name, handler) {
    const handlers = this.handlers.get(name) ?? [];
    handlers.push(handler);
    this.handlers.set(name, handlers);
  }
  async emit(name, event = {}, ctx) {
    const results = [];
    for (const handler of this.handlers.get(name) ?? []) results.push(await handler(event, ctx));
    return results;
  }
  registerTool(tool) { this.tools.set(tool.name, tool); }
  sendUserMessage(goal) { this.goals.push(goal); }
  sendMessage(message, options) {
    const entry = { message, options };
    this.messages.push(entry);
    this.messageEvents.emit("sent", entry);
  }
}
class FakeChild extends EventEmitter {
  stdin = new PassThrough();
  stdout = new PassThrough();
  stderr = new PassThrough();
  exitCode = null;
  signals = [];
  input = "";
  constructor() {
    super();
    this.stdin.setEncoding("utf8");
    this.stdin.on("data", (chunk) => { this.input += chunk; });
  }
  finish(output = "", code = 0, signal = null) {
    if (this.exitCode !== null) return;
    if (output) this.stdout.write(output);
    this.exitCode = code;
    this.emit("close", code, signal);
  }
  kill(signal) { this.signals.push(signal); this.finish("", null, signal); return true; }
}
function idleContext(directory, sessionFile, entries = []) {
  return {
    cwd: directory, idle: true, pending: false, aborts: 0, notices: [],
    sessionManager: { getSessionId: () => ID, getSessionFile: () => sessionFile, getEntries: () => entries },
    isIdle() { return this.idle; }, hasPendingMessages() { return this.pending; }, abort() { this.aborts++; },
    ui: { notify(message, type) { this.owner.notices.push({ message, type }); } },
  };
}
const waitingFetch = async (_url, { signal }) => new Promise((_resolve, reject) => {
  if (signal.aborted) return reject(new DOMException("Aborted", "AbortError"));
  signal.addEventListener("abort", () => reject(new DOMException("Aborted", "AbortError")), { once: true });
});
async function fixture(t, { recovery = false, confirmed = true, holdSubmissionAt, deliveryConfirmed = true, deliveryError } = {}) {
  const directory = await mkdtemp(join(tmpdir(), "mosaic-pi-test-"));
  const sessionDirectory = join(directory, "sessions");
  await mkdir(sessionDirectory);
  const sessionFile = join(sessionDirectory, "session.jsonl");
  const header = `${JSON.stringify({ type: "session", id: ID, cwd: directory })}\n`;
  if (recovery) await writeFile(sessionFile, header);
  const launchFile = join(directory, "launch.json");
  const browser = "/fake/mosaic-browser";
  await writeFile(launchFile, JSON.stringify({
    taskID: "task-1", sessionID: ID, capability: "session-secret", socketPath: "/fake/mosaic.sock",
    browser, workingDirectory: directory, sessionDirectory, sessionFile: recovery ? sessionFile : null,
    goal: recovery ? null : "Make a plan", title: "Test Task", plannotator: "/fake/plannotator",
  }));
  const env = { MOSAIC_TASK_LAUNCH_FILE: launchFile, PATH: "/test/path", PLANNOTATOR_AUTO_UPDATE: "1", PLANNOTATOR_UPDATE_CHECK: "1" };
  const pi = new FakePi();
  const entries = [];
  const ctx = idleContext(directory, sessionFile, entries);
  ctx.ui.owner = ctx;
  const nativeCalls = [];
  const spawns = [];
  const phases = new EventEmitter();
  let releasePrepare;
  const prepareWait = new Promise((resolve) => { releasePrepare = resolve; });
  let reviewNumber = 0;
  const nativeCall = async (_socket, name, args) => {
    nativeCalls.push({ name, args });
    if (name === "mosaic_task_session_ready") return { confirmed };
    if (name === "mosaic_prepare_task_review") {
      phases.emit("prepare");
      if (holdSubmissionAt === "prepare") await prepareWait;
      return { review_id: `review-${++reviewNumber}`, environment: {
        PLANNOTATOR_BROWSER: browser, MOSAIC_TASK_REVIEW_ID: `review-${reviewNumber}`,
        MOSAIC_TASK_REVIEW_CAPABILITY: `browser-secret-${reviewNumber}`,
      } };
    }
    if (name === "mosaic_task_review_delivered") {
      phases.emit("handoff", args);
      if (deliveryError) throw new Error(deliveryError);
      return { confirmed: deliveryConfirmed };
    }
    if (name === "mosaic_open_explanation") {
      return { tile_id: "tile-explain", url: "http://127.0.0.1:9/charts/abc" };
    }
    throw new Error("Unexpected native tool");
  };
  const spawn = (command, args, options) => {
    const child = new FakeChild();
    spawns.push({ command, args, options, child });
    phases.emit(command === browser ? "helper" : "ready");
    setImmediate(() => {
      if (command === browser) {
        if (holdSubmissionAt !== "helper") child.finish();
      } else if (holdSubmissionAt !== "ready") {
        child.stderr.write("\n  Plannotator session ready: http://127.0.0.1:49321\n\n");
      }
    });
    return child;
  };
  const runtime = registerPiTask(pi, { env, callMosaic: nativeCall, spawn, fetch: waitingFetch });
  t.after(async () => { await runtime.stop(); await tick(); await rm(directory, { recursive: true, force: true }); });
  await pi.emit("session_start", { reason: "startup" }, ctx);
  const persist = async () => {
    if (!recovery) await writeFile(sessionFile, header + `${JSON.stringify({ type: "message", message: { role: "user", content: "Make a plan" } })}\n`);
    await pi.emit("before_provider_request", {}, ctx);
    assert.equal(ctx.aborts, 0);
  };
  const acceptDecision = async (message, { entryID = `entry-${entries.length + 1}`, persistEntry = true } = {}) => {
    await pi.emit("message_end", { message: { role: "custom", ...message } });
    if (persistEntry) {
      const entry = { type: "custom_message", id: entryID, ...message };
      entries.push(entry);
      await writeFile(sessionFile, JSON.stringify(entry) + "\n", { flag: "a" });
    }
    await tick();
    return entryID;
  };
  return { directory, sessionDirectory, sessionFile, launchFile, env, pi, ctx, nativeCalls, spawns, runtime, persist, phases, releasePrepare, acceptDecision,
    submit: (filePath, signal = new AbortController().signal) => pi.tools.get("mosaic_submit_plan").execute("call-1", { filePath }, signal) };
}

// The native acknowledgement is the authorization boundary, not extension loading.
test("startup consumes capability, confirms identity, then sends goal; failed ack sends no goal", async (t) => {
  const f = await fixture(t);
  assert.equal(f.env.MOSAIC_TASK_LAUNCH_FILE, undefined);
  await assert.rejects(access(f.launchFile));
  assert.equal(f.nativeCalls[0].args.durable, false);
  assert.equal(f.pi.goals.length, 1);
  assert.match(f.pi.goals[0], /Task: Test Task\nGoal: Make a plan$/);
  await f.persist();
  assert.equal(f.nativeCalls[1].args.durable, true);
  const failed = await fixture(t, { confirmed: false });
  assert.deepEqual(failed.pi.goals, []);
  assert.equal(failed.runtime.isAlive(), false);
  assert.match(failed.ctx.notices[0].message, /connection failed/);
});

test("only a fresh Task receives conversational starting-point guidance; reconnect never reinjects it", async (t) => {
  const f = await fixture(t);
  const first = f.pi.goals[0];
  assert.match(first, /title and goal as a discussion starting point/);
  assert.match(first, /does not by itself authorize repository exploration or changes/);
  assert.match(first, /If the intent is vague, start conversationally and clarify it before exploring/);
  assert.match(first, /Follow explicit, concrete requests to explore or act in the normal conversation/);
  assert.match(first, /do not add fixed stages or a permission wizard/);
  await f.pi.emit("session_start", { reason: "startup" }, f.ctx);
  assert.deepEqual(f.pi.goals, [first]);
  const recovered = await fixture(t, { recovery: true });
  assert.deepEqual(recovered.pi.goals, []);
});

test("recovery verifies exact header and never replays initial goal", async (t) => {
  const f = await fixture(t, { recovery: true });
  assert.deepEqual(f.pi.goals, []);
  assert.deepEqual(f.nativeCalls.map((call) => call.args.durable), [false, true]);
  assert.equal(f.runtime.isAlive(), true);
});

test("nonblocking submit captures bytes, uses explicit browser ack, and returns plain approval to original session", async (t) => {
  const f = await fixture(t);
  await f.persist();
  const text = "# Plan\n\n1. Build one thing.\n";
  const path = join(f.directory, "plan.md");
  await writeFile(path, text);
  const submission = new AbortController();
  const result = await f.submit(path, submission.signal);
  submission.abort();
  assert.equal(result.terminate, true);
  assert.equal(f.pi.messages.length, 0);
  const [review, browser] = f.spawns;
  assert.deepEqual(review.child.signals, []);
  assert.equal(review.command, "/fake/plannotator");
  assert.deepEqual(JSON.parse(review.child.input), { tool_input: { plan: text }, permission_mode: "default" });
  assert.equal(review.options.env.PLANNOTATOR_BROWSER, "none");
  assert.equal(review.options.env.PLANNOTATOR_AI, "enabled");
  assert.equal(review.options.env.PLANNOTATOR_AUTO_UPDATE, "0");
  assert.equal(review.options.env.PLANNOTATOR_UPDATE_CHECK, "0");
  assert.equal(review.options.env.PLANNOTATOR_SESSION_BRIDGE_HOST, "pi");
  assert.ok(review.options.env.PLANNOTATOR_SESSION_BRIDGE_TOKEN.length >= 32);
  assert.deepEqual(browser.args, ["http://127.0.0.1:49321"]);
  assert.equal(browser.options.env.MOSAIC_TASK_REVIEW_CAPABILITY, "browser-secret-1");
  assert.equal(browser.options.env.PLANNOTATOR_SESSION_BRIDGE_TOKEN, undefined);
  await assert.rejects(f.submit(path), /pending review/);
  const sent = once(f.pi.messageEvents, "sent");
  review.child.finish(JSON.stringify(approval(text)));
  const [decision] = await sent;
  assert.equal(decision.message.details.approved, true);
  assert.equal(decision.message.details.reviewedText, text);
  assert.equal(decision.message.details.sha256, sha256(text));
  assert.equal(decision.message.details.sessionID, ID);
  assert.deepEqual(decision.options, { triggerTurn: true, deliverAs: "followUp" });
  assert.equal(JSON.stringify(result).includes("browser-secret"), false);
  assert.equal(f.nativeCalls.some((call) => call.name === "mosaic_task_review_delivered"), false);
  const entryID = await f.acceptDecision(decision.message);
  const handoff = f.nativeCalls.find((call) => call.name === "mosaic_task_review_delivered");
  assert.deepEqual(handoff.args, { task_id: "task-1", review_id: "review-1",
    session_capability: "session-secret", review_capability: "browser-secret-1", session_id: ID,
    session_file: f.sessionFile, working_directory: f.directory, receipt_entry_id: entryID });
  await f.pi.emit("message_end", { message: { role: "custom", ...decision.message } });
  await tick();
  assert.equal(f.nativeCalls.filter((call) => call.name === "mosaic_task_review_delivered").length, 1);
});

test("sendMessage acceptance alone and an unpersisted message_end never report delivery", async (t) => {
  const f = await fixture(t);
  await f.persist();
  const path = join(f.directory, "plan.md");
  const text = "# Await durable receipt\n";
  await writeFile(path, text);
  await f.submit(path);
  const sent = once(f.pi.messageEvents, "sent");
  f.spawns[0].child.finish(JSON.stringify(approval(text)));
  const [{ message }] = await sent;
  await tick();
  assert.equal(f.nativeCalls.some((call) => call.name === "mosaic_task_review_delivered"), false);
  await f.acceptDecision(message, { persistEntry: false });
  assert.equal(f.nativeCalls.some((call) => call.name === "mosaic_task_review_delivered"), false);
  await f.acceptDecision({ ...message, details: { ...message.details, sessionID: "another-session" } });
  assert.equal(f.nativeCalls.some((call) => call.name === "mosaic_task_review_delivered"), false);
});

test("failed or unconfirmed native delivery acknowledgement keeps its receipt and never resends the decision", async (t) => {
  for (const outcome of [{ deliveryConfirmed: false }, { deliveryError: "connection dropped" }]) {
    await t.test(JSON.stringify(outcome), async (t) => {
      const f = await fixture(t, outcome);
      await f.persist();
      const path = join(f.directory, "plan.md");
      await writeFile(path, "# Delivery failure\n");
      await f.submit(path);
      const sent = once(f.pi.messageEvents, "sent");
      f.spawns[0].child.finish(JSON.stringify(denial("Add the missing check.")));
      const [{ message }] = await sent;
      await f.acceptDecision(message);
      assert.equal(f.pi.messages.length, 1);
      assert.match(f.ctx.notices.at(-1).message, /delivery unconfirmed.*left open.*not been resent/);
      assert.equal(f.nativeCalls.filter((call) => call.name === "mosaic_task_review_delivered").length, 1);
    });
  }
});

test("process exit, malformed decision, and a rejected Pi send never report a completed review", async (t) => {
  for (const failure of ["process-exit", "malformed-decision", "send-rejected"]) {
    await t.test(failure, async (t) => {
      const f = await fixture(t);
      await f.persist();
      const path = join(f.directory, "plan.md");
      const text = "# No inferred delivery\n";
      await writeFile(path, text);
      await f.submit(path);
      if (failure === "send-rejected") {
        const sendMessage = f.pi.sendMessage.bind(f.pi);
        f.pi.sendMessage = (message, options) => {
          if (message.details?.reviewID) throw new Error("Pi refused this decision");
          return sendMessage(message, options);
        };
      }
      const notice = once(f.pi.messageEvents, "sent");
      f.spawns[0].child.finish(failure === "malformed-decision" ? "{}" : JSON.stringify(approval(text)),
        failure === "process-exit" ? 1 : 0);
      await notice;
      await tick();
      assert.equal(f.nativeCalls.some((call) => call.name === "mosaic_task_review_delivered"), false);
      assert.ok(f.pi.messages.every((entry) => entry.options.triggerTurn === false));
    });
  }
});

test("a late old receipt targets only its old review while a revised plan stays separate in the same session", async (t) => {
  const f = await fixture(t);
  await f.persist();
  const path = join(f.directory, "plan.md");
  await writeFile(path, "# First plan\n");
  await f.submit(path);
  const firstSent = once(f.pi.messageEvents, "sent");
  f.spawns[0].child.finish(JSON.stringify(denial("Add a test.")));
  const [{ message: first }] = await firstSent;
  await writeFile(path, "# Revised plan with test\n");
  await f.submit(path);
  await f.acceptDecision(first);
  const firstHandoff = f.nativeCalls.filter((call) => call.name === "mosaic_task_review_delivered");
  assert.equal(firstHandoff.length, 1);
  assert.equal(firstHandoff[0].args.review_id, "review-1");
  assert.equal(firstHandoff[0].args.review_capability, "browser-secret-1");
  assert.equal(firstHandoff[0].args.session_id, ID);
  assert.equal(f.spawns[2].child.exitCode, null);
  const secondSent = once(f.pi.messageEvents, "sent");
  f.spawns[2].child.finish(JSON.stringify(approval("# Revised plan with test\n")));
  const [{ message: second }] = await secondSent;
  await f.acceptDecision(second);
  const handoffs = f.nativeCalls.filter((call) => call.name === "mosaic_task_review_delivered");
  assert.deepEqual(handoffs.map((call) => call.args.review_id), ["review-1", "review-2"]);
  assert.deepEqual(handoffs.map((call) => call.args.session_id), [ID, ID]);
  assert.equal(f.pi.messages.length, 2);
});

test("clean approval keeps Plannotator review available for later learning material", async (t) => {
  const f = await fixture(t);
  await f.persist();
  const tool = f.pi.tools.get("mosaic_submit_plan");
  assert.match(tool.description, /Plannotator/);
  assert.match(tool.description, /available after every review/);
  assert.match(tool.promptSnippet, /Plannotator/);
  assert.match(tool.promptSnippet, /reusable/);

  const planPath = join(f.directory, "plan.md");
  const planText = "# Implementation plan\n\n1. Add the feature.\n";
  await writeFile(planPath, planText);
  await f.submit(planPath);
  const firstSent = once(f.pi.messageEvents, "sent");
  f.spawns[0].child.finish(JSON.stringify(approval(planText)));
  const [{ message: first }] = await firstSent;
  assert.equal(first.details.approved, true);
  assert.equal(first.details.reviewID, "review-1");
  assert.match(first.content, /does not by itself authorize implementation/);
  assert.match(first.content, /File: /);

  const learningPath = join(f.directory, "effects.md");
  const learningText = "# Algebraic effects\n\nAn explanation and an exercise.\n";
  await writeFile(learningPath, learningText);
  await f.submit(learningPath);
  assert.equal(f.spawns.length, 4);
  assert.equal(f.nativeCalls.filter((call) => call.name === "mosaic_prepare_task_review").length, 2);
  const secondSent = once(f.pi.messageEvents, "sent");
  f.spawns[2].child.finish(JSON.stringify(approval(learningText)));
  const [{ message: second }] = await secondSent;
  assert.equal(second.details.reviewID, "review-2");
  assert.equal(second.details.approved, true);
  assert.equal(second.details.reviewedText, learningText);
  assert.equal(second.details.sessionID, ID);
  assert.match(second.content, /does not by itself authorize implementation/);
});

test("shutdown before a queued decision reaches Pi cannot report owner handoff", async (t) => {
  const f = await fixture(t);
  await f.persist();
  const path = join(f.directory, "plan.md");
  const text = "# Queued plan\n";
  await writeFile(path, text);
  await f.submit(path);
  const sent = once(f.pi.messageEvents, "sent");
  f.spawns[0].child.finish(JSON.stringify(approval(text)));
  const [{ message }] = await sent;
  await f.pi.emit("session_shutdown");
  await f.acceptDecision(message);
  assert.equal(f.nativeCalls.some((call) => call.name === "mosaic_task_review_delivered"), false);
});

test("tree navigation is refused without stopping pending review or changing approval conversation", async (t) => {
  const f = await fixture(t);
  await f.persist();
  const path = join(f.directory, "plan.md");
  const text = "# Bound history plan\n";
  await writeFile(path, text);
  await f.submit(path);
  const treeResult = await f.pi.emit("session_before_tree");
  assert.equal(treeResult[0].cancel, true);
  assert.equal(f.runtime.isAlive(), true);
  assert.deepEqual(f.spawns[0].child.signals, []);
  assert.match(f.ctx.notices.at(-1).message, /changing Pi history/);
  const sent = once(f.pi.messageEvents, "sent");
  f.spawns[0].child.finish(JSON.stringify(approval(text)));
  const [{ message }] = await sent;
  assert.equal(message.details.sessionID, ID);
  assert.equal(message.details.approved, true);
  assert.equal(message.details.reviewedText, text);
});

test("submission cancellation at prepare, ready, or helper stops only its children and never opens later", async (t) => {
  for (const phase of ["prepare", "ready", "helper"]) {
    await t.test(phase, async (t) => {
      const f = await fixture(t, { holdSubmissionAt: phase });
      await f.persist();
      const path = join(f.directory, "plan.md");
      await writeFile(path, "# Cancelled plan\n");
      const controller = new AbortController();
      const reached = once(f.phases, phase);
      const submit = f.submit(path, controller.signal);
      const rejected = assert.rejects(submit, /submission was cancelled/);
      await reached;
      controller.abort();
      await rejected;
      f.releasePrepare();
      await tick();
      assert.equal(f.spawns.length, phase === "prepare" ? 0 : phase === "ready" ? 1 : 2);
      for (const { child } of f.spawns) assert.deepEqual(child.signals, ["SIGTERM"]);
      assert.equal(f.ctx.aborts, 0);
      assert.ok(f.pi.messages.every((entry) => entry.options.triggerTurn === false));
      await assert.rejects(f.submit(path, controller.signal), /submission was cancelled/);
    });
  }
});

test("changed source makes approval invalid, then correction can open a second immutable review", async (t) => {
  const f = await fixture(t);
  await f.persist();
  const path = join(f.directory, "plan.md");
  await writeFile(path, "# Version one\n");
  await f.submit(path);
  await writeFile(path, "# Version two\n");
  const staleSent = once(f.pi.messageEvents, "sent");
  f.spawns[0].child.finish(JSON.stringify(approval("# Version one\n")));
  await staleSent;
  assert.equal(f.pi.messages[0].message.details.approved, false);
  assert.equal(f.pi.messages[0].message.details.stale, true);
  assert.match(f.pi.messages[0].message.content, /Do not change implementation code/);
  await f.submit(path);
  const correctionSent = once(f.pi.messageEvents, "sent");
  f.spawns[2].child.finish(JSON.stringify(denial("Please include a test.")));
  await correctionSent;
  assert.equal(f.pi.messages[1].message.details.reviewID, "review-2");
  assert.equal(f.pi.messages[1].message.details.feedback, "Please include a test.");
});

test("session shutdown stops only owned review and cannot deliver into a replacement", async (t) => {
  const f = await fixture(t);
  await f.persist();
  const path = join(f.directory, "plan.md");
  await writeFile(path, "# Plan\n");
  await f.submit(path);
  await f.pi.emit("session_shutdown");
  assert.deepEqual(f.spawns[0].child.signals, ["SIGTERM"]);
  assert.equal(f.ctx.aborts, 0);
  await tick();
  assert.equal(f.pi.messages.length, 0);
  const replacement = await f.pi.emit("session_before_switch");
  assert.equal(replacement[0].cancel, true);
});

test("wrong durable header aborts before model request and plan outside cwd is refused", async (t) => {
  const f = await fixture(t);
  await writeFile(f.sessionFile, `${JSON.stringify({ type: "session", id: "different", cwd: f.directory })}\n`);
  await f.pi.emit("before_provider_request", {}, f.ctx);
  assert.equal(f.ctx.aborts, 1);
  assert.equal(f.nativeCalls.some((call) => call.args.durable === true), false);
  const valid = await fixture(t);
  await valid.persist();
  await assert.rejects(valid.submit(f.sessionFile), /Markdown file inside/);
  assert.equal(valid.spawns.length, 0);
});

test("strict result parser distinguishes explicit approval, correction, and malformed or mismatched results", () => {
  assert.deepEqual(parseDecision(JSON.stringify(approval("snapshot")), "snapshot"), { approved: true, feedback: "" });
  assert.deepEqual(parseDecision(JSON.stringify(denial("fix it")), "snapshot"), { approved: false, feedback: "fix it" });
  assert.throws(() => parseDecision("{}", "snapshot"));
  assert.throws(() => parseDecision(JSON.stringify(approval("other")), "snapshot"), /different plan/);
  assert.throws(() => parseDecision("", "snapshot"));
});

test("exclusive session lock rejects live owner and reclaims only matching stale owned lock", async (t) => {
  const dir = await mkdtemp(join(tmpdir(), "mosaic-pi-lock-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const unlock = await acquireSessionLock(dir, ID);
  await assert.rejects(acquireSessionLock(dir, ID), /live Mosaic executor/);
  await unlock();
  await mkdir(join(dir, `.mosaic-pi-${ID}.lock`));
  await writeFile(join(dir, `.mosaic-pi-${ID}.lock`, "owner.json"), JSON.stringify({ sessionID: ID, pid: 99999999, nonce: "old" }));
  const unlockRecovered = await acquireSessionLock(dir, ID, { isPidAlive: () => false });
  await unlockRecovered();
});

test("Mosaic MCP client uses initialized NDJSON and parses structured tool result without new listener", async (t) => {
  const dir = await mkdtemp(join(tmpdir(), "mosaic-pi-mcp-"));
  const path = join(dir, "m.sock");
  const methods = [];
  const server = createServer((socket) => {
    let buffer = "";
    socket.on("data", (chunk) => {
      buffer += chunk;
      let end;
      while ((end = buffer.indexOf("\n")) !== -1) {
        const record = JSON.parse(buffer.slice(0, end));
        buffer = buffer.slice(end + 1);
        methods.push(record.method);
        if (record.id !== undefined) socket.write(`${JSON.stringify({ jsonrpc: "2.0", id: record.id, result:
          record.method === "initialize" ? { protocolVersion: "2025-06-18" } : { content: [{ type: "text", text: '{"confirmed":true}' }] } })}\n`);
      }
    });
  });
  server.listen(path);
  await once(server, "listening");
  t.after(async () => { await new Promise((resolve) => server.close(resolve)); await rm(dir, { recursive: true, force: true }); });
  assert.deepEqual(await callMosaic(path, "mosaic_task_session_ready", { task_id: "task" }), { confirmed: true });
  assert.deepEqual(methods, ["initialize", "notifications/initialized", "tools/call"]);
});

test("question hub streams own Ask, cancels only it, and refuses interrupt after takeover", async () => {
  const pi = new FakePi();
  const ctx = idleContext("/tmp", "/tmp/session");
  let alive = true;
  const hub = createQuestionHub(pi, { isAlive: () => alive, context: () => ctx });
  const events = [];
  const sink = { delta: (text) => events.push(["delta", text]), tool: (name) => events.push(["tool", name]),
    done: (text) => events.push(["done", text]), error: (code) => events.push(["error", code]) };
  const cancel = new AbortController();
  hub.ask({ askId: "q1", text: "Question" }, sink, cancel.signal);
  ctx.idle = false;
  await pi.emit("message_start", { message: { role: "custom", customType: ASK_MESSAGE_TYPE, details: { askId: "q1" } } });
  await pi.emit("message_update", { assistantMessageEvent: { type: "text_delta", delta: "Answer" } });
  cancel.abort();
  assert.equal(ctx.aborts, 1);
  await pi.emit("agent_end", { messages: [] });
  assert.deepEqual(events.at(-1), ["error", "aborted"]);
  ctx.idle = true;
  const otherCancel = new AbortController();
  hub.ask({ askId: "q2", text: "Question" }, sink, otherCancel.signal);
  await pi.emit("message_start", { message: { role: "custom", customType: ASK_MESSAGE_TYPE, details: { askId: "q2" } } });
  ctx.idle = false;
  await pi.emit("message_start", { message: { role: "user", content: "Another task" } });
  otherCancel.abort();
  assert.equal(ctx.aborts, 1);
  assert.throws(() => hub.interrupt(), /another message/);
  alive = false;
  assert.equal(hub.status(), "gone");
  hub.close();
});

test("pull bridge deduplicates Ask commands and transport close does not cancel its Pi turn", async () => {
  const controller = new AbortController();
  const posted = [];
  const polls = [
    { commands: [{ type: "ask", askId: "q", text: "Question", mode: "turn" }], features: ["taken_over"] },
    { commands: [{ type: "ask", askId: "q", text: "Question", mode: "turn" }], features: ["taken_over"] },
    { commands: [], closing: true },
  ];
  let asks = 0;
  let questionSignal;
  const fetchImpl = async (url, options) => {
    assert.equal(options.headers.authorization, "Bearer private-token");
    assert.equal(options.headers.origin, undefined);
    if (url.endsWith("/poll")) return Response.json(polls.shift());
    const event = JSON.parse(options.body);
    posted.push(...(event.events ?? [event]));
    return Response.json({ ok: true });
  };
  await runPullBridge({ baseUrl: "http://127.0.0.1:12345", token: "private-token", signal: controller.signal, fetchImpl,
    hub: { status: () => "ready", ask(_command, _sink, signal) { asks++; questionSignal = signal; } } });
  assert.equal(asks, 1);
  assert.equal(questionSignal.aborted, false);
  assert.deepEqual(posted, [{ type: "started", askId: "q" }]);
  assert.throws(() => loopbackOrigin("https://example.com"), /loopback/);
  assert.throws(() => loopbackOrigin("http://127.0.0.1:1234/other"), /loopback/);
});

test("pi submit explanation ensures durable binding and opens the frozen page", async (t) => {
  const { pi, directory, sessionFile, nativeCalls } = await fixture(t);
  const header = `${JSON.stringify({ type: "session", id: ID, cwd: directory })}\n`;
  await writeFile(sessionFile, header + `${JSON.stringify({ type: "message", message: { role: "user", content: "Explain" } })}\n`);
  const tool = pi.tools.get("mosaic_submit_explanation");
  assert.ok(tool);
  const result = await tool.execute("call-1", {
    chart: { title: "Wake", summary: "The scan joins the walk.", views: [] },
  });
  const durableCall = nativeCalls.find((call) => call.name === "mosaic_task_session_ready" && call.args.durable === true);
  const openCall = nativeCalls.find((call) => call.name === "mosaic_open_explanation");
  assert.ok(durableCall);
  assert.ok(openCall);
  assert.equal(openCall.args.task_id, "task-1");
  assert.equal(openCall.args.session_capability, "session-secret");
  assert.equal(JSON.parse(openCall.args.chart).title, "Wake");
  assert.match(result.content[0].text, /http:\/\/127\.0\.0\.1:9\/charts\/abc/);
  assert.match(result.content[0].text, /not a runtime trace/);
  assert.equal(result.details.tileID, "tile-explain");
  assert.equal(nativeCalls.some((call) => call.name === "mosaic_prepare_task_review"), false);
});
