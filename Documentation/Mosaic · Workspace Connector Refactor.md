# Mosaic · Workspace Hub Refactor

> **2026-09-06 接续入口：[Workspace Hub v3 会话交接](<Mosaic · Handoff · Workspace Hub v3 会话交接.md>)。**
> 本文保留原阶段路线；单侧梳、正面列归位等旧显示/手势结论已被圆形 Hub、直接连线和自由几何原则更新。不要按历史“Decided”状态恢复冲突行为。v3 尚未实现。

| 字段 | 值 |
| --- | --- |
| 日期 | 2026-09-02 · 更新 2026-09-03 |
| 状态 | Decided · … S6 已提交（见 Handoff S6）；S7 Attention + 首轮 hub chrome 已提交（见 Handoff S7，评审 PASS）；**下一阶段：hub 显示对齐**（单侧梳端口 + 卡片对照 Hub 形态设计图；S 曲线保持） |
| 主要输入 | Design/Redesign/Workspace Redesign.html；Design/Redesign/Workspace Hub 形态.html（2026-09-03 形态与交互讨论稿）；代码核对；本机 Mosaic / Mosaic Debug 库的只读统计 |
| 术语 | Workspace 是持久概念，名字不变；画布节点叫 hub，线叫 wire，端点叫 port，整束在代码内部叫 harness |
| 文件名 | 保留 Workspace Connector Refactor.md 不改，.agent/current/plan.md 按此路径引用本文 |
| 范围 | Workspace 语义、数据、画布交互、线束渲染、上下文解析、MCP 与迁移 |
| 非授权项 | 本文不授权修改产品代码；实现以重新生成的 .agent 计划与各阶段 PR 为准 |

---

## 结论

这次改造不是把 Workspace 的矩形皮肤换成一个图标，而是一次领域语义迁移：

- 旧语义：Workspace 是画布上的几何区域；tile 中心落在区域里便属于它。
- 新语义：Workspace 是一个显式的项目上下文；hub 是它在画布上的锚点，wire 是 tile 与 Workspace 关系的可视化。

推荐将 tiles.workspaceID 升格为唯一真相。tile 的位置、大小、层级与 Workspace 归属彼此独立；hub 和 wire 只投影关系，不反向推导关系。这样才能真正兑现设计稿中的三条核心承诺：

1. 插入或拔出不移动、不缩放 tile。
2. 移动 tile 不会意外改变上下文。
3. 连接关系可被数据库、sidebar、目录解析、undo 和 agent API 一致理解。

命名上不改 Workspace。用户理解的 Workspace 一直是“一组 tile 共享的项目上下文”，变的只是归属的表达方式和画布上的样子；改名会牵动 workspaces 表、mosaic_*_workspace 工具、sidebar 文案和测试，换不来新的理解。画布上的节点叫 hub，不叫 connector：在 FigJam、Miro、draw.io 里 connector 一律指两个图形之间的线，“drag the connector”会分不清是拖节点还是拖线；hub 只有“多根线汇聚的中心”一个读法，也不暗示电流方向。也不叫 adapter：adapter 的含义是接口转换，这个节点不转换任何东西，它是 tile 接上去以后继承上下文的源头。将来若要给概念改名，唯一值得考虑的是 Project，但它和 Room 的边界绑在一起，应与决策门第 7 项一起决定。

当前数据库已经有可空的 tiles.workspaceID，因此不需要新建多对多关系表。真正的缺口是：画布模型加载时丢掉该字段，保存时又根据矩形几何重算它。第一阶段应先修正这条数据链，再替换视觉和手势。

---

## 真实用法与成功标准

2026-09-02 对本机两个库做了只读统计：

| 库 | Room | Workspace | Tile | 挂在 Workspace 里的 tile |
| --- | --- | --- | --- | --- |
| Mosaic | 6 | 2 | 2 | 0 |
| Mosaic Debug | 1 | 0 | 6 | 0 |

正式库里的 Room 分别指向 Mosaic 主检出、STTiOS 主检出与它的两个 worktree，以及用户主目录；两个 Workspace 指向 Mosaic 的主检出和 room-music worktree，建于 8 月 13 日至 14 日，此后一直为空。也就是说“一个 Room 里放多个 worktree Workspace”被试过又放弃了，后来的 STTiOS worktree 改成了一个 worktree 一个 Room。这正是设计稿 2a 诊断的问题在真实数据里的样子。

由此定 v1 的成功标准：下一次并行开两个 worktree 时，愿意用一个 Room 加两个 hub，而不是两个 Room。每个 hub 挂自己的 Agent、Terminal、Git、Files，hub 的 waiting 聚合和琥珀线指出哪个 worktree 的 agent 在等你。密度 fixture 因此先做这个场景：3 个 hub、12 张 tile；8 个 Workspace 50 张 tile 的场景留到 S10 验证，不再作为进入代码的阻断项。

分支状态：workspace-refactor 与 main 完全相同，只有本文和设计稿两个未跟踪文件，没有任何 hub 相关代码。

---

## 目标体验

### 已由设计方向确定

- Workspace 不再占据一块背景矩形，不再拥有可调整尺寸的边界。
- 每个成员 tile 有且只有一根线连到一个 hub。
- hub 可独立拖动；成员 tile 原地不动。
- tile 可移动到画布任何地方，线随之更新，归属不改变。
- 从 hub 的空端口拖到 tile，表示加入；从 tile 端口拔出，表示离开。
- hub 展开时承载 Workspace 名称、目录、摘要、成员数、聚合状态与快捷创建入口。
- 点击 hub 是聚焦和高亮，不是重排：相机适配 hub 与成员 tile 的并集，相关线束增强，其他内容降噪。
- 点击 hub 或使用独立的 Cmd-Shift-digit Workspace 快捷键进入该聚焦状态。
- Esc 收起 hub；tile 的 frame 始终不变。
- waiting tile 的线用现有 attention amber 强调；普通线使用 Workspace accent。

### 本方案建议固定的语义

| 项目 | 建议 |
| --- | --- |
| 归属基数 | 一个 tile 最多属于一个 Workspace；nil 表示 free tile |
| Room 边界 | hub 与成员 tile 必须在同一 Room；不允许跨 Room 连线 |
| 默认状态 | 打开 Room 后 hub 默认收起；展开状态不持久化 |
| 持久状态 | Workspace 信息、hub 世界坐标、shortcutDigit、tile.workspaceID |
| runtime 状态 | hover、正在接线、展开、高亮、wire 路径缓存、聚合 attention |
| undo | 创建/删除 Workspace、移动 hub、连接/断开/换接均可撤销 |
| 不进 undo | hover、展开/收起、相机动画、waiting/running/succeeded/failed |
| 连接的含义 | 改变项目上下文归属，不代表 tile 位置或内容的物理移动 |
| Workspace 全屏 | 由“线束聚焦”取代；不保留区域投影和自动重排语义 |
| Layout / wallpaper | 从 hub v1 的产品面移除；旧列暂留作迁移与回退材料 |

多重 Workspace 归属不进入 v1。它会把现有可空外键升级成图关系，令目录继承、删除、sidebar、MCP 和连接端口同时变复杂，而当前设计的一根线和一个 tile 端口也明确暗示单归属。

---

## Room、Workspace 与 tile 的新边界

| 对象 | 回答的问题 | 是否持久化 | 是否拥有空间 |
| --- | --- | --- | --- |
| Room | 我在哪块长期画布里？ | 是 | 拥有整张 canvas、viewport、背景和恢复入口 |
| Workspace | 这些 tile 共享哪个项目上下文？ | 是 | 只拥有 hub 锚点，不拥有矩形区域 |
| Tile | 我是什么内容，放在哪里？ | 是 | 拥有自己的 frame 和 z-order |
| Wire | 我属于哪个 Workspace？ | 否，派生 | 没有独立身份；由 workspaceID 和两个端点计算 |
| Attention | 现在谁在运行、等待或刚完成？ | 否 | 只改变 wire/hub 的呈现 |

Room directory 暂时继续作为 free tile 的回退目录。Workspace directory 只覆盖显式成员。这样先消除几何歧义，不把仍在 Decisions & Open Questions 中的 Room/Workspace 产品边界顺带伪装成已解决。

目标数据流：

    SQLite
      workspaces.anchorX / anchorY
      tiles.workspaceID
                │
                ▼
    RoomSnapshot → CanvasFeature.State
                │
        ┌───────┼───────────┬────────────┐
        ▼       ▼           ▼            ▼
      AppKit  directory   sidebar      MCP read
      harness resolver    counts       / writes
        ▲
        │ runtime-only
    TileAttentionStore

这条链上不存在“根据 tile frame 猜 workspaceID”的步骤。

---

## 当前实现与目标之间的断层

### 数据层已有关系，但没有贯穿

- MosaicPersistence/Records.swift:209 中 Tile 已有 workspaceID，可空外键指向 Workspace，列注释仍写着“derived from geometry”。
- Tile.canvasNode（Records.swift:282）没有把 workspaceID 带入 CanvasNode；CanvasNode 也没有 zIndex，绘制顺序是数组顺序。
- RoomStore.persistCanvas（RoomStore.swift:156）每次保存都会调用 region(containing:) 按 tile 中心重新计算 owner。
- RoomOutline.readOutline（RoomOutline.swift:713）直接按数据库 workspaceID 统计，而 AppFeature.outlineWithLiveCounts（AppFeature.swift:506）又对已加载 Room 按几何覆盖一次。画布与 sidebar 在一次保存窗口内确实采用不同真相。
- undo memento 只含 nodes 与 workspaces，CanvasNode 没有 workspaceID，所以今天的 undo 只能通过恢复几何来恢复归属；创建 Workspace 目前被 isUndoableEdit 明确排除（AppFeature.swift:2422）。

region(containing:) 在产品代码里有 24 处调用，分布在 RoomStore、InfiniteCanvasNSView、CanvasFeature、CanvasWorkspaceViewController、AppFeature、SidebarViewController、MosaicRootViewController 和 MosaicAgentServer；另有约 10 处直接调用 region.contains(...)，在 CanvasFeature、InfiniteCanvasNSView、AppFeature 的删除路径和 mosaic_delete_workspace 里。S9 全仓搜索时两种写法都要搜。

因此应先让 CanvasNode 携带 workspaceID，并让 load、memento、persist、outline、MCP 和目录解析都读取同一字段。

