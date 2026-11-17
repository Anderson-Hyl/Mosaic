import test from "node:test";
import assert from "node:assert/strict";
import { EventEmitter } from "node:events";
import { PassThrough } from "node:stream";
import { access, mkdir, mkdtemp, readFile, rm, stat, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createChain, unifiedDiff, CHAIN_FILE, CHAIN_TEXT_CAP } from "../../MosaicPackage/Sources/MosaicFeatures/Resources/CodexTask/ask-chain.mjs";
import { createForkHub, questionOf } from "../../MosaicPackage/Sources/MosaicFeatures/Resources/PiTask/session-bridge.mjs";

class FakeChild extends EventEmitter {
  stdout = new PassThrough();
  stderr = new PassThrough();
  signals = [];
  kill(signal) { this.signals.push(signal); this.emit("close", null, signal); return true; }
}
const tick = () => new Promise((resolve) => setImmediate(resolve));
// Copies touch the real filesystem, so wait by time, not by ticks.
const until = async (condition) => {
  const deadline = Date.now() + 3000;
  while (!(await condition()) && Date.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 2));
  assert.ok(await condition());
};
const exists = (path) => access(path).then(() => true, () => false);

async function plans(...texts) {
  const dir = await mkdtemp(join(tmpdir(), "ask-chain-"));
  const files = [];
  for (const [i, text] of texts.entries()) {
    const file = join(dir, `plan-${i}.md`);
    await writeFile(file, text);
    files.push(file);
  }
  const chains = [];
  const track = (chain) => { chains.push(chain); return chain; };
  return { dir, files, track, cleanup: async () => {
    for (const chain of chains) await chain.settled();
    await rm(dir, { recursive: true, force: true });
  } };
}

test("a unified diff shows removed and added lines with context", () => {
  assert.equal(unifiedDiff("a\nb\n", "a\nb\n"), "");
  const diff = unifiedDiff("one\ntwo\nthree\nfour\n", "one\ntwo\n3\nfour\n");
  assert.deepEqual(diff.split("\n"), [" one", " two", "-three", "+3", " four", " "]);
});

test("a revision carries the chain's questions, feedback and the diff; an approval starts a new chain", async () => {
  const p = await plans("# Plan\nstep one\n", "# Plan\nstep 1 reworded\n", "# Notes\n");
  try {
    const chain = p.track(createChain(p.dir));
    const first = await chain.begin(p.files[0], "h1");
    assert.equal(await chain.contextFor(first), "");
    await chain.record(first, "Why step one?", "Because of X.");
    await chain.decide(first, false, "Reword step one.");
    const second = await chain.begin(p.files[1], "h2");
    const context = await chain.contextFor(second);
    assert.match(context, /revision in a chain/);
    assert.match(context, /Q: Why step one\?\nA: Because of X\./);
    assert.match(context, /feedback on version 1:\nReword step one\./);
    assert.match(context, /-step one\n\+step 1 reworded/);
    await chain.record(second, "And now?", "Fine.");
    assert.match(await chain.contextFor(second), /Earlier questions on this version:\nQ: And now\?/);
    await chain.decide(second, true, "");
    // The approval ended the chain: nothing of it reaches the next document.
    const third = await chain.begin(p.files[2], "h3");
    assert.equal(await chain.contextFor(third), "");
  } finally { await p.cleanup(); }
});

test("a review that ended without a decision does not end the chain", async () => {
  const p = await plans("a\n", "b\n");
  try {
    const chain = p.track(createChain(p.dir));
    const first = await chain.begin(p.files[0], "h1");
    await chain.record(first, "Q1", "A1");
    const second = await chain.begin(p.files[1], "h2");
    assert.match(await chain.contextFor(second), /Q: Q1\nA: A1/);
  } finally { await p.cleanup(); }
});

test("chain records are a private file, written atomically and read back by a new chain object", async () => {
  const p = await plans("a\n", "b\n");
  try {
    const chain = p.track(createChain(p.dir));
    const first = await chain.begin(p.files[0], "h1");
    await chain.record(first, "Q1", "A1");
    await chain.decide(first, false, "fb");
    await chain.begin(p.files[1], "h2");
    await chain.settled();
    const file = join(p.dir, CHAIN_FILE);
    assert.equal((await stat(file)).mode & 0o777, 0o600);
    assert.equal(JSON.parse(await readFile(file, "utf8")).rounds.length, 2);
    const again = p.track(createChain(p.dir));
    const third = await again.begin(p.files[1], "h3");
    assert.match(await again.contextFor(third), /Q: Q1\nA: A1/);
  } finally { await p.cleanup(); }
});

