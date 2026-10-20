# Task Loop 剩余工作计划

2026-10-17 · 基线 `5f0b1f5`，分支 `ai-development-loop`。

## 2026-10-20 消息列表转向后的工作顺序

当前正在构建 message list UI。后续流程按 [消息列表与版本反馈流程规划](Mosaic-Task-Loop-Message-Flow-Plan.md) 推进：UI 交付盘点 → 统一记录与版本 → 局部反馈闭环 → 跨步骤改版 → 恢复与完成 → 真实产品验收。决策模型在基础 Task Loop 完成后作为独立扩展，先提供建议，不作为前置依赖。本次仅整理规划，不启动代码实施或重启应用。

下方 10 月 19 日及更早的状态保留为实现与验证历史，其中“UI 仍暂停”等表述属于当时边界，不覆盖当前 UI 工作。实施前结合实际交付重新盘点，复用已完成能力。

## 2026-10-19 · 当前推进边界

以下优先级更新当前工作顺序；后文 Phase 状态保留为 10 月 17 日的记录。

- **本步完成：范围扩充命令场景通过。** 记录 C/D → 采用新范围 → 追加两步工作 → 读取同一 task 的最新上下文；旧步骤、tile ID、attempt 和 acceptance 保留，新步骤尚未覆盖，`finish` 被拒绝。设计契约见 [持续演进的任务](Mosaic-AI-Development-Loop-Proposal.md#131-持续演进的任务2026-10-19)。
  证据：`LoopScopeTests` 与 `LoopCommandFlowTests` 的范围扩充场景（真实 git 与进程）通过；原有的两步修改 Goal 命令测试也恢复通过。
- **本步完成：追加工作的实施与验收覆盖。** 两个追加步骤分别 start、记录真实 change/check、accept；第一项验收通过后仍保持未覆盖，第二项通过后 `hasUncoveredScope` 才解除，`finish` 成功。旧步骤、attempt、tile ID 和 acceptance 均保留。
  覆盖状态由当前报告和检查推导，不信任可能过期的持久标志；修改 Goal 或使追加步骤过期后，已覆盖项会重新变为未覆盖。
  证据：`LoopScopeTests`（5 项）与 `LoopCommandFlowTests`（同一场景延伸到 `finish`）通过。
- **本步完成：完成后发现 E、显式重开与再次完成。** 完成记录保存当时的 Goal、验收、计划版本、范围快照和每一步的 acceptance；已完成后不能直接记录发现，必须先 `reopen` 并给出原因。重开保留旧完成记录和生成新 attempt 的能力，但不自动派发 Agent。记录 E、采用并追加工作后，新验收未覆盖时 `finish` 再次被拒绝；实施并接受 E 后第二次完成成功，旧完成记录原样保留。
  证据：`LoopScopeTests`（6 项，含重开与历史保留）与 `LoopCommandFlowTests`（命令级 E 场景，真实 git 与进程）通过。
- **下一步：真实 Agent 会话与 UI 复核。** 用真实 Claude / Codex / Grok / agy 会话走同一范围扩充与重开场景；重启 Debug App 后用 `Scripts/loop` 复核 CLI；UI 仍暂停。

共享上下文、版本失效和命令桥接已有命令级证据。真实 App 内的 CLI 尚未复核：当前运行的 Mosaic Debug 进程早于本轮命令加入，`loop.context` 在旧进程上返回 unknown command；需要重启 App 后才能用 `Scripts/loop` 走同一场景。UI 与离线视觉稿本轮不修改。

另有已知失败：`LoopFeedbackTests.repairReportCanBeRefinedWithoutLosingItsScope` 仍在“修复报告再次修正”流程失败（首个断言即未进入下一步）。它属于修复上下文，不在本轮范围扩充场景内。`ManagedAgentFlowTests` 单独运行通过，但与多个真实进程测试并行时可能因等待超时而失败；测试隔离仍待整理。

执行状态：

- **Phase 1 已完成**：sticky 页头、表格横向滚动、安全链接、代码复制、Key 步骤、快照清理。
- **Phase 2 进行中**：`loop_tasks` SQLite 最新快照、`loop_task_events` 追加事件、legacy JSON 一次性迁移、schema-migration 基线、单条 upsert、房间替换、重开测试已完成。`loop.history` 可读事件。独立任务服务、晚到事件归属、读取投影和并发压力测试仍需继续。
- **Phase 4 部分完成**：HTML 右栏显示有效依赖边（计划 / 用户修正），带 `aria-label`；修复尝试与后续步骤文件重叠时会显示警告，但还没有自动合并；画布上的拖线编辑和批量复检仍未实现。
- **Phase 5 部分完成**：HTML 步骤、复制按钮和 WebView 有辅助功能标签；真实 VoiceOver、浅色模式、字号/密度和 UI 自动化仍未验收。
- **Phase 3 尚未开始**：它需要真实 Claude / Codex / Grok / agy 会话、权限回执和停止协议验证，不能用本地单元测试代替。

这份计划把剩余工作分成可验收的阶段。原则是先把“用户看到的阅读面”和“用户可以表达的意图”补齐，再处理需要替换原型存储和真实适配器的部分。每个阶段结束时都必须有定向测试、Debug 构建或真实会话证据。

## 当前已经成立

- 规划、开始、单步实施、代码记录、检查记录和接受。
- 发现记录、范围采用、追加工作及验收覆盖（命令层；真实 Agent 未验证）。
- 完成记录、显式重开与同一主题的再次完成（命令层；旧完成记录保留）。
- 用户问题记录、影响传播、带已知问题继续。
- 独立修复上下文、当前代码补修、受影响复检、取消。
- 显式依赖、串行假设、依赖修正和影响重算。
- 原生 Markdown 阅读层；最大化 Doc / Code / Verification 使用 HTML 阅读面。
- V3 开放式 workspace：serif 标题与 Goal、左侧 Plan rail、右侧上下文栏。

## Phase 1 · 阅读面与 Key（本轮执行）

目标是让 V3 不只是一个静态好看的页面，而是能长期阅读、能标记重点、能在真实窗口里稳定使用。

### 1. 长文档阅读

- 页头在滚动时保持可见；Plan rail 和上下文栏的 sticky 偏移跟随页头高度。
- 表格允许独立横向滚动，不把正文列撑宽。
- 正文链接点击通过 Swift 打开；只允许 `http` / `https`，拒绝其他 scheme。
- 代码块和 diff 提供复制按钮；复制仍由 Swift 写入系统剪贴板。
- HTML 交互只做只读路由；Accept / Redo / Report / Dependencies / Key 仍由 AppKit 校验和执行。

验收：

- HTML 渲染测试覆盖 sticky 变量、表格滚动容器和链接安全策略。
- Debug 构建通过；最大化 Doc 截图检查页头、Plan rail 和上下文栏。

### 2. Key 步骤

- `LoopPlanStep` 增加 `isKey` 与 `keyReason`，旧存档默认 `false` / `nil`。
- 计划工具可选提供 `key_steps` 与 `key_reason`；引用必须是当前步骤的 1-based 编号。
- 用户可以右键步骤标记/取消 Key，并填写理由；修正绑定当前计划版本，旧计划显示自己的标记。
- Key 不是 gate，不改变执行、检查、接受或依赖影响。
- Doc、HTML Plan rail 和 `loop.list` 调试输出显示 Key 与理由。

验收：

- 核心测试覆盖计划 Key、用户修正、旧计划不继承、取消 Key。
- HTML 测试覆盖 Key chip 与理由。
- Debug 构建通过；Demo fixture 中第二步显示 Key。

### 3. 清理

- 修正 `TaskLoopSnapshotTests` 里遗留的中文 expected 字符串。
- 更新阅读设计文档和提案的“仍未实现”列表。

## Phase 2 · 持久化与重启恢复

这是下一个真正的门槛，不能在 Phase 1 里假装完成。

### Phase 2 数据层设计

当前实现采用“最新快照 + 追加事件”的两层结构，先把崩溃恢复和审计边界做可靠，再拆查询投影。这样避免为了拆表而复制两套事实来源。

#### 表

- `loop_tasks`
  - 一行一个任务，保存最新 `LoopTask` JSON payload。
  - `id`、`roomID`、`position`、`updatedAt`。
  - 读取时按 `roomID, position, updatedAt, id` 排序。
- `loop_task_events`
  - 追加写入，不覆盖。
  - `sequence` 自增主键、`taskID`、`roomID`、`createdAt`、`reason`、`phase`、`payload`。
  - 每次真实状态变化写一条；相同 payload 的重复保存不写新事件。
  - 用于审计、重启后解释状态、后续晚到事件归属。
- 后续可选投影表：`loop_revisions`、`loop_steps`、`loop_attempts`、`loop_checks`、`loop_issues`、`loop_edits`。它们只能作为读取投影，不能成为第二个事实来源。

#### 写路径

1. 在一个 SQLite 写事务里读取现有 `loop_tasks` payload。
2. 如果 payload 相同，直接返回，不产生事件。
3. 计算房间内位置；upsert `loop_tasks`。
4. 追加 `loop_task_events`，记录 reason、phase 和完整 payload。
5. 事务提交后才发布到 UI；失败时调用方抛错，不显示成功。

#### 迁移

- 新表创建后，首次 live 读取/写入时检查 `loop_tasks` 是否为空。
- 空表时读取 legacy `loop-tasks.json`，逐条插入最新快照，并追加 `legacy-migration` 事件。
- 迁移和首次写入在同一个事务里；重复运行不会重复导入。
- 旧 JSON 保留只读，不删除；删除要单独做，且必须先确认 SQLite 已有完整数据。

#### 恢复与失败边界

- 应用重启只读最新快照，不重放事件，不重新派发动作。
- 事件顺序不代表新的执行许可；许可仍由任务状态和连接状态校验。
- 晚到检查结果仍写回原 attempt；事件只记录变化，不改变归属。
- 如果最新快照和事件原子提交失败，数据库保持旧状态；界面不能显示新状态。
- 同一任务并发保存时，SQLite 串行化写入；后写覆盖最新快照，但两条事件都保留。

#### 验收

- `[x]` 最新快照、房间隔离、重开测试。
- `[x]` 单条 upsert / 房间 replace。
- `[x]` 相同 payload 不产生重复事件。
- `[x]` 每次真实变化产生一条事件，顺序稳定。
- `[x]` legacy JSON 迁移只导入一次；首次迁移也写事件。
- `[ ]` 写失败不更新 UI；并发保存不丢事件（事务已保证，压力测试未做）。
- `[ ]` 重启后不重放事件；晚到结果仍属于原 attempt。
- `[ ]` 更细的读取投影（按步骤、检查、问题查询）。

验收：

- 旧存档迁移后内容一致。
- 重启恢复测试覆盖 active repair、pending recheck、unresolved issue 和旧计划阅读。
- 保存失败时不显示成功，不丢执行事实。

## Phase 3 · 适配器与停止协议

- 补齐 Claude、Codex、Grok、agy 的能力矩阵：输入拦截、工具事件、检查证据、暂停回执。
- agy 流式薄适配器；未知 ACP 必须声明阶段控制能力，不能默认 Loop 就绪。
- 原始输入可靠留存和重投。
- 后台工具、子任务和进程的停止协议；没有回执时显示执行未知，不假装已停止。
- 真实会话验证与协议测试分开报告。

验收：

- 每个适配器都有同一套契约测试。
- 关闭、断线、进程异常和晚到结果的人工验收记录。
- 不支持的 Agent 明确显示未就绪。

## Phase 4 · 修复冲突、批量复检与依赖图

- [x] 修复与后续步骤文件重叠警告；不自动 reset，也不宣称已合并。
- [ ] 提供可预览的合并/整合建议。
- 批量复检交互；逐个结果显示，不把批量命令当成一个通过。
- 画布依赖图编辑或至少可视化；Doc 修正仍是当前入口。
- 计划反馈区分解释、问题、替代方案和新目标。

验收：

- 修复冲突场景有可复现 fixture 和人工验收。
- 批量复检的晚到、失败、取消和部分成功都有测试。
- 依赖图修改不绕过现有领域校验。

## Phase 5 · 真实端到端验收

- 真实模型会话走完规划 → 开始 → 问题 → 修复 → 复检 → 恢复。
- 关闭/停止/断线/重启。
- UI 自动化：Plan 点击、右键、Esc、最大化与 focused 切换。
- 阅读面：浅色模式、字号/密度、VoiceOver、查找、代码复制、语法高亮。

验收：

- 不只用状态测试代替人工验收。
- 每个结论注明证据范围：状态测试、协议测试或真实会话。
