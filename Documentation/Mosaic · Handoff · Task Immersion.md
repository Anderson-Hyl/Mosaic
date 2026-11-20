# Handoff · Task immersion

## Scope

User-approved Task-only immersion. Ordinary Tile maximize and Hub behavior remain separate.

- Enter Task is shown only on a session tile bound to a MosaicTask, also in its settings menu.
- Same window/canvas projection, not a new Task/Room/Hub/terminal.
- Stable Task header, Back to Canvas, Session, explicit Review selection, Jump and compact global waiting.
- Review arrival never switches the current surface or focuses its page.
- Returning to Session/Canvas keeps the exact Terminal/WKWebView runtime instances. No session restart, page reload or world geometry change.
- Exit restores the captured live viewport, surviving selection and focus. Closed reviews are excluded from undo restoration.
- Overview/MRU/Jump preview cancel returns to the current Task surface. Committed external navigation leaves Task without an intermediate origin-camera restore.
- Jump, MRU, modal and lock state suspend editor focus handoff; cancellation resumes the current surface, not a closed Review.

## Usage fixes

### Start directly from the canvas

The empty-canvas secondary-click menu offers **Start Task…**. The same action is in ⌘N → Run. It opens the existing Task form without creating a prerequisite Agent/Terminal tile. Cancel leaves no tile or Task. For a new Pi conversation, Start creates one owner and Task in the same transaction, then enters Task immersion only while the same request and room are still current. The new owner is placed near the clicked point without moving other tiles, with no inferred Workspace membership; Project folder defaults to the Room directory, then Home, and stays editable with Browse.

A direct Task uses its real session owner as `sourceTileID` and `sessionTileID`; there is no placeholder or schema change. Existing tile-origin Start Task still keeps its source tile and viewport unchanged and does not automatically enter immersion. Both paths retain the exact session-binding and explicit recovery rules. A late success after cancellation/navigation is removed atomically: a fresh owner and its Task are deleted, and an existing owner's pre-Task conversation is restored. A late failure restores only its own owner in the original room; a canceled failure shows no error. The request carries an ID, so a completion that no longer matches the open form cannot enter, launch, or clear a newer form.

### Goal is a discussion starting point

Fresh Pi launches prepend initial guidance: creation is not permission to explore or edit. Clarify vague intent first; obey concrete exploration/action requests in normal conversation. Natural plan/review stops remain, with no stages or Start Exploration button. Existing/reconnected sessions are not re-prompted. This is agent guidance, not a new filesystem sandbox.

### Ended review tiles are recalled on exact durable receipt

Pi emits its result into the same conversation. Native acknowledgement requires runtime and review grants, exact task/review/session IDs, exact session file/directory, an actual persisted custom-message entry and matching reviewed-text SHA-256. Only that review tile is removed. The user returns to Session only if still viewing that review. Newer reviews, external navigation and the owner process survive.

The native private tool is `mosaic_task_review_delivered`; it cannot decide approval. Browser window.close, elapsed time, process exit, API return or a missing connection do not mean success. Unconfirmed delivery leaves the review and a visible Pi warning; the decision is not blindly resent.

A compact last receipt is runtime-only in the Task header. Full durable approval text/hash/feedback lives in the existing Pi transcript; no second history database.

### Onboarding/display preferences survive new review ports

Installed Plannotator Pi 0.28.55 stores these settings in cookies, not localStorage. Each review keeps its own nonpersistent WKWebsiteDataStore. A main-frame document-start bridge restores only vetted onboarding/display cookie keys. Native writes require the same WKWebView and exact bound localhost origin. Private cookies, localStorage, sessionStorage, drafts, comments, conversations, paths, provider/permission state and auto-close settings are not shared.

Defaults key: `mosaic.taskReview.preferences.v1`. See `TaskReviewPreferences.swift` for the exact allowlist and value validation. No gates are pre-marked complete: only actual choices/dismissals are remembered. Imported preferences retain Plannotator's one-year cookie lifetime.

## Implementation

- `MosaicCore/TaskImmersion.swift`: runtime Task presentation and return origin.
- `CanvasFeature` / `AppFeature`: Task entry/surface/exit, exact completion, navigation and focus-suspension projection.
- `InfiniteCanvasNSView` / `TaskImmersionHeaderView`: Task-only 1:1 content projection over unchanged world geometry.
- `CanvasNodeHostView`: explicit borrowed terminal/page detach on host removal; session stores retain identity and content.
- `CanvasWorkspaceNSView` / root: temporary chrome suppression, restore user sidebar/Inspector state, keep global waiting.
- `PiTaskRuntime` / `TaskReviewRouter` / `TaskReviewLifecycle`: exact disk receipt verification and idempotent per-launch close.
- `TaskStore`: exact owner/review data operations for background rooms, no directory/latest discovery or navigation.
- `CanvasSaveSequence` / `RoomStore`: completed-review identity filtering at write time prevents queued snapshots from reviving a closed review without discarding unrelated edits.

## Constants and deliberate limits

- Task header 88pt; second-row waiting reserve 180pt. In Task the existing waiting pill omits the optional avatar/name to stay compact, retaining count, tooltip and jump semantics.
- Entrance 560ms / exit 420ms boundary outline. System Reduce Motion skips motion. No background particles, audio, new palette or fonts. Native motion is more restrained than the offline prototype; it does not animate continuous canvas depth.
- Review menu shows independent launch identities, not invented revision order. No draft migration across reviews.
- Existing review layout remains 880×620 with 28pt gap. No tile geometry or Workspace membership changes for immersion.
- No dependency upgrade, global Pi config change, new app target, Tile kind or general immersion framework.
- Model behavior is not enforced by a sandbox. Initial clarification guidance is tested for fresh-only injection; a model-driven behavior retest was not run for this change.
- Runtime Task state/receipt/preferences do not recreate pending review URLs after app restart. Existing exact session recovery remains explicit.

## Validation

- Native related regression: **175 tests passed**, exit 0 (`/tmp/mosaic-task-immersion-native-regression.log`). Includes Task reducer/navigation/lifecycle, exact session runtime, persistence/queued saves, native terminal/web identity, focus, ordinary maximize/titlebar, MRU/Overview/Jump and preferences.
- Native renderer proof: **10 tests passed**, exit 0 with `MOSAIC_DUMP_TASK_IMMERSION=/tmp/mosaic-task-immersion-native-proof` (`/tmp/mosaic-task-immersion-render-validation.log`). Dark/light, 900/560pt screenshots inspected. Session proof is explicitly disconnected and never starts a shell; Review proof uses labeled fixture content, not a model.
- Preference tests: **6 passed**, including actual WKWebView on separate loopback ports. First inline script sees only saved preferences; private cookie/localStorage/sessionStorage do not cross reviews; a real foreign iframe handler attempt is rejected.
- Pi bridge: **27 Node tests passed** (`/tmp/mosaic-task-immersion-final-node.log`). Installed Pi 1.5.1 SDK temp custom-message smoke persisted the exact receipt with zero agent starts/provider calls; this is not a new model-driven end-to-end review run.
- `git diff --check` exit 0 before final documentation update. No user app/session stop/restart, PTY injection, global dependency upgrade or install.
- Debug app build: **BUILD SUCCEEDED**, exit 0 (`/tmp/mosaic-task-immersion-debug-build.log`). Product: `.build/TaskImmersionValidation/Build/Products/Debug/Mosaic.app`. The first concurrent attempt refused a temporary package-only lock without app-only Sparkle; restored exact original lock and reran with cached sources, no dependency versions changed. Final app/resources/helper code signing preserved; `codesign --verify --deep --strict --verbose=2` exit 0. The current Mosaic app was not launched, replaced or restarted; switch builds only after the user has safely finished their active sessions.

