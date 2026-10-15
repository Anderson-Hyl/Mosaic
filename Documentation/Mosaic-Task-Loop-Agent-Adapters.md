# Task Loop · 统一流程与 Agent 接入

日期：2026-10-15。接入设计、调查与实现记录。Grok TUI 兼容路径和受控 ACP 会话入口并存；各条路径的验证范围见文末。

## 产品目标

用户选择任意 Agent 后，Mosaic 提供同一个“准备 Task Loop”的入口，负责发现运行环境、选择适配器、安装、配置、检查连接和给出下一步。用户无需手写 MCP 配置或复制一套工作流提示词。登录与组织授权仍由用户在 Agent 自己的认证界面完成。

“任何 Agent 都能进入同一个准备流程”是架构目标；“任何现有 CLI 都已经能被完整控制”不是当前事实。没有公开输入/权限/停止接口的 Agent，不能仅靠安装 MCP 就兑现先规划后修改的约定。应提供自定义 ACP 启动命令、安装兼容适配器或更换接入方式的路径，明确尚缺的能力。

## 三层边界

```text
Agent（Grok / Claude / Codex / agy / 自定义 Agent）
  │
  ├── MCP：读取任务、发布计划、记录改动、提交检查证据
  │          ↓
  │      Task Loop 服务：版本、许可、证据、问题、状态与历史
  │          ↓
  │      Doc / Code / Verification：同一状态的画布投影
  │
  └── 会话适配器：输入边界、权限限制、执行事件、取消及回执
             ↑
       接入管理器：发现、安装、会话配置、探测、升级、诊断
```

MCP 是业务操作接口。适配器是执行控制接口。两者共享同一个任务服务，不分别实现一套 Loop。

模型只能提出计划、解释改动和引用证据；它不能通过 MCP 给自己批准实施、修改连接身份、制造工具退出码或把失联写成已停止。用户点击开始、暂停、撤回等动作直接进入任务服务。适配器收到工具请求时，在实际派发前读取当前许可。

原型已经提供 `mosaic_loop_status`、`mosaic_loop_plan`、`mosaic_loop_change`、`mosaic_loop_check` 和受控会话的 `mosaic_loop_run_check`；`mosaic_loop_begin` 暂留兼容。普通输入由适配器登记，不能依赖模型自愿调用 begin。内部的连接心跳与生命周期工具不暴露给模型。

后续多步版本扩展这些语义操作，而不按厂商增加 `grok_plan`、`claude_plan` 等业务工具。完整计划的结构化发布是正式版本；文本流只更新草稿与进度。ACP 的 plan/TODO 事件可以作为草稿，不能直接当成用户已接受的计划或成功证据。

## 可统一的协议：优先 ACP

