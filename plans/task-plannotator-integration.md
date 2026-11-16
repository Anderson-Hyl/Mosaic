# Mosaic Task · 持续会话与 Plannotator（修订计划）

状态：v2 待批注。用户已确认方向：Task 可以从新 Agent 会话开始；开始讨论后，后续评论、批注和计划版本应继续同一会话。旧版“必须热连接入口终端原会话”的要求由本版替代。尚未实施产品代码。

## 1. 我们要做的体验

1. 用户从现有 Terminal / Agent Tile 选择 **Start Task**，给出目标和必要约束。
2. 默认可为 Task 建立新会话，不复制入口终端的整段聊天，也不重启或清空入口 Agent。已有上下文确有价值时，再显式选择沿用。
3. **Agent 生成计划；Plannotator 展示计划、接受批注，并提供页面内 Agent 交互。** Plannotator 本身不是计划执行器。
4. 第一次讨论开始后，提问、提交批注、修改计划、再次审查都回到同一 Task 会话。
5. 页面服务结束可以再开一个 URL；Agent 进程退出可以恢复同一 conversation。两者都不应悄悄变成新会话。

Mosaic 只负责会话绑定、来源关联和画布承载，不编排步骤、不替 Agent 执行任务。不新增 Tile kind，不恢复 workflows / recipes / findings。

## 2. 需要固定的身份

| 身份 | 生命周期 |
| --- | --- |
| Task ID | 用户这件事的稳定身份 |
| Task 的 Agent 会话 | 提问、批注、改计划与实现持续使用；一次只允许一个实际执行者 |
| 入口 Tile | 记录任务从哪里发起；不必就是后续 Agent 的所有者 |
| 本次 Review / Web Tile | 一次审查和展示；不是 Agent 会话身份 |
| URL、PTY、进程、连接令牌 | 运行时，可结束、可重建，不写成持久会话身份 |

Task 不能用标题、项目目录、临时 URL 或“最近一个 session”猜身份。恢复必须使用明确的 provider 与 conversation/session ID 或官方恢复定位描述。

持久化沿用 SQLiteData；vendor 转录仍由 Agent 自己保存，不复制进 Mosaic。建议复用稳定的会话 Tile 作为 owner：Task 只保存 `sessionTileID`，provider、已确认的 conversation ID / 恢复定位描述和项目目录仍只存 owner 的会话配置。当前支持的工具可复用 `AgentTileConfiguration`，不在 Task 再复制 sessionID；Pi 的最小持久接线在连续性验证后补齐，不假装现有实现已支持。

入口 Tile 与会话 Tile 可以不同。入口移动、改目录或删除，不应替 Task 换会话；会话 Tile 丢失则明确报错，不自动建一个补位。Agent 自己分配的 ID 不能用 Task UUID 或 Tile UUID 冒充。运行进程、PTY 与连接令牌仍由 runtime 持有。

## 3. Plannotator 现成能力与缺口

已核实的本机基线：Plannotator CLI 0.28.25；Pi 1.5.1，已装 Pi 扩展 0.28.55；Codex CLI 0.166.0。版本不同不等于已证实不兼容，Pi 扩展自带 server；真正的运行组合仍需验证。

- 截图中的 **Agent tab** 会创建自己的 PTY / Agent；现有 `spawned.id` 是 PTY 身份，不是 vendor conversation ID。页面刷新或关 tab 会断开 terminal WebSocket 并清理其 PTY；server 退出也会清理。现有入口没有取得 canonical conversation ID、再按该 ID 恢复的完整契约，因此不能直接当作持续 Task 会话。
- **Ask this session** 是另一种页面内交互。Pi 官方扩展可将问题发到打开页面的同一 Pi 会话；不需要安装 Agent terminal runtime。
- 因此首个验证建议采用 **Task 专属会话 + 页面内 Ask this session**。不是必须继承入口终端；新建的 Task 会话以后就是持续使用的那个会话。
- 不把“旁边有一块终端”当作页面内交互完成，也不把 Ask this session 标成“截图 Agent tab 已嵌入原终端”。