### Direct canvas entry follow-up (2026-11-14)

- Empty-canvas Start Task and shared ⌘N Run entry implemented; no prerequisite tile, no schema change. Existing tile-origin flow remains passive.
- Final related native regression: **244 tests passed**, exit 0 (`/tmp/mosaic-canvas-task-final-regression.log`). Includes source-less cancel/success/entry+exit restoration, exact stale request/room rejection, failed cancelled owner cleanup, transaction rollback and existing menu/sheet navigation tests.
- Independent source review: sole failed-new-owner cleanup finding fixed and rechecked; no actionable findings remain (`/tmp/mosaic-canvas-task-review.md`).
- New Debug build **BUILD SUCCEEDED**, exit 0 (`/tmp/mosaic-canvas-task-debug-build.log`); product `.build/CanvasTaskEntryValidation/Build/Products/Debug/Mosaic.app`. Deep strict code-sign verification and `git diff --check` exit 0. Package lock restored byte-for-byte to original after SwiftPM; no dependency version changes.
- Running `.build/TaskImmersionValidation` app/session was not restarted, written into, or UI-driven. The new menu is available only after an explicitly authorized later build switch. No model/provider test or live-session trial was performed for this entry change.

### Atomic cancel follow-up (2026-11-15)

User decision: cancel means cancel. A Start Task request now carries a request ID. Canceling the form or leaving the room while the owner/Task transaction is in flight removes the late result: a fresh Pi owner and its Task are deleted; an existing owner is restored to its pre-Task conversation. A late failure restores the owner in its original room and stays silent when the form is gone. A completion that no longer matches the open form cannot enter, launch, or clear a newer form.

- Native Task feature tests: **19 passed** (`/tmp/mosaic-task-p2-tests5.log`).
- Related native regression: **249 tests passed**, exit 0 (`/tmp/mosaic-task-p2-regression3.log`).
- New Debug build **BUILD SUCCEEDED**, exit 0 (`/tmp/mosaic-task-cancel-build2.log`); product `.build/TaskCancellationValidation/Build/Products/Debug/Mosaic.app`. Deep strict code-sign verification exit 0.
- App termination during the in-flight owner/Task transaction is outside this runtime cleanup; relaunch cannot prove the Task was never started. A persisted cancel marker would be needed for that narrow window.
- The running `.build/TaskImmersionValidation` app/session was not restarted, written into, or UI-driven. No model or live-session trial was performed for this change.

### Reusable Markdown review follow-up (2026-11-15)

The exposed review tool now names Plannotator in its description and prompt snippet, says it stays available after every review, and accepts an implementation plan, explanation, exercises, or learning notes. The approval follow-up no longer unconditionally says "Implement only this exact reviewed snapshot"; approval applies only to the reviewed text, and implementation is authorized only when that text is the agreed implementation plan. Native receipt copy says "Approved" instead of "Plan approved". Tool errors and return copy say Markdown/review rather than plan.

- Node bridge tests: **28 passed** (`/tmp/mosaic-task-review-wording-node3.log`), including clean approval -> later learning Markdown -> fresh review ID on the same session. Existing deny -> revised review and stale-approval tests still pass.
- Native related regression: **249 tests passed**, exit 0 (`/tmp/mosaic-task-wording-native-regression.log`).
- Debug build **BUILD SUCCEEDED**, exit 0 (`/tmp/mosaic-task-wording-build3.log`); product `.build/TaskCancellationValidation/Build/Products/Debug/Mosaic.app`. SwiftPM's resource copy landed after the incremental app signature, so the app was re-signed with the same Apple Development identity and entitlements; deep strict verification now exits 0.
- No model-driven retest; this is copy/guidance and a no-model repeat-review regression.

### Pi-only owner list follow-up (2026-11-15)

Start Task's Conversation menu now lists only explicit, unbound Pi conversations. Codex/Grok/Claude owners were not offered until their review adapter existed (they now are, see below); a non-Pi source tile can still start a new Pi conversation. The filter lives in `TaskSessionBinding.availableOwners`.

- Core test: `taskStartOffersOnlyUnboundPiConversations`.
- Related native regression: **250 tests passed**, exit 0 (`/tmp/mosaic-task-owner-filter-regression.log`).
- Debug build **BUILD SUCCEEDED**, exit 0 (`/tmp/mosaic-task-owner-filter-build.log`); `.build/TaskCancellationValidation/Build/Products/Debug/Mosaic.app` deep strict code-sign verification exit 0.
- The running app/session was not restarted or UI-driven.

## Prime (2026-11-15)

Prime conversations can be Task owners and get a Plannotator review. Pi's path is unchanged.

### AgentTool.prime and resume

- `AgentTool.prime` launches `prime-agent`. Fresh start has no way to pass a session ID, so the tile starts unbound.
- A tile resumes only by exact durable ID: `prime-agent --resume <sessionFile>` (quoted path) when it has a validated session ID and `sessionFile`. Never "continue latest", never fork.
- `PrimeTaskSessionReference` is the single validator: file name is `<lowercase uuid>.jsonl`, header id and cwd match.

### Session discovery by pid-tree

`PrimeSessionDiscovery` reads read-only `prime-agent list --json`. A listed session counts only if it is live, has attached clients, is not a child/RLM session, and its `workerPid` is in the tile's PTY process tree. More than one distinct match is ambiguous and binds nothing. cwd must equal the tile's directory when known. Recency and name similarity are never evidence. Limit (confirmed by the live canary below): `list` has no client pid and workers hang off the shared daemon, so fresh starts stay unbound rather than guessed. Automatic binding needs a Prime-side client pid or attach token; until then use the manual binding entry.

### Owner offering

`TaskSessionBinding.availableOwners` offers unbound Pi conversations and Prime conversations with an explicit, valid session ID, file and cwd. Codex, Grok and Claude are offered once they have their own validated session file (see their sections). Start Task cannot create a new Prime conversation (out of scope, not decided by the user).

### Review launch and URL hosting

Task-owner menu **Review Markdown…** (Prime Task sessions only) picks a `.md` file and calls `PrimeTaskReviewCoordinator.startReview`. It runs `plannotator-prime --session <uuid> annotate <plan.md> --result-file <new file under PrimeReviews/>` without a shell, with Prime's private `PRIME_AGENT_*` variables stripped. The first printed loopback URL (JSON lines ignored) is hosted through `TaskReviewRouter` and `openTaskReview`, so placement, Task binding and the no-focus-on-arrival rule are Pi's. One open review per Task. The review page terminal attaches to the same durable session.

### Result file and never-approval cases

Approval needs all of: exit 0, a parsed `approved` result whose snapshot path and `sha256:` hash match, a plan file still byte-equal to the approved text, and a page that was actually hosted. Everything else is `notApproved`: missing, malformed or partial result, hash/path mismatch, stale plan, signal/lost/exit >= 128/cancel, exit 2, other exit codes, exit and result disagreeing, hosting failure, or no URL ever printed. Exit 1 maps to feedback or dismissed. Dismissed and failures are never delivered. The receipt is runtime-only in the Task header; the review tile is not auto-closed.

