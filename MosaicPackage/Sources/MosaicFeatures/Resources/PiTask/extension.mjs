import { createHash, randomBytes, randomUUID } from "node:crypto";
import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdir, open, readFile, realpath, rename, rm, stat, unlink, writeFile } from "node:fs/promises";
import { dirname, isAbsolute, join, relative, resolve, sep } from "node:path";
import { callMosaic } from "./native-client.mjs";
import { createQuestionHub, loopbackOrigin, runPullBridge } from "./session-bridge.mjs";

export const MAX_PLAN_BYTES = 2 * 1024 * 1024;
export const REVIEW_START_TIMEOUT_MS = 15_000;
export const RESULT_MESSAGE_TYPE = "mosaic-task-review";
const INITIAL_GOAL_INSTRUCTION = "Treat the Task title and goal as a discussion starting point. Creating a Task does not by itself authorize repository exploration or changes. If the intent is vague, start conversationally and clarify it before exploring the repository. Follow explicit, concrete requests to explore or act in the normal conversation; do not add fixed stages or a permission wizard. When Markdown review would help, including an implementation plan, explanation, exercise, or learning notes, use the Plannotator review tool; it remains available after each review.";
const LAUNCH_ENV = "MOSAIC_TASK_LAUNCH_FILE";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PLAN_INSTRUCTION = "Mosaic Task: discuss first. Do not change implementation code until a Mosaic Task review message explicitly approves an exact Markdown snapshot. When Markdown is ready, write it to a file inside this working directory and call mosaic_submit_plan with that file. That tool opens the text in Plannotator as a nonblocking review: end your turn and wait. It remains available after every review. The reviewed Markdown may be an implementation plan, an explanation, exercises, or learning notes. Reviewer questions and corrections continue this same conversation; revise and resubmit when needed. An approval applies only to its reviewed text and SHA-256, never to later file edits, and by itself does not authorize implementation unless that text is the agreed implementation plan. When a round of code changes is in the working tree, you may call mosaic_submit_explanation with flowchart JSON (title, summary, views of steps). Each step has text, tone changed or unchanged or inferred, and source refs of path, startLine and endLine. Mosaic freezes git diff HEAD, checks those lines against the files, and opens a page beside this Task. Do not send HTML. The call returns when the page is open.";
const inside = (directory, path) => {
  const suffix = relative(directory, path);
  return suffix !== ".." && !suffix.startsWith(`..${sep}`) && !isAbsolute(suffix);
};
export const sha256 = (text) => createHash("sha256").update(text, "utf8").digest("hex");

async function readHeader(path) {
  const file = await open(path, "r");
  try {
    const buffer = Buffer.alloc(64 * 1024);
    const { bytesRead } = await file.read(buffer, 0, buffer.length, 0);
    const end = buffer.subarray(0, bytesRead).indexOf(10);
    if (end < 0) throw new Error("Pi session header is missing or exceeds 64 KiB.");
    const header = JSON.parse(buffer.subarray(0, end).toString("utf8"));
    if (header?.type !== "session") throw new Error("Pi session file has no session header.");
    return header;
  } finally {
    await file.close();
  }
}

export async function acquireSessionLock(directory, sessionID, { pid = process.pid, isPidAlive = pidAlive } = {}) {
  const lock = join(directory, `.mosaic-pi-${sessionID}.lock`);
  const ownerPath = join(lock, "owner.json");
  const owner = { sessionID, pid, nonce: randomUUID() };
  try {
    await mkdir(lock, { mode: 0o700 });
  } catch (error) {
    if (error.code !== "EEXIST") throw error;
    const previous = JSON.parse(await readFile(ownerPath, "utf8"));
    if (previous.sessionID !== sessionID || !Number.isSafeInteger(previous.pid) || !previous.nonce) {
      throw new Error("The Pi session lock is not owned by this Mosaic session.");
    }
    if (isPidAlive(previous.pid)) throw new Error("This Pi conversation already has a live Mosaic executor.");
    const cleanup = join(lock, "cleanup");
    await mkdir(cleanup);
    try {
      const current = JSON.parse(await readFile(ownerPath, "utf8"));
      if (current.nonce !== previous.nonce || isPidAlive(current.pid)) throw new Error("The Pi session lock changed.");
      const stale = `${lock}.stale-${owner.nonce}`;
      await rename(lock, stale);
      await rm(stale, { recursive: true });
    } catch (error) {
      await rm(cleanup, { recursive: true, force: true });
      throw error;
    }
    await mkdir(lock, { mode: 0o700 });
  }
  await writeFile(ownerPath, JSON.stringify(owner), { flag: "wx", mode: 0o600 });
  return async () => {
    try {
      const current = JSON.parse(await readFile(ownerPath, "utf8"));
      if (current.nonce === owner.nonce) await rm(lock, { recursive: true });
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
    }
  };
}
function pidAlive(pid) {
  try { process.kill(pid, 0); return true; }
  catch (error) { return error.code !== "ESRCH"; }
}