**推荐所有权：Task 会话独立于临时 Review 服务。** Task 引用稳定会话 owner，Agent 宿主持有实际运行会话，页面只是连接它的界面。关闭 Review 不删除 owner。Mosaic 复用现有会话启动/恢复接缝，不因此成为任务执行器或通用 Agent runner。不要每次开审查都由页面再新建 Agent。

若最终必须在截图的 Agent terminal tab 内使用同一会话，需要额外的启动/取得 ID/恢复/停止契约，单列 Plannotator 适配；不能靠隐藏的 JS 注入补上。

## 4. 首个验证：证明会话连续，而不是热连接旧终端

先用 **Pi 官方扩展**跑一个独立测试 Task，收窄到一条真实链路。不先做完整 Task UI、不先铺所有 Agent，也不为验证安装 terminal runtime。

### 验证 A：新会话 → 第二次审查

1. 明确建立一个新测试会话，记录准确 session ID、provider、cwd 和运行版本；只提供目标、约束与必要资料。
2. 由该会话的官方非阻塞入口打开计划审查，不用同步等待的裸 CLI 代替宿主接线。
3. 页面内提问，提交一条批注；核对问题、回答和已提交反馈进入同一会话。
4. Agent 修改计划，再打开第二次 Review。核对会话 ID 不变，页面能接着理解上一轮讨论，没有第二个 Agent 同时写会话。
5. 对纯批准、要求修改分别核对回传。Pi 的 slash annotate 纯批准可能只通知 TUI，不能和可选工具 gate=true / plan submit 的行为混为一谈。

### 验证 B：关闭与恢复

- 只关/重开页面：不结束 Task、不清空 Agent 上下文、不把同源页面当新任务。
- Review server 退出后再开：临时 URL 可以变化，Task 会话身份不变。
- 让 Agent 进程明确结束后，再按准确会话描述恢复；确认旧执行者已结束，才启动新的进程继续同一 conversation。
- 恢复失败、转录缺失或已绑定会话被替换：保留原绑定并显示具体错误，允许用户检查或重试。**不自动创建新会话，不按相同 cwd 找最近会话，不通过复制摘要冒充恢复。** `resume` 命令已发出不等于恢复成功，要由宿主确认会话身份。

允许 Agent 自身压缩上下文；这里保证的是同一 conversation 和可追溯历史，不保证模型每次都把所有历史装进上下文窗口。

### 验证 C：来源与取消

- 页面问题忙时显式等待；不隐式打断其他工作。
- 未提交的批注只是草稿，不自动执行。提交后投到绑定的 Task 会话，不能改投“当前”其他会话。
- 停止问题只停止它自己；关闭审查页不杀 Task Agent。明确的停止 Task Agent 操作与关闭展示分开。

Pi 上游已有原宿主失效后将部分 decision 转投当前会话的 fallback；必须在 Task 接入处失败即停止投递，或关闭对应 review。不能只保存一个 ID 就宣称来源严格不变。

真实模型调用需要明确的测试会话与可用授权；不在用户正在工作的会话里试探，不读认证内容，不自动安装或修改全局设置。本轮先完成修订计划。

## 5. 验证后实施的 Mosaic 薄切片

### 会话绑定

- 建立 Task → 稳定会话 Tile 的关联，owner 配置是会话描述的唯一来源。首版不让多个 Task 共享一个会话 owner。入口 Tile 可与会话 Tile 不同；评论发往 Task 会话，不发回入口旧聊天。
- 活跃时复用唯一执行者。进程结束后显式恢复同一会话，不能一边运行一边 resume。
- 新建 Task 默认不采用现有 `AgentLaunch` 按 cwd 猜最近 Codex 会话的策略；失败不另建会话。
- Pi proof 不等于 Mosaic 已支持所有 provider 的启动/恢复；首个通过后再加 Codex，复用同一 Task 关联而不是复制一套流程。

### Browser Router 与 Web Tile

- 从会话启动前的明确配置取得 `PLANNOTATOR_BROWSER`、准确 app endpoint 与 Task/source 运行时凭据。现有进程不后注入环境、不静默重启。
- 随 app 分发的小 helper 通过生产 MosaicMCP 语义通道通知 app；不使用 DEBUG control socket，不新增远程服务。
- app 校验来源，创建或复用现有 `.web` Tile。临时 URL 不写普通 durable homepage、SQLite、undo 或日志。
- review 页面可替换，Task 会话不可因此替换。正在进行的并发 review 不互相覆盖；同一会话的已提交反馈按宿主的串行机制处理，不让 Mosaic 发明调度器。
- 已绑定 Task 会话的页面不能另外启用未绑定的 Agent terminal Start。若上游没有正式开关，将其列为窄适配，不靠 DOM 隐藏来冒充单一会话保证。

