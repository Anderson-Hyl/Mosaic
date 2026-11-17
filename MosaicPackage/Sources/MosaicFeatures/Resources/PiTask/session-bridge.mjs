import { randomUUID } from "node:crypto";
import { rmSync } from "node:fs";
import { cp, readFile, rm, writeFile } from "node:fs/promises";
import { basename, dirname, join } from "node:path";

export const ASK_MESSAGE_TYPE = "mosaic-task-ask";
export const ASK_START_TIMEOUT_MS = 15_000;
export const POLL_WAIT_MS = 25_000;
export const STATUS_INTERVAL_MS = 500;
export const DELTA_FLUSH_MS = 40;

export function loopbackOrigin(value) {
  const url = new URL(value);
  if (url.protocol !== "http:" || !["127.0.0.1", "localhost", "[::1]"].includes(url.hostname) ||
      !url.port || url.username || url.password || url.pathname !== "/" || url.search || url.hash) {
    throw new Error("Plannotator did not return a loopback review origin.");
  }
  return url.origin;
}

export function createQuestionHub(pi, { isAlive, context, startTimeoutMs = ASK_START_TIMEOUT_MS }) {
  let active;
  let turnPrelude = false;
  let lastTurnFinal = false;
  let takenOver = false;
  const finish = (ask, code, message) => {
    if (active !== ask) return;
    clearTimeout(ask.watchdog);
    active = undefined;
    if (code) ask.sink.error(code, message);
    else ask.sink.done(ask.answer);
  };
  const status = () => {
    if (!isAlive()) return "gone";
    try {
      const ctx = context();
      return !active && ctx.isIdle() && !ctx.hasPendingMessages() ? "ready" : "busy";
    } catch {
      return "gone";
    }
  };
  pi.on("turn_start", () => { turnPrelude = true; });
  pi.on("turn_end", (event) => {
    turnPrelude = false;
    const message = event.message;
    lastTurnFinal = message?.stopReason === "stop" && !event.toolResults?.length &&
      !message.content?.some((part) => part.type === "toolCall");
  });
  pi.on("message_start", (event) => {
    const message = event.message;
    const prelude = turnPrelude;
    const final = lastTurnFinal;
    if (message?.role === "assistant") {
      turnPrelude = false;
      lastTurnFinal = false;
    }
    const ask = active;
    if (!ask || !isAlive()) return;
    if (message?.role === "custom" && message.customType === ASK_MESSAGE_TYPE && message.details?.askId === ask.id) {
      ask.started = true;
      clearTimeout(ask.watchdog);
      return;
    }
    if (ask.started && (message?.role === "user" || (message?.role === "custom" && prelude))) {
      takenOver = true;
      finish(ask, final && ask.answer ? undefined : "taken_over");
    } else if (ask.started && message?.role === "assistant") {
      ask.pendingError = undefined;
      ask.separator = Boolean(ask.answer);
    }
  });
  pi.on("message_update", (event) => {
    const ask = active;
    const update = event.assistantMessageEvent;
    if (!ask?.started || ask.cancelled || !isAlive() || update?.type !== "text_delta" || !update.delta) return;
    const delta = `${ask.separator ? "\n\n" : ""}${update.delta}`;
    ask.separator = false;
    ask.answer += delta;
    ask.sink.delta(delta);
  });
  pi.on("tool_execution_start", (event) => {
    if (active?.started && !active.cancelled && isAlive()) active.sink.tool(event.toolName);
  });
  pi.on("agent_end", (event) => {
    turnPrelude = false;
    lastTurnFinal = false;
    const ask = active;
    if (!ask?.started) return;
    if (ask.cancelled) return finish(ask, "aborted");
    const last = event.messages?.findLast((message) => message.role === "assistant");
    if (last?.stopReason === "error") {
      ask.pendingError = last.errorMessage ?? "The session failed while answering.";
    } else if (last?.stopReason === "aborted") {
      finish(ask, "failed", "The question was stopped in Pi.");
    } else {
      finish(ask);
    }
  });
  pi.on("agent_settled", () => {
    takenOver = false;
    if (active?.pendingError) finish(active, "failed", active.pendingError);
  });
  return {
    status,
    ask(command, sink, signal) {
      const current = status();
      if (current !== "ready") return sink.error(current === "gone" ? "gone" : "busy");
      const ask = { id: command.askId, sink, started: false, cancelled: false, answer: "", separator: false };
      active = ask;
      signal.addEventListener("abort", () => {
        if (active !== ask) return;
        ask.cancelled = true;
        if (!ask.started) return finish(ask, "aborted");
        if (!isAlive()) return finish(ask, "gone");
        try {
          if (!context().isIdle()) context().abort();
          else finish(ask, "aborted");
        } catch {
          finish(ask, "gone");
        }
      }, { once: true });
      const checkStarted = () => {
        if (active !== ask || ask.started) return;
        if (!isAlive()) return finish(ask, "gone");
        if (!context().isIdle()) ask.watchdog = setTimeout(checkStarted, startTimeoutMs);
        else finish(ask, "failed", "The question did not reach the bound Pi session.");
      };
      ask.watchdog = setTimeout(checkStarted, startTimeoutMs);
      try {
        pi.sendMessage({
          customType: ASK_MESSAGE_TYPE, content: command.text, display: true,
          details: { askId: command.askId, source: "mosaic-task" },
        }, { triggerTurn: true });
      } catch (error) {
        finish(ask, "failed", error.message);
      }
    },
    interrupt() {
      if (!isAlive()) throw new Error("The bound Pi session is gone.");
      if (takenOver) throw new Error("Pi is now answering another message; wait for it to finish.");
      context().abort();
    },
    close() {
      if (active) finish(active, "gone");
    },
  };
}