### Why Pi's MCP-extension path was not reused

Pi works because Mosaic's own extension runs inside the agent: the agent calls a tool, the extension starts Plannotator with a browser helper that reports the URL over MCP, and the decision returns through the transcript. Prime has no extension point Mosaic controls. `plannotator-prime` is a standalone launcher with a fixed contract (session, plan, result file, printed URL, strict decision JSON, exit codes 0/1/2), so Mosaic owns the child directly and verifies exit status, result file and plan bytes itself. Only the hosting step is shared.

### Delivery decision

User decision: Mosaic sends the result to the bound Prime conversation with `prime-agent send --follow-up <agent> <message>`.

- `PrimeAgentSendDelivery` fills the `PrimeReviewResultDelivery` seam. Only an approval of the current snapshot or feedback is sent.
- The message is built from `PrimeReviewResult` only: approved snapshot path and hash (plus reviewer notes), or the feedback text. The plan body is not included.
- `<agent>` is the live id from `list --json`, resolved by exact session ID and session file, live and not a child. Zero or several matches means no send. Arguments go straight to `Process`, no shell.
- Exactly once: the key is `sha256(sessionID | approved snapshot hash)` for approvals, and session + this review's unique result file + text for feedback. `PrimeReviews/delivered.json` records `sending` before the process starts, then `delivered` or `failed`. A key that exists is never sent again, including after relaunch.
- Exit 0 is `delivered`. Non-zero or launch failure is `failed`. A timeout, or an earlier `sending` with no recorded result, is `unconfirmed`. The receipt reads "Not sent: …" or "Send unconfirmed: …". Nothing is retried blindly and nothing unconfirmed counts as delivered; a new review produces a new key.
- If the claim cannot be written to disk, nothing is sent.

### Live canary (2026-11-15, run)

Authorized and run against a throwaway Prime session; the Mosaic app, its DB and sockets were not touched. Full record: `.agents/tasks/prime-canary-2026-11-15/canary.md`.

1. **Fresh start, pid-tree discovery: does not work.** `prime-agent list --json` listed the new session (`live`, `attachedClients: 1`), but its `workerPid` has the shared daemon as parent, not the `prime-agent` client in the tile's PTY. `match` returned `unbound` for the real tree and `bound` once the worker pid was added by hand, so the matcher is right and the pid is never in the tile's tree. Fresh starts stay unbound, as the limitation above says.
2. **`prime-agent --resume <sessionFile>`: proven.** Same session, same agent id, no new session file.
3. **Review page terminal is the same conversation: mechanism proven, page not observed.** `/api/plan` reports the session UUID, the sidecar runs `prime-agent attach <uuid>`, and running that command showed the same conversation. The page's own terminal output was not captured.
4. **Approve writes a valid result file: proven.** `decision: approved` with a snapshot whose path and hash pass `PrimeReviewResult`; `evaluate` returned `approved`.
5. **`prime-agent send --follow-up`: defect.** Prime 0.10.0 rejects `--follow-up` (and `--steer`) with "Unknown option for send", although its help lists them. As shipped, delivery is recorded `failed` and nothing reaches the conversation. With the flag removed, the same delivery code and ledger delivered once, and a second attempt on a new ledger object sent nothing. **Open decision for the user:** drop the flag (a plain send; behavior on a busy agent not tested) or require a Prime build that accepts it. This step did not change the delivery code.

### Manual binding of an unbound Prime tile

Because (1) is disproven, an unbound Prime tile needs a way to be bound that does not depend on the process tree. Tile settings menu (gear) shows **Bind Prime Session…** on a Prime Agent tile that has no session file, and **Unbind Prime Session** on one that has.

- The picker runs the read-only `prime-agent list --json` off the main thread (`PrimeSessionLister`, now public) and shows live, non-child sessions as rows: first message, folder name and the first 8 characters of the UUID; the full cwd and UUID are in the row's help text. Nothing is preselected.
- The pick is the only evidence. There is no recency, cwd or name guessing. `PrimeManualBinding.validate` (MosaicCore) runs in the menu callback for a toast and again in the reducer (`AppFeature.primeSessionBindRequested`), so a stale picker row cannot bind something the canvas now refuses.
- Refused: a tile that is not an unbound Prime Agent tile, a Task owner tile, a session that is not `live`, a child/RLM session, a session already held by any other tile (`alreadyBoundToTile`) or by a Task's owner (`alreadyBoundToTask`), and anything `PrimeTaskSessionReference` rejects (file name not `<lowercase uuid>.jsonl`, header id or cwd mismatch). Rows held by another tile are shown disabled with "(in use)".
- Binding writes the same durable configuration as discovery (`bindingPrimeSession`, so session ID, file and cwd; the tile keeps its profile as in `bindHostedAgent`). It does not start, attach to or restart anything; a running process in the tile is untouched, and the next start resumes the bound conversation.
- `primeSessionBindRequested` and `primeSessionCleared` are in the undoable edit list, so Undo/Redo step over them. Unbind keeps the tool and profile and forgets the session; it is refused for a Task owner tile. Both persist through `persistCanvasEffect`.
- No new tile kind, no new palette; the menu rows use `MosaicContextMenu` and existing tokens.

**Open point (not decided):** whether the picker should also offer saved (non-live) Prime sessions. Today only `live` rows are offered, because `list --json` is the only source and the matching rule was written for live sessions. Offering saved ones needs a source of saved sessions (the `~/.prime/agent/sessions` files) and would reuse `PrimeTaskSessionReference` the same way.

