# Handoff · Attention layer (P0)

> **Session 2026-08-19.** P0 of the attention layer is on `attention`:
> process-tile status, chrome pill, jump to the oldest waiter.
> MRU, glance overview, the jump palette, and the lobby are **not** started.

**Branch:** `attention`

**Read in order when resuming:** `Agents.md` → this file →
[`Mosaic · Attention Layer & Lobby.md`](./Mosaic%20%C2%B7%20Attention%20Layer%20%26%20Lobby.md)
(product design, still Draft) →
[`Design/Redesign/注意力层 设计（离线版）.html`](../Design/Redesign/注意力层%20设计（离线版）.html)
(1:1 pixels and timing for A–D). E (lobby) is a separate track.

Status is **runtime only**. Do not persist it, do not put it on undo, do not
restore "waiting" across launch. Do not invent a second palette: amber and
the succeeded green already live on `MosaicPalette`.

How to try: Debug build (`./Scripts/run`). Start a terminal or agent tile.

| Action | Expected |
| --- | --- |
| Idle login shell | Quiet grey 8px dot, no tag, no pill |
| `printf '\a'` | Amber waiting dot + tag; chrome pill `N waiting` left of soundtrack |
| Click the pill or **⌥\`** | Camera fits the oldest waiting tile and clears it |
| Type in that tile | Waiting → quiet |
| Child holds the TTY (e.g. grok printing for 30s) | Running: accent blue, breathe, **no tag**, not in the pill |
| Grok finishes a turn but stays in the foreground | Still running. Its own prompt is not the shell |
| `exit 0` / `exit 65` in the **session** process | Succeeded green / failed red. Leaves on focus or 5 min |
| Child command exits, shell comes back | Quiet, not succeeded |

---

## Do not re-do

| Item | Status |
| --- | --- |
| Product slice | **P0 shipped.** A: status + pill + in-room jump. Not C/B/D/E. |
| Persistence | **Settled.** `TileAttentionStore` is a sibling of `TerminalSessionStore`. Restart is quiet. |
| Who has a status | `CanvasNodeKind.carriesProcess` — terminal and agent only. |
| Waiting | Explicit only: BEL, `mosaic_set_tile_status`, (later) opt-in heuristic. Heuristic stays **off**. |
| Running | `tcgetpgrp` vs shell `getpgid`, polled ~0.6s. Design also mentions "recent output"; that extra signal is **not** implemented. |
| Succeeded / failed | Session process exit, not a child returning to zsh. SwiftTerm's forkpty path hands a raw `waitpid` status (`65` arrives as `65 << 8`); `TileAttentionStore.normalizedExitCode` decodes it. |
| Pill | Count is waiting tiles **on the loaded room**. 0 hides the whole control. Failed / succeeded / running do not count. v2 can aggregate background rooms. |
| Focus vs input | `focusTile` (any source) clears waiting / succeeded / failed. Keystrokes / `send` clear **waiting only**. Running is unchanged. |
| BEL seam | `MosaicTerminalView` overrides `MacTerminalView.bell`. Do not replace `terminalDelegate`; SwiftTerm 1.16's default is `NSSound.beep()` and `processDelegate` never sees BEL. |
| Chrome zoom | Dot stays 8 **world** points. Inverse-zoom would swim the title bar (`TileChromeZoomTests`). Thumbnail hides buttons, ⌘ badge, and the tag — never the dot. |
| Type | Tag / pill use caption **11**, not the mock's 10. |
| Copy | English, matching the rest of chrome (`2 waiting`, `waiting · 4 min`, `done · 2 min ago`, `exit 65`). MCP `note` replaces the default tag. |
| Tokens | `attentionAmber*` / `attentionGreen*` on `MosaicPalette`. Theme role `waiting` / `succeeded` (the latter is not `success`). |
| MCP | `mosaic_set_tile_status` (`waiting` / `succeeded` / `failed` / `clear` + optional `note`). `mosaic_read_canvas` adds `status` / `status_note` on process tiles only. Camera / overview / MRU stay off the agent surface. |

---

## Where it lives

| Piece | File |
| --- | --- |
| Status vocab + MCP write enum | `MosaicCore/TileAttention.swift` |
| Runtime store, decay, jump order | `MosaicCanvas/TileAttentionStore.swift` |
| `tcgetpgrp` probe | `MosaicCanvas/ProcessAttention.swift` |
| BEL / keystrokes / exit callback | `MosaicCanvas/MosaicTerminalView.swift` |
| Wire store ↔ PTY, poll, reap without wiping completions | `MosaicCanvas/TerminalSessionStore.swift` |
| Title-row dot + tag | `TileAttentionDot` / `TileAttentionTag` / `TerminalNodeView` |
| Chrome pill | `AttentionPillView` + `CanvasWorkspaceNSView` |
| Jump, ⌥\`, clear-on-focus | `MosaicRootViewController` |
| Agent write / read | `MosaicAgentServer` (`mosaic_set_tile_status`) |

Tests: `TileAttentionTests`, palette succeeded token, `AgentToolTests` status tools, `UIDriverTests` pill click, `TileShortcutTests` ⌥\`.

```sh
swift test --package-path MosaicPackage --filter TileAttention
swift test --package-path MosaicPackage --filter setTileStatus
```

---

## Next (do not start unless asked)

Track 1 from the design, in order:

| Phase | What |
| --- | --- |
| **P1** | MRU bounce. Per-room focus stack, whitelist (click / ⌘digit / pill / present — not pan, not marquee). Straw man ⌥Tab: tap swaps top two, hold walks a HUD. |
| **P2** | Overview / glance. Fit the room with no 0.36 floor; `NodeRenderTier.glance` (or an overview flag); Esc restores the snapshot viewport. |
| **P3** | Jump palette — vocabulary only until then. |
| **L0+** | Lobby. Separate track; needs `isLobby` schema. |

Open questions still open: final key bindings (Q1), measured BEL coverage for claude / codex / grok (Q2), when to aggregate waiting across rooms (Q3).

---

## Do not

- Persist attention or put it on the undo stack.
- Count running / succeeded / failed in the pill.
- Treat an agent REPL prompt as quiet or as waiting.
- Turn the silent heuristic on by default.
- Re-prove SwiftTerm BEL by swapping `terminalDelegate`.
- Reintroduce 10pt type or a second colour system.