// Plannotator words every transient ask as "tools are not available". The copy
// does have read tools, so the instruction that follows the question says which
// and keeps it read-only. One suffix per CLI, since each names its own tools.
export const FORK_ASK_SUFFIX = "\n\n[Mosaic] This session is a read-only copy. For this question the read and search tools (Read, Grep, Glob) are available even though the note above says tools are not: use them when the answer depends on a file. You cannot edit, write or run commands; if asked to, say so.";
const FORK_SUFFIXES = {
  claude: FORK_ASK_SUFFIX,
  grok: "\n\n[Mosaic] This session is a read-only copy. For this question the read and search tools (read_file, grep, list_dir) are available even though the note above says tools are not: use them when the answer depends on a file. You cannot edit, write or run commands; if asked to, say so.",
  kiro: "\n\n[Mosaic] This session is a read-only copy. For this question the read and search tools (fs_read, grep, glob) are available even though the note above says tools are not: use them when the answer depends on a file. You cannot edit, write or run commands; if asked to, say so. A tool call of yours that looks unfinished is still waiting on the review; do not retry it.",
  codex: "\n\n[Mosaic] This session is a read-only copy. For this question you may read files and run read-only shell commands even though the note above says tools are not: use them when the answer depends on a file. The sandbox rejects writes; do not try to edit, write or change anything, and say so if asked to.",
};

// Each CLI streams a different JSONL dialect. A parser turns one event into
// bridge output through `ask` and sets `ask.outcome = { ok, detail, answer }`
// when the CLI reports that the turn ended.
const FORK_PARSERS = {
  // claude -p --output-format stream-json --include-partial-messages
  claude(ask, event) {
    if (event.type === "stream_event") {
      const inner = event.event;
      if (inner?.type === "message_start") ask.separator = Boolean(ask.answer);
      else if (inner?.type === "content_block_start" && inner.content_block?.type === "tool_use") {
        ask.sink.tool(inner.content_block.name);
      } else if (inner?.type === "content_block_delta" && inner.delta?.type === "text_delta") ask.emit(inner.delta.text);
    } else if (event.type === "result") {
      ask.outcome = {
        ok: !event.is_error && event.subtype === "success",
        detail: typeof event.result === "string" ? event.result : "", answer: event.result,
      };
    }
  },
  // grok -p --output-format streaming-json: text deltas, whole tool_call events.
  grok(ask, event) {
    if (event.type === "text") ask.emit(event.data);
    else if (event.type === "tool_call") {
      ask.separator = Boolean(ask.answer);
      ask.sink.tool(event.toolName ?? event.title ?? "tool");
    } else if (event.type === "end") {
      ask.outcome = { ok: event.stopReason === "end_turn", detail: `stopped: ${event.stopReason}` };
    }
  },
  // kiro-cli chat --no-interactive --output-format stream-json: ACP session updates.
  kiro(ask, event) {
    const update = event.data?.update;
    if (event.type === "sessionUpdate") {
      if (update?.sessionUpdate === "agent_message_chunk") ask.emit(update.content?.text);
      else if (update?.sessionUpdate === "tool_call") {
        ask.separator = Boolean(ask.answer);
        ask.sink.tool(update.title ?? "tool");
      }
    } else if (event.type === "runFinished") {
      ask.outcome = { ok: event.data?.status === "success", detail: `stopped: ${event.data?.stopReason ?? event.data?.status}`, answer: event.data?.finalText };
    } else if (event.type === "runError") {
      ask.outcome = { ok: false, detail: event.data?.message ?? "the run failed" };
    }
  },
  // codex exec fork --json: whole agent messages, no token deltas. An "error"
  // item is a configuration warning; only turn.failed and a top-level error end the turn.
  codex(ask, event) {
    const item = event.item;
    if (event.type === "item.completed" && item?.type === "agent_message") {
      ask.separator = Boolean(ask.answer);
      ask.emit(item.text);
    } else if (event.type === "item.started" && item?.type && item.type !== "agent_message" && item.type !== "error") {
      ask.sink.tool(item.type === "command_execution" ? "shell" : item.type);
    } else if (event.type === "turn.completed") {
      ask.outcome = { ok: true, detail: "" };
    } else if (event.type === "turn.failed" || event.type === "error") {
      ask.outcome = { ok: false, detail: event.error?.message ?? event.message ?? "the turn failed" };
    }
  },
};

