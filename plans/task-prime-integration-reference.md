# Mosaic Task · 借鉴本机 Prime Agent / Plannotator 接入

2026-11-12。只读核实既有实现；未修改 Prime/Plannotator、配置或产品源码，未启动或附着会话、未运行测试。此文补充正在审阅的 Task v2，不把既有测试记录当作本次重新验证。

## 归属：这是 Mosaic 的能力

用户已明确：借鉴 Prime 的实现，但持续会话、计划交互与产物承载是 **Mosaic Task 的产品能力**，不是给 Prime 或某个 Agent 增加功能。

- Mosaic 定义 Task、会话绑定、Review 关联、页面生命周期和用户操作；Agent 仍负责实际执行与自身 conversation 存储。
- 核心模型使用 provider 与该 provider 的明确会话引用，不把 Prime UUID、daemon 或 `plannotator-prime` 路径写成通用前提。
- 具体 Agent 通过小的接入层提供可验证的创建/连接/恢复及反馈能力。缺少能力时明确显示限制，不静默换会话或假装其他 Agent 已支持。
- 可以用 Prime 做首个技术验证，但交付与验收按 Mosaic Task 的行为定义，不按某个 Agent 的安装状态定义产品，也不因此先造通用插件平台。

## 结论

**本机 `plannotator-prime`** 可作为持续会话接入的首个参考样本，而不是 Mosaic 的产品依赖。它在截图对应的 Agent terminal 面板中提供对**明确 Prime durable session UUID**的附着路径；值得借鉴的是“稳定会话与可断开的页面客户端分离”，不是把 Prime 专属实现直接移入 Mosaic 核心。

这是本机的 Plannotator **本地扩展分支**，不是普通 `plannotator` 二进制的上游现成功能。当前独立命令与原命令并存；源码在 `/Users/anderson/.local/share/plannotator-prime/source`，分支 `feature/prime-agent-attach`，改动未提交/发布。不能把这台机器的绝对路径当作 Mosaic 的发布依赖。

## 可借鉴的实际链路

```text
Task 的明确会话绑定（Prime durable UUID）
  → plannotator-prime --session <UUID> annotate <plan.md>
  → server 验证目标 saved root session、锁定本机 Prime 可执行文件
  → 页面同源 WebSocket → Node/WebTUI sidecar
  → PTY 中 exec prime-agent attach <UUID>
  → 原 Prime daemon / worker
```

- 新建的是**附着用终端客户端**，不是另一个执行同一 conversation 的 Agent worker。WebTUI PTY ID 与 Prime durable UUID 分开。
- 浏览器不能选择其他 session、命令或可执行文件；原生端只传入已绑定的 UUID，server 生成固定 launch。
- Prime 模式的 Disconnect 不发送 Ctrl+C，只结束 attach 客户端。关页、review server/launcher退出不以停止 Agent worker 为目标。手动在终端输入 Ctrl+C 仍会中断实际工作，不能把它说成只读镜像。
- 同一 Markdown 文件修改由 watcher更新当前页面，连续改计划不必每次重开 server。
- 终端 ready 后，页面的 Ask/批注通过嵌入终端输入到所选 session；这不是新的 `Ask this session` provider。未 ready 或发送失败仍可能走普通 annotate 结果路径，Task 必须单独规定回传去向和失败提示，不能宣称已有严格投递确认协议。
- 审批与聊天分开。聊天里说 approved、发批注不等于审批；结果附带精确计划 snapshot（path/hash/text），避免批准了旧版却实施新版。
- 默认本地 loopback、禁止 remote/Tailscale、关闭 share；过滤内部 kernel/worker 环境，不把私有环境和凭据传给页面。

## 对 Mosaic 计划的具体影响

1. **继续沿用已确认的产品方向**：Task 首次允许创建新会话，之后保存精确 durable UUID，页面只连接它。不再把入口旧终端的热 attach 作为门槛。
2. 第一条验证可选 Prime：建立专属测试 session C → 页面附着 C → 评论/批注 → 同页修改计划 → Disconnect/重接 C → 新 review再附着 C。记录相同 durable UUID和worker，不用PTY UUID或URL证明连续性。
3. 启动新 Task session、持久化绑定以及 app/worker退出后的恢复仍需独立验证。现有 launcher只接受已存在的 root session；它本身不创建Task或新conversation。worker不在时attach的恢复/拒绝语义未由本轮运行证明，失败不能静默换session。
4. Mosaic负责提供精确session、项目、plan路径和Browser Router；WKWebView承载现有HTTP/WS页面。优先复用该明确接口，不重写Plannotator文档UI，也不新增JS→原生任意执行桥。
5. Prime worker由Prime daemon管理。Mosaic会话Tile和Web内终端若都附着它，只是多个客户端；输入、resize、并发问题仍须实测，不宣称两个客户端天然具备排他的输入权。
6. 不直接以本机源码绝对路径发版。选择固定版本的独立adapter/上游扩展方案；不覆盖普通 `plannotator`，不自动升级/安装依赖，也不提前铺全部Agent provider。

## 已有验证记录与未验证项

本地 `integration-receipt.json` 记录了独立canary：attach/disconnect/reattach、worker断连后继续、terminal反馈输入、同页文件修订、过期审批拒绝与snapshot输出。另列多组focused tests/typecheck/UI builds通过。**这些是既有记录，未在本轮重跑。** receipt的 `actual_plan_approved` 为false，不能说某个真实业务计划已获批。

本轮直接读到的代码支持上述attach/disconnect设计；仍未验证 Mosaic WKWebView、Task创建、持久绑定、worker/app退出恢复、反馈exactly-once或多客户端输入/resize所有权。不能把本机canary等同Mosaic闭环已完成。

## 本地证据

- `~/.local/bin/plannotator-prime`
- `~/.local/share/plannotator-prime/source/docs/prime-agent.md`
- `scripts/plannotator-prime.ts`
- `packages/server/agent-terminal.ts`
- `packages/server/agent-terminal-node-sidecar.mjs`
- `packages/editor/components/AnnotateAgentTerminalPanel.tsx`
- `~/.local/share/plannotator-prime/integration-receipt.json`
- 本机 `prime-agent help attach`：`prime-agent attach <agent>`，附着交互UI。