### Workspace 当前是彻底的 Region 模型

CanvasWorkspaceRegion 本身只有 frame 和 contains(tileFrame)（CanvasModels.swift:233），类型注释明说“Membership is geometric”。围绕它的几何语义散落在：

- WorkspaceLayout 的 slot 计算与 drop 吸附；
- InfiniteCanvasNSView 的 resize、move、hit-test、title band、⌘-拖画框与 fullscreen 投影；
- accent 与 wallpaper 的 plate 绘制；
- open-space、创建、删除和相机 fit 的几何基础。

CanvasFeature、AppFeature、InfiniteCanvasNSView、CanvasWorkspaceViewController、RoomStore 与 MosaicAgentServer 都直接依赖这些几何语义。此外还有四处硬依赖几何归属，原稿遗漏：SidebarViewController.swift:321 的 free tile 高亮；SceneDiff.swift:102 把 Workspace“移动”定义为 frame 变化；GitPlacement.swift:15 与 GitNodeView.swift:465 的 Git 容器解析；MosaicControl/UIDriver.swift:299 供 tour 使用的最大化命中点。不能只替换 redrawRegions，否则目录、删除、undo、MCP 和 fullscreen 仍会暗中按矩形工作。

### 现有 attention 边界可以复用

TileAttentionStore 已经是 app 级 runtime store，状态不进 SQLite、不进 undo，waiting 只来自 BEL、MCP 或其他明确信号。新线束只读取它：

- 普通成员线：Workspace accent。
- waiting 成员线：attention amber，并辅以粗细或端点形状，不能只靠颜色。
- hub 聚合：成员总数、waiting 数量；running 不冒充 waiting。

不得为线束增加第二套状态机，也不得开启 silent heuristic。

### 其他核对结果

- 多选只有 shift-click。⌘-拖是画 Workspace 框的手势（InfiniteCanvasNSView.swift:995），不存在框选 tile 的 marquee。
- 文件夹拖入画布会变成 Files tile（CanvasFileDrop.swift:148），不存在 folder → Workspace 的意图。
- JumpPaletteDestination 只有 tile、elsewhere、room、action 四类（JumpPalette.swift:19），⌘K 今天不提供 Workspace 入口。
- 只有 tile 有 shortcutDigit；Workspace 快捷键是全新字段。⌘⇧1…9 与 ⌘G 均未被任何菜单或事件 monitor 绑定。
- mosaic_update_workspace 没有 wallpaper 参数（MosaicAgentServer.swift:800）；wallpaper 只能从 region 菜单改。
- TileDirectory.inherited(workspace:room:)（FilesTile.swift:64）已经是纯目录解析器。重复的是“这张 tile 属于哪个 Workspace”这一步，而 MosaicAgentServer.workingDirectory(for:store:)（MosaicAgentServer.swift:2106）完全绕过了它。
- Region 层故意不按 viewport cull：交互相机用 affine 平移这些层（InfiniteCanvasNSView.swift:2769），settle 时才重画。
- NodeRenderTier 在 MosaicCore（CanvasModels.swift:163），thumbnail 阈值是 zoom < 0.35 或 tile 高度乘 zoom < 48；CanvasFeature 注释里的 0.36 是旧值。
- 当前 schema 为 v9；DEBUG 下 eraseDatabaseOnSchemaChange 为 true（Schema.swift:43），任何 schema 变化都会清空 Debug 库。
- 现有 Worktree… 流程创建带 2+1 布局的 Workspace，并放入 Files、Git 和一个 Agent 或 Terminal。

---

## 领域模型

### CanvasWorkspace

建议用中性的新模型 CanvasWorkspace 取代 CanvasWorkspaceRegion，而不是继续让 Region 名称承载相反语义。

建议字段：

- id
- name
- summary
- directoryPath
- anchor：hub 的世界坐标
- accent
- shortcutDigit：1–9；使用 Cmd-Shift 修饰键，与 tile 的 Cmd-digit 分属两个输入空间
- isFolded：折叠态，持久；成员隐藏但占位

以下字段不属于 hub v1：

- region frame
- layout
- wallpaper

数据库旧列可先保留，但新画布模型和新 UI 不再消费它们。

### CanvasNode

CanvasNode 增加 workspaceID: UUID?，initializer 给 nil 默认值，以降低既有 call site 和测试迁移成本。

必须满足：

- workspaceID 是成员关系唯一来源。
- frame 变化不修改 workspaceID。
- workspaceID 变化不修改 frame。
- Room 迁移时，Workspace 与成员 tile 作为一个原子操作跨 Room；普通 hub 拖动绝不带动 tile。
- 保存前验证 Workspace 与 tile 的 roomID 一致。
- 不加 hidden 字段：隐藏 = 成员 ∧ 所属 Workspace.isFolded ∧ 不在 runtime 的 revealed 集合。断开、换接、删除 Workspace 都自然让 tile 重新可见。

### CanvasWorkspacePresentation

展开卡片中的 branch、dirty count、成员状态等是展示数据，不应塞进持久领域模型。建议在 feature 层组装一个短生命周期 presentation：

- Workspace 静态字段来自 CanvasWorkspace。
- memberIDs 从 CanvasNode.workspaceID 派生。
- waiting/running 等来自 TileAttentionStore。
- Git branch/dirty 只在展开或可见时异步查询并缓存，复用现有 GitInspect 能力。
- 端口顺序（按正面投影位置）、每个端口的灯态（运行、空闲、waiting、已退出、目录未跟上）与 revealedMemberIDs 都是 runtime 展示数据。

Git 信息不进 Workspace 表，也不进入 undo。

---

## 持久化与迁移

### Schema v10 建议

当前最后一条迁移是 v9（Add lobby room），下一条即 v10。DEBUG 下 schema 变化会清空 Debug 库，其中现有 6 张 free tile 会丢失，属预期。正式库里的两个 Workspace 都没有成员，迁移后成为两个空 hub，anchor 落在旧 region 中心。

在 workspaces 追加三个可空列：

- anchorX REAL
- anchorY REAL
- shortcutDigit INTEGER

v10 已随 worktree 的 membership cutover 落地。折叠态另起一条 v11：workspaces.isFolded INTEGER NOT NULL DEFAULT 0，随 S4 的折叠 PR 一起进入，不改写已提交的 v10。

不建议直接把 originX/originY 改名或偷偷复用，原因是旧字段表示矩形左上角，而 anchor 表示 hub 中心；混用会令迁移、调试和回退语义不清。shortcutDigit 在每个 Room 的 Workspace 集合内唯一，取值范围为 1–9；它与 tile.shortcutDigit 不冲突，因为实际 chord 分别是 Cmd-Shift-digit 与 Cmd-digit。

迁移规则：

1. 对 width > 0 且 height > 0 的旧 Workspace：
   - anchorX = originX + width / 2
   - anchorY = originY + height / 2
2. 对 width 或 height 为 0 的未放置 Workspace：
   - anchor 保持 nil。
   - 首次打开 Room 时，沿用 free-frame 放置策略为 hub 分配 anchor。
3. 保留所有 tile frame、zIndex 和内容，不运行 layout，不移动 tile。
4. 保留现有 tiles.workspaceID；它代表旧版本最后一次成功持久化的几何归属。
5. 清理任何不存在的 Workspace 引用，并在 store 层拒绝同一 Room 之外的引用。

旧 originX/originY/width/height/layoutRaw/backgroundStyleRaw 至少保留一个迁移周期。它们在 hub renderer 切换后只作为 legacy 数据，不再写回；稳定后再单独决定是否重建表移除，避免把高风险 schema 清理塞进交互重构。

### RoomStore 改造原则

- roomSnapshot 必须把 Tile.workspaceID 带入 CanvasNode。
- persistCanvas 直接写 node.workspaceID，移除 region(containing:) 推导。
- Workspace 保存 anchor，而非 frame。
- delete Workspace 默认把显式成员 workspaceID 置 nil；选择 delete members 时只删除这些显式成员。
- outline count 与 freeTiles 继续使用同一个 workspaceID。
- undo memento 因 CanvasNode 和 CanvasWorkspace 已含新字段，可以自然覆盖连接关系与 hub 位置。

### 增量切换

S1 与 S2 合成一个 PR：两者都是模型与持久化改动，没有 UI。兼容层只有一处，不长期维护双真相：

1. 首先让 workspaceID 成为持久真相。
2. 旧 Region UI 尚存在的短窗口内，finishTileDrag 的 mouse-up 显式派发一次 setWorkspaceMembership，以保持旧“拖入矩形”行为。
3. hub 交互切换后立刻删除这一处派发。

兼容层只能写 workspaceID；持久化层绝不能再次根据 geometry 猜测。

---

## 上下文与目录语义

不新建解析器。TileDirectory.inherited(workspace:room:) 已经是纯解析入口，给它补一步“按 node.workspaceID 在本 Room 的 Workspace 里查找”，供 Terminal、Agent、Files、Git、MCP 和创建流程共同调用；MosaicAgentServer 里那份绕过 TileDirectory 的副本删除。规则：

1. 若 node.workspaceID 指向本 Room 的 Workspace 且它有 directoryPath，使用 Workspace directory。
2. 否则使用 Room directory。
3. 否则回到进程或系统默认目录。

不要在各个 NodeView 或 Agent tool 内重复查 hub 几何。

### 正在运行的 Terminal 是一个必须公开的例外

设计稿注释“connect → cwd becomes …”不能原样实现为自动向 PTY 注入 cd：

- 当前 shell 的工作目录属于正在运行的进程。
- TerminalSessionStore 已明确约定：目录变更只影响之后启动的 session，不扰动运行中的 shell。
- 自动发送 cd 可能覆盖用户未提交的输入、进入错误 shell 层级，或改变正在运行的 agent 会话环境。

推荐行为：

- 新建或尚未启动的 Terminal/Agent：首次启动直接使用 Workspace directory。
- 已运行的 session：连接立即改变持久上下文与将来的重启目录，但不改变当前进程 cwd。
- 连接后若当前 cwd 与 Workspace directory 不同，用现有 toast 提示“Shell started in <启动目录> · Restart here”，点击才重启；否则设计稿那句“connect → cwd becomes …”在用户眼里就是坏的。
- hub 或 tile 菜单同时提供显式的“在 Workspace 目录启动新 shell”或“发送 cd…”动作，并清楚说明副作用。
- 不在 v1 自动重启 session，也不偷偷发送命令。

