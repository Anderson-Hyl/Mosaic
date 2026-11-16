# Task / Plannotator · A 阶段原会话接入结论

状态：历史调查。这里“必须热连接入口终端原会话”的产品前提已由 `task-plannotator-integration.md` v2 替代；新目标是允许新建 Task 会话、后续精确保持同一 conversation。本报告的接口事实仍可参考，不再作为 Task 首版的全部前置条件。

本次仅静态接口核实；未做真实问答闭环，未安装依赖、修改产品代码或全局配置。

## 已核实

- 截图 Agent tab 的官方实现新建 PTY，不 attach 来源 terminal。不能作为同原会话接入验收。
- 官方 Ask this session / SessionBridge 是另一条原会话问答通路，已有 busy、显式 wait/interrupt、流式回复、只取消本问、session gone 等契约；不需要 Mosaic 网页 JS-native 执行桥。
- Pi 官方扩展有在原 Pi 进程/会话中运行这条链路的实现，使用 extension 的非阻塞入口；裸 `plannotator annotate` 不会因为继承标签环境就变成同会话 bridge。
- 本机 Pi 1.5.1，Plannotator CLI 0.28.25，而已装 Pi extension 为 0.28.55。扩展自带 server，原生路径不调用独立 CLI；版本不同不是已证实的不兼容，也不要求为问答 smoke 先改全局 CLI。但必须分别记录，不能把某个 CLI 的 help 当作扩展闭环已验证。
- Pi extension .25 / .55 对部分 decision 发送路径都允许原宿主失效后向当前会话 fallback。严格“不换来源”必须单独 fail closed，降级版本不能消除这个边界。
- Pi 的 slash annotate gate 纯批准可能只通知 TUI；若要求纯批准触发原 Agent，需验证官方可选工具 gate=true 或 plan submit 路径。问答、带批注反馈与纯批准不能混成一个测试。
- 本机 Codex CLI 0.166.0 的固定版本源码支持同一 shared daemon 多 client 复用现有 live thread；这提供原会话接入点，但实际 daemon 版本/能力与连接尚未验证。必须明确绑定 daemon endpoint + thread.id，不能按 cwd、最近转录或候选列表猜来源，也不能另起 server resume 同 ID。
- Codex 原 turn 若正在同步等待这张 Plannotator 页面的决定，下一问排队可能与页面互等；此时应标 blocked，不能声称原会话问答可用。尚无已验证的 Codex transient 回答能力。先验证非阻塞审查发起方式；adapter 初版不开放全局 interrupt，取消只能作用于能证明归属本问的队列/turn。
- Plannotator v0.28.25 的 SessionBridge host 仅接受 pi/opencode/claude-code/t3；Codex 尚无现成 host 接线，不能冒用 Pi 标签。

## 接入选择

1. 推荐优先原会话问答：Pi 复用官方 extension / SessionBridge；Codex 验证并适配同 shared daemon、精确原 thread。需要单列版本契约、来源失效 fail closed 和 Codex host 适配；不称为把原终端嵌进 Agent tab。
2. 若必须在截图 Agent tab 显示原终端，需独立的 PTY attach/mirror transport 与页面 backend adapter，明确单一输入/resize所有权、鉴权、断开不杀原Agent。这是另一个设计，尚未批准实施。
3. 官方新 Agent terminal 只有用户显式选择独立新会话时才可用，不能替代首选目标。

## 尚未通过

Pi / Codex 页面内真实问答、原进程与会话身份、等待审查时的可重入性、反馈与中止归属、WKWebView SSE/WS与布局。阶段 A 不宣称这些测试已通过。

## 证据与下一步

- [Plannotator SessionBridge v0.28.25](https://github.com/backnotprop/plannotator/blob/v0.28.25/packages/ai/session-bridge.ts)
- [跨进程 host 协议 v0.28.25](https://github.com/backnotprop/plannotator/blob/v0.28.25/packages/ai/session-bridge-pull.ts)
- [官方 AI 功能与 Ask this session](https://github.com/backnotprop/plannotator/blob/v0.28.25/apps/marketing/src/content/docs/guides/ai-features.md)
- [Pi 官方扩展](https://github.com/backnotprop/plannotator/tree/v0.28.25/apps/pi-extension)
- 专项静态证据：`/tmp/mosaic-task-phase-a-pi.md`、`/tmp/mosaic-task-phase-a-evidence/codex-live-session-conclusion.md`；接口与固定版本源码缓存：`/tmp/mosaic-task-phase-a-evidence/`。
- [Codex 同 live thread 复用 · rust-v0.166.0](https://github.com/openai/codex/blob/rust-v0.166.0/codex-rs/app-server/src/request_processors/thread_processor.rs#L4628)
- [Codex 同 daemon 队列约束 · rust-v0.166.0](https://github.com/openai/codex/blob/rust-v0.166.0/codex-rs/tui/src/session_queue_commands.rs#L41)

原会话能力与 Artifact 承载是两条接线。下一步需选择采用“原会话问答桥”还是“原终端镜像”。推荐前者：保留原 Terminal Tile，用官方页面问答方式连原 Agent；不重复渲染一份原终端。若两者都要，先另审 PTY 接入设计，不把它塞进 Browser Router。