/// The question itself, without Plannotator's wrapper and draft annotations.
export function questionOf(text) {
  const marker = "[End of draft annotations]";
  const at = text.lastIndexOf(marker);
  if (at >= 0) return text.slice(at + marker.length).trim();
  const surface = /(?:^|\n)Surface: [^\n]*\n\n/.exec(text);
  return (surface ? text.slice(surface.index + surface[0].length) : text).trim();
}

// Kiro has no fork command, so the fork is a copy of the session directory
// under a new id: the copy resumes headless and is deleted afterwards. The copy
// must sit beside the source (the directory name is a hash of the cwd) and drop
// the source's lock.
async function copyKiroSession({ sessionFile, executable }, { spawnProcess, cwd, env }) {
  const source = dirname(sessionFile);
  if (!basename(source).startsWith("sess_")) throw new Error("The Kiro session file is not in a session directory.");
  const id = `sess_${randomUUID()}`;
  const target = join(dirname(source), id);
  await cp(source, target, { recursive: true, force: false, errorOnExist: true });
  try {
    const file = join(target, "session.json");
    const meta = JSON.parse(await readFile(file, "utf8"));
    meta.id = id;
    await writeFile(file, JSON.stringify(meta, null, 2));
    await rm(join(target, ".lock"), { force: true });
  } catch (error) {
    await rm(target, { recursive: true, force: true });
    throw error;
  }
  return {
    id,
    target,
    // Only this copy: `chat -d` takes the id, then the directory goes regardless.
    async remove() {
      await new Promise((resolve) => {
        let child;
        const timer = setTimeout(resolve, 15_000);
        const done = () => { clearTimeout(timer); resolve(); };
        try {
          child = spawnProcess(executable, ["chat", "-d", id], { cwd, env, stdio: "ignore" });
          child.once("close", done);
          child.once("error", done);
        } catch { done(); }
      });
      await rm(target, { recursive: true, force: true });
    },
  };
}

// The bridge runs under the owner's Kiro, whose KIRO_* variables describe that
// session; the fork runs with none of them, as measured.
const kiroForkEnvironment = (env) => Object.fromEntries(
  Object.entries(env).filter(([name]) => !name.startsWith("KIRO_")));