ACP 提供创建/恢复会话、发送请求、流式更新、工具事件、权限请求和取消回合的公共通道。Mosaic 可以实现一个 ACP 客户端，复用已有适配器。先固定兼容的 v1 版本；v2 当前仍是 draft，不把草案字段当作稳定基础。[ACP 协议](https://agentclientprotocol.com/protocol/v1/prompt-turn)

需要保留三个边界：

- 工具更新是报告，不能据此认定所有写入都会等待 Mosaic 批准。`rawInput` / `rawOutput` 也是可选且不限定内容的字段；不能只看 `completed` 就推导命令退出码或验证通过。[工具事件](https://agentclientprotocol.com/protocol/v1/tool-calls)
- 模式由各 Agent 提供，甚至可能由 Agent 自己请求切换。名叫 plan/read-only 不足以证明覆盖 shell、MCP、副 Agent 和后台执行；必须按适配器实际能力验证。[会话模式](https://agentclientprotocol.com/protocol/v1/session-modes)
- 取消请求不是停止回执。收到原 prompt 的取消完成前仍处理晚到的真实结果；后台命令和子任务需要单独跟踪。超时进入执行未知，不能显示已暂停。[回合取消](https://agentclientprotocol.com/protocol/v1/prompt-turn#cancellation)

ACP 通常由 Mosaic 启动并持有会话。它不承诺能无损接管用户已经在任意终端运行的 TUI。新建受控 Agent tile 与“接入现有 Terminal”必须分别探测；需要新会话时明确告知，不偷偷创建第二个会话继续原任务。

## 已核对的 Agent

下表区分本机证据、上游公开接口和待验证项，没有运行 Claude/Codex/agy 的模型任务，也没有修改它们的全局配置。

| Agent / 本机版本 | 可用入口与统一路径 | 仍需验证 |
| --- | --- | --- |
| Grok 1.0.52 | 本机文档与真实初始化验证了 `grok agent --no-leader stdio` 的原生 ACP。当前 Mosaic 原型走 TUI hooks + MCP，保留用户现有终端交互 | ACP 下阶段权限与 UI 的组合；TUI hooks 故障放行、后台执行和恢复的边界 |
| Claude Code 2.1.246 | 本机 CLI 有 stream-json、会话级 `--plugin-dir` / `--mcp-config`、plan 权限模式；现成 `@agentclientprotocol/claude-agent-acp` 将官方 Agent SDK 接到 ACP | 固定适配器与 CLI 兼容版本；只读覆盖范围、取消后台任务、恢复会话、登录复用 |
| Codex CLI 0.156.1 | 已从本机导出 App Server schema，确认 `thread/start`、`turn/start`、`turn/interrupt`、`turn/completed` 与 sandbox 参数。现成 `@agentclientprotocol/codex-acp` 基于 App Server 转为 ACP | read-only 与 MCP 的权限组合、后台命令、订阅/恢复后的事件归属；不从终端输出猜状态 |
| agy 1.2.9 | 本机 CLI 有双向 stream-json、plan、conversation 恢复、插件和 MCP；本机 hooks 文档确认 PreToolUse deny 和 Stop。可写薄适配器进入相同业务接口 | 尚未找到可确认的原生 ACP 入口；新用户请求边界、取消确认、真实退出码、故障行为仍需实测。PreInvocation 不等于 UserPromptSubmit |

Claude 的 ACP 适配器基于官方 SDK，支持工具、权限请求和客户端 MCP；上游也明确存在取消后仍运行的后台命令/子任务，不能把父会话取消解释成所有工作已结束。[Claude 适配器](https://github.com/agentclientprotocol/claude-agent-acp)

Codex 适配器已迁移到 `agentclientprotocol/codex-acp`；旧的 `zed-industries/codex-acp` 仓库已归档。新适配器声明支持 sandbox/approval 设置及客户端 MCP，接入应固定稳定版本，避免使用随 main 发布的 preview。[Codex 适配器](https://github.com/agentclientprotocol/codex-acp)

agy 的公开 hook 结构使用 `conversationId`、`stepIdx` 和 `toolCall`，与 Grok/Claude 不同；本机版本文档与网页也有字段差异。因此不能把三家的 hooks.json 当成同一协议。PostToolUse 的错误字段不自动等同完整检查输出和可靠退出码。[agy hooks](https://www.agy.dev/docs/hooks/)、[agy 流式输入输出](https://www.agy.dev/docs/cli/headless)

Claude 同样需要区分 CLI 命令 hook 与 SDK callback 的故障行为，并验证本机版本；“安装了 hook”不构成所有异常都拒绝执行的证明。[Claude hooks](https://code.claude.com/docs/en/hooks)

## 接入管理器的交互契约

1. **发现**：读取所选命令的可执行路径、版本、协议与会话归属。未知 Agent 也可输入自定义 ACP 命令，不以固定厂商枚举限制扩展。
2. **匹配**：优先原生 ACP，其次经过验证的 ACP 适配器，最后是原生 SDK/hooks 薄适配器。相似参数名不能作为兼容证明。
3. **准备**：使用声明式适配器清单管理启动参数、版本范围、平台包、安装来源与完整性信息。优先安装到 Mosaic 自己的支持目录，优先会话级配置；必须注册全局插件的 Agent 只操作 Mosaic 自己的命名项。
4. **认证**：已有登录能复用就复用；否则引导 Agent 原生认证。缺少认证保持待准备，不创建假任务、不开始模型工作。
5. **探测**：启动真实会话，确认输入边界、MCP tools/list、工具前限制、结果身份、取消请求与回执。探测失败给出具体缺口；不能用文件存在或进程存活代替成功。
6. **就绪**：绑定实例、Tile、启动代次、会话、目录、适配器及协议版本。开关从下一条用户请求生效。只准备环境不创建 Doc。
7. **维护**：退出、更新、断线或会话切换后撤销就绪；重新探测不恢复旧许可。升级先撤销新派发、等待停止，再更新自有文件，已有记录继续可读。

安装状态、连接状态、Loop 开关、任务执行状态分别保存。下载成功不等于安装成功，安装成功不等于会话已接入。重复准备必须幂等；禁用的插件、同名其他来源插件和用户配置不能被静默覆盖。取消准备只清理本次临时安装，不杀其他会话。

Agent 清单是可扩展的数据，但执行适配器是需要验证的代码。对于未知 CLI，不自动让模型猜一个配置并把结果标记为已就绪。支持自定义适配器后也必须经过同样的能力检查。

## 内部适配契约

业务层只接收统一语义：

- `SessionBound` / `SessionLost`：实例、启动代次、真实会话 ID、目录、能力版本。
- `UserRequest`：原文、请求 ID、会话；先归属任务再交给模型。
- `BeforeOperation`：执行 ID、所属回合、实际操作；返回允许/拒绝与阶段上下文。
- `OperationFinished`：同一个执行 ID、成功/失败/取消/未知、实际输出与可选退出码。
- `TurnFinished` / `StopAcknowledged`：对应回合，不让晚到事件结束新回合。

向下只发 `submit`、`requestStop` 和阶段权限更新。MCP 业务调用携带任务/步骤/尝试/控制版本，连接身份由适配器注入，不接受模型自报。任何一个异步操作返回时都重新核对控制版本；统一状态机处理关开、晚到、重试和依赖失效，适配器不另写状态机。

能力至少区分：能观察、能登记输入、能限制写入、能获取真实结果、能请求停止、能确认停止、能恢复会话、能管理后台工作。只有组合满足当前执行方式才开放对应功能；观察能力不能冒充受控 Loop。

## 本轮实际落地与验证范围

已选择受控会话作为 Claude、Codex 和自定义 ACP 的新入口。在创建菜单选择 **Managed Agent…**，填写 Agent 与项目目录后，由 Mosaic 准备适配器并创建简洁对话 Tile。现有终端不被接管。准备不会运行模型或创建 Doc；完成后用户明确打开 Loop，再发送普通需求。

已实现：

- 公共 ACP v1 stdio 客户端：请求 ID、双向权限请求、按序通知、消息大小限制、输入写入期限、请求超时、EOF 与取消处理。
- 按需准备 Claude `@agentclientprotocol/claude-agent-acp@0.90.0`、Codex `@agentclientprotocol/codex-acp@2.2.2`。适配器装到 Mosaic 自有版本目录，安装阶段隔离、校验固定包完整性记录后再移入正式目录，复用 Node.js 22+；不替用户修改全局 Claude/Codex 配置。已有登录可以复用，必要时使用适配器提供的认证入口。
- Grok 原始 hooks 转成统一 `LoopAgentEvent`；受控 ACP 输入直接进入同一事件入口，复用任务、计划、许可和 MCP 服务。
- Loop 开启以服务端状态为准。界面发送明确的启用值，重复开启幂等；服务端确认来源 Tile 和当前连接后才接受。画布缓存包含开关和 LoopTask 的附加状态，不能只比较 Tile 的几何与正文。
- 受控输入先登记任务，再切换并确认阶段模式，再核对许可后发送给 Agent。规划权限请求不能替用户批准实施；实施时的额外权限由用户明确选择一次，关闭/换回合后旧答复失效。权限确认绑定独立请求 ID；Doc 的开始/重做绑定用户所见的计划版本与 runID，旧点击不能批准新内容。
- 关闭 Loop 撤销许可并发送 ACP cancel，原 prompt 完成后才结束该回合。断线/超时不会伪装成停止完成；旧代次回调不能覆盖新准备。连接租约变化同步到新界面。
- 公共检查执行：`mosaic_loop_run_check` 在用户确认具体命令后由 Mosaic 运行，自动将退出状态、输出与运行前后代码版本记录到 Verification。同一 check ID 幂等；拒绝、代码变化、取消、断线和后台子进程都有回归测试。原生 Agent 工具的完成事件仍不能直接成为通过证据。

已完成真实传输探测：Claude、Codex、Grok 均完成 ACP 创建会话、真实 Mosaic MCP helper 的 tools/list 与心跳；Claude 确认 `plan`，Codex 确认 `read-only`。没有为这些探测提交模型开发任务。`Scripts/tests/probe_acp_adapters.py` 可复现。

受控会话的端到端状态测试使用隔离 ACP 测试进程连接真实 Mosaic MCP 服务，验证普通输入创建 Doc、规划阶段写入被拒绝、完整计划发布后停步，以及关闭后的取消确认。它与真实厂商传输探测相互补充，不能替代真实模型与 GUI 的手动验收。

当前边界：

- Grok ACP 未返回可确认的阶段模式，因此新受控入口只完成连接探测，不开放 Loop；Grok 开发试验继续走已经实现的原生 Tile + hooks 路径。
- agy 1.2.9 已有统一发现/诊断入口，但尚无可开启 Loop 的薄适配器。无模型实测确认它拒绝 `control_request` / `control_response`（退出码 2）；准备界面说明权限答复、阶段切换和取消回执的缺口。复现脚本为 `Scripts/tests/probe_agy_control.py`。
- 自定义 ACP 能创建会话，但缺少经过验证的阶段控制契约时不开启 Loop。任意 Agent 可进入同一准备流程，不等于任意 CLI 已能被完整控制。
- ACP 工具完成事件不等于完整、可信的退出码和代码基线。Claude/Codex 通过公共检查工具取得实际证据；直接使用 Agent 原生 shell 的结果仍未全面适配，没有可核验 evidence_id 时只能记为“结果未知”，未运行的检查记为“未执行”。
- 用户自有扩展、后台命令、子任务、提供方权限故障和恢复等边界仍需专项验证。已确认的模式与正常协议控制不构成任意扩展的文件系统隔离证明。
- Grok TUI 兼容路径仍在应用启动时准备自有插件；新 ACP 适配器按需准备。原 TUI 同一 PTY 换会话仍要求新 Tile。

下一阶段验证公共检查在真实模型回合中的行为，补各 Agent 自有后台工作控制，并选择 agy 的可控接入方式，再扩多步依赖及问题传播。不能靠放宽就绪门槛掩盖这些缺口。

## 公共检查执行与 agy 控制探测（2026-10-15 后续实现）

各 ACP 实现的 `tool_call_update` 不一定包含命令开始前的基线和真实退出码。因此增加公共 `mosaic_loop_run_check`，供受控会话在用户批准实施、记录 Code 后使用。该工具携带 task/run/check ID、具体命令和要证明的行为；Mosaic 在同一 Agent Tile 展示命令、固定目录和超时，请用户逐次确认。批准后再次检查会话、回合、代码版本和 Loop 开关，再启动自己的进程。确认检查命令不等于批准下一步。

命令运行在任务固定目录，输出有大小上限、运行有期限。Mosaic 记录操作系统退出状态、运行前后代码指纹；有信号、取消、超时、残留后台进程或代码变化时都不标为通过。关闭 Loop、断线、关闭 Tile 时取消该会话的检查进程组。重复 check ID 复用同一次执行，不能在网络重试时再次运行。晚到结果保留于原尝试，不推进任务、不恢复许可。命令成功只证明这条命令在这版代码上退出成功，其行为解释仍由开发者核对。

此路径只对已验证并由 Mosaic 持有的受控会话开放，Grok 原生 TUI 继续使用现有命令事件证据。它不是任意 shell 的隔离沙盒；显式脱离进程组的 daemon 不在当前支持范围内。尚未通过界面/真实模型验收前不宣称跨 Agent 完整闭环已验证。

验证记录：141 项定向 Swift 测试通过，包含公共检查的 6 种状态场景和进程组清理测试；Debug 构建通过。真实 Claude/Codex/Grok 的 ACP 创建会话、MCP 发现与心跳复测通过。构建后的 MCP helper 已验证 9 秒检查等待期间心跳仍持续，避免原 8 秒 socket 期限提前断开；检查调用的桥接等待上限为 13 分钟（批准最多 2 分钟、执行最多 10 分钟及收尾余量）。

agy 1.2.9 的流式 CLI 明确拒绝 `control_request` / `control_response`，没有会话内权限答复和模式切换协议；关闭 stdin 要等待当前回合完成，不能作为取消回执。本机无模型探测已复现协议拒绝行为，不以传输可读写代替 Loop 就绪。[Headless 协议](https://www.agy.dev/docs/cli/headless/)。官方 SDK 有策略回调，但使用 Gemini API key / Vertex 认证，不能静默替换用户现有 CLI 登录；作为独立接入方式留待完整验证。[SDK](https://www.agy.dev/docs/sdk/overview)。