这是产品文案与设计稿需要同步修正的地方。

### 连接时的三类 tile

连接改变的是继承，不是覆盖，也改不了正在运行的进程。tile 按当前状态分三类：

| tile 当前状态 | 连接到目录不同的 hub | 断开或换接 | 标记与出口 |
| --- | --- | --- | --- |
| Files / Git，rootPath 为空 | 立刻切到 Workspace 目录 | 把原来继承到的目录 pin 进 rootPath，复用 RoomOutline.swift:737 跨 Room 移动的规则 | 无 |
| Files / Git，rootPath 已设 | 保持覆盖 | 保持 | 端点空心；菜单 Use workspace folder 清掉覆盖 |
| Terminal 未启动或已退出 | 下次启动即在 Workspace 目录 | 下次启动回到 Room 目录 | 无 |
| Terminal 运行中，启动目录 ≠ Workspace 目录 | 进程不动；持久上下文与下次启动目录改变 | 同上，不发 cd | 端点空心；toast “Shell started in <启动目录> · Restart here”；菜单 Send cd… 并写明副作用 |
| Agent 未启动，workingDirectory 为空 | 下次启动在 Workspace 目录 | 同 Terminal | 无 |
| Agent，workingDirectory 已设 | 保持 | 保持 | 端点空心；菜单 Use workspace folder |
| Agent 运行中，目录 ≠ Workspace 目录 | 进程不动 | 不动 | 端点空心；toast “Agent keeps <启动目录> · Start a new agent here” |

### Agent 的重启是新会话

claude 的会话记录按项目目录存放，AgentSessionLocator.transcriptExists 查找时带着 workingDirectory。所以“在新目录重启”对 agent 意味着新会话，不是搬家。agent 的 toast 不写 Restart here，写 Start a new agent here：走同一个 hub 的 quick add 新建一张 agent tile，旧的留着直到用户自己关。终端可以 Restart here，shell 重启丢历史是用户能预期的。

### 判定只看启动目录

Mosaic 不追踪 shell 的实时 cwd，没有 OSC 7，也没有 proc_pidinfo。v1 比较的是 session 的启动目录与 Workspace 目录，空心标记直到重启才消失；文案写 started in，不写 is in。实时 cwd 以后可用 proc_pidinfo 的 PROC_PIDVNODEPATHINFO 补上，不进 v1。

### Cmd-G 的目录来源

设计稿说“取自 Shell 的 cwd”，实际能取到的是各 tile 解析出的目录。sheet 的默认值取多数，少数几张按上表处理，端点空心。

---

## 交互设计

### Hub 状态

> 2026-09-07：v3 圆形 Hub 的圆内内容已决定为名称入圆（契约 R4），圆内不再有 glyph 与计数；本节的胶囊、灯与成员数
> 属于 v1 卡片时代的历史记录；现行规则见 `Mosaic · Workspace Hub v3 · D4 圆内名称.md`。

| 状态 | 视觉 | 行为 |
| --- | --- | --- |
| collapsed | 名称、颜色、成员数与一排灯的胶囊；线汇到胶囊右端并降噪 | 单击展开并聚焦；点灯跳到该成员 |
| expanded | 完整信息、quick add、端口；成员线增强 | 可拖 hub，可开始接线 |
| focused | hub 与成员清晰，其他 tile 降低对比 | 相机 fit hub ∪ member frames |
| connecting | 一根预览线跟随指针，可连接 tile 高亮 | mouse-up 提交；Esc 取消 |
| waiting aggregate | amber count；对应成员线 amber | 不改变持久状态 |
| folded | 卡片或胶囊上一排成员芯片，成员隐藏但占位，线不画 | 点芯片露出一张；折叠按钮、右键或快捷键展开 |

展开建议是每 Room 至多一个 runtime workspaceID。点击 hub 同时更新持久的 activeWorkspaceID 与 runtime expandedWorkspaceID；Esc 只收起，不回滚用户已经导航到的相机位置。重开 Room 时 expandedWorkspaceID 为 nil。

activeWorkspaceID 的含义应收窄为“sidebar/导航中的当前 Workspace”，不能再被用来推断 tile 归属。

### 连接与断开

- 从 hub 空端口拖出，进入 connecting。
- 指针靠近 tile 时，显示 tile 边缘目标端口和 Workspace 名称。
- mouse-up 在目标端口内：提交 setWorkspaceMembership。
- tile 原本属于另一个 Workspace 时，显示“Move from A to B”的明确反馈；一次原子 action 完成换接，一次 undo 还原。
- 从 tile 端口向空白拖出并释放：断开，workspaceID 变 nil。
- 在 hub、tile 与 sidebar 中都提供菜单替代项：
  - Connect to Workspace…
  - Move to Workspace…
  - Disconnect from Workspace
- 小端口的视觉尺寸可以遵循设计稿，但 hit target 必须使用独立的屏幕空间命中范围，不能要求用户精确点击 6 px 圆点。
- 拉线落在目标 tile 的任何位置都算命中，边缘亮出目标端点；进入 24 px 内自动吸附，Force Touch 触控板上给一次 haptic。
- 从列尾空口拉到空白处松手：在落点新建一张 tile 并连接，弹 Shell / Agent / Files / Git 四项小菜单，回车选第一个；走 S6 的 createTile(workspaceID:)。一个手势同时决定接到哪个 hub 和放在哪里，quick add 按钮只是它的快捷版。
- 断开时把原先继承到的目录 pin 进 Files / Git 的 rootPath，复用 RoomOutline.swift:737 跨 Room 移动的规则，视图不跳。
- 线段本身可抓：拖线段，另一端的 tile 跟着走，只改 frame；双击线段，tile 收回正面列尾的空位。线的命中范围是可见段的 8 px，只在 hub 展开时生效。这用手动方式解决了异议 6 的“成员太远 fit 过度缩小”，不引入自动布局。

普通 tile drag 永远只改变 frame。即使 tile 穿过 hub 或旧 Workspace 的历史区域，也不加入、不离开。唯一的显式例外是 hub 卡片本身：把 tile 拖到卡片上，指针停留 250 ms 后卡片亮起并显示“接到 <name>”，松手即连接并归位到正面列尾；Esc 取消，一次 undo 还原。从卡片旁边经过不触发。多张 tile 仍用 Cmd-G。

### Hub 拖动

- 只修改 anchor。
- wire 路径实时更新。
- 不移动、不缩放成员 tile。
- mouse-up 时提交一次持久 action；拖动中保留在 AppKit 本地 transient state，避免每个 mouseDragged 事件进入 reducer 与 SQLite。
- ⌥ 拖：hub 与全部成员一起平移，相对位置不变，复用 Move Workspace to Room 保持相对位置的逻辑；拖动中只平移 harness 容器，mouse-up 一次提交。旧 Region 拖框带走 tile 的习惯用这个修饰键显式找回。

### 快捷跳转

- 设计稿指定 Cmd-Shift-digit 聚焦 Workspace，应作为 hub v1 的一部分。
- Workspace shortcut 在每个 Room 内唯一；新绑定会解除该 Room 内旧 Workspace 的同号绑定。
- tile 的 Cmd-digit 规则完全不变，二者不共享唯一性。
- Cmd-K 新增 Workspace 目的地。JumpPaletteDestination 今天没有这一类，这是新功能，归入 S4，与 hub 点击和 Cmd-Shift-digit 走同一条 focus 路径。
- hub badge 必须画出 Shift 修饰键，不能简写成会与 tile 混淆的 Cmd-digit。
- 进入 Workspace 后，Tab / Shift-Tab 沿端口顺序在成员间移动焦点，Return 进入 tile 内容，Esc 收起；镜头只在目标出画时平移。端口顺序就是 Tab 顺序，这是梳状形态独有的资产。
- 端口本身可点：点端口等于按该成员的 Cmd-digit；hover 端口弹出 preview 档的小窗，看 agent 最后几行不移镜头；右键端口是成员菜单：Restart here、Send cd…、Disconnect、Move to…。

### 创建与可发现性

旧的“按住 Command 在空白处拖一个矩形”应移除，⌘-拖改为框选 tile 的 marquee，复用现有 marqueeLayer；多选今天只有 shift-click，下面的入口依赖框选。建议保留四条可见入口：

1. 多选 tile 后按 Cmd-G 或右键“Connect as New Workspace…”：
   - 从现有 Lobby graduate 的 Enclose Workspace 路径改出来，创建改为 hub 加成员；
   - 打开轻量 sheet；
   - 默认绑定所选 tile；
   - hub 放在选集包围盒的左侧、与顶部对齐；左侧没有空间依次试上、右、下。不用质心，质心几乎总是压在 tile 上；
   - 不移动所选 tile。
2. 空白处右键或 New Item 中选择 New Workspace…：
   - 创建空 hub；
   - sheet 只保留 name、folder、accent 等仍有意义的字段。
3. 拖入文件夹：
   - 这是新功能，今天目录拖入只会变成 Files tile；
   - 创建绑定该目录的 hub；
   - 若仍要保留 Files tile 落点，用修饰键区分，S6 定；
   - 不自动生成一组 tile，除非用户选择 quick add。
4. Worktree…：
   - 现有流程创建 2+1 布局的 Workspace；
   - 改为创建 hub，并 quick add Files、Git 和一个 Agent 或 Terminal，放在 hub 周围。

hub 上的 Shell、Agent、Files quick add 必须通过统一 createTile(workspaceID:) 路径创建。新 tile 落在 hub 正面列的下一个空位，但归属来自 workspaceID，不来自落点。Worktree… 与拖入文件夹生成的 tile 同样落在正面成列。第五条入口是从列尾空口拉线到空白处，见“连接与断开”。

Cmd-G 是提案，不是既有约定。已核对：⌘G 与 ⌘⇧1…9 在 MosaicApplication 菜单和 MosaicRootViewController 的事件 monitor 里均未绑定，可以直接使用。

### 聚焦与相机

focus Workspace 的目标 frame 是以下并集：

- hub 可见 frame；
- 所有显式成员 tile frame。

空 Workspace 只 fit hub。成员横跨很大距离时如实 fit 全部，不自动搬运；后续如实测过度缩小，可增加“只聚焦 hub”和“Show all members”两个动作，但不应暗中改变几何。