// Answers asks in a forked headless copy of an agent session, so the main
// session (blocked in the review tool call) is untouched. Each ask runs the
// provider's fork command with read-only tools or sandbox, and its stream
// becomes bridge events. `fork.arguments` holds `{sessionID}` and `{prompt}`
// placeholders; `fork.format` names the stream dialect (default claude).
// `fork.copySession` copies `fork.sessionFile`'s directory first and resumes the
// copy. `context()` may return text placed before the question (the review
// chain's history); `onAnswer({question, answer})` hears each finished answer.
export function createForkHub({ fork, cwd, env: inheritedEnv, spawnProcess, isAlive = () => true, context, onAnswer }) {
  const format = FORK_PARSERS[fork.format] ? fork.format : "claude";
  const parse = FORK_PARSERS[format];
  const suffix = FORK_SUFFIXES[format];
  const env = fork.copySession ? kiroForkEnvironment(inheritedEnv ?? {}) : inheritedEnv;
  let active;
  const finish = (ask, code, message) => {
    if (active !== ask) return;
    active = undefined;
    if (code) ask.sink.error(code, message);
    else {
      ask.sink.done(ask.answer);
      if (onAnswer) { try { onAnswer({ question: ask.question, answer: ask.answer }); } catch { /* records are best effort */ } }
    }
  };
  const argumentsFor = (text, sessionID) => fork.arguments.map((word) =>
    word.replace("{sessionID}", () => sessionID).replace("{prompt}", () => text + suffix));
  const handleLine = (ask, line) => {
    let event;
    try { event = JSON.parse(line); } catch { return; }
    parse(ask, event);
  };
  // Resolves when the child has ended (or never started).
  const run = (ask, text, sessionID) => new Promise((ended) => {
    let child;
    try {
      child = spawnProcess(fork.executable, argumentsFor(text, sessionID), { cwd, env, stdio: ["ignore", "pipe", "pipe"] });
    } catch (error) {
      finish(ask, "failed", error.message);
      return ended();
    }
    ask.child = child;
    let buffer = "";
    child.stdout.setEncoding("utf8");
    child.stdout.on("data", (chunk) => {
      buffer += chunk;
      let end;
      while ((end = buffer.indexOf("\n")) >= 0) {
        const line = buffer.slice(0, end);
        buffer = buffer.slice(end + 1);
        if (line.trim() && !ask.cancelled) handleLine(ask, line);
      }
    });
    child.stderr?.setEncoding?.("utf8");
    child.stderr?.on?.("data", (chunk) => { ask.stderr = (ask.stderr + chunk).slice(-2000); });
    child.once("error", (error) => { finish(ask, "failed", error.message); ended(); });
    child.once("close", (code) => {
      ended();
      if (buffer.trim() && !ask.cancelled) handleLine(ask, buffer);
      if (ask.cancelled) return;
      const outcome = ask.outcome;
      if (outcome?.ok) {
        if (!ask.answer && typeof outcome.answer === "string") ask.answer = outcome.answer;
        finish(ask);
      } else {
        const detail = outcome?.detail || ask.stderr.trim() || `exit ${code}`;
        finish(ask, "failed", `The forked session could not answer (${detail.slice(0, 300)}).`);
      }
    });
  });
  return {
    status: () => (isAlive() ? (active ? "busy" : "ready") : "gone"),
    ask(command, sink, signal) {
      if (!isAlive()) return sink.error("gone");
      if (active) return sink.error("busy");
      const ask = { sink, answer: "", separator: false, cancelled: false, stderr: "", outcome: undefined,
        question: questionOf(command.text) };
      ask.emit = (text) => {
        if (typeof text !== "string" || !text) return;
        const delta = `${ask.separator ? "\n\n" : ""}${text}`;
        ask.separator = false;
        ask.answer += delta;
        sink.delta(delta);
      };
      active = ask;
      signal.addEventListener("abort", () => {
        if (active !== ask) return;
        ask.cancelled = true;
        ask.child?.kill("SIGTERM");
        finish(ask, "aborted");
      }, { once: true });
      if (!fork.copySession && !context) { void run(ask, command.text, fork.sessionID); return; }
      // The copy is deleted whichever way the ask ends.
      (async () => {
        let copy;
        try {
          const prefix = context ? await context().catch(() => "") : "";
          if (fork.copySession) {
            copy = await copyKiroSession(fork, { spawnProcess, cwd, env });
            ask.copy = copy.target;
          }
          if (active !== ask) return;
          await run(ask, prefix ? `${prefix}\n\n${command.text}` : command.text, copy ? copy.id : fork.sessionID);
        } catch (error) {
          finish(ask, "failed", `The forked session could not start (${String(error.message ?? error).slice(0, 300)}).`);
        } finally {
          if (copy) await copy.remove().catch(() => {});
        }
      })();
    },
    interrupt() {
      if (!active) throw new Error("No question is being answered.");
      active.cancelled = true;
      active.child?.kill("SIGTERM");
      finish(active, "aborted");
    },
    close() {
      const ask = active;
      if (!ask) return;
      ask.cancelled = true;
      ask.child?.kill("SIGTERM");
      // The bridge process may exit before the asynchronous removal runs.
      if (ask.copy) { try { rmSync(ask.copy, { recursive: true, force: true }); } catch { /* removal also runs later */ } }
      finish(ask, "gone");
    },
  };
}

function pause(ms, signal) {
  return new Promise((resolve) => {
    if (signal.aborted) return resolve();
    const done = () => { clearTimeout(timer); signal.removeEventListener("abort", done); resolve(); };
    const timer = setTimeout(done, ms);
    signal.addEventListener("abort", done, { once: true });
  });
}