test("a long chain keeps the latest round and cuts old text from the start", async () => {
  const p = await plans("a\n", "b\n", "c\n");
  try {
    const chain = p.track(createChain(p.dir));
    const one = await chain.begin(p.files[0], "h1");
    await chain.record(one, "OLDEST", "x".repeat(CHAIN_TEXT_CAP));
    await chain.decide(one, false, "fb1");
    const two = await chain.begin(p.files[1], "h2");
    await chain.record(two, "SECOND", "y");
    await chain.decide(two, false, "fb2");
    const three = await chain.begin(p.files[2], "h3");
    const context = await chain.contextFor(three);
    assert.ok(!context.includes("OLDEST") && context.includes("SECOND") && context.includes("fb2"));
    await chain.record(three, "HUGE", "z".repeat(CHAIN_TEXT_CAP * 2));
    const cut = await chain.contextFor(three);
    assert.match(cut, /earlier text cut/);
    assert.ok(cut.length < CHAIN_TEXT_CAP + 3000);
  } finally { await p.cleanup(); }
});

test("the question is what follows Plannotator's wrapper and draft list", () => {
  const wrapped = "[Plannotator Ask AI] A question.\nSurface: plan review\n\n[Draft annotations x]\n1. [comment] on \"a\": b\n[End of draft annotations]\n\nWhy step one?";
  assert.equal(questionOf(wrapped), "Why step one?");
  assert.equal(questionOf("[Plannotator Ask AI] A question.\nSurface: plan review\n\nWhy?"), "Why?");
});

const stream = (type, data) => `${JSON.stringify({ type, data })}\n`;
const update = (u) => stream("sessionUpdate", { sessionId: "s", update: u });

async function kiroFixture(extra = {}) {
  const root = await mkdtemp(join(tmpdir(), "kiro-fork-"));
  const hash = join(root, "hash");
  const source = join(hash, "sess_11111111-1111-4111-8111-111111111111");
  await mkdir(source, { recursive: true });
  await writeFile(join(source, "session.json"), JSON.stringify({ id: "sess_11111111-1111-4111-8111-111111111111", title: "t" }));
  await writeFile(join(source, "messages.jsonl"), "{}\n");
  await writeFile(join(source, ".lock"), "{}");
  const spawned = [];
  const events = { deltas: [], tools: [], done: [], errors: [] };
  const sink = {
    delta: (t) => events.deltas.push(t), tool: (n) => events.tools.push(n),
    done: (a) => events.done.push(a), error: (c, m) => events.errors.push([c, m]),
  };
  const answers = [];
  const hub = createForkHub({
    fork: { executable: "/bin/kiro-cli", format: "kiro", copySession: true, sessionFile: join(source, "session.json"),
      sessionID: "11111111-1111-4111-8111-111111111111",
      arguments: ["chat", "--no-interactive", "--resume-id", "{sessionID}", "{prompt}"] },
    cwd: "/work", env: { KIRO_SESSION_ID: "x", KIRO_API_KEY: "key", PATH: "/bin" },
    spawnProcess: (command, args, options) => {
      const child = new FakeChild();
      child.stdout.setEncoding("utf8");
      spawned.push({ command, args, options, child });
      return child;
    },
    context: extra.context, onAnswer: (answer) => answers.push(answer),
  });
  return { root, hash, source, hub, spawned, events, sink, answers, cleanup: () => rm(root, { recursive: true, force: true }) };
}