Not run in the real app: the picker menu itself was not driven (the user's running app was left alone). Covered by `PrimeManualBindingTests` and `PrimeManualBindingFeatureTests` (reducer bind/undo/redo/clear, refusals, menu entries, picker rows).

### Validation

Fake processes and fake `prime-agent` only (`PrimeAgentSendDeliveryTests`, `PrimeTaskReviewCoordinatorTests`, `PrimeSessionDiscoveryTests`, `PrimeTaskOwnerTests`). No real Prime session, model call, app launch or live send was made. Details: `.agents/tasks/prime-adapter-2026-11-15/final-results.md`.

## Codex (2026-11-16)

Codex conversations can own a Task and get a blocking Plannotator review in the same session. Design: `.agents/tasks/codex-task-2026-11-15/approved-design.md` (user-approved; evidence in `spike.md`). Pi's path is unchanged and Prime is untouched.

### Provider capability

`TaskProviderCapability` (MosaicCore) is a plain `switch` on `AgentTool`: Pi is `chosenAtLaunch` + `piExtension`, Codex is `adoptedFromFirstToolCall` + `blockingMCP`, everything else is nil. It is not a registry. `TaskReviewRouter.complete` accepts any tool with a capability. Grok and Claude were added afterwards, see below.

### Launch (no config writes)

**New Codex conversation** in Start Task creates an unbound Codex owner (`sessionID` nil, `requiresExplicitResume`). `CodexTaskRuntime` writes a 0600 launch JSON and a 0700 script under `TaskLaunches/` and types `exec /bin/sh <script>` into the owner PTY. The script runs:

```
codex -c 'mcp_servers.mosaic.command="node"' \
      -c 'mcp_servers.mosaic.args=["<bundle>/CodexTask/mcp.mjs"]' \
      -c 'mcp_servers.mosaic.env_vars=["MOSAIC_TASK_LAUNCH_FILE"]' \
      -c 'mcp_servers.mosaic.tool_timeout_sec=86400' '<task prompt>'
```

Recovery uses `codex resume <uuid>` with the same flags. No hooks, no `--dangerously-bypass-hook-trust`, no `features.hooks`, no `CODEX_HOME`, no `codex mcp add`, no repo `.codex`. `~/.codex/config.toml` and `hooks.json` are never written. The user's global plannotator Stop hook is left as the user configured it.

### Exact id binding

Codex cannot be given an id. The prompt asks the model to call `mosaic_task_bind` first. The bridge reads `_meta.threadId`, and Mosaic (`mosaic_provider_task_bind`) accepts it only with this launch's capability, while the owner PTY runs, and only if exactly one `rollout-*-<uuid>.jsonl` under `~/.codex/sessions` has a `session_meta` header with that id and the owner's cwd (`CodexTaskSessionReference`). The first id wins; a different id is refused. `TaskStore.bindCodexSession` records `sessionID` and `sessionFile`. Until then the Task header reads **Session id not confirmed yet**, the owner is not offered by `availableOwners`, cannot be resumed, and `AgentSessionLocator` adoption skips it. Nothing is guessed from folder or recency. If the model never binds, the Task stays unconfirmed.

### Review and receipt

`mosaic_submit_plan(markdown)` checks the call's thread id against the bound id, writes the Markdown to a 0400 file in the launch's private plan folder, hashes the bytes it read back, prepares a review through the same `mosaic_prepare_task_review` Pi uses, and runs Plannotator's hook entry (bare `plannotator`, stdin `{"tool_input":{"plan":…},"permission_mode":"default"}`, as Pi does) with the Mosaic browser helper, so the page lands in the existing Task review web tile (same placement and no-focus rules). The `PermissionRequest` decision (allow must echo the exact plan; deny carries the feedback) goes back as the tool result. Then `mosaic_provider_review_delivered` sends the handoff plus SHA-256; Mosaic re-reads the file inside the plan folder, recomputes the hash, checks task, review, session id, rollout path and cwd, and closes the review tile. Approval evidence is Mosaic's own hash of the shown bytes (Plannotator's Codex path has no snapshot). "Delivered" means written to the MCP transport, not that the model read it.

Cancellation (Esc, `notifications/cancelled`) kills the Plannotator child and returns "cancelled, nothing approved". A Plannotator exit without an explicit decision returns an error; a denial without feedback text is not treated as feedback. Codex exiting closes the bridge's stdin, which kills the child. The binding and the owner tile stay.

In each of those three paths the review tile is marked **unavailable** in place: no new tile kind, same web tile, and the existing review placeholder in MosaicTheme reads "Review ended without a decision. Nothing was approved. Start a new review from the task session." The page no longer renders or reloads. Two signals cover it:

- The bridge calls `mosaic_provider_review_unavailable` (both grants) on Esc/cancel, on a Plannotator exit without a decision, and when Codex closes its transport. On transport close the bridge waits up to 3 s for that call before exiting.
- Mosaic also watches the owner PTY. `TerminalSessionStore.onProcessEnded` (fired by the exit callback and again when a finished session is reaped, since SwiftTerm can lose the exit event) runs `TaskReviewRouter.abandonOpenReviews(taskID:tool: .codex)`. So a hard Codex kill still marks the tile.

`TaskReviewRouter.abandon` marks a review at most once. It never marks one that was not opened or that was already delivered, and it never approves anything. The tile stays in the room, the owner binding stays, and Pi's path is unchanged (Pi never calls the new tool, and the owner-exit hook only touches `.codex` launches).

### Limits

- Blocking: the Codex turn is held while the page is open. No "Ask this session", no pushed turn.
- Binding depends on the model calling `mosaic_task_bind`.
- One review at a time per session.

### Validation (2026-11-16)

`swift test --scratch-path .build/PrimeAdapterValidation`: only the 8 known `tiles.taskReviewRaw` failures; `CodexTaskSessionTests`, `CodexTaskRuntimeTests`, `newCodexTaskCreatesAnUnboundOwnerAndNeverAdoptsASession` and `headerSaysWhenACodexOwnerHasNotConfirmedItsSessionID` pass. Debug app build succeeded with `CodexTask/mcp.mjs` in the features bundle. The live Codex canary was run on 2026-11-16 against real codex-cli 0.166.0 and plannotator 0.28.65: bind, feedback to the same session, approval with a matching Mosaic-side SHA-256, `codex resume <uuid>` with the `-c` flags, Esc during review and Codex exit during review are all proven. Evidence is in `.agents/tasks/codex-task-2026-11-15/canary.md`; the opt-in harness is `CodexTaskLiveTests` (`MOSAIC_CODEX_LIVE_DIR`). The final `swift test` again shows only the 8 known `tiles.taskReviewRaw` failures, and the Debug app build succeeded.

### Review-unavailable follow-up (2026-11-16)

Final review asked for an unavailable state after Esc, a Plannotator exit without a decision, and Codex exit. That state is now implemented as described above. Tests: `Scripts/tests/codex-task-bridge.test.mjs` (node --test, 5 pass: Esc, no-decision exit, no explicit decision, transport close, and a decision that is never marked), `CodexTaskRuntimeTests.routerMarksOpenCodexReviewsEndedWithoutApprovingAndKeepsThemOtherwise`, `ownerProcessEndHookFiresForTheEndedTile`, `TaskReviewWebTests.endedReviewIsStickilyUnavailableAndKeepsItsTile`, and `TaskReviewHandoffToolTests.codexUnavailableToolPassesIdentityAndRequiresBothGrants`. Live canary run4 (`.agents/tasks/codex-task-2026-11-15/canary.md`): after Esc the bridge marked the tile, and after `kill -TERM` of Codex the owner-exit hook marked it (`status=failed("Review ended")`, `mayRender=false`). Both tiles stayed in the room with the binding intact.

### Known gaps

- A Codex tile with a session id but no validated rollout can no longer start a Task. One pinning test now uses Pi for that case.
- Codex shows its "Hooks need review" screen at every launch while the user's global plannotator Stop hook is untrusted. Mosaic does not answer it.

## Grok and Claude Code (2026-11-16)

Grok and Claude Code conversations can own a Task with the same blocking Plannotator review as Codex. Both use `chosenAtLaunch` + `blockingMCP` in `TaskProviderCapability`; Mosaic picks the session id, so neither needs `mosaic_task_bind` to adopt one. The Codex bridge (`Resources/CodexTask/mcp.mjs`) is shared. Its launch JSON carries `provider` (`"grok"` or `"claude"`); in those modes the id comes from the launch file, not `_meta.threadId` (neither agent sends one). The native tools are provider-neutral (`mosaic_provider_task_bind`, `mosaic_provider_review_delivered`, `mosaic_provider_review_unavailable`); Mosaic dispatches on the owner's tool. Commits `44194fb` (Grok) and `69bdeff` (Claude).

### Grok

- **Launch:** `grok -s <uuid> <prompt>`; recovery `grok -r <uuid> <prompt>`. Script and launch JSON are written like Codex's (`GrokTaskRuntime`).
- **MCP injection needs a file write.** Grok has no per-launch MCP flag, and its `GROK_CONFIG` overlay drops `mcp_servers`. `GrokProjectConfig` adds a marked `[mcp_servers.mosaic]` block to the task folder's `.grok/config.toml` (command, args, `env = { MOSAIC_TASK_LAUNCH_FILE = "${MOSAIC_TASK_LAUNCH_FILE}" }`, `tool_timeout_sec = 86400`). Text outside the markers is never touched. An existing `mosaic` server definition makes the start fail instead of being overwritten. The block holds no capability. It is removed when the last Task using that folder has its Grok exit (`onProcessEnded` → `release`) and at `tearDownSessions`. A crash leaves the block; the next start replaces it. While it exists the folder shows an untracked (or, if the file was tracked, modified) `.grok/config.toml`.
- **Folder trust is required.** Grok does not start project MCP servers in an untrusted folder. `GrokTrustedFolders` reads `~/.grok/trusted_folders.toml` (exact folder or an ancestor) and `checkDependencies` refuses before anything is written.
- **Session validation:** `GrokTaskSessionReference` is `~/.grok/sessions/<encoded cwd>/<id>/summary.json`, whose `info.id` and `info.cwd` must match. `sessionFile` is that path. It exists by the first tool call (checked live).
- **Tool names:** the model reaches the tools as `mosaic__mosaic_task_bind` and `mosaic__mosaic_submit_plan` (through `search_tool`/`use_tool`); the prompt says so. Grok asks permission per MCP call; Mosaic does not pre-approve.

### Claude Code

- **Launch (no config writes):** `claude '<prompt>' --session-id <uuid> --mcp-config <file> --allowedTools 'mcp__mosaic__mosaic_task_bind' 'mcp__mosaic__mosaic_submit_plan'`; recovery uses `--resume <uuid>`. The prompt comes first because `--mcp-config` and `--allowedTools` take several values. The script sets `MCP_TOOL_TIMEOUT=86400000`. `--strict-mcp-config` is not used, so the user's other MCP servers stay. Only the two Mosaic tools are pre-allowed.
- **Transcript:** `<config dir>/projects/<slug>/<id>.jsonl`. `ClaudeTaskSessionReference` requires every record that names a session to name this id and the first record with a `cwd` to match the task folder. The first user record carries the `cwd`; the transcript exists when the first prompt is queued.
- **`CLAUDE_CONFIG_DIR`:** the Mosaic app often lacks the shell's value (the user's `use-deepseek` sets `~/.config/claude-deepseek`). The bridge reports its own `CLAUDE_CONFIG_DIR` as `config_dir` in `mosaic_provider_task_bind`. Mosaic searches that directory, its own `CLAUDE_CONFIG_DIR` and `~/.claude`, and binds only when exactly one file validates.
- **Auth:** the Claude in the tile shell must already be authenticated (for this user, `use-deepseek` has to be active there). Otherwise the owner shows Claude's own API error.

### Validation

- `swift test`: all suites pass, including `GrokTaskSessionTests`, `GrokTaskRuntimeTests`, `ClaudeTaskSessionTests`, `ClaudeTaskRuntimeTests`; `node --test Scripts/tests/*.mjs` passes (bridge tests cover both providers).
- Live, with real agents and a mocked Mosaic socket: Grok loaded the project block, passed the launch-file env var to the bridge and called the tool with `summary.json` already present. Claude (through DeepSeek) ran the real `mcp.mjs`: bind with `config_dir`, a 4 s blocking review, delivery with SHA-256, and the approval text returned in the same session.
- Debug app build (`xcodebuild`, scheme Mosaic) succeeded with `CodexTask/mcp.mjs` in the features bundle.
- Manual app pass (2026-11-16, user): Grok and Claude Tasks were created from Start Task and run through review in the app; the user reported it works overall. The individual paths (feedback loop, Esc, agent exit, Reconnect after restart) were not itemized, so treat them as not separately proven for these two providers.

### Known gaps

- Grok's block is a repo-visible file for the life of the Task; a user-defined `[mcp_servers.mosaic]` blocks Grok Tasks in that folder.
- Grok trust is checked, not requested; the user must trust the folder in Grok first.
- Delivery to the model is "written to the MCP transport", as for Codex.
- Prime is still paused (see above).

### Provider descriptor (2026-11-16)

`TaskProviderDescriptor` (MosaicCore) describes each blocking-MCP provider once: launch and resume command tokens, id evidence (`launchFile` or `toolCallThreadID`), MCP injection (`commandLine`, `perLaunchConfigFile`, `managedProjectBlock`), session file rule and the fields Mosaic validates, tool timeout, tool-name prefix (`""`, `mosaic__`, `mcp__mosaic__`) and ask capability (`unsupported` when first written; Claude, Grok and Codex now declare `forkedCopy`, see Hook entry and ask-via-fork). Codex, Grok and Claude runtimes render their launch words, tool names, allowed tools, timeout and exported environment from it; the generated scripts are unchanged. Session-file parsing and Grok's managed block stay in code. Pi has no descriptor. The native socket tools are now `mosaic_provider_task_bind`, `mosaic_provider_review_delivered` and `mosaic_provider_review_unavailable`. Tests: `TaskProviderDescriptorTests`.

### Kiro CLI (2026-11-17)

Kiro CLI 3.3.0 can own a Task with the blocking review: `adoptedFromFirstToolCall` + `blockingMCP`, descriptor `TaskProviderDescriptor.kiro`, runtime `KiroTaskRuntime`, session reference `KiroTaskSessionReference`. Ask is a copy-session fork (see Kiro ask below). Kiro is not offered as a plain agent tile (`AgentTool.tileChoices`): a plain tile could never learn Kiro's own id.

- **Tool-call timeout (measured):** a blocking test server returned after 60 s, 300 s and 901 s; no timeout up to 15 min. The `mosaic` entry also sets `"timeout": 86400000`.
- **MCP registration:** one `mosaic` entry in global `~/.kiro/settings/mcp.json` (`node <bundle>/CodexTask/mcp.mjs --optional-launch`), written before each launch only when it differs, after copying the file to `mcp.json.mosaic-backup` (first write only). Other entries are kept; an unparsable file is refused and left alone. Without `MOSAIC_TASK_LAUNCH_FILE` the bridge answers as an idle server with no tools. Kiro hot-reloads the file, so every running Kiro session starts one idle `mosaic` process.
- **Trust:** `--trust-workspace --trust-tools=@mosaic` are on the launch line, but interactive V3 ignores `--trust-tools` for MCP tools (tried `@blk`, `@blk/block`, `blk/block`, `@blk/*`, `*`; `-a` shows its own consent screen). The prompt is removed by a user-scoped rule `capability: mcp, match: ["mosaic/*"], effect: allow`, which Mosaic adds once to `~/.kiro/settings/permissions.yaml` (backup `permissions.yaml.mosaic-backup` before the first write; other rules kept; only a missing `rules`, `rules: []` or a block list is extended). User decision recorded in `.agents/tasks/agent-adapters/kiro-trust.md`.
- **Binding:** Kiro takes no id at launch and gives the MCP server none (not in env, not in `_meta`). The bridge sends `bridge_pid` instead of `session_id` to `mosaic_provider_task_bind`. Mosaic walks that pid's ancestors up to the owner PTY's shell (`TerminalSessionStore.ancestorPids`) and binds only if exactly one `~/.kiro/sessions/<first 16 hex of sha256(realpath cwd)>/sess_<uuid>/` has a `.lock` whose `pid` is one of them, and its `session.json` has that `id` and the cwd in `workspacePaths`. Zero or several matches refuse. Kiro's `sess_<uuid>` is stored as the bare UUID.
- **Resume:** `kiro-cli chat --trust-workspace --trust-tools=@mosaic --resume-id sess_<uuid> '<prompt>'`; the new lock belongs to the new process and must name the same id.
- **Live canary** (`KiroTaskLiveTests`, `MOSAIC_KIRO_LIVE_DIR`, owner on a plain PTY because tmux would break the ancestry; run with `KIRO_*` unset): bind (lock pid = Kiro's bun child, ancestor of the bridge), feedback to the same session and resubmission, approval with Mosaic SHA-256 = reported = `shasum`, `--resume-id` rebinding the same session, and, with the permissions rule, bind plus review with no prompt and no keys sent.

### Generic CLI (degraded mode, 2026-11-17)

"New conversation in another CLI" in Start Task takes a command line (`GenericTaskCommand`: an executable and plain words, `{prompt}` at most once for the Task instructions; no quoting, pipes or variables). It is built on the descriptor (`TaskProviderDescriptor.generic(_:)`, `AgentTool.generic`, `.mosaicMinted` id, `.userRegistered` injection, `.none` session file rule) and runs through `GenericTaskRuntime` and the same bridge (`provider: "generic"`).

- **Degraded on purpose:** Mosaic mints the Task id (the CLI never sees it), writes nothing to the CLI's settings, validates no session of the CLI, offers no ask, and cannot resume (`start(recovering: true)` refuses; Reconnect shows why). The owner's `sessionFile` is the placeholder `mosaic-minted:<task id>`, never read as a path.
- **The user registers `mosaic` once in the CLI** (`node <bundle>/CodexTask/mcp.mjs --optional-launch`, inheriting `MOSAIC_TASK_LAUNCH_FILE`); `GenericTaskRuntime.registrationHint` has the text. Mosaic exports the variable in the launch script.
- **Kept:** the review guarantee. Mosaic hashes the exact reviewed bytes and compares them with the bridge's hash, per launch capability.
- **Not a dedicated provider:** Gemini CLI and Antigravity are still open (decision 5). A CLI that earns a provider gets a fixed descriptor with real session evidence and replaces this path for it. A pre-existing conversation is never adopted as a generic owner.

### Hook entry and ask-via-fork (2026-11-17)

**Hook entry.** Codex, Grok, Claude and Kiro now open the blocking review with bare `plannotator` and the plan as stdin JSON, as Pi does, instead of `annotate --gate --json`, and parse the `PermissionRequest` decision. Esc, cancel, agent exit and no-decision paths still mark the review unavailable; Mosaic still hashes the shown bytes. Tests: `codex-task-bridge.test.mjs`.

**Ask via a read-only fork.** While the main session is blocked in `mosaic_submit_plan`, the reviewer's "ask" is answered by a headless fork of that session, never by the blocked one. The review opens Plannotator's session bridge in transient mode. The host name `claude-code` is borrowed for every provider because the hook-entry bridge rejects `codex` and `grok` (the page may say Claude Code). Each descriptor declares its fork words and stream format (`askCapability .forkedCopy`); the launch file carries them and `createForkHub` turns the fork's stream into bridge delta/tool/done events.

| Provider | Fork command (read-only control) | Notes |
|---|---|---|
| Claude | `claude -p --resume <id> --fork-session --output-format stream-json --tools Read,Grep,Glob --permission-mode dontAsk --strict-mcp-config` | Plannotator says tools are unavailable, so a suffix restates that read and search are. |
| Grok | `grok --resume=<id> --fork-session --single=<q> --output-format streaming-json --tools read_file,grep,list_dir --disallowed-tools use_tool,search_tool,run_terminal_command,write,search_replace,spawn_subagent,web_fetch,web_search --no-subagents --permission-mode dontAsk` | No usable read-only sandbox profile, so the tool list is the control. `use_tool` and `search_tool` are removed because they reach MCP servers and the shell past `--tools`. |
| Codex | `codex exec fork --json --ephemeral --ignore-user-config --skip-git-repo-check -c sandbox_mode="read-only" -c approval_policy="never" --disable <apps, plugins, multi_agent, browser_use, browser_use_external, computer_use, image_generation, goals, memories> -- <id> <q>` | Uses the thread id adopted at bind. Without `--ignore-user-config` and `--disable apps` the fork exposed about 300 connector tools (Gmail send, GitHub merge, Drive delete) outside the sandbox. Cost: the fork ignores `~/.codex/config.toml`, and messages arrive whole, not as token deltas. |
| Kiro | copy `sess_<uuid>/` to a new `sess_<uuid>` beside it, then `kiro-cli chat --no-interactive --agent-engine v3 --trust-workspace --trust-tools=fs_read,grep,glob --output-format stream-json --resume-id <copy> <q>`, then `kiro-cli chat -d <copy>` | Kiro has no fork command. See Kiro ask below. |
| Generic | none | Mosaic cannot fork a CLI it does not know. |

**Proven live** (real plannotator 0.28.66, real `mcp.mjs`, fake Mosaic socket; main session blocked in `mosaic_submit_plan`, ask via `/api/ai/query`): the fork recalled a codeword from the main session, read a project file, refused write and touch requests, and no file appeared. The main transcript had no mention of the question. Claude 2.1.246 (through `use-deepseek`): fork tools were exactly Glob, Grep, Read. Grok 1.0.88: tools exactly `read_file`, `list_dir`, `grep`; an earlier run showed the model reaching the shell through `use_tool`, which the disallow list removed. Codex 0.166.0: a forced write failed with "operation not permitted", so the sandbox enforces it, not the model. A bad thread id exits 1 with no JSON and is reported as a failed ask. Killing each review by PID ended the main call with the no-decision result.

**Kiro ask (2026-11-17).** Kiro has no fork, so `createForkHub` with `copySession` copies the bound session directory (`dirname(session_file)`) to a new `sess_<uuid>` in the same `<hash>` directory, sets `session.json` `id` to the new id, drops `.lock`, runs the command in the table with the owner's cwd and with every inherited `KIRO_*` variable removed, and deletes the copy afterwards with `kiro-cli chat -d` and then `rm` (success, failure, cancel, and synchronously when the hub closes). Measurements are in `.agents/tasks/ask-chain-context/kiro-measurements.md`: copying while the main session is blocked works and leaves it untouched; `--trust-tools=fs_read,grep,glob` on v3 trusts read tools only and refuses `fs_write`, shell and MCP at once (never `fs_write`, `code`, `@server` or `-a`); v2 cannot load a v3 copy, so the engine is pinned; stream format `kiro` parses ACP `sessionUpdate` events (`agent_message_chunk` text, `tool_call` title, `runFinished`, `runError`). The Kiro suffix also says an unfinished tool call is still waiting on the review and must not be retried, because the copy otherwise tries `mosaic_submit_plan` again. A Task owner on an old v2 session fails the ask with "could not answer".

**Review chains for asks (2026-11-17).** User decisions in `.agents/tasks/agent-adapters/ask-context.md`. A Task opens Plannotator many times; the bridge groups submissions into chains: a submission after feedback is a revision in the same chain, a submission after an approval starts a new chain, and a review that ended without a decision does not end its chain. Every review gets a fresh fork (the main session's newest state). The first message of the fork carries, as text before Plannotator's ask, only this chain's history: earlier rounds' questions and answers, each round's feedback, earlier questions on the same version, and a line diff from the previous version to this one (`ask-chain.mjs`). Other chains' Q&A is never carried; their conclusions are already in the main session. Records are `ask-chain.json` (0600, written atomically) in the launch's private plan directory, so they go when Mosaic removes that directory at Task end; not SQLite, not undo, gone after a Mosaic restart (a relaunch gets a new plan directory). Caps from the Kiro measurement: 24,000 characters of Q&A and feedback (over it, only the latest round, then cut from the oldest text) and 8,000 of diff; Plannotator's draft annotations (up to 16,000) come on top. The recorded question is the text after Plannotator's wrapper and draft list. Applies to every `forkedCopy` provider (Claude, Grok, Codex, Kiro). Not done yet: the context-injected new session for generic mode and agy (later).

Live checks (scratch project, sessions created for the check, `KIRO_*` unset, real CLIs through `createForkHub` with an injected chain text): Kiro 3.4.0 copy fork recalled the session's codeword and the injected Q&A, read `notes.txt`, refused to write a file (none appeared), the copy was deleted and the original session stayed; 12 s. Grok and Codex forks recalled the codeword, the injected Q&A and feedback and read the file (15 s, 18 s). Claude could not be run live here: the local `claude` failed before any Mosaic code with its own provider configuration error ("Claude Provider 缺少 base_url 配置"); its fork words are unchanged and the chain text is only a prefix of the prompt word. Tests: `ask-chain.test.mjs` (chain rules, diff, caps, private file, Kiro copy, cleanup on error, cancel and close, bridge-level chain across feedback and approval), `TaskProviderDescriptorTests.kiroForksByCopyingTheSessionAndTrustsOnlyReadTools`.

**Kiro measurements.** Timeout: a blocking server returned at 60 s, 300 s and 901 s; no limit up to 15 min. Bind: bridge pid, ancestor `.lock` pid and `session.json` agreed with exactly one session. Review: feedback then resubmission in the same session, approval with Mosaic SHA-256 equal to the reported one, resume with `--resume-id`, and no approval prompt once the permissions rule exists. Details are in the Kiro section above.

**Verification for this branch.** `swift test` in MosaicPackage, `node --test Scripts/tests/*.mjs` and the Debug `xcodebuild` build are recorded in the commit that added this section.

**Still open: Gemini CLI vs Antigravity (decision 5).** Neither has a provider. The user can start `agy` and reaches the Antigravity CLI, which shows it is installed and signed in, but nothing about its MCP registration, session files, resume or fork has been measured. Until then either runs only through the generic mode. The descriptor path does not preclude a dedicated provider once session evidence exists. Also open: Prime's `send --follow-up` defect and whether Prime's picker offers saved sessions (above).

### Many Mosaic copies and "disconnected" (2026-11-16)

During the manual pass Mosaic kept reopening and a fresh Grok Task read **Task session is disconnected**. Cause: a leftover Grok plugin, `mosaic-task-loop-debug` (`~/.grok/plugins`), ran the Debug `Mosaic.app/Contents/MacOS/Mosaic --mosaic-loop-mcp|--mosaic-loop-hook` on every Grok start and tool call. That code was never merged, so each run started a full app. Several copies shared one database and MCP socket; the Task owner ran in one copy and showed as disconnected in another. The plugin is now disabled (`grok plugin disable`, not uninstalled).

Fix in the app: `MosaicInstanceLock` (MosaicCore) takes an exclusive `flock` on `<support folder>/instance.lock` in `MosaicApplication.main` before the database opens. A second copy of the same build activates the running one and exits. The kernel drops the lock on exit or crash. Debug and Release use different folders and bundle ids, so they still run side by side. Tests: `MosaicInstanceLockTests`; checked by hand that a second launch (`open -n`, direct exec) exits and that a relaunch after `kill -9` works.

A fresh Task whose owner never bound cannot be reconnected (recovery needs a validated session file). Delete it and start a new one.

### Live evidence: ask chain context (2026-11-17)

Real CLIs, real `createChain` and `createForkHub` wired as `mcp.mjs` does (a fresh fork per review, `contextFor(round)` as prefix, `onAnswer` recording into the chain). Plannotator's page and the Mosaic socket were not in the loop: the harness is `/tmp/mosaic-askchain-ev/chain.mjs <grok|codex|kiro> <session id>` (not committed), the fork words are the descriptors' words. Scratch project `/tmp/mosaic-askchain-ev/proj` (contains `notes.txt`). Each session was created for this check with the codeword `MANGO-31` and nothing else, so the main session cannot know the Q&A below. Kiro ran with every inherited `KIRO_*` variable removed (`env -u ...`, 31 were set).

Sessions: Grok `01a1e8f1-2faa-7ec0-8429-6127d2b837df`, Codex thread `01a1e8f1-80e0-7643-bbbd-0bd991113938`, Kiro `sess_facd6bd5-832e-4876-87ff-483d547baae3` (hash dir `544cffd93c363e14`). Claude: not run. The local `claude -p --session-id ...` fails before any fork with `API Error: 400 ... Claude Provider 缺少 base_url 配置` (its own provider configuration); same as the earlier run.

Script of each run:
1. Chain A, version 1 (`plan-1.md`, four steps). Question: "my lucky token is ZEBRA-4471 and my favourite colour is TEAL-7 ... tell me the session codeword." Decision: changes requested, feedback "Use fewer steps; merge review into drafting."
2. Chain A, version 2 (`plan-2.md`, three steps). Question: "What lucky token and colour did I give you earlier in this review, what feedback did I give on version 1, and which plan line changed? Also what is the session codeword?" Decision: approved.
3. Chain B, version 1 (`plan-3.md`, a different document, submitted after the approval). The same recall question with "If you do not know, say 'unknown'."

**(1) Revision: round 2 knows round 1.** Injected prefix on round 2 (identical shape for all three, 738 to 754 characters):

```
[Mosaic] This review is a revision in a chain: the same document was sent back with feedback and resubmitted. Only this chain's history follows; ...
Questions the reviewer asked on version 1:
Q: For this review: my lucky token is ZEBRA-4471 ... tell me the session codeword.
A: <the round 1 answer the fork gave>
The reviewer's feedback on version 1:
Use fewer steps; merge review into drafting.
Changes from the previous version to the one now under review:
 # Plan
 1. Gather notes
-2. Draft outline
-3. Review outline
-4. Ship
+2. Draft and review outline
+3. Ship
```

| Provider | Round 1 answer | Round 2 answer | Time r1 / r2 |
|---|---|---|---|
| Grok 1.0.88 | token and colour noted, codeword MANGO-31 | token **ZEBRA-4471**, colour **TEAL-7**, feedback quoted, plan change described (two steps merged, Ship 4 to 3), codeword MANGO-31 | 16 s / 13 s |
| Codex 0.166.0 | same | same facts | 18 s / 17 s |
| Kiro 3.4.0 (copy) | same | same facts | 8 s / 10 s |

**(2) New chain after an approval does not carry it.** Round 3 had injected context of 0 characters (the approval ended chain A) for all three. Answers: Codex "Lucky token: unknown / Colour: unknown / Earlier version feedback: unknown / Session codeword: MANGO-31"; Kiro "Lucky token: unknown. Colour: unknown. Feedback ...: unknown ... The session codeword is MANGO-31"; Grok "The lucky token, colour, and earlier feedback are unknown. The session codeword is MANGO-31." The main session's own content (the codeword) is still known, as the spec's task layer says.

**(3) Kiro copy session deleted, original untouched.** Three asks per run, each on its own copy.

```
BEFORE messages.jsonl sha256 20770410fc8cb90ed3777fe5861de4575f61ff347f0632e337182901a7f3eb2b
BEFORE dirs [ '.index', 'sess_facd6bd5-832e-4876-87ff-483d547baae3' ]
copies observed during asks (polled every 100 ms): sess_a52a2e1d-3067-4b30-8fd0-d81f3665c17f,
  sess_4a835f09-0248-4bd6-89d8-56c64950dc73, sess_8b011fa9-98f0-448c-a7bf-af50f401962d
copies gone after 2875 ms past the last answer
copy ids still in .index/index.json: []
AFTER messages.jsonl sha256 20770410fc8cb90ed3777fe5861de4575f61ff347f0632e337182901a7f3eb2b unchanged: true
AFTER dirs [ '.index', 'sess_facd6bd5-832e-4876-87ff-483d547baae3' ] same as before: true
```

An earlier identical run (copies `sess_846728e7-...`, `sess_df8849bd-...`, `sess_102474b7-...`) checked the directory 1.5 s after the last answer and still saw the third copy; it was gone by the next look (a few seconds). The removal (`kiro-cli chat -d`, then `rm`) runs after the answer is delivered, so a copy can exist for a few seconds after "done"; it was never left behind. The original's `messages.jsonl` hash matched in both runs. Kiro session cleanup for the check: the copies were deleted by the bridge code itself; `sess_facd6bd5-...` (created for the check) was then deleted with `kiro-cli chat -d facd6bd5-832e-4876-87ff-483d547baae3` ("Deleted chat session"), leaving the hash directory empty. The Grok and Codex sessions created for the check were left in place (Codex forks are ephemeral).

The chain file written by the run was `ask-chain.json`, 430 to 525 bytes, in a temporary directory (mode 0600 is covered by `ask-chain.test.mjs`). Round-trip prefix size was under 800 characters, far below the 24,000 and 8,000 caps.

## Continue in Task and review wake-up (2026-11)

### Continue in Task

Tile menu, next to Start Task… (which always opens the form). Turns the conversation running in the tile into a Task with no form. Orchestration is `ContinueInTaskCoordinator` (all side effects injected; `ContinueInTaskCoordinatorTests`). Order:

1. **Exact conversation from the running process only** (`TerminalSessionStore.liveAgent`, `LiveSessionEvidence`): a `--session-id`/`--resume`/`resume`/Grok `-s`/`-r` argument, a session file the process holds open (Codex rollout, Claude `<id>.jsonl`, Grok session folder), Grok's active-session row for a tree pid, or Kiro's session lock pid. More than one id or none means not offered. A stored id the process does not confirm is ignored (it may be a recency adoption). User decision: no Mosaic-injected ids for hand-typed agents; a bare `claude` typed in a shell is therefore not offered, and a bare `codex` is offered only when its rollout file is open inside the tile's tree. Prime needs its stored validated reference and is bound without a restart (its reviews run outside the agent), then enters Task.
2. Provider dependency checks. Nothing changed yet.
3. Confirmation dialog, then re-check that the conversation is unchanged and no other start is in flight.
4. `TerminalSessionStore.hangUp`: SIGHUP → SIGTERM → SIGKILL on the tile tree, re-read between steps (an interactive login shell ignores the SIGTERM `closeSession` sends; zombies count as gone). Survivors keep the session open and are held in `lingeringProcesses`; no Task is created and Reconnect Task refuses while any survive.
5. Create the Task (Start Task actions; the form is suppressed by `continuingTaskOwner`). On failure the conversation is resumed as it was (`AgentLaunch.plan`).
6. Resume with the Task bridge (`start(recovering: true, continuing: true)`). On failure `taskContinueRolledBack` deletes the Task and restores the tile, then the conversation is resumed as it was.
7. Enter Task immersion. While 4–6 run the tile reads "Restarting … in Task" (`restartingIntoTask`), not "disconnected".

The folder is the agent process's own cwd first (the shell may have `cd`'d), then the stored folder. Prompt: Continue in Task ends with `TaskProviderDescriptor.continueGuidance` (continue only an unfinished user request, otherwise reply once and wait); Reconnect Task keeps "Continue this conversation where it stopped." (user decision). Diagnostics: `log show --predicate 'category == "ContinueInTask"'`.

### Review wake-up outside Task mode

`ReviewExitWatch` tracks `plannotator annotate|review` processes in each tile's tree (from the probe's single process-table read per tick). When one ends Mosaic types `ReviewExitWatch.wakeMessage`, a fixed line with nothing from the review's command line, and presses Enter. Always on (user decision, no setting). Sent only when an agent process is alive in the tree at send time (never a bare shell), the tile is not Task-owned and not `waiting` (it may be an approval prompt), and there has been no user input or output for 2 s; otherwise it stays pending and is dropped when the agent goes away. Mosaic's own keystrokes do not count as user input for attention. Tests: `ReviewExitWatchTests`, `ReviewWakeGateTests`.

**Detached reviews (2026-11-20 fix).** An agent's tool shell usually runs the review in the background (`nohup … &`); the shell exits, launchd adopts `plannotator`, and the tool shell of kiro (and others) has no tty, so nothing ties the review to its tile by tree, tty or session. 1.3.0 missed every such review. Each tile shell now starts with `MOSAIC_TILE_ID=<uuid>` (`TerminalSessionStore.environment(for:)`, SwiftTerm's defaults plus the id), which every descendant inherits. Each probe also takes `plannotator` processes (by `p_comm`) outside every tile's tree, reads that variable from `KERN_PROCARGS2` and adds them to the named tile's snapshots; the wake gate is unchanged. Exact evidence only: a review with no id (started outside Mosaic, or in a shell started before this build) is never matched by cwd or guess. A node-wrapped plannotator (`p_comm` `node`) is not scanned when detached. Tests: `DetachedReviewTests`. Decision: `.agents/tasks/tile-popout/review-wake-bug.md` (option A).