export function parseDecision(output, reviewedText) {
  const record = JSON.parse(output.trim());
  const decision = record?.hookSpecificOutput?.decision;
  if (record?.hookSpecificOutput?.hookEventName !== "PermissionRequest") throw new Error("Unexpected Plannotator result.");
  if (decision?.behavior === "allow") {
    if (decision.updatedInput?.plan !== reviewedText) throw new Error("Plannotator approved a different plan snapshot.");
    return { approved: true, feedback: "" };
  }
  if (decision?.behavior === "deny" && typeof decision.message === "string") {
    return { approved: false, feedback: decision.message };
  }
  throw new Error("Plannotator returned no explicit approval or correction.");
}

function nativeEnvironment(inherited, returned) {
  const env = { ...inherited };
  for (const name of Object.keys(env)) {
    if (name === LAUNCH_ENV || name.startsWith("PLANNOTATOR_SESSION_BRIDGE_") ||
        name.startsWith("PLANNOTATOR_HOST_") || name === "PLANNOTATOR_READY_FILE") delete env[name];
  }
  return { ...env, ...returned };
}
function waitForExit(child) {
  return new Promise((resolveExit, reject) => {
    child.once("error", reject);
    child.once("close", (code, signal) => resolveExit({ code, signal }));
  });
}