test("a Kiro ask copies the session under a new id, resumes the copy and deletes it", async () => {
  const f = await kiroFixture({ context: async () => "CHAIN CONTEXT" });
  try {
    f.hub.ask({ askId: "a", text: "Surface: plan review\n\nWhy?" }, f.sink, new AbortController().signal);
    await until(() => f.spawned.length === 1);
    const { args, options, child } = f.spawned[0];
    const id = args[args.indexOf("--resume-id") + 1];
    assert.match(id, /^sess_[0-9a-f-]{36}$/);
    assert.notEqual(id, "sess_11111111-1111-4111-8111-111111111111");
    assert.match(args.at(-1), /^CHAIN CONTEXT\n\nSurface: plan review\n\nWhy\?\n\n\[Mosaic\] This session is a read-only copy/);
    assert.deepEqual(Object.keys(options.env), ["PATH"]);
    const copy = join(f.hash, id);
    assert.equal(JSON.parse(await readFile(join(copy, "session.json"), "utf8")).id, id);
    assert.ok(await exists(join(copy, "messages.jsonl")));
    assert.ok(!(await exists(join(copy, ".lock"))));
    assert.ok(await exists(join(f.source, ".lock")), "the original is untouched");
    child.stdout.write(stream("runStarted", { engine: "v3" }));
    child.stdout.write(update({ sessionUpdate: "agent_thought_chunk", content: { type: "text", text: "hmm" } }));
    child.stdout.write(update({ sessionUpdate: "agent_message_chunk", content: { type: "text", text: "Because " } }));
    child.stdout.write(update({ sessionUpdate: "tool_call", title: "Read File", kind: "read", toolCallId: "t" }));
    child.stdout.write(update({ sessionUpdate: "agent_message_chunk", content: { type: "text", text: "of X." } }));
    child.stdout.write(stream("runFinished", { status: "success", stopReason: "end_turn", finalText: "Because of X." }));
    child.emit("close", 0, null);
    await until(() => f.events.done.length === 1);
    assert.equal(f.events.done[0], "Because \n\nof X.");
    assert.deepEqual(f.events.tools, ["Read File"]);
    assert.deepEqual(f.answers, [{ question: "Why?", answer: "Because \n\nof X." }]);
    await until(() => f.spawned.length === 2);
    assert.deepEqual(f.spawned[1].args, ["chat", "-d", id]);
    f.spawned[1].child.emit("close", 0, null);
    await until(async () => !(await exists(copy)));
    assert.equal(f.hub.status(), "ready");
  } finally { await f.cleanup(); }
});

test("a Kiro run that errors reports it and still removes the copy", async () => {
  const f = await kiroFixture();
  try {
    f.hub.ask({ askId: "a", text: "q" }, f.sink, new AbortController().signal);
    await until(() => f.spawned.length === 1);
    const id = f.spawned[0].args[f.spawned[0].args.indexOf("--resume-id") + 1];
    f.spawned[0].child.stdout.write(stream("runError", { sessionId: null, stage: "init", message: "Session not found" }));
    f.spawned[0].child.emit("close", 1, null);
    await until(() => f.events.errors.length === 1);
    assert.match(f.events.errors[0][1], /Session not found/);
    assert.equal(f.answers.length, 0);
    await until(() => f.spawned.length === 2);
    f.spawned[1].child.emit("close", 0, null);
    await until(async () => !(await exists(join(f.hash, id))));
  } finally { await f.cleanup(); }
});

test("cancelling a Kiro ask ends the run and removes the copy", async () => {
  const f = await kiroFixture();
  try {
    const controller = new AbortController();
    f.hub.ask({ askId: "a", text: "q" }, f.sink, controller.signal);
    await until(() => f.spawned.length === 1);
    const id = f.spawned[0].args[f.spawned[0].args.indexOf("--resume-id") + 1];
    controller.abort();
    assert.deepEqual(f.spawned[0].child.signals, ["SIGTERM"]);
    assert.equal(f.events.errors[0][0], "aborted");
    await until(() => f.spawned.length === 2);
    f.spawned[1].child.emit("close", 0, null);
    await until(async () => !(await exists(join(f.hash, id))));
  } finally { await f.cleanup(); }
});

test("closing the hub while Kiro answers removes the copy at once", async () => {
  const f = await kiroFixture();
  try {
    f.hub.ask({ askId: "a", text: "q" }, f.sink, new AbortController().signal);
    await until(() => f.spawned.length === 1);
    const id = f.spawned[0].args[f.spawned[0].args.indexOf("--resume-id") + 1];
    f.hub.close();
    assert.ok(!(await exists(join(f.hash, id))));
    assert.equal(f.events.errors[0][0], "gone");
    assert.ok(await exists(f.source));
  } finally { await f.cleanup(); }
});

// ---- The MCP bridge feeds the chain to the fork ----
import { createBridge } from "../../MosaicPackage/Sources/MosaicFeatures/Resources/CodexTask/mcp.mjs";