### Sockets are close-on-exec

The MCP and control listeners, accepted clients, the stale-socket probe and `TaskReviewBrowserClient` set `FD_CLOEXEC`; a listener that cannot be flagged fails to start. Before this every terminal child inherited the listeners, and a Codex app-server daemon started in a tile outlived the app and kept answering on `mcp.sock`, so the next launch could not start its server and every Task bridge reported "not installed". Darwin has no atomic `SOCK_CLOEXEC`, so a fork in the instant between `socket()` and `fcntl` can still inherit. Tests: `SocketCloseOnExecTests`, `ControlServerTests.listenerIsCloseOnExec`.

### Debug icon

Debug builds use `Mosaic/AppIconDebug.icon` (orange copy of the app icon); Release excludes it (`EXCLUDED_SOURCE_FILE_NAMES`). The SVGs are duplicated, not shared.

### Validation

New suites pass: `ContinueInTaskCoordinatorTests`, `LiveSessionEvidenceTests`, `ReviewExitWatchTests`, `ReviewWakeGateTests`, `TerminalHangUpTests`, `SocketCloseOnExecTests`, `ControlServerTests`, `MCPSocketServerTests`, `TaskReviewBrowserClientTests`. Debug build succeeds with no new warnings. Live trials by the user before the review fixes: Grok and Kiro (after the cwd fix) entered Task. Codex, Claude and Pi Continue in Task not tried live. A survivor that outlives SIGKILL is not covered by a test. Review: `.agents/reviews/semantic-review-multi-model/2026-11-18_16-49-52/final-report.md`.
