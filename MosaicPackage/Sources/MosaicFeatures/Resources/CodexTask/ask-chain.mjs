// Review chains for questions asked on a Plannotator review page.
//
// A chain is one document from its first submission through every revision the
// reviewer asked for, until an approval. A submission that follows feedback is
// a revision in the same chain; a submission after an approval starts a new
// one. A side session answering a question in review N is told, as text, what
// the chain holds: earlier questions and answers, the reviewer's feedback after
// each round, and the diff from the previous version to this one. Other chains
// are never carried: their conclusions already reached the main session.
//
// The records live in a private file beside the plans, so they go when Mosaic
// removes the plan directory. They are not persisted anywhere else.
import { readFile, rename, writeFile } from "node:fs/promises";
import { join } from "node:path";

export const CHAIN_FILE = "ask-chain.json";
/// Characters of questions, answers and feedback injected into one question.
export const CHAIN_TEXT_CAP = 24_000;
/// Characters of diff injected into one question.
export const DIFF_CAP = 8_000;
const MAX_DIFF_CELLS = 4_000_000;

/// A line diff of two texts: `-` and `+` lines with up to two lines of context.
/// Returns "" when the texts are equal.
export function unifiedDiff(before, after) {
  if (before === after) return "";
  const a = before.split("\n");
  const b = after.split("\n");
  let head = 0;
  while (head < a.length && head < b.length && a[head] === b[head]) head++;
  let tail = 0;
  while (tail < a.length - head && tail < b.length - head && a[a.length - 1 - tail] === b[b.length - 1 - tail]) tail++;
  const x = a.slice(head, a.length - tail);
  const y = b.slice(head, b.length - tail);
  const ops = [];
  if (x.length * y.length > MAX_DIFF_CELLS) {
    for (const line of x) ops.push(["-", line]);
    for (const line of y) ops.push(["+", line]);
  } else {
    const table = Array.from({ length: x.length + 1 }, () => new Uint32Array(y.length + 1));
    for (let i = x.length - 1; i >= 0; i--) {
      for (let j = y.length - 1; j >= 0; j--) {
        table[i][j] = x[i] === y[j] ? table[i + 1][j + 1] + 1 : Math.max(table[i + 1][j], table[i][j + 1]);
      }
    }
    let i = 0;
    let j = 0;
    while (i < x.length || j < y.length) {
      if (i < x.length && j < y.length && x[i] === y[j]) { ops.push([" ", x[i]]); i++; j++; }
      else if (i < x.length && (j === y.length || table[i + 1][j] >= table[i][j + 1])) { ops.push(["-", x[i]]); i++; }
      else { ops.push(["+", y[j]]); j++; }
    }
  }
  const before2 = a.slice(Math.max(0, head - 2), head).map((line) => [" ", line]);
  const after2 = a.slice(a.length - tail, a.length - tail + 2).map((line) => [" ", line]);
  return [...before2, ...ops, ...after2].map(([sign, line]) => sign + line).join("\n");
}

function clip(text, cap, fromStart) {
  if (text.length <= cap) return text;
  return fromStart ? `… (earlier text cut)\n${text.slice(text.length - cap)}` : `${text.slice(0, cap)}\n… (the rest was cut)`;
}

const qaBlock = (qa) => qa.map(({ q, a }) => `Q: ${q}\nA: ${a}`).join("\n\n");

export function createChain(planDirectory) {
  const file = join(planDirectory, CHAIN_FILE);
  // rounds: { planFile, hash, qa: [{q, a}], decision: "pending"|"approved"|"changes_requested", feedback }
  let rounds = [];
  let loaded = false;

  async function load() {
    if (loaded) return;
    loaded = true;
    try {
      const saved = JSON.parse(await readFile(file, "utf8"));
      if (Array.isArray(saved.rounds)) rounds = saved.rounds;
    } catch { /* no records yet */ }
  }
  let writing = Promise.resolve();
  // Writes run one after another; each stores the rounds as they are by then.
  function save() {
    writing = writing.catch(() => {}).then(async () => {
      const temporary = `${file}.tmp`;
      await writeFile(temporary, JSON.stringify({ rounds }), { mode: 0o600 });
      await rename(temporary, file);
    });
    writing.catch(() => {});
    return writing;
  }

  return {
    /// Resolves when the records written so far are on disk.
    async settled() { await writing.catch(() => {}); },
    /// Opens the round for a new submission. An approval ended the chain, so
    /// the submission after it starts a new one. Returns the round.
    async begin(planFile, hash) {
      await load();
      if (rounds.at(-1)?.decision === "approved") rounds = [];
      const round = { planFile, hash, qa: [], decision: "pending", feedback: "" };
      rounds.push(round);
      save();
      return round;
    },
    async decide(round, approved, feedback) {
      round.decision = approved ? "approved" : "changes_requested";
      round.feedback = approved ? "" : feedback;
      save();
    },
    async record(round, question, answer) {
      round.qa.push({ q: question, a: answer });
      save();
    },
    /// The text injected before a question asked in `round`. Empty when the
    /// chain has nothing earlier to say.
    async contextFor(round) {
      await load();
      const index = rounds.indexOf(round);
      if (index < 0) return "";
      const earlier = rounds.slice(0, index);
      const rendered = (list) => list.map((entry) => {
        const parts = [];
        if (entry.qa.length) parts.push(`Questions the reviewer asked on version ${rounds.indexOf(entry) + 1}:\n${qaBlock(entry.qa)}`);
        if (entry.feedback) parts.push(`The reviewer's feedback on version ${rounds.indexOf(entry) + 1}:\n${entry.feedback}`);
        return parts.join("\n\n");
      }).filter(Boolean).join("\n\n");
      const own = round.qa.length ? `Earlier questions on this version:\n${qaBlock(round.qa)}` : "";
      let history = [rendered(earlier), own].filter(Boolean).join("\n\n");
      if (history.length > CHAIN_TEXT_CAP) {
        history = [rendered(earlier.slice(-1)), own].filter(Boolean).join("\n\n");
        history = clip(history, CHAIN_TEXT_CAP, true);
      }
      let diff = "";
      const previous = earlier.at(-1);
      if (previous) {
        try {
          const [old, current] = await Promise.all([readFile(previous.planFile, "utf8"), readFile(round.planFile, "utf8")]);
          diff = clip(unifiedDiff(old, current), DIFF_CAP, false);
        } catch { /* the plan files are gone; skip the diff */ }
      }
      if (!history && !diff) return "";
      const sections = [earlier.length
        ? "[Mosaic] This review is a revision in a chain: the same document was sent back with feedback and resubmitted. Only this chain's history follows; use it as background for the question below."
        : "[Mosaic] Earlier questions from this same review follow; use them as background for the question below."];
      if (history) sections.push(history);
      if (diff) sections.push(`Changes from the previous version to the one now under review:\n${diff}`);
      return sections.join("\n\n");
    },
  };
}