const THREAD = "12345678-1234-1234-1234-123456789abc";
const REVIEW = "abcdefab-1234-1234-1234-123456789abc";
const decision = (behavior, extra) => JSON.stringify({ hookSpecificOutput: { hookEventName: "PermissionRequest",
  decision: { behavior, ...extra } } });

test("a resubmission after feedback gives the next review's fork the chain; one after approval does not", async () => {
  const directory = await mkdtemp(join(tmpdir(), "ask-chain-bridge-"));
  const children = [];
  const hubs = [];
  const forks = [];
  const bridge = createBridge({
    provider: "claude", taskID: "t", capability: "c", socketPath: "/tmp/none.sock",
    workingDirectory: directory, planDirectory: join(directory, "plans"), plannotator: "/bin/plannotator",
    sessionID: THREAD, ask: { kind: "forkedCopy", host: "claude-code", executable: "/bin/claude", arguments: ["{prompt}"] },
  }, {
    env: {},
    spawn: (command, args, options) => {
      const child = new FakeChild();
      child.stdin = new PassThrough();
      child.stdout.setEncoding("utf8");
      (command === "/bin/claude" ? forks : children).push({ args, child });
      return child;
    },
    runPullBridge: ({ hub }) => { hubs.push(hub); return new Promise(() => {}); },
    callMosaic: async (_socket, name) => {
      if (name === "mosaic_provider_task_bind") return { confirmed: true, session_file: "/tmp/x.jsonl" };
      if (name === "mosaic_prepare_task_review") return { review_id: REVIEW, environment: { MOSAIC_TASK_REVIEW_CAPABILITY: "cap" } };
      return { confirmed: true };
    },
  });
  const submit = (markdown) => bridge.handle({ id: 1, method: "tools/call", params: { name: "mosaic_submit_plan", arguments: { markdown } } });
  const ask = async (review, text) => {
    const done = [];
    hubs[review].ask({ askId: `q${review}`, text }, { delta() {}, tool() {}, done: (a) => done.push(a), error() {} }, new AbortController().signal);
    await until(() => forks.length > review);
    return { fork: forks[review], done };
  };
  const open = async (index, markdown) => {
    const reply = submit(markdown);
    await until(() => children.length > index);
    children[index].child.stderr.write("\n  Plannotator session ready: http://localhost:5599\n");
    await until(() => hubs.length > index);
    return { reply };
  };
  const answer = async ({ fork, done }, text) => {
    fork.child.stdout.write(`${JSON.stringify({ type: "result", subtype: "success", is_error: false, result: text })}\n`);
    fork.child.emit("close", 0, null);
    await until(() => done.length === 1);
  };
  try {
    let { reply } = await open(0, "# Plan\nstep one\n");
    const first = await ask(0, "Surface: plan review\n\nWhy step one?");
    assert.ok(!first.fork.args[0].includes("[Mosaic] This review"));
    await answer(first, "Because of X.");
    children[0].child.stdout.write(decision("deny", { message: "Reword step one." }));
    children[0].child.emit("close", 0, null);
    await reply;

    ({ reply } = await open(1, "# Plan\nstep 1 reworded\n"));
    const second = await ask(1, "Surface: plan review\n\nBetter?");
    const prompt = second.fork.args[0];
    assert.match(prompt, /^\[Mosaic\] This review is a revision in a chain/);
    assert.match(prompt, /Q: Why step one\?\nA: Because of X\./);
    assert.match(prompt, /Reword step one\./);
    assert.match(prompt, /-step one\n\+step 1 reworded/);
    assert.match(prompt, /Better\?\n\n\[Mosaic\] This session is a read-only copy/);
    await answer(second, "Yes.");
    children[1].child.stdout.write(decision("allow", { updatedInput: { plan: "# Plan\nstep 1 reworded\n" } }));
    children[1].child.emit("close", 0, null);
    await reply;

    ({ reply } = await open(2, "# Notes\n"));
    const third = await ask(2, "Surface: plan review\n\nWhat now?");
    assert.ok(!third.fork.args[0].includes("Why step one"));
    assert.ok(!third.fork.args[0].includes("[Mosaic] This review"));
    await answer(third, "Done.");
    children[2].child.stdout.write(decision("allow", { updatedInput: { plan: "# Notes\n" } }));
    children[2].child.emit("close", 0, null);
    await reply;
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
});
