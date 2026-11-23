#!/usr/bin/env node
// Mosaic Task bridge: a per-launch stdio MCP server. Codex starts it with
// `-c mcp_servers.mosaic.*` and the bridge adopts the exact thread id from its
// own tool-call metadata. Grok starts it from a managed block in the project's
// `.grok/config.toml` (launch.provider === "grok"); Claude Code starts it from
// a per-launch `--mcp-config` file (launch.provider === "claude"). For both the
// id is the one Mosaic chose at launch. Kiro CLI starts it from one global
// `mosaic` entry (launch.provider === "kiro"); without the launch file in its
// environment (`--optional-launch`) it lists no tools. Kiro gives the bridge no
// id, so the bridge reports its own pid and Mosaic matches it to Kiro's session
// lock. Any other MCP-capable CLI (launch.provider === "generic") uses the same
// global entry and an id Mosaic minted; Mosaic returns a placeholder instead of
// a session file. Every provider runs one blocking Plannotator review per call.
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { spawn } from "node:child_process";
import { chmod, mkdir, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { pathToFileURL } from "node:url";
import { createChain } from "./ask-chain.mjs";
import { callMosaic } from "./native-client.mjs";
import { createForkHub, loopbackOrigin, runPullBridge } from "../PiTask/session-bridge.mjs";

export const MAX_PLAN_BYTES = 2 * 1024 * 1024;
export const MAX_CHART_BYTES = 256 * 1024;
const LAUNCH_ENV = "MOSAIC_TASK_LAUNCH_FILE";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const sha256 = (data) => createHash("sha256").update(data).digest("hex");

const toolsFor = (label) => [
  {
    name: "mosaic_task_bind",
    description: `Confirm this exact ${label} conversation to its Mosaic Task. Call it first, once. Takes no arguments.`,
    inputSchema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "mosaic_submit_plan",
    description: "Open Markdown (an implementation plan, explanation, exercises or learning notes) in Plannotator inside Mosaic and wait for the reviewer. Returns the decision in this conversation. Stays available after every review. Approval applies only to the exact reviewed text.",
    inputSchema: {
      type: "object",
      properties: { markdown: { type: "string", description: "The complete Markdown to review." } },
      required: ["markdown"],
      additionalProperties: false,
    },
  },
  {
    name: "mosaic_submit_explanation",
    description: "Freeze git diff HEAD and open an inferred flowchart beside this Task. Returns when the page is open. Do not send HTML.",
    inputSchema: {
      type: "object",
      properties: {
        chart: {
          type: "object",
          description: "Flowchart: title, summary, and one or two views of steps. Each step has text, tone (changed, unchanged, or inferred), and source refs {path, startLine, endLine}.",
          additionalProperties: true,
        },
      },
      required: ["chart"],
      additionalProperties: false,
    },
  },
];

// Plannotator's hook entry answers with a PermissionRequest decision: allow
// (echoing the reviewed plan) or deny with the reviewer's feedback as message.
export function parseDecision(output, reviewedText) {
  const record = JSON.parse(output.trim());
  if (record?.hookSpecificOutput?.hookEventName !== "PermissionRequest") throw new Error("Unexpected Plannotator result.");
  const decision = record.hookSpecificOutput.decision;
  if (decision?.behavior === "allow") {
    if (decision.updatedInput?.plan !== reviewedText) throw new Error("Plannotator approved a different plan snapshot.");
    return { approved: true, feedback: "" };
  }
  if (decision?.behavior === "deny" && typeof decision.message === "string" && decision.message.trim()) {
    return { approved: false, feedback: decision.message };
  }
  throw new Error("Plannotator returned no explicit approval or feedback.");
}

function reviewEnvironment(inherited, returned) {
  const env = { ...inherited };
  for (const name of Object.keys(env)) {
    if (name === LAUNCH_ENV || name.startsWith("PLANNOTATOR_SESSION_BRIDGE_") ||
        name.startsWith("PLANNOTATOR_HOST_") || name === "PLANNOTATOR_READY_FILE") delete env[name];
  }
  return { ...env, ...returned };
}

export function createBridge(launch, deps = {}) {
  // Grok, Claude and a generic CLI cannot report their id in tool metadata; Mosaic chose it.
  const grok = ["grok", "claude", "generic"].includes(launch.provider);
  const kiro = launch.provider === "kiro";
  const label = { grok: "Grok", claude: "Claude", kiro: "Kiro", generic: "CLI" }[launch.provider] ?? "Codex";
  const TOOLS = toolsFor(label);
  const spawnProcess = deps.spawn ?? spawn;
  const nativeCall = deps.callMosaic ?? callMosaic;
  const environment = deps.env ?? process.env;
  let sessionID = null;
  let sessionFile = null;
  let review = null;
  let chain = null;
  const active = new Map();
  const inflight = new Set();

  const text = (value, isError = false) => ({ content: [{ type: "text", text: value }], isError });

  async function bindKiro() {
    if (sessionID && sessionFile) return;
    const reply = await nativeCall(launch.socketPath, "mosaic_provider_task_bind", {
      task_id: launch.taskID, capability: launch.capability, bridge_pid: deps.pid ?? process.pid,
    });
    const id = typeof reply?.session_id === "string" ? reply.session_id.toLowerCase() : "";
    if (!UUID.test(id) || typeof reply?.session_file !== "string" || !reply.session_file) {
      throw new Error("Mosaic could not match this Kiro session to its Task.");
    }
    if (launch.sessionID && launch.sessionID.toLowerCase() !== id) throw new Error("This launch resumes a different Kiro session.");
    sessionID = id;
    sessionFile = reply.session_file;
  }

  async function bind(meta) {
    if (kiro) return bindKiro();
    // Grok cannot report its id in tool metadata; Mosaic chose it at launch.
    const thread = grok ? launch.sessionID : meta?.threadId;
    if (typeof thread !== "string" || !UUID.test(thread)) {
      throw new Error(`${label} did not report a thread id for this call.`);
    }
    const id = thread.toLowerCase();
    if (sessionID && sessionID !== id) throw new Error(`${label} reported a different session id for this launch.`);
    if (launch.sessionID && launch.sessionID.toLowerCase() !== id) {
      throw new Error(`This launch resumes a different ${label} session.`);
    }
    if (sessionID === id && sessionFile) return;
    const reply = await nativeCall(launch.socketPath, "mosaic_provider_task_bind", {
      task_id: launch.taskID, capability: launch.capability, session_id: id,
      // Claude keeps transcripts under its own config dir, which the app may not share.
      ...(launch.provider === "claude" && environment.CLAUDE_CONFIG_DIR ? { config_dir: environment.CLAUDE_CONFIG_DIR } : {}),
    });
    if (typeof reply?.session_file !== "string" || !reply.session_file) throw new Error("Mosaic returned no session file.");
    sessionID = id;
    sessionFile = reply.session_file;
  }

  async function submitPlan(args, meta, requestID) {
    // A resumed launch already names its session, so it may bind implicitly.
    // A fresh launch must have called mosaic_task_bind first.
    if (!sessionID) {
      if (!launch.sessionID) throw new Error("Call mosaic_task_bind first.");
      await bind(meta);
    } else if (!grok && !kiro && meta?.threadId?.toLowerCase?.() !== sessionID) {
      throw new Error(`This call does not belong to the bound ${label} session.`);
    }
    const markdown = args?.markdown;
    if (typeof markdown !== "string" || !markdown.trim()) throw new Error("markdown must be non-empty text.");
    const bytes = Buffer.from(markdown, "utf8");
    if (bytes.length > MAX_PLAN_BYTES) throw new Error("The Markdown is larger than 2 MiB.");
    if (review) throw new Error("A review is already open for this session.");
    review = { requestID };
    try {
      await mkdir(launch.planDirectory, { recursive: true, mode: 0o700 });
      const file = join(launch.planDirectory, `plan-${randomUUID()}.md`);
      await writeFile(file, bytes, { mode: 0o600, flag: "wx" });
      const shown = await readFile(file);
      const hash = sha256(shown);
      await chmod(file, 0o400);
      // A submission after feedback continues the chain; after an approval it starts one.
      chain ??= createChain(launch.planDirectory);
      const round = await chain.begin(file, hash);
      const prepared = await nativeCall(launch.socketPath, "mosaic_prepare_task_review", {
        task_id: launch.taskID, session_capability: launch.capability,
      });
      if (!UUID.test(prepared?.review_id ?? "") || typeof prepared.environment !== "object") {
        throw new Error("Mosaic returned no review launch.");
      }
      // The page is hosted by a child that ends without a decision on Esc, on
      // cancellation, on its own failure, and when the agent exits. In each case
      // Mosaic is told so the tile shows the review ended. Best effort: Mosaic
      // also notices the owner process exiting on its own side.
      const unavailable = () => nativeCall(launch.socketPath, "mosaic_provider_review_unavailable", {
        task_id: launch.taskID, review_id: prepared.review_id, session_capability: launch.capability,
        review_capability: prepared.environment.MOSAIC_TASK_REVIEW_CAPABILITY,
      }).catch(() => {});
      let outcome;
      try {
        outcome = await runPlannotator(markdown, prepared.environment, requestID, round);
      } catch (error) {
        await unavailable();
        throw error;
      }
      if (outcome.cancelled) {
        await unavailable();
        return text("The review was cancelled before a decision. Nothing was approved.", true);
      }
      let decision;
      try {
        if (outcome.code !== 0) throw new Error(`Plannotator exited with ${outcome.code ?? outcome.signal}.`);
        decision = parseDecision(outcome.stdout, markdown);
      } catch (error) {
        await unavailable();
        return text(`Plannotator ended without a decision (${error.message}). Nothing was approved; submit again to reopen the review.`, true);
      }
      await chain.decide(round, decision.approved, decision.feedback);
      let note = "";
      try {
        await nativeCall(launch.socketPath, "mosaic_provider_review_delivered", {
          task_id: launch.taskID, review_id: prepared.review_id, session_capability: launch.capability,
          review_capability: prepared.environment.MOSAIC_TASK_REVIEW_CAPABILITY,
          session_id: sessionID, session_file: sessionFile, working_directory: launch.workingDirectory,
          plan_path: file, sha256: hash, decision: decision.approved ? "approved" : "changes_requested",
          feedback: decision.feedback,
        });
      } catch (error) {
        note = ` Mosaic could not record this review (${error.message}); its page was left open.`;
      }
      if (decision.approved) {
        return text(`Plannotator: approved. This approval applies only to the exact reviewed text (SHA-256 ${hash}), not to later edits, and does not by itself authorize implementation unless that text is the agreed implementation plan.${note}`);
      }
      return text(`Plannotator: the reviewer requested changes. Revise and resubmit with mosaic_submit_plan.\n\n${decision.feedback}${note}`);
    } finally {
      review = null;
      await chain?.settled();
    }
  }

  async function submitExplanation(args, meta) {
    if (!sessionID) {
      if (!launch.sessionID) throw new Error("Call mosaic_task_bind first.");
      await bind(meta);
    } else if (!grok && !kiro && meta?.threadId?.toLowerCase?.() !== sessionID) {
      throw new Error(`This call does not belong to the bound ${label} session.`);
    }
    const chart = args?.chart;
    if (!chart || typeof chart !== "object" || Array.isArray(chart)) {
      throw new Error("chart must be a flowchart object.");
    }
    const encoded = JSON.stringify(chart);
    if (Buffer.byteLength(encoded) > MAX_CHART_BYTES) throw new Error("The flowchart is larger than 256 KB.");
    const reply = await nativeCall(launch.socketPath, "mosaic_open_explanation", {
      task_id: launch.taskID, session_capability: launch.capability, chart: encoded,
    });
    if (typeof reply?.url !== "string" || !reply.url) throw new Error("Mosaic did not open an explanation page.");
    return text(`Opened an explanation page beside this task: ${reply.url}. It is an inference from the diff frozen at this call, not a runtime trace.`);
  }

  function runPlannotator(markdown, returned, requestID, round) {
    const env = reviewEnvironment(environment, returned);
    // Providers whose descriptor declares a forked copy let the reviewer ask
    // questions: the session bridge (transient mode) answers them in a headless
    // read-only fork, never in the blocked main session.
    // Codex learns its thread id at bind; the others chose theirs at launch.
    const forkID = sessionID || launch.sessionID;
    const fork = launch.ask?.kind === "forkedCopy" && forkID ? launch.ask : null;
    const token = fork ? randomBytes(32).toString("hex") : null;
    if (fork) {
      Object.assign(env, {
        PLANNOTATOR_AI: "enabled", PLANNOTATOR_SESSION_BRIDGE_TOKEN: token,
        PLANNOTATOR_SESSION_BRIDGE_HOST: fork.host, PLANNOTATOR_SESSION_BRIDGE_MODES: "transient",
      });
    }
    // The bare hook entry reads the plan as JSON on stdin, as Pi's extension does.
    const child = spawnProcess(launch.plannotator, [], {
      env, cwd: launch.workingDirectory, stdio: ["pipe", "pipe", "pipe"],
    });
    child.stdin?.on?.("error", () => {});
    child.stdin?.end?.(JSON.stringify({ tool_input: { plan: markdown }, permission_mode: "default" }));
    let stdout = "";
    let cancelled = false;
    child.stdout?.setEncoding?.("utf8");
    child.stdout?.on("data", (chunk) => { stdout += chunk; });
    const bridgeAbort = new AbortController();
    let stderr = "";
    let bridged = false;
    child.stderr?.setEncoding?.("utf8");
    child.stderr?.on?.("data", (chunk) => {
      if (!fork || bridged) return;
      stderr += chunk;
      const match = /(?:^|\n)  Plannotator session ready: ([^\r\n]+)(?:\r?\n)/.exec(stderr);
      if (!match) return;
      bridged = true;
      try {
        const hub = createForkHub({
          fork: { ...fork, sessionID: forkID, sessionFile }, cwd: launch.workingDirectory,
          env: reviewEnvironment(environment, {}), spawnProcess,
          context: () => chain.contextFor(round),
          onAnswer: ({ question, answer }) => { void chain.record(round, question, answer); },
        });
        const pull = (deps.runPullBridge ?? runPullBridge)({
          baseUrl: loopbackOrigin(match[1]), token, hub, signal: bridgeAbort.signal,
          modes: { turn: false, transient: true },
        });
        pull.catch(() => {}).finally(() => hub.close());
        bridgeAbort.signal.addEventListener("abort", () => hub.close(), { once: true });
      } catch { /* the review still works without questions */ }
    });
    active.set(requestID, { child, cancel: () => { cancelled = true; child.kill("SIGTERM"); } });
    return new Promise((resolve, reject) => {
      child.once("error", (error) => { active.delete(requestID); bridgeAbort.abort(); reject(error); });
      child.once("close", (code, signal) => {
        active.delete(requestID);
        bridgeAbort.abort();
        resolve({ code, signal, stdout, cancelled });
      });
    });
  }

  async function callTool(params, requestID) {
    const meta = params?._meta;
    try {
      if (params?.name === "mosaic_task_bind") {
        await bind(meta);
        return text(`Bound to Mosaic Task ${launch.taskID}. Session ${sessionID}.`);
      }
      if (params?.name === "mosaic_submit_plan") {
        const call = submitPlan(params.arguments, meta, requestID);
        const settled = call.catch(() => {});
        inflight.add(settled);
        try { return await call; } finally { inflight.delete(settled); }
      }
      if (params?.name === "mosaic_submit_explanation") {
        const call = submitExplanation(params.arguments, meta);
        const settled = call.catch(() => {});
        inflight.add(settled);
        try { return await call; } finally { inflight.delete(settled); }
      }
      return text(`Unknown tool ${params?.name}.`, true);
    } catch (error) {
      return text(error.message ?? String(error), true);
    }
  }

  return {
    callTool,
    cancel(requestID) { active.get(requestID)?.cancel(); },
    /// The agent closed the transport: end the review child, then give Mosaic a
    /// moment to hear that the review ended before the process exits.
    async shutdown(graceMs = 3000) {
      for (const entry of active.values()) entry.child.kill("SIGTERM");
      if (inflight.size === 0) return;
      let timer;
      await Promise.race([
        Promise.all([...inflight]),
        new Promise((resolve) => { timer = setTimeout(resolve, graceMs); }),
      ]);
      clearTimeout(timer);
    },
    async handle(message) {
      const { id, method, params } = message;
      if (method === "initialize") {
        return { id, result: { protocolVersion: params?.protocolVersion ?? "2025-06-18", capabilities: { tools: {} },
          serverInfo: { name: `mosaic-${label.toLowerCase()}-task`, version: "1" } } };
      }
      if (method === "ping") return { id, result: {} };
      if (method === "tools/list") return { id, result: { tools: TOOLS } };
      if (method === "tools/call") return { id, result: await callTool(params, id) };
      if (id === undefined) return null;
      return { id, error: { code: -32601, message: `Method not found: ${method}` } };
    },
  };
}

// What a globally registered server answers when Mosaic did not start the
// agent: a valid MCP server with no tools.
export function createIdleBridge() {
  return {
    cancel() {},
    async shutdown() {},
    async handle(message) {
      const { id, method, params } = message;
      if (method === "initialize") {
        return { id, result: { protocolVersion: params?.protocolVersion ?? "2025-06-18", capabilities: { tools: {} },
          serverInfo: { name: "mosaic-task-idle", version: "1" } } };
      }
      if (method === "ping") return { id, result: {} };
      if (method === "tools/list") return { id, result: { tools: [] } };
      if (id === undefined) return null;
      return { id, error: { code: -32601, message: `Method not found: ${method}` } };
    },
  };
}

export async function main(env = process.env, argv = process.argv) {
  const file = env[LAUNCH_ENV];
  if (!file && !argv.includes("--optional-launch")) throw new Error(`${LAUNCH_ENV} is not set.`);
  const bridge = file ? createBridge(JSON.parse(await readFile(file, "utf8")), { env }) : createIdleBridge();
  const lines = createInterface({ input: process.stdin });
  const write = (message) => process.stdout.write(`${JSON.stringify({ jsonrpc: "2.0", ...message })}\n`);
  lines.on("line", (line) => {
    if (!line.trim()) return;
    let message;
    try { message = JSON.parse(line); } catch { return; }
    if (message.method === "notifications/cancelled") {
      bridge.cancel(message.params?.requestId);
      return;
    }
    bridge.handle(message).then((reply) => { if (reply) write(reply); },
      (error) => { if (message.id !== undefined) write({ id: message.id, error: { code: -32603, message: String(error.message ?? error) } }); });
  });
  process.stdout.on("error", () => {});
  lines.on("close", () => { bridge.shutdown().finally(() => process.exit(0)); });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((error) => { process.stderr.write(`${error.message}\n`); process.exit(1); });
}