### 布局与生命周期

- 新页优先放会话 Tile 右侧，其次右下/附近空位；不移动用户已有 Tile。
- 默认尺寸暂沿用讨论值 **880 × 620 逻辑点，间距 28**，待视觉验收；普通 Web 默认值不变。
- 保留显式 workspaceID，不从位置推导归属。空位搜索最后仍校验不重叠。
- 首版不自动换房、fit/pan或抢键盘焦点。用户主动查看才导航。
- 页面失联保留来源与布局，标为不可用；不判 Task 完成、不自动隐藏、不重开过期 localhost URL。

### 页面权限

- 保留真实 HTTP origin、必要 JavaScript、同源 API/SSE/WebSocket；不把网页复制成 file URL。
- 审查页与普通浏览网页隔离数据存储；不向 HTML 注入 Mosaic MCP 凭据、原生执行或任意 PTY 控制接口。
- 本地界面中的 Agent 仍可能调用模型、修改工作区。首次启用与依赖安装必须明确，不把页面当只读聊天沙箱。

## 6. Codex 与截图 Agent tab 怎么排期

- **Codex**：不再要求接入口旧 TUI。可为 Task 选择新的受控会话，但仍需准确 ID、单一执行者、非阻塞审查和页面问答桥。现有 shared daemon 提供技术接点，Plannotator 尚需正式 Codex host 适配；这不是直接配置就已完成。
- **截图 Agent terminal tab**：若选择由它承载 Task Agent，必须先补“首次返回会话描述、后续按原 ID继续、停止/退出不丢绑定”的接口，再做第二条实现。仅安装 runtime 不够。
- 不同时实现两套 Agent 所有权。先用官方原生路径验证持续会话，再决定是否值得把完整终端也放进页面。

## 7. 验收与范围

首版会话验收不是“页面打开”，而是：

**新建 Task 会话 → 页面提问/批注 → 改计划 → 再次审查 → 关闭/恢复后继续同一 conversation。**

记录可核对的会话身份和真实运行结果；没有跑过的生命周期不标通过。恢复失败、来源已替换、并发与取消归属至少各测一项。

再验 Mosaic 来源准确、普通 web homepage 不变、URL 不进持久化、无重叠、不抢视口和焦点。

本轮不做步骤编排、自动重试、模型路由、通用 Artifact 托管、Inbox、历史快照或新 Tile kind。未确定的 provider 接口不以兼容层或隐式 fallback 补上。

## 本次批注重点

1. 默认允许新建 Task 会话；入口旧聊天不必继承。
2. 讨论开始后固定同一 conversation；Review 页面与进程只是可替换的载体。
3. 先用 Pi 的页面内问答验证连续性；完整 Agent terminal tab 的持续会话作为独立适配，不混称已完成。
4. 会话失效不换人、不新开、不转投当前会话；用户明确选择重新开始时才建立新绑定。

## 证据

- 当前 Mosaic：`AgentTile.swift`、`TerminalSessionStore.swift`、`WebSessionStore.swift`、`AppFeature.swift`、`Records.swift`。
- [Plannotator SessionBridge v0.28.25](https://github.com/backnotprop/plannotator/blob/v0.28.25/packages/ai/session-bridge.ts)
- [Pi 官方原会话桥](https://github.com/backnotprop/plannotator/blob/v0.28.55/apps/pi-extension/pi-session-bridge.ts)
- [Agent terminal sidecar](https://github.com/backnotprop/plannotator/blob/v0.28.25/packages/server/agent-terminal-node-sidecar.mjs)
- [Agent terminal 生命周期设计](https://github.com/backnotprop/plannotator/blob/v0.28.25/adr/implementation/annotate-agent-terminal-recap.md)
- 上一轮原会话调查：`plans/task-plannotator-original-session-feasibility.md`；其中“热连接入口会话”的产品前提已被本版替代，协议事实仍可参考。