export async function runPullBridge({ baseUrl, token, hub, signal, fetchImpl = fetch,
  modes = { turn: true, transient: false }, pollWaitMs = POLL_WAIT_MS, statusIntervalMs = STATUS_INTERVAL_MS, deltaFlushMs = DELTA_FLUSH_MS }) {
  const base = loopbackOrigin(baseUrl);
  const headers = { "content-type": "application/json", authorization: `Bearer ${token}` };
  const asks = new Map();
  const interrupts = new Set();
  let outbox = [];
  let sending = Promise.resolve();
  let flushTimer;
  let features = [];
  const flush = () => {
    clearTimeout(flushTimer);
    flushTimer = undefined;
    const events = outbox;
    outbox = [];
    if (!events.length || signal.aborted) return sending;
    sending = sending.then(async () => {
      const res = await fetchImpl(`${base}/api/ai/bridge/event`, {
        method: "POST", headers, signal,
        body: JSON.stringify(events.length === 1 ? events[0] : { events }),
      });
      if (res.status === 409) {
        for (const event of events) if (event.askId) asks.get(event.askId)?.controller.abort();
      } else if (!res.ok) {
        throw new Error(`Plannotator rejected session progress (HTTP ${res.status}).`);
      }
      await res.body?.cancel();
    });
    // The next poll is the liveness authority; a failed event must not leak an unhandled rejection.
    sending = sending.catch(() => {});
    return sending;
  };
  const emit = (event, immediate = true) => {
    if (signal.aborted) return;
    const last = outbox.at(-1);
    if (event.type === "delta" && last?.type === "delta" && last.askId === event.askId) last.text += event.text;
    else outbox.push({ ...event });
    if (immediate) void flush();
    else flushTimer ??= setTimeout(flush, deltaFlushMs);
  };
  const handle = (command) => {
    if (command.type === "ask") {
      if (asks.has(command.askId)) return;
      const ask = { controller: new AbortController(), settled: false, text: "" };
      asks.set(command.askId, ask);
      emit({ type: "started", askId: command.askId });
      const finish = (event) => { if (!ask.settled) { ask.settled = true; emit(event); } };
      hub.ask(command, {
        delta(text) { if (!ask.settled) { ask.text += text; emit({ type: "delta", askId: command.askId, text }, false); } },
        tool(name) { if (!ask.settled) emit({ type: "tool", askId: command.askId, name }); },
        done(answer) { finish({ type: "done", askId: command.askId, answer }); },
        error(code, message) {
          if (code === "taken_over" && !features.includes("taken_over")) {
            const note = `_${message ?? "Another message entered this session; the rest of the reply belongs to it."}_`;
            const delta = `${ask.text ? "\n\n" : ""}${note}`;
            emit({ type: "delta", askId: command.askId, text: delta });
            finish({ type: "done", askId: command.askId, answer: ask.text + delta });
          } else finish({ type: "error", askId: command.askId, code, ...(message ? { message } : {}) });
        },
      }, ask.controller.signal);
    } else if (command.type === "cancel") {
      const ask = asks.get(command.askId);
      if (!ask || ask.settled) emit({ type: "error", askId: command.askId, code: "aborted" });
      else ask.controller.abort();
    } else if (command.type === "interrupt" && !interrupts.has(command.interruptId)) {
      interrupts.add(command.interruptId);
      try {
        hub.interrupt();
        emit({ type: "interrupted", interruptId: command.interruptId, ok: true });
      } catch (error) {
        emit({ type: "interrupted", interruptId: command.interruptId, ok: false, message: error.message });
      }
    }
  };
  let lastStatus = hub.status();
  const statusTimer = setInterval(() => {
    const status = hub.status();
    if (status !== lastStatus) { lastStatus = status; emit({ type: "status", status }); }
  }, statusIntervalMs);
  statusTimer.unref?.();
  let failures = 0;
  try {
    while (!signal.aborted) {
      let res;
      try {
        lastStatus = hub.status();
        res = await fetchImpl(`${base}/api/ai/bridge/poll`, {
          method: "POST", headers, signal,
          body: JSON.stringify({ status: lastStatus, modes, waitMs: pollWaitMs }),
        });
      } catch (error) {
        if (signal.aborted) break;
        if (++failures >= 6) throw new Error("Plannotator is no longer answering the session bridge.", { cause: error });
        await pause(Math.min(4_000, 500 * 2 ** (failures - 1)), signal);
        continue;
      }
      if (!res.ok) {
        await res.body?.cancel();
        throw new Error(`Plannotator refused the session bridge (HTTP ${res.status}).`);
      }
      failures = 0;
      const reply = await res.json();
      features = Array.isArray(reply.features) ? reply.features : [];
      if (!signal.aborted) for (const command of reply.commands ?? []) handle(command);
      if (reply.closing || reply.superseded) break;
    }
  } finally {
    clearInterval(statusTimer);
    clearTimeout(flushTimer);
    await flush();
    // Review shutdown is not a request to stop the Pi turn already answering an Ask.
  }
}