export function registerPiTask(pi, deps = {}) {
  const environment = deps.env ?? process.env;
  const spawnProcess = deps.spawn ?? spawn;
  const nativeCall = deps.callMosaic ?? callMosaic;
  let binding;
  let captured;
  let alive = false;
  let runtimeConfirmed = false;
  let durable = false;
  let durability;
  let releaseLock;
  let pendingReview;
  const deliveries = new Map();
  let permanentlyStopped = false;
  const notify = (message, type = "error") => {
    try { captured?.ctx.ui.notify(message, type); } catch { /* A replaced Pi context cannot be notified. */ }
  };
  const isAlive = () => {
    if (!alive || !runtimeConfirmed || !captured) return false;
    try {
      return captured.ctx.sessionManager.getSessionId() === captured.sessionID &&
        captured.ctx.sessionManager.getSessionFile() === captured.sessionFile &&
        captured.ctx.cwd === captured.cwd;
    } catch { return false; }
  };
  const requireAlive = () => {
    if (!isAlive()) throw new Error("The bound Mosaic Pi session is no longer active. Reconnect it explicitly in Mosaic.");
  };
  const hub = createQuestionHub(pi, { isAlive, context: () => captured.ctx });
  const send = (content, details, triggerTurn) => {
    requireAlive();
    pi.sendMessage({ customType: RESULT_MESSAGE_TYPE, content, details, display: true },
      triggerTurn ? { triggerTurn: true, deliverAs: "followUp" } : { triggerTurn: false });
  };
  const confirmDelivery = async (delivery) => {
    if (delivery.confirming || delivery.confirmed || !isAlive()) return;
    const entry = captured.ctx.sessionManager.getEntries().find((candidate) =>
      candidate.type === "custom_message" && candidate.customType === RESULT_MESSAGE_TYPE &&
      candidate.content === delivery.content && candidate.display === true && typeof candidate.id === "string" &&
      Object.entries(delivery.details).every(([key, value]) => candidate.details?.[key] === value));
    if (!entry) return;
    delivery.confirming = true;
    try {
      const ack = await nativeCall(binding.socketPath, "mosaic_task_review_delivered", {
        task_id: binding.taskID, review_id: delivery.details.reviewID,
        session_capability: binding.capability, review_capability: delivery.capability,
        session_id: captured.sessionID, session_file: captured.sessionFile,
        working_directory: captured.cwd, receipt_entry_id: entry.id,
      });
      requireAlive();
      if (ack?.confirmed !== true) throw new Error("Mosaic did not confirm delivery of this exact review.");
      delivery.confirmed = true;
      deliveries.delete(delivery.details.reviewID);
    } catch (error) {
      notify(`Review delivery unconfirmed: ${error.message} The review has been left open. The decision has not been resent.`);
    } finally {
      delivery.confirming = false;
    }
  };
  const diagnostic = (message) => {
    notify(message);
    if (isAlive()) {
      try { send(`Mosaic Task review unavailable: ${message} No review was approved. Wait for the user to reconnect or resubmit; do not retry automatically.`,
        { taskID: binding.taskID, sessionID: captured.sessionID, approved: false, error: true }, false); } catch { /* Keep the visible notification. */ }
    }
  };
  const stop = async () => {
    alive = false;
    permanentlyStopped = true;
    deliveries.clear();
    hub.close();
    const review = pendingReview;
    pendingReview = undefined;
    if (review) {
      review.closed = true;
      review.controller.abort();
      if (review.child && review.child.exitCode === null) review.child.kill("SIGTERM");
      if (review.browserChild && review.browserChild.exitCode === null) review.browserChild.kill("SIGTERM");
    }
    await releaseLock?.();
    releaseLock = undefined;
  };
  const confirm = (confirmedDurable) => nativeCall(binding.socketPath, "mosaic_task_session_ready", {
    task_id: binding.taskID, capability: binding.capability,
    session_id: captured.sessionID, session_file: captured.sessionFile,
    working_directory: captured.cwd, durable: confirmedDurable,
  });
  const ensureDurable = async () => {
    requireAlive();
    if (durable) return;
    durability ??= (async () => {
      const path = await realpath(captured.sessionFile);
      if (!inside(binding.sessionDirectory, path)) throw new Error("Pi persisted outside its dedicated Task session directory.");
      const header = await readHeader(path);
      if (header.id !== captured.sessionID || await realpath(header.cwd) !== binding.workingDirectory) {
        throw new Error("Pi persisted a different session identity.");
      }
      const ack = await confirm(true);
      requireAlive();
      if (ack?.confirmed !== true) throw new Error("Mosaic did not confirm the durable Pi session.");
      durable = true;
    })();
    try { await durability; } finally { if (!durable) durability = undefined; }
  };

  pi.on("session_start", async (event, ctx) => {
    const launchFile = environment[LAUNCH_ENV];
    delete environment[LAUNCH_ENV];
    if (!launchFile || permanentlyStopped) return;
    try {
      const raw = await readFile(launchFile, "utf8");
      await unlink(launchFile);
      if (event.reason !== "startup") throw new Error("Mosaic Pi reload and implicit replacement are not supported; reconnect in Mosaic.");
      binding = JSON.parse(raw);
      for (const key of ["taskID", "sessionID", "capability", "socketPath", "browser", "workingDirectory", "sessionDirectory"]) {
        if (typeof binding[key] !== "string" || !binding[key]) throw new Error(`Missing Mosaic Task launch field: ${key}.`);
      }
      if (!UUID.test(binding.sessionID)) throw new Error("Mosaic Task requires an exact Pi session UUID.");
      for (const key of ["socketPath", "browser", "workingDirectory", "sessionDirectory"]) {
        if (!isAbsolute(binding[key])) throw new Error(`Mosaic Task ${key} must be absolute.`);
      }
      if (binding.plannotator !== undefined && (typeof binding.plannotator !== "string" || !isAbsolute(binding.plannotator))) {
        throw new Error("The Plannotator executable must be an absolute path.");
      }
      binding.workingDirectory = await realpath(binding.workingDirectory);
      binding.sessionDirectory = await realpath(binding.sessionDirectory);
      const sessionFile = ctx.sessionManager.getSessionFile();
      if (ctx.sessionManager.getSessionId() !== binding.sessionID ||
          await realpath(ctx.cwd) !== binding.workingDirectory || !isAbsolute(sessionFile ?? "") ||
          await realpath(dirname(sessionFile)) !== binding.sessionDirectory) {
        throw new Error("Pi did not start the exact Mosaic Task session and working directory.");
      }
      if (binding.sessionFile) {
        if (await realpath(binding.sessionFile) !== await realpath(sessionFile)) throw new Error("Pi recovered another conversation file.");
        const header = await readHeader(sessionFile);
        if (header.id !== binding.sessionID || await realpath(header.cwd) !== binding.workingDirectory) {
          throw new Error("The recovery session header does not match Mosaic's binding.");
        }
        if (binding.goal) throw new Error("Recovery cannot inject a new initial Task goal.");
      } else if (existsSync(sessionFile) || ctx.sessionManager.getEntries().some((entry) =>
        entry.type === "message" && ["user", "assistant"].includes(entry.message?.role))) {
        throw new Error("A new Mosaic Task must not silently load an existing conversation.");
      }
      captured = { ctx, sessionID: binding.sessionID, sessionFile, cwd: ctx.cwd };
      releaseLock = await acquireSessionLock(binding.sessionDirectory, binding.sessionID);
      alive = true;
      const ack = await confirm(false);
      if (ack?.confirmed !== true || !alive) throw new Error("Mosaic refused the Pi Task runtime identity.");
      runtimeConfirmed = true;
      requireAlive();
      if (binding.sessionFile) await ensureDurable();
      if (binding.goal) pi.sendUserMessage(`${INITIAL_GOAL_INSTRUCTION}\n\nTask: ${binding.title}\nGoal: ${binding.goal}`);
    } catch (error) {
      try { ctx.ui.notify(`Mosaic Task connection failed: ${error.message}`, "error"); } catch { /* No live UI. */ }
      await stop();
    }
  });
  pi.on("before_agent_start", (event, ctx) => {
    if (!isAlive()) { ctx.abort(); return; }
    return { systemPrompt: `${event.systemPrompt}\n\n${PLAN_INSTRUCTION}` };
  });
  pi.on("message_end", (event) => {
    if (event.message?.role === "user" && isAlive() && !durable) {
      setImmediate(() => { if (isAlive()) void ensureDurable().catch(diagnostic); });
    }
    if (event.message?.role === "custom" && event.message.customType === RESULT_MESSAGE_TYPE) {
      const delivery = deliveries.get(event.message.details?.reviewID);
      // Pi emits message_end before persisting. Inspect its session entry after this event has settled.
      if (delivery) setImmediate(() => { void confirmDelivery(delivery).catch((error) => notify(error.message)); });
    }
  });
  pi.on("before_provider_request", async (_event, ctx) => {
    if (!runtimeConfirmed) { ctx.abort(); return; }
    try { await ensureDurable(); }
    catch (error) { ctx.abort(); diagnostic(error.message); }
  });
  const cancelReplacement = () => {
    notify("This conversation belongs to a Mosaic Task. Reconnect or start another Task in Mosaic instead of switching, forking, or changing Pi history.", "warning");
    return { cancel: true };
  };
  pi.on("session_before_switch", cancelReplacement);
  pi.on("session_before_fork", cancelReplacement);
  pi.on("session_before_tree", cancelReplacement);
  pi.on("session_shutdown", stop);

  pi.registerTool({
    name: "mosaic_submit_plan", label: "Review Markdown",
    description: "Open a Markdown file in Plannotator for Mosaic Task review. Returns when shown, not when decided. This review tool remains available after every review; the file may be an implementation plan, explanation, exercise, or learning notes. End this turn and wait; do not change implementation code until an explicit version-approved Mosaic review message arrives.",
    promptSnippet: "Open Markdown in Plannotator for Task review; reusable after each review",
    parameters: { type: "object", properties: { filePath: { type: "string" } }, required: ["filePath"], additionalProperties: false },
    async execute(_id, params, signal) {
      requireAlive();
      if (pendingReview) throw new Error("This Task already has a pending review. Finish or close it before submitting another.");
      const review = { controller: new AbortController(), closed: false };
      pendingReview = review;
      let submissionCancelled = false;
      let rejectCancelled;
      const cancelled = new Promise((_resolve, reject) => { rejectCancelled = reject; });
      const cancelSubmission = () => {
        submissionCancelled = true;
        review.closed = true;
        review.controller.abort();
        if (review.child?.exitCode === null) review.child.kill("SIGTERM");
        if (review.browserChild?.exitCode === null) review.browserChild.kill("SIGTERM");
        if (pendingReview === review) pendingReview = undefined;
        rejectCancelled(new Error("Review submission was cancelled."));
      };
      signal?.addEventListener("abort", cancelSubmission, { once: true });
      const submitting = async (operation) => {
        const result = await Promise.race([operation, cancelled]);
        if (submissionCancelled) throw new Error("Review submission was cancelled.");
        return result;
      };
      try {
        if (signal?.aborted) cancelSubmission();
        await submitting(ensureDurable());
        const path = await submitting(realpath(resolve(binding.workingDirectory, params.filePath)));
        if (!inside(binding.workingDirectory, path) || !path.toLowerCase().endsWith(".md")) {
          throw new Error("The reviewed file must be a Markdown file inside the Task working directory.");
        }
        const info = await submitting(stat(path));
        if (!info.isFile() || info.size > MAX_PLAN_BYTES) throw new Error("The Markdown file must be a regular file no larger than 2 MiB.");
        const reviewedText = await submitting(readFile(path, "utf8"));
        if (!reviewedText.trim() || Buffer.byteLength(reviewedText) > MAX_PLAN_BYTES) throw new Error("The Markdown file is empty or too large.");
        const hash = sha256(reviewedText);
        const prepared = await submitting(nativeCall(binding.socketPath, "mosaic_prepare_task_review", {
          task_id: binding.taskID, session_capability: binding.capability,
        }));
        requireAlive();
        if (!prepared?.review_id || !prepared.environment || typeof prepared.environment !== "object") {
          throw new Error("Mosaic returned no review capability.");
        }
        const browser = prepared.environment.PLANNOTATOR_BROWSER;
        if (browser !== binding.browser) throw new Error("Mosaic returned a different browser helper.");
        const reviewCapability = prepared.environment.MOSAIC_TASK_REVIEW_CAPABILITY;
        if (typeof reviewCapability !== "string" || !reviewCapability) throw new Error("Mosaic returned no exact review grant.");
        const token = randomBytes(32).toString("hex");
        const helperEnvironment = nativeEnvironment(environment, prepared.environment);
        const childEnvironment = {
          ...helperEnvironment, PLANNOTATOR_BROWSER: "none", PLANNOTATOR_ORIGIN: "pi", PLANNOTATOR_REMOTE: "0",
          PLANNOTATOR_SHARE: "disabled", PLANNOTATOR_AI: "enabled", PLANNOTATOR_AUTO_UPDATE: "0", PLANNOTATOR_UPDATE_CHECK: "0",
          PLANNOTATOR_SESSION_BRIDGE_TOKEN: token, PLANNOTATOR_SESSION_BRIDGE_HOST: "pi", PLANNOTATOR_SESSION_BRIDGE_MODES: "turn",
        };
        delete childEnvironment.PLANNOTATOR_SKIP_BROWSER_OPEN;
        const child = spawnProcess(binding.plannotator ?? "plannotator", [], { cwd: binding.workingDirectory, env: childEnvironment, stdio: ["pipe", "pipe", "pipe"] });
        review.child = child;
        const exited = waitForExit(child);
        let stdout = "";
        let stderr = "";
        let resolveReady;
        let rejectReady;
        const ready = new Promise((yes, no) => { resolveReady = yes; rejectReady = no; });
        const startTimer = setTimeout(() => rejectReady(new Error("Plannotator did not announce a review URL.")), REVIEW_START_TIMEOUT_MS);
        child.stdout.setEncoding("utf8");
        child.stderr.setEncoding("utf8");
        child.stdout.on("data", (chunk) => { stdout += chunk; });
        child.stderr.on("data", (chunk) => {
          stderr += chunk;
          const match = /(?:^|\n)  Plannotator session ready: ([^\r\n]+)(?:\r?\n)/.exec(stderr);
          if (match) {
            try { resolveReady(loopbackOrigin(match[1])); } catch (error) { rejectReady(error); }
          }
        });
        child.stdin.on("error", rejectReady);
        child.stdin.end(JSON.stringify({ tool_input: { plan: reviewedText }, permission_mode: "default" }));
        exited.then(() => rejectReady(new Error("Plannotator exited before the review opened.")), rejectReady);
        let url;
        try { url = await submitting(ready); } finally { clearTimeout(startTimer); }
        requireAlive();
        const pull = runPullBridge({ baseUrl: url, token, hub, signal: review.controller.signal, fetchImpl: deps.fetch ?? fetch });
        pull.catch((error) => { if (!review.closed && isAlive()) diagnostic(error.message); });
        const browserChild = spawnProcess(browser, [url], { cwd: binding.workingDirectory, env: helperEnvironment, stdio: "ignore" });
        review.browserChild = browserChild;
        const browserResult = await submitting(waitForExit(browserChild));
        if (browserResult.code !== 0 || browserResult.signal) throw new Error("Mosaic did not accept the review page.");
        requireAlive();
        void (async () => {
          try {
            const result = await exited;
            if (review.closed || !isAlive()) return;
            if (result.code !== 0 || result.signal) throw new Error("Plannotator stopped without a review decision.");
            const outcome = parseDecision(stdout, reviewedText);
            let stale = false;
            if (outcome.approved) {
              try { stale = sha256(await readFile(path, "utf8")) !== hash; } catch { stale = true; }
            }
            const approved = outcome.approved && !stale;
            const feedback = stale
              ? "The reviewed file changed after this review opened. This approval is stale and does not authorize implementation. Review the current file and resubmit it."
              : outcome.feedback;
            const details = { taskID: binding.taskID, sessionID: captured.sessionID, reviewID: prepared.review_id,
              path, sha256: hash, reviewedText, approved, feedback, ...(stale ? { stale: true } : {}) };
            const content = approved
              ? `Mosaic Task review approved. This approval applies only to the reviewed text below. If this text is the agreed implementation plan, implement only this exact snapshot; otherwise, this approval does not by itself authorize implementation or other changes.\nFile: ${path}\nSHA-256: ${hash}\n\n${reviewedText}`
              : `Mosaic Task review ${stale ? "approval invalid" : "changes requested"}. Do not change implementation code; revise the Markdown and resubmit.\nFile: ${path}\nSHA-256: ${hash}\n\n${feedback}`;
            const delivery = { content, details, capability: reviewCapability, confirming: false, confirmed: false };
            deliveries.set(prepared.review_id, delivery);
            pendingReview = undefined;
            try { send(content, details, true); }
            catch (error) { deliveries.delete(prepared.review_id); throw error; }
          } catch (error) {
            if (!review.closed && isAlive()) diagnostic(error.message);
          } finally {
            review.closed = true;
            review.controller.abort();
            if (pendingReview === review) pendingReview = undefined;
          }
        })();
        return { content: [{ type: "text", text: "Markdown review is open in Plannotator. End your turn and wait for its decision. Do not change implementation code unless this exact reviewed text is the agreed implementation plan." }],
          details: { reviewID: prepared.review_id, path, sha256: hash }, terminate: true };
      } catch (error) {
        review.closed = true;
        review.controller.abort();
        if (!submissionCancelled) {
          review.child?.kill("SIGTERM");
          review.browserChild?.kill("SIGTERM");
        }
        if (pendingReview === review) pendingReview = undefined;
        diagnostic(error.message);
        throw error;
      } finally {
        signal?.removeEventListener("abort", cancelSubmission);
      }
    },
  });
  pi.registerTool({
    name: "mosaic_submit_explanation", label: "Explain changes",
    description: "Freeze git diff HEAD and open an inferred flowchart beside this Task. Returns when the page is open. Do not send HTML.",
    promptSnippet: "Open an inferred flowchart beside this Task",
    parameters: {
      type: "object",
      properties: { chart: { type: "object", description: "Flowchart JSON: title, summary, and views of steps with text, tone, and source refs." } },
      required: ["chart"],
      additionalProperties: false,
    },
    async execute(_id, params) {
      requireAlive();
      if (!binding) throw new Error("This Task is not bound to Mosaic.");
      await ensureDurable();
      requireAlive();
      const chart = params?.chart;
      if (!chart || typeof chart !== "object" || Array.isArray(chart)) throw new Error("chart must be a flowchart object.");
      const encoded = JSON.stringify(chart);
      if (Buffer.byteLength(encoded) > 256 * 1024) throw new Error("The flowchart is larger than 256 KB.");
      const reply = await nativeCall(binding.socketPath, "mosaic_open_explanation", {
        task_id: binding.taskID, session_capability: binding.capability, chart: encoded,
      });
      requireAlive();
      if (typeof reply?.url !== "string" || !reply.url) throw new Error("Mosaic did not open an explanation page.");
      return {
        content: [{ type: "text", text: `Opened an explanation page beside this task: ${reply.url}. It is an inference from the diff frozen at this call, not a runtime trace.` }],
        details: { url: reply.url, tileID: reply.tile_id },
      };
    },
  });
  return { stop, isAlive, ensureDurable };
}

export default function mosaicPiTask(pi) { registerPiTask(pi); }