Workspace focus 与 Overview 不同：

- Workspace focus 是一次导航，Esc 收起高亮但不恢复旧 viewport。
- Overview 仍遵循现有快照与 Esc 恢复规则。
- 指路牌：成员在画外时，线在视口边缘停下，挂一枚 screen-space 的牌（名字、Cmd-digit，waiting 时整枚琥珀），点一下镜头过去。只给展开的 Workspace 和 waiting 的线挂牌，其余线到边缘淡出。⌥` 的 inbox 仍是 Room 级，指路牌是 Workspace 级，两者不重复。
- 胶囊永不出画：当前 Workspace 的 collapsed 胶囊 clamp 在视口内，锚点出画时贴到最近的边跟着走，镜头回来它回到锚点；只对 active Workspace 做。

### 折叠与俯瞰

两者基于同一个能力：hub 可以把成员收进来。折叠是持久的、按 Workspace 的；俯瞰是临时的、全 Room 的。收进来的 tile 会话照跑、注意力照报，只是不占视线。

折叠：

- 触发：卡片上的折叠按钮、hub 右键菜单、当前 Workspace 时按 Cmd-Shift-H（键位待与菜单核对）。再按一次展开。
- 隐藏 = 成员 ∧ Workspace.isFolded ∧ 不在 runtime 的 revealed 集合。不给 tile 加 flag，断开、换接、删除 Workspace 都自然让 tile 重新可见。持久化只加一列 workspaces.isFolded（v11）。
- 隐藏的 tile 仍占位：open-space 找空位时算作已占，展开时不会叠在别人身上。
- 隐藏的 tile 不进框选、不进命中，但进 Cmd-K、Cmd-digit 与 ⌥` inbox：跳过去就露出它。MCP 的 list/read 回 hidden。
- 折叠卡片上留一排成员芯片（名字、Cmd-digit、灯）。点芯片只露出那一张并跳过去，再点收回；⌥` 跳到折叠中的 waiting 成员走同一条路，不把整组打开。露出是 runtime 状态，重开 Room 回到全折叠。

俯瞰（⌥O）：

- 成员收进各自的 hub，画面只剩 glance 尺寸的 hub 卡片（名字、路径、成员数、一排灯）和自由 tile 的 glance 身份卡。
- 成员留一层很淡的脚印保住空间记忆；“只显示 hub”作为旋钮。已折叠的 hub 没有脚印。
- 点 hub 卡片 = 退出俯瞰并 fit 到那个 Workspace，与 Cmd-Shift-digit 同一条路径；Esc 照旧恢复原视口。⌥O 轻点锁定、按住即松开退出的现有行为不变（MosaicRootViewController.handleOverviewEvent）。
- 俯瞰的收起是临时的，不写 isFolded。

| | 折叠 | 俯瞰收起 |
| --- | --- | --- |
| 范围 | 一个 Workspace | 整个 Room |
| 持久 | 是，workspaces.isFolded | 否，随 overview 结束 |
| 触发 | 折叠按钮、右键、Cmd-Shift-H | ⌥O |
| 成员画法 | 隐藏且占位，芯片可露出一张 | 淡脚印，点卡片进入 |
| 注意力 | 灯、脉冲、指路牌照常 | 灯照常，inbox 照常 |

### 删除与跨 Room

- Delete Workspace 默认断开成员，tile 原地保留。
- Delete Workspace and Tiles 明确确认后删除显式成员及对应 runtime session。
- Move Workspace to Room 携带 hub 和所有成员，因为跨 Room wire 不合法；保持成员之间的相对位置，整体落到目标 Room 的 free space。
- 只拖 hub 绝不能触发 Move Workspace to Room 的群组移动语义。

### 手势语法

所有动作都是“从哪里拖到哪里”。同一个起点在不同落点上做不同的事，没有第二套手势要学。

| 起点 | 落点或动作 | 结果 |
| --- | --- | --- |
| 列尾空口 | 拖到 tile | 连接 |
| 列尾空口 | 拖到空白 | 在那里新建并连接（Shell / Agent / Files / Git） |
| tile 端点 | 拖到空白 | 断开，原目录 pin 住 |
| tile 端点 | 拖到另一个 hub 的空口 | 换接，“Move from A to B” |
| tile | 拖到 hub 卡片 | 连接并归位到正面列尾 |
| tile | 拖到其他任何地方 | 只移动，归属不变 |
| 线段 | 拖 | 另一端的 tile 跟着走 |
| 线段 | 双击 | tile 收回正面列尾空位 |
| hub | 拖 | 只动 hub |
| hub | ⌥ 拖 | 整组一起走 |
| hub | 折叠按钮 / 右键 / Cmd-Shift-H | 整组收进 hub，再按展开 |
| 折叠卡片上的芯片 | 点 | 只露出那一张并跳过去 |
| 端口 | 点 / hover / 右键 | 跳转 / 预览 / 成员菜单 |
| 键盘 | Cmd-Shift-digit · Tab · Shift-Tab · Return · Esc | 进入 · 下一个 · 上一个 · 进内容 · 收起 |
| ⌥O | 轻点锁定 / 按住即松开退出 | 俯瞰：成员收进 hub，只剩卡片 |

---

## 视觉方案与噪音控制

### 必须提出的异议：线也会变成噪音

固定 35% opacity 的每 tile 一根线，在 20–50 个 tile 或多个 Workspace 交错时可能比半透明矩形更嘈杂。线还会制造交叉、方向误读和视觉上的“数据流”暗示。

因此建议把“线表示显式关系”定为固定语义，把“所有线永远常显 35%”降为待验证的呈现参数。

同时也要说明线的噪音有一个自然上限：线画在 tile 下面，quick add 出来的 tile 紧贴 hub，线几乎全被 tile 遮住；只有用户主动把 tile 拖远，线才变长。噪音与离散度成正比，而离散是用户自己的选择。所以常显线在真实密度下的表现比原稿担心的好，分层显隐仍然要做，但不必等静态密度图。

推荐分层：

- hub expanded/focused：该 Workspace 全部 wire 完整显示。
- hub collapsed：成员 wire 低对比；hover hub 或 member 时局部增强。
- waiting：即使 collapsed 也保留 amber 线或端点标记。
- 低 zoom 直接绑现有 tier：zoom < 0.35 或 tile 高度乘 zoom < 48 进入 thumbnail 档时隐藏普通 wire，只保留 hub、waiting 和当前 focus；展开后恢复。阈值来源是 NodeRenderTierResolver，不另设数字。
- Overview：优先身份卡和 waiting，不强制绘制所有普通 wire。
- unrelated 内容降噪只调低对比，不禁用点击；点击 unrelated tile 应退出 Workspace focus。

密度 gate 不做静态图，改用 DEBUG seed room 加快照测试，在 S3 的 renderer 开关下用真渲染评估。RoomStore.swift:467 已有 demo seed，加变体即可：

- S3 gate：3 个 hub / 12 个 tile 的多 worktree 场景，以及 4 个 Workspace / 20 个 tile；
- S10 gate：8 个 Workspace / 50 个 tile，以及 1,000 node 的性能场景。

若 3 hub 图好看而 50 tile 图不可读，线束方案仍未完成，只是这个判断挪到 S10。

### 画布形态

形态不是布局开关，而是三个默认值：hub 落在哪、端口怎么排、线怎么走。tile 的位置永远是用户的，open = highlight，不 reflow。2026-09-03 的讨论稿（Design/Redesign/Workspace Hub 形态.html）比较了放射、单侧梳、母线、集束、只标记五种形态，结论：

- 默认是单侧梳：hub 是成员列的列首，端口沿朝向成员的那条边排成列表，线是横向的短 S 曲线，画在 tile 下面。成员紧贴时线只在缝隙里露出一小段，噪音与离散度成正比。
- 放射不禁止，只在用户自己把 tile 摆成一圈时出现；它是退化形态，不是默认形态。母线与集束不做：前者把要维护的几何请了回来，后者需要本文已否决的路由。
- 静止态就是“只标记”：collapsed 胶囊 + tile 端点，线汇到胶囊右端并降到低对比；展开时端口列表与线满亮；拖散时线随离散变长，背面端口只在有成员真在那边时出现。
- 出生位置：quick add、Worktree…、拖入文件夹与拉线新建的 tile 都落在 hub 正面列的下一个空位。Cmd-G 的 hub 落点在选集包围盒左侧、顶部对齐。
- 收起即汇拢：收起时线汇到胶囊右端，展开就是扇开。
- v1 不做手动端口排序：端口顺序随 tile 位置变化，交换时动画。
- 不做五种形态的风格开关。它们的差别在三个默认值，做成开关意味着五套创建落点、端口命中、路由与测试矩阵，还要定义不同风格 hub 的混排。v1 之后最多开三个呈现旋钮，见下文。

同一 Room 里多个 worktree hub 像多张工作台上下排开，互不交错，这正是 v1 的成功标准场景。

### Wire 路由

> 2026-09-07：v3 圆形 Hub 下线形已决定为 circuit 圆角正交（契约 R3），本节的 cubic Bézier 与单侧端口列
> 属于 v1 单侧梳的历史记录；现行规则见 `Mosaic · Workspace Hub v3 · D3 连接线.md`。

v1 推荐确定性的 cubic Bézier，不做障碍物自动绕行：

- 线画在 tile 下、canvas floor 上。
- 端口沿正面一条边排成列表，按成员在该边上的投影位置排序，同一条边上的线永不交叉；列尾固定一个空口作为拉线起点。背面、顶、底边的端口只在有成员真在那边时出现。
- tile 端点落在标题栏靠近 hub 的那个角。
- 正面由成员多数决定，默认右侧（sidebar 在左，阅读从左到右）；若成员多在下方，正面就是底边，端口横排，同一个模型。
- 翻面加迟滞：hub 越过成员包围盒中线约四分之一 tile 宽才翻，避免拖 hub 时端点在左右边之间抖动。
- 不进行昂贵且跳动的 obstacle routing。
- path 只缓存计算结果，不持久化。

线路穿过无关 tile 时会被 tile 遮住，这是有意的层级，而不是把线画到内容之上。

### 面板与灯

端口列是这组 tile 的面板，不只是接线的地方。

- 每个端口是一盏灯，沿用 TileAttentionDot 的语义：运行实心，空闲半透明，waiting 琥珀加一圈晕，已退出灰环，目录未跟上空心。晕是一层洗色，不是雷达脉冲。
- 端口旁标 Cmd-digit；点端口跳到该成员，hover 弹出 preview 档小窗，右键是成员菜单。
- collapsed 胶囊里保留同一排灯；俯瞰卡片也用这排灯。
- 空心端点只表示目录未跟上，琥珀留给 waiting，两者不混用。

### Hub 的缩放层级

hub 的 anchor 始终是世界坐标，但“28 px pill”在设计稿中仍有歧义：它可能指世界尺寸，也可能指屏幕恒定尺寸。建议直接定下：

- collapsed hub 是屏幕空间恒定的 pill，Overview 的 glance card 已经是屏幕空间身份的先例；远景互相覆盖时按 waiting、focus、其余的顺序让位。
- expanded 卡片跟随 canvas zoom；低于 thumbnail 阈值时自动收起为 collapsed。
- 阈值复用 NodeRenderTierResolver，不在模型里硬编码视觉像素。

### 动效

动效只负责解释动作，不做主角。每一个都由用户动作或状态变化触发一次，没有常驻动画。

| 动效 | 触发 | 时长 | Reduce Motion | 落点 |
| --- | --- | --- | --- | --- |
| 扇开 | 点胶囊、Cmd-Shift-digit、Cmd-K | 220 ms，端口错开 30 ms | 直接展开 | WorkspaceHubView + harness layer |
| 吸附 | 拉线进入 tile 24 px | 120 ms，一次 haptic | 直接吸附，无 haptic | WorkspaceHarnessController |
| 回缩 | 断开松手 | 200 ms | 直接消失 | harness layer |
| 出生 | quick add、拉线到空白 | 260 ms | 直接出现 | createTile(workspaceID:) 完成后 |
| 脉冲 | waiting 开始 | 600 ms，一次 | 直接点亮 | TileAttentionStore → CAShapeLayer strokeStart/strokeEnd |
| 拎起 | 拖 hub、⌥ 拖 hub | 线滞后不超过 60 ms | 无滞后 | mouseDragged 的 transient state |

不做的事：常驻呼吸、电流流动（异议 5）、声音、指路牌叠加。

### 呈现旋钮（v1 之后）

梳状几何只保留一份，只在呈现层开三个开关，它们已经覆盖放射、梳、只标记之间合理的区间：

| 旋钮 | 取值 | 成本 |
| --- | --- | --- |
| 线的显示 | 常显 · 只在展开时 · 从不（只留端点） | 呈现层一个枚举，几何不变 |
| 正面方向 | 自动 · 左 · 右 · 上 · 下 | 覆盖多数决的一行判断；持久化时为可空列 |
| 线的形状 | 曲线 · 直线 | path builder 一个分支 |

母线与集束不进旋钮，它们各需一套路由。动效不做逐项开关，只跟随系统 Reduce Motion，最多一个总开关。

### Token 与无障碍

- 不增加第二套 palette。设计稿的琥珀 F5B441 与蓝 2D74CC 分别就是 attentionAmberDark 与 accent500，颜色核对已过。
- Workspace 身份继续使用 MosaicTheme 的 Workspace accent。
- waiting 使用现有 attention amber；selection 使用系统/app accent，二者职责不同。
- 不使用 10pt 文本，也不引入禁止的 radius 5/8/12/13。
- Differentiate Without Color 时，waiting wire 同时增加粗细、端点 halo 或线型差异。
- Reduce Motion 时停止端点呼吸和接线弹性动画，保留状态变化。
- Increase Contrast / Reduce Transparency 时提升线与 hub 边界，不依赖半透明底。
- hub 与端口需进入 accessibility tree，提供 press、show menu 与 Connect/Disconnect custom actions。

---

## AppKit / SwiftUI 技术选择

### 结论

画布热路径继续使用 AppKit + Core Animation；不把 hub/wire 系统改写成一层 SwiftUI Canvas。

当前应用 Sources 实际上是纯 AppKit；架构文档允许在有明确收益时使用 SwiftUI，但本重构没有为线束或 hub 新增 SwiftUI 边界的必要。

| 层 | 选择 | 原因 |
| --- | --- | --- |
| Wire 批量绘制 | 自定义 WorkspaceHarnessLayer，一次 Core Graphics 绘制可见路径 | 避免每根 wire 一个 NSView/CAShapeLayer 的对象与合成开销 |
| 接线预览 | 单个 CAShapeLayer 或等价 transient layer | 同时只存在一条，path 更新和取消简单 |
| Hub | 轻量、layer-backed 的 WorkspaceHubView | 需要 hit-test、drag、按钮、LOD 与 viewport culling |
| Tile 端口 | CanvasNodeHostView 上的 overlay/decoration | 所有 tile kind 共用，避免修改十多个内容视图 |
| Sheet / 设置 | 延用当前 AppKit 实现；只有出现明确表单收益时才局部引入 SwiftUI | 不为本重构建立第二套视图架构 |
| 持久业务 action | CanvasFeature / AppFeature reducer | 明确 effects、undo、测试与 UI/MCP 共路 |
| mouseDragged transient | InfiniteCanvasNSView 或拆出的 interaction controller | 高频指针状态不进入持久 reducer |

Apple 官方文档核对支持这一选择：

- CALayerDelegate.draw(_:in:) 明确支持在 layer context 中绘制 vector curves/lines，并由 setNeedsDisplay 驱动刷新。
- CAShapeLayer 原生绘制 cubic Bézier，适合单条交互预览。
- NSView.updateLayer() 适合仅修改 layer 属性的高频视图更新；layerContentsRedrawPolicy 会显著影响动画和 resize 性能。
- NSTrackingArea.enabledDuringMouseDrag 可支持拖线过程中目标 hover。
- 自定义 AppKit 控件应采用相应 NSAccessibility role protocol，并可暴露 NSAccessibilityCustomAction。
- NSWorkspace 的 Reduce Motion、Differentiate Without Color、Increase Contrast 和 Reduce Transparency 是呈现分支的系统来源。

这些 API 证明实现路径可行，但“批量 layer 比每 wire 一个 shape layer 更快”仍需用 Mosaic 自己的 20/50/1,000 node fixture 测量，而不是当作未经验证的结论。

### 渲染数据

建议由纯函数 WorkspaceHarnessGeometry 输入：

- workspace anchor 与 hub visual bounds；
- member node frames；
- viewport / zoom；
- expanded、hovered、waiting 集合。

输出：

- 可见 hub presentation；
- 每条 wire 的端点、path、style 与 path bounds；
- port hit targets；
- harness union frame。

这样 geometry 可在 MosaicCore 单测，AppKit 只负责绘制与事件转译。

### Culling 与更新策略

- Region 层今天故意不按 viewport cull，交互相机用 affine 平移它们。harness layer 放进同一个受 affine 的容器：交互期只平移不重画，settle 时重画；剔除只在重画时做，不在交互帧做。
- hub view 与 tile host 一样按 expanded viewport cull；collapsed hub 是屏幕空间 pill，随 settle 重排。
- 重画时 wire 用 path bounds 与 viewport 相交判断；offscreen 两端但横穿 viewport 的线仍可绘制。
- tile/hub frame、membership 或 attention 变化时只使 harness layer dirty。
- SceneDiff 里 Workspace“移动”的判定从 frame 变化改为 anchor 变化。
- pan/zoom 先复用既有 canvas transform 管线；不要激活额外 live tile。
- Git 元数据不在 draw 或 layout 内同步读取。
- 记录 visible hub、visible wire、path recompute 数量，和现有 pan/zoom 基线对比。

---

## Feature 与状态边界

建议的持久语义 actions：

- createWorkspace
- updateWorkspaceIdentity
- moveWorkspaceHub
- setWorkspaceMembership(nodeIDs, workspaceID?)
- deleteWorkspace(deleteMembers)
- moveWorkspaceToRoom

建议的 runtime actions/state：

- expandedWorkspaceID
- hoveredWorkspaceID / hoveredPort
- connectionDraft
- focusWorkspace
- cancelWorkspaceFocus
- harness presentation cache

AppKit 在 mouse-up 时提交一个语义 action。UI、sidebar 与 MCP 必须走同一个 reducer action，不能各自直接改数据库。

createWorkspace 进 undo：今天 isUndoableEdit 明确排除创建，Cmd-G 一键成 hub 之后必须能 Cmd-Z 撤销。

连接 action 的事务顺序：

1. 验证所有 tile 与目标 Workspace 同 Room。
2. 捕获旧 workspaceID 映射。
3. 原子更新 node.workspaceID。
4. 更新 active workspace / selection 仅在交互约定要求时进行。
5. 注册一个 undo memento。
6. 触发一次 debounce persistence。

不需要为 hub 引入独立 TCA feature 树；先在 CanvasFeature 中保持几何/交互语义，在 AppFeature 中编排 Room、persistence、MCP 和跨 Room effects。只有当 interaction state 显著膨胀时再拆。

---

## MCP 与 agent surface

Agent 操作关系，不模拟拖线。

### 保留并改义

- mosaic_create_workspace
  - loaded Room 中接受或生成 anchor；
  - unloaded Room 中 anchor 为 nil，首次打开时放置。
- mosaic_update_workspace
  - 保留 name、summary、accent、anchor x/y；
  - layout、x、y、width、height 标为 deprecated，并在 hub cutover 后移除；工具今天没有 wallpaper 参数，无需处理。
- mosaic_create_tile
  - workspace_id 直接写入 CanvasNode；S1 起工具描述从“放进矩形”改为“写入归属”；
  - 新 tile 只是在 hub 附近找空位，不靠位置获得归属。
- mosaic_move_tile
  - 只改变 geometry；返回 node.workspaceID，不再重新推导；描述里“Geometry decides membership”一句在 S1 删除。
- mosaic_delete_workspace
  - 依据显式成员计数、disconnect 或 delete。
- mosaic_focus_workspace
  - fit hub 与显式成员的并集。
- mosaic_set_workspace_shortcut
  - 对齐现有 tile shortcut 工具，设置或清除 Cmd-Shift-digit；
  - 重新绑定前沿用现有原则，优先让 agent 先征得用户同意。
- mosaic_read_canvas / mosaic_overview
  - Workspace 输出 anchor，不再把 frame/layout 描述成当前语义；
  - Workspace 新增 shortcut_digit 输出，今天不存在这个字段；
  - tile.workspace_id 直接来自 node。

### 新增一个小的语义工具

推荐一个工具，而不是 connect/disconnect 两个工具：

    mosaic_set_tile_workspace(
      tile_ids: [UUID],
      workspace_id: UUID?
    )

- workspace_id 有值：连接或原子换接。
- workspace_id 为 null/省略：断开。
- 支持批量，方便“选中的五张 tile 同一上下文”。
- 同 Room 验证失败时整体失败，不做半成功。
- 返回每个 tile 的 old/new workspace id。

### Workspace fullscreen 兼容

mosaic_present(workspace_id:) 的“把区域投影到全屏”与新设计直接冲突。建议一个版本的兼容窗口：

- 接受 workspace_id，但执行 focus/open harness，不重排 tile。
- response 明确 mode = harness，并把旧 maximized_workspace_id 标为 deprecated。
- 文档引导 agent 使用 mosaic_focus_workspace。
- 稳定后让 mosaic_present 只接受 tile。

不得新增“drag wire”之类像素级 agent 工具。

---

## 对设计稿的异议与提案

### 1. 常显线束可能转移噪音，而非减少噪音

结论：保留 wire 作为关系语言，但采用 progressive disclosure。线画在 tile 下、成员多半紧贴 hub，噪音与离散度成正比，比原稿担心的好；S3 用 seed room 的 3 hub / 12 tile 与 4/20 场景把关，8/50 留到 S10。

### 2. 插上正在运行的 Terminal 不能自动改 cwd

结论：不注入 cd，不重启。连接改变后续 session 的继承；当前 session 用 toast 给出“Shell started in <启动目录> · Restart here”的显式出口，菜单再提供新 shell 与 cd 动作。

### 3. Workspace badge 不能省略 Shift

现有 Cmd-1…9 属于 tile；设计稿为 Workspace 指定的是 Cmd-Shift-1…9。后者当前可用，不需要与 tile 争夺同一个唯一性空间，但若 UI 把它简写成 Cmd-1，就会制造真实的认知冲突。

结论：v1 实现独立的 Workspace shortcutDigit；hub 明确显示 Cmd-Shift-digit；Cmd-K 新增 Workspace 目的地作为无需预分配的入口。Cmd-Shift-1…9 已核对未被占用。

### 4. 上一轮的 primary + rail stage 不应混入 hub v1

hub 最终稿明确“open = highlight, not reflow”。当前 Workspace fullscreen、grid layout 与上一轮 stage 都会移动或投影 tile。

结论：hub v1 只做 fit + highlight；stage 如需回来，作为独立 presentation feature 立项，不承担成员关系。

### 5. Socket 容易被理解为数据流

线的真实含义是“共享上下文”，不是 tile 之间传输数据。

结论：文案统一使用 Connect to Workspace / Disconnect；首次 hover 或空态解释“Connected tiles inherit this project context”。不做电流方向动画。

### 6. Hub 离成员太远时，fit 会过度缩小

结论：v1 尊重空间事实，不自动拉回 tile。先给用户移动 hub 和单独 focus member 的能力；极端距离问题用实测决定是否增加 Show All Members 二级动作。

### 7. Room 与 Workspace 仍有相似之处

结论：本次只固定技术边界——Room 是持久画布，Workspace 是同一 Room 内可选项目上下文。是否进一步弱化 Room directory 仍是产品开放题，不在这次迁移中偷做决定。本机数据显示 Room 目前实际被当作 worktree 容器在用，这个开放题在 v1 用过之后再定。

### 8. 节点叫 hub，不叫 connector 或 adapter

设计稿的“接头”若写成 connector，会与图形工具里“两个图形之间的线”撞车；adapter 则暗示接口转换，而这个节点只是上下文的源头。

结论：概念仍叫 Workspace；画布节点 hub、线 wire、端点 port、整束 harness。本文其余部分已按此改写。

### 9. 默认形态是单侧梳，不是放射

设计稿 5a 的线按朝向从 hub 四边出，默认会长成放射：hub 占住主角 tile 想待的中心，端口没有顺序，也没有固定的“下一个空口”，蜘蛛感来自方向而不是数量。

结论：默认单侧梳，放射只作为用户自己摆出来的退化形态；详见“画布形态”。

---

## 分阶段实施计划

每一阶段都应是可审查、可测试的小步。阶段编号保持原样，执行顺序改为：S1+S2 一个 PR → S3（含 S0 的 seed room）→ S4 → S5a → S6 → S5b → S7 → S8 → S9 → S10。理由：真实用法说明“值得用”的部分是创建与 quick add，先把它们送到手上；指针拉线是最贵的一块，放在菜单式连接之后。阶段 1–2 可以保持旧 UI；阶段 3 开始可在内部开关下对比；阶段 8 后才删除 legacy UI。

### S0 · 决策门与 seed room（并入 S3 执行）

交付：

- 确认本文决策门。
- 不做静态密度图。给 RoomStore 的 demo seed 加 DEBUG 变体：3 hub / 12 tile 的多 worktree 场景，以及 4 Workspace / 20 tile。
- collapsed/expanded、zoom LOD、wire opacity、端口位置与无颜色差异样式在 S3 的 renderer 开关下用真渲染定。
- 明确 live Terminal 连接文案与 toast 文案。

验收：

- 3 hub 与 20 tile 两个 seed room 能先读 tile，再读关系。
- waiting 在不只靠颜色的情况下可识别。
- 不引入新 palette、10pt 或禁用 radius；琥珀与 accent 沿用现有 token。

进入产品代码前不再有视觉阻断项；50 tile 与 1,000 node 的验收挪到 S10。

### S1 · 显式 membership 贯穿，行为暂时不变（与 S2 同一个 PR）

改动边界：

- CanvasNode 增 workspaceID。
- Tile.canvasNode、RoomSnapshot、RoomStore load/save、CanvasMemento 贯穿关系。
- TileDirectory 补按 workspaceID 查找的一步；outline、MCP read 和 MosaicAgentServer 的目录副本改用显式关系。
- 旧 Region 拖放只在 finishTileDrag 的 mouse-up 派发一次 setWorkspaceMembership。
- mosaic_create_tile 与 mosaic_move_tile 的工具描述同步改掉“几何决定归属”的说法。

验收：

- load → edit → persist → reload 后 workspaceID 不变。
- 单独移动 frame 不会在 persistence 层改 workspaceID。
- 旧 UI 暂时仍表现一致。
- free tile 正确回退 Room directory。
- outlineWithLiveCounts 不再按几何覆盖 sidebar 计数。

### S2 · Hub 数据模型与 schema v10（与 S1 同一个 PR）

改动边界：

- 新 CanvasWorkspace 模型与 anchor。
- workspaces.anchorX/anchorY/shortcutDigit 追加迁移。
- 旧 region center → anchor；未放置 Workspace 延迟放置。
- create/update/delete store API 改为 hub 语义。
- isFolded 不在 v10；随 S4 作为 v11 追加。

验收：

- 迁移前后所有 tile frame、z-order、内容和成员数完全一致。
- 旧 Workspace anchor 位于旧 region 中心；正式库里两个空 Workspace 各得一个 anchor，Debug 库被清空属预期。
- 空 Workspace 首次打开 Room 后获得稳定 anchor。
- Cmd-Shift-digit 在同一 Room 的 Workspace 中唯一，且不影响 tile Cmd-digit。
- 同 Room invariant 有测试。

### S3 · 只读 harness renderer（含 S0 的 seed room）

改动边界：

- WorkspaceHarnessGeometry 纯函数。
- WorkspaceHarnessLayer 批量 wire，放进与 region 层相同的受 affine 容器，交互期只平移。
- WorkspaceHubView 与 CanvasNodeHostView port decoration；线束交互放在新的 WorkspaceHarnessController，三个新类型从第一天起独立于 InfiniteCanvasNSView。
- SceneDiff 的 Workspace moved 判定改为 anchor。
- DEBUG seed room 变体与快照测试。
- 形态：正面端口列表、S 曲线、端点在标题栏近角、收起时线汇到胶囊；快照覆盖静止、展开、拖散三态。
- 先不允许连接/断开；内部开关可切 old region 与 new harness。

验收：

- 每个显式成员恰好一根线。
- tile frame 与 live session 完全不变。
- pan/zoom、culling、thumbnail/glance 不激活额外 live view。
- 3 hub / 12 tile 与 4/20 seed room 的 snapshot 通过，并据此定下 LOD 与 opacity。

### S4 · Hub 导航与拖动

改动边界：

- click → active + expanded + fit harness。
- Cmd-Shift-digit 与 Cmd-K 的新 Workspace 目的地 → 同一条 active + expanded + fit harness 路径。
- collapsed hub 为屏幕空间 pill，expanded 跟随 zoom，低于 thumbnail 阈值自动收起。
- Esc 收起；unrelated tile 可退出 focus。
- hub drag 使用 transient state，mouse-up 一次提交。
- sidebar focus 改到同一路径。
- 端口可点、可 hover 预览；Tab / Shift-Tab 沿端口顺序走焦点。
- 指路牌与胶囊 clamp。
- 折叠、展开与露出一张（v11 的 isFolded 随本阶段进入）；Overview 把成员收进 hub 卡片，成员画淡脚印。

验收：

- 移 hub 时所有 tile frame bit-for-bit 不变。
- undo/redo 只还原 hub anchor。
- focus 的 union frame 只包含 hub 与显式成员。
- 空 Workspace 仍可聚焦。
- pointer、sidebar 与快捷键聚焦得到相同 harness bounds。
- 折叠后成员隐藏但仍占位；断开或删除 Workspace 后 tile 立即可见；重开 Room 露出集合清空。
- Tab 顺序与端口顺序一致；俯瞰下每个 hub 一张卡片，自由 tile 照旧。

### S5a · 菜单式 connect、disconnect 与 replug（在 S6 之前）

改动边界：

- batch membership action、同 Room 校验与 undo memento。
- tile/sidebar/context menu 的 Connect to Workspace…、Move to Workspace…、Disconnect 入口，键盘和 VoiceOver 可达。
- 端口右键的成员菜单：Restart here、Send cd…、Disconnect、Move to…。

验收：

- connect、disconnect、A → B replug 各为一次 undo。
- 任意普通 tile drag 不改变 workspaceID。
- 跨 Room 或无效目标整体拒绝。

### S5b · 指针拉线（在 S6 之后）

改动边界：

- port hit-test、drag preview、candidate highlight、边切换 hysteresis。
- 手势提交复用 S5a 的同一个 action。
- 拉线到空白处新建并连接（菜单走 S6 的 createTile）；拖 tile 到 hub 卡片连接并归位；线段拖拽与双击收回；⌥ 拖 hub 整组平移；吸附与 haptic。

验收：

- 取消手势不产生持久变化。
- 视觉小端口有合适的屏幕空间 hit target。
- 拉线与菜单产生相同的 state、undo 与 persistence。
- 拖 tile 从 hub 旁经过不改 workspaceID；只有停在卡片上 250 ms 后松手才连接。
- 线段拖拽只改另一端 tile 的 frame；⌥ 拖后成员相对位置 bit-for-bit 不变。

### S6 · 创建与上下文（在 S5a 之后、S5b 之前）

改动边界：

- New Workspace sheet 去除 region size/layout/wallpaper。
- ⌘-拖改为框选 marquee；selected tiles → Cmd-G / Connect as New Workspace…，从 Enclose Workspace 路径改出。
- folder drop → hub，属新功能。
- quick add Shell/Agent/Files；Worktree… 改为 hub 加三张 quick add tile。
- createWorkspace 进 undo。
- 连接运行中 Terminal 后的“Shell started in <启动目录> · Restart here” toast。
- 所有内容 view 与 agent runtime 使用统一 directory resolver。
- 连接运行中 Agent 后的“Agent keeps <启动目录> · Start a new agent here” toast；目录不同的端点画空心；断开时 pin 目录。
- 出生位置：quick add、Worktree…、拖入文件夹与拉线新建都落在正面列；Cmd-G 的 hub 落点在包围盒左侧顶对齐。

验收：

- 新建成员 tile 无论落点在哪都继承目标 directory。
- free tile 不会因为经过 hub 而继承目录。
- 已运行 PTY 不被重启、不收到隐式 cd。
- 新 session 从 Workspace directory 启动。
- Cmd-G 之后 Cmd-Z 撤销创建。
- 断开后 Files / Git 的 rootPath 被 pin 成原目录，视图不跳。

### S7 · Attention、摘要与下游表面

改动边界：

- waiting wire 与 hub aggregate。
- 展开时延迟加载 branch/dirty。
- sidebar counts、Jump Palette subtitle、room outline 使用显式成员。
- update/delete/move-to-room 采用成员 ID。
- 端口灯态五种：运行、空闲、waiting、已退出、目录未跟上（空心）；waiting 开始时沿线一次脉冲；指路牌 waiting 变琥珀。

验收：

- waiting 仍为 runtime-only，重启为 quiet。
- running 不计为 waiting。
- Git 查询不发生在 draw/layout。
- 删除与跨 Room 操作只处理显式成员。

### S8 · MCP 语义切换与兼容

改动边界：

- read/create/update/move/delete/focus 的 Workspace 输出改为 anchor/membership。
- 增 mosaic_set_tile_workspace。
- 增加或对齐 mosaic_set_workspace_shortcut。
- mosaic_present(workspace_id:) 进入兼容行为和 deprecation。
- read/list 输出 isFolded 与每张 tile 的 hidden；update_workspace 可写 isFolded。

验收：

- UI 与 MCP 对同一动作产生相同 state、undo 与 persistence。
- mosaic_move_tile 不再改变 workspaceID。
- 批量换接原子成功或原子失败。
- overview/read_canvas/outline 成员数一致。

### S9 · 删除 legacy Region 语义

改动边界：

- 删除 region hit-test、resize、title band、plate 与 Cmd-drag 创建。
- 删除 layout reflow、workspace wallpaper 与 region open-space UI。
- 删除 fullscreen region projection。
- 删除所有 region(containing:) 业务调用、直接调用 region.contains 的约 10 处，以及 S1 的那一处兼容派发。
- 更新原稿遗漏的四处：SidebarViewController、SceneDiff、GitPlacement 与 GitNodeView、UIDriver。
- 线束代码从 S3 起就不在 InfiniteCanvasNSView 里；S9 删掉的是它的旧 region 块，marqueeLayer 留给框选：

| 旧块 | InfiniteCanvasNSView.swift 行范围（2026-09-02） |
| --- | --- |
| ⌘-拖画框 | 1077 到 1229 |
| Region 移动与缩放 | 1319 到 1472 |
| 最大化投影 | 1474 到 1731 |
| redrawRegions | 2729 到 3148 |

合计约 900 行，超过该文件的四分之一。

验收：

- 产品路径不存在按 geometry 推导 membership。
- Workspace 操作不会移动/缩放成员 tile，跨 Room 群组迁移除外。
- 全仓搜索不再出现业务性的 region(containing:) 与 region.contains。
- 旧 schema 列仍可读但不参与新状态。

### S10 · 性能、无障碍与 rollout

改动边界：

- 8 Workspace / 50 tile seed room 的可读性验收与 1,000 node synthetic room profiling。
- dirty-region/path-cache/culling 优化。
- Reduce Motion、Differentiate Without Color、Increase Contrast、Reduce Transparency。
- VoiceOver、键盘、菜单与指针完整走查。
- 删除内部 renderer 开关；决定 legacy 列后续清理 issue。
- 每个动效的 Reduce Motion 退化；haptic 只在 Force Touch 上启用。
- 呈现旋钮（线的显示、正面方向、线的形状）留到 v1 之后。

验收：

- pan/zoom 相对现有基线无明显回退；记录可见 wire、recompute 和 frame-time 数据。
- 不创建每 wire 一个 view。
- 50 tile 密度场景可读。
- 所有连接动作不依赖精确指针操作。
- migration、undo、MCP、snapshot 与 package test 全部通过。

---

## 测试矩阵

| 层 | 新增或改写的测试 |
| --- | --- |
| MosaicCore | membership invariant、directory resolver、端口按投影排序无交叉、翻面迟滞、wire path bounds、harness union frame、hidden 推导、open-space 视隐藏 tile 为占位 |
| MosaicPersistence | v10 migration、workspaceID round-trip、invalid/cross-room repair、delete → nil、unplaced anchor |
| MosaicFeatures | connect/disconnect/replug、undo/redo、create、delete、move-to-room、focus/open、live PTY 语义、fold/reveal/overview 收起、拖到 hub 卡片的 arming、线段拖拽只改 frame、⌥ 拖相对位置不变、Tab 顺序 = 端口顺序 |
| MosaicCanvas | hub hit-test、drag cancel、port target、seed room snapshot（S3 3 hub / 12 与 4/20，S10 8/50；静止、展开、拖散三态）、LOD、attention style、端口灯态、脉冲一次性、指路牌交点、胶囊 clamp、reduced motion |
| MCP | read/create/move/set membership/delete/focus/present compatibility、批量原子性 |
| Integration | sidebar count = canvas = overview；quick add cwd；Room reload；Overview 与 hub focus 不互相污染 |
| Performance | 1,000 node culling、20/50 wire pan/zoom、Git metadata 不阻塞主线程绘制 |
| Accessibility | VoiceOver actions、键盘菜单替代、无颜色差异、提高对比度、减弱透明度与动效 |

ViewportCullingTests、SpatialGridTests、TileAttentionTests 与 TileDirectoryTests 没有 Region 假设，应原样通过；它们是 S3 与 S7 的回归基线。

优先重写目前直接覆盖 Region 的测试：

- WorkspaceRegionTests
- WorkspaceLayoutTests
- RegionInteractionTests
- RegionMaximizeTests
- WorkspaceDeleteTests
- CanvasPersistenceTests
- RoomStoreTests
- RoomOutlineTests
- AgentToolTests / AgentCommandTests
- SidebarTests
- OverviewTests
- SceneDiffTests
- LobbyGraduateTests
- MoveToRoomTests
- OpenSpaceTests
- GitPlacementTests
- UIDriverTests

不要机械删除旧测试；每个旧断言应映射到新语义或明确成为被移除功能的证据。

---

## 预计影响文件

| 模块 | 主要文件/职责 |
| --- | --- |
| MosaicCore | CanvasModels.swift、FilesTile.swift 的 TileDirectory、JumpPalette.swift、GitPlacement.swift；新增 WorkspaceHarnessGeometry |
| MosaicPersistence | Records.swift、Schema.swift、RoomStore.swift、RoomOutline.swift |
| MosaicFeatures | CanvasFeature.swift、AppFeature.swift、CanvasWorkspaceViewController.swift、MosaicRootViewController.swift、SidebarViewController.swift、WorkspaceEditorViewController.swift、Agent/MosaicAgentServer.swift |
| MosaicCanvas | CanvasSceneSnapshot.swift、SceneDiff.swift、InfiniteCanvasNSView.swift、CanvasNodeHostView.swift、GitNodeView.swift、CanvasFileDrop.swift、GlanceNodeView.swift（俯瞰 hub 卡片）；新增 WorkspaceHarnessLayer / WorkspaceHubView / WorkspaceHarnessController |
| MosaicControl | UIDriver.swift 的 regionMaximizeViewPoint 与 tour 脚本 |
| MosaicComponents | 只扩充必要的语义 role；复用 MosaicTheme/MosaicPalette |
| Tests | Core、Persistence、Features、Canvas、MCP 与 Control 中所有 Region 假设 |

hub/wire 代码从 S3 第一天起就放在 WorkspaceHarnessController、WorkspaceHarnessLayer、WorkspaceHubView 三个新类型里，一行都不进 InfiniteCanvasNSView。该文件已有 3,323 行，同时承担 camera、region、node、drag、fullscreen 与 rendering；S9 删除旧 region 块后会减少约 900 行。

---

## 决策门

以下 10 项已于 2026-09-02 全部按推荐值确认：

1. 一个 tile 最多一个 Workspace：是。
2. collapsed 普通线采用渐进显隐，而非所有 zoom 永久 35%：是。
3. 连接运行中 Terminal 不自动 cd / restart：是。
4. hub v1 移除 Workspace layout、wallpaper 与 region fullscreen：是。
5. primary + rail stage 独立立项，不进入本次 v1：是。
6. 实现设计稿的 Cmd-Shift-digit，并与 tile Cmd-digit 分开保证唯一性：是。
7. Room directory 继续作为 free tile fallback，本次不重定 Room/Workspace 边界：是。
8. S1 与 S2 合并为一个 PR，S0 的静态密度图改为 DEBUG seed room：是。
9. ⌘-拖改为框选 marquee，Cmd-G 从选集建 hub：是。
10. v1 成功标准改为“一个 Room 里的多 worktree hub 真被用起来”，密度从 3 hub / 12 tile 起步，8/50 留到 S10：是。

2026-09-03 追加确认 5 项：

11. 默认形态为单侧梳：hub 是成员列的列首，端口沿正面一条边排成列表，线是横向 S 曲线；放射只在用户自己把 tile 摆成一圈时出现：是。
12. 不做五种形态的风格开关；线的显示、正面方向、线的形状三个呈现旋钮留到 v1 之后：是。
13. 拖 tile 到 hub 卡片上松手 = 连接并归位，作为“tile 拖动只改 frame”的唯一显式例外：是。
14. 线段可拖拽、双击收回；⌥ 拖 hub 整组平移：是。
15. 折叠持久（isFolded，v11）、露出一张为 runtime、⌥O 俯瞰把成员收进 hub 卡片：是。折叠快捷键暂定 Cmd-Shift-H，待与菜单核对。

第 4 项已确认，因此“open 不 reflow”与旧 fullscreen/layout 不再需要共存方案；开发中不得临时拼接两套相反语义。

---

## v1 完成定义

只有同时满足以下条件，Workspace Hub 才算完成，而不是换皮：

- Canvas、SQLite、sidebar、目录解析与 MCP 对 workspaceID 的理解一致。
- 移动 tile 不改变上下文；连接上下文不改变 tile frame。
- hub 能创建、移动、展开、收起、删除。
- tile 能通过指针、菜单和无障碍 action 连接、断开和换接。
- focus fit 与 waiting wire 工作，且不持久化 runtime attention。
- live Terminal 不被隐式改变进程 cwd。
- 旧 Region 的 resize/layout/wallpaper/fullscreen/geometry membership 已退出产品路径。
- 3 hub / 12 tile 与 4/20 场景在 S3 验证；8/50 场景的噪音和 1,000 node 场景的性能在 S10 验证。
- 多 worktree hub 的场景在日常 Room 里被真实使用过。
- 所有迁移、undo、MCP 与关键 UI 测试通过。
- 手势语法表里的动作全部可用，且每个动作只有一种含义。
- 折叠、露出一张与俯瞰收起可用；隐藏的 tile 会话不中断、注意力照报。

不属于 v1：

- 多 Workspace membership。
- 自动避障或智能 wire bundling。
- primary + rail stage。
- 自动改变运行中 shell cwd。
- 持久化 expanded、hover、wire path 或 attention。
- 清理 legacy schema 列。
- 呈现旋钮：线的显示、正面方向、线的形状。
- 手动端口排序。
- 实时 cwd 探测（proc_pidinfo）；v1 只比较启动目录。

---

## 参考

仓库内：

- Documentation/Mosaic · Vision & Scope.md
- Documentation/Mosaic · Campus Feature Inventory.md
- Documentation/Mosaic · AppKit SwiftUI Tech Map.md
- Documentation/Mosaic · Architecture & Data Model.md
- Documentation/Mosaic · Decisions & Open Questions.md
- Documentation/Mosaic · Telegram Component Reference.md
- Documentation/Mosaic · Handoff · UI Redesign.md
- Documentation/Mosaic · Handoff · Attention Layer.md
- Documentation/Mosaic · Handoff · Post Batch C.md（相机与 region 层策略）
- Documentation/Mosaic · Handoff · Alignment Guides & Digital Rain.md（runtime overlay 先例）
- Documentation/Mosaic · Attention Layer & Lobby.md
- Design/Redesign/Workspace Redesign.html
- Design/Redesign/Workspace Hub 形态.html（2026-09-03 形态与交互讨论稿；线上稿 https://claude.ai/code/artifact/c6f26dbe-6b0b-487c-a7c3-f74fce771139）
- Design/Redesign/Mosaic 设计检视.dc.html
- Design/Mosaic Design Audit.dc.html
- Design/Redesign/Mosaic Tile 检视（离线版）.html
- Design/Redesign/Mosaic Tile 设计图（离线版）.html
- Design/Redesign/Canvas Chrome 提案（离线版）.html
- Design/Redesign/Sidebar 设计（离线版）.html
- Design/Redesign/注意力层 设计（离线版）.html

Apple Developer Documentation（通过 Xcode Documentation Search 核对）：

- CALayerDelegate.draw(_:in:)
- CALayer.setNeedsDisplay()
- CAShapeLayer
- NSView.updateLayer()
- NSView.layerContentsRedrawPolicy
- NSTrackingArea.Options.enabledDuringMouseDrag
- AppKit Custom Controls / NSAccessibilityButton / NSAccessibilityCustomAction
- NSWorkspace accessibility display options

---

## 评审记录

2026-09-02 · 代码核对与评审合并：

- 术语：正文里的 connector 统一改为 hub；Workspace、wire、port、harness 不变。
- 新增“真实用法与成功标准”一节，成功标准改为多 worktree hub 场景。
- 断层一节补上精确位置、24 处 region(containing:) 与约 10 处 region.contains 的分布，以及原稿遗漏的四处。
- 新增“其他核对结果”：无框选、无 folder → Workspace、⌘K 无 Workspace 目的地、Workspace 快捷键为新字段、update_workspace 无 wallpaper、TileDirectory 已存在、region 层不 cull、schema 现为 v9、DEBUG 清库。
- 目录解析改为扩展 TileDirectory，不新建 Resolver；运行中 Terminal 补 toast 出口。
- 密度 gate 改为 DEBUG seed room；3 hub / 12 tile 与 4/20 在 S3，8/50 与 1,000 node 在 S10。
- collapsed hub 定为屏幕空间 pill；LOD 阈值绑定 NodeRenderTierResolver。
- harness layer 进受 affine 的容器，剔除只在重画时做；SceneDiff moved 判定改为 anchor。
- 执行顺序改为 S1+S2 → S3（含 S0）→ S4 → S5a → S6 → S5b → S7 → S8 → S9 → S10；S5 拆为菜单式与指针式两半。
- createWorkspace 进 undo；⌘-拖改为框选；Cmd-G 与 Cmd-Shift-digit 已核对未占用。
- 决策门增至 10 项；影响文件与测试矩阵补全；S9 附旧块行范围表。

2026-09-03 · 形态与交互讨论合并（讨论稿：Design/Redesign/Workspace Hub 形态.html）：

- 新增“画布形态”：默认单侧梳，放射为退化形态，母线与集束不做；静止即只标记；出生位置与 Cmd-G 落点定死；不做风格开关，三个呈现旋钮后置。
- Wire 路由改为正面一条边的列表、按投影排序无交叉、列尾空口、端点在标题栏近角；翻面迟滞。
- 新增“面板与灯”、“动效”、“呈现旋钮（v1 之后）”。
- 交互设计：hub 状态表加 folded；连接与断开加拉线到空白新建、吸附、断开 pin 目录、线段拖拽与双击、拖到 hub 卡片的唯一例外；Hub 拖动加 ⌥ 整组；快捷跳转加 Tab 沿端口、端口点击 / hover / 右键；创建入口改为正面成列与包围盒左侧；聚焦与相机加指路牌与胶囊 clamp；新增“折叠与俯瞰”与“手势语法”。
- 上下文与目录语义：新增三类 tile 矩阵、agent 重启即新会话、判定只看启动目录、Cmd-G 目录来源；toast 文案改为 Shell started in <启动目录> · Restart here。
- 领域模型：CanvasWorkspace 加 isFolded；hidden 由成员关系推导，不加字段；presentation 加端口顺序、灯态与 revealedMemberIDs。Schema：isFolded 作为 v11。
- 阶段：S3 加形态三态快照；S4 加端口交互、Tab、指路牌、clamp、折叠 / 露出 / 俯瞰；S5a 加端口成员菜单；S5b 加拉线到空白、拖到卡片、线段拖拽、⌥ 拖；S6 加出生位置、agent toast、pin；S7 加灯态与脉冲；S8 加 hidden / isFolded；S10 加 Reduce Motion 与 haptic 条件。
- 决策门增至 15 项；异议加第 9 条；测试矩阵、影响文件与 v1 完成定义同步。
- worktree 状态：S1+S2 的 membership cutover 已提交（cfa688e、4769d82，含 v10 迁移）；WorkspaceHarnessGeometry / WorkspaceHarnessController 与 seed room 测试为未提交的进行中文件。本次只改文档与设计稿，不动它们。

2026-09-03 · S3 / S4 落地记录：

- S3 只读 harness renderer 已提交：`b8c38c1`。
- S4 hub navigation / fold / overview 已提交：`2c056a3`。`isFolded` 与 schema v11（`migrateWorkspaceFoldV11`）属于 S4，不以 HTML mock 的 “v10 isFolded” 为准。
- S5a 菜单式 connect / disconnect / replug 已提交：`280af10`。
- S5b 指针拉线：草稿 `7c8eb5a`；第一轮修复 `d2ff707`，`grok-46-reviewer-xhigh` **PASS**。交接见 `Documentation/Mosaic · Handoff · Workspace S5b.md`。
- S6 创建与上下文：经 grok-46-45-review 落地；首轮 FAIL（跨 Room 创建、toast 重复、Agent 菜单锚点）后 repair **PASS**。含 Cmd-G、harness marquee、folder→hub、Worktree…、hub quick add、create undo、pin、toast、hollow lagging、正面列出生。交接见 `Documentation/Mosaic · Handoff · Workspace S6.md`。
- S7 Attention + hub chrome 首轮：经 grok-46-45-review，repair 后 **PASS**。交接见 `Documentation/Mosaic · Handoff · Workspace S7.md`。S 曲线保持。
- 业主烟测：live hub 仍呈多边出线、卡片潦草，与 `Design/Redesign/Workspace Hub 形态.html` 单侧梳 + 面板差一截。**下一阶段为 hub 显示对齐**（强制正面单侧端口列 + 卡片版式对照设计图），再进 S8。

2026-09-02 · 决策门确认：10 项全部按推荐值确认，状态改为 Decided。下一步是重新生成 .agent 计划，再进入 S1+S2。
