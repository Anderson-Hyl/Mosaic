# 注意力层与门厅（Attention Layer & Lobby）

| 字段 | 值 |
| --- | --- |
| 作者 | Mosaic |
| 日期 | 2026-08-18 |
| 状态 | Draft |
| 相关 | Vision & Scope · Decisions & Open Questions · Open Issues · Workflow Recipes · User-bound Surfaces · Campus Feature Inventory |

---

## Overview

Room 与 Workspace 是**组织层**：回答「东西放在哪」，冷、持久、进 SQLite。本设计补一个**注意力层**：回答「现在看哪、谁在等我、怎么最快过去」——热、瞬时、只活在 runtime；再加上这一层站立的**地面**：一块不可删除的常驻画布（门厅），承担新用户 quick start 与「结构后置」。

五个部件，交互 mock 见 `Design/Attention Layer & Lobby Mocks.html`：

- **A** tile 状态 + 注意力药丸（谁在等我）
- **B** 总览（glance 身份渲染，「上滑」的画布直译）
- **C** MRU 弹跳（⌘Tab 的直译）
- **D** 跳转面板（只定词汇，推迟实现）
- **E** 门厅（不可删除的出发点）

三条铁律：

1. **状态不进 SQLite、不进 undo。** 同「库里只存绑定意图；运行时会话在 store」的既有边界（User-bound Surfaces、Room Soundtrack）。重启即 quiet——「等你」超过一次重启就是谎言。
2. **视觉沿用 MosaicTheme token。** 唯一新增是一组语义状态色；danger 是目前唯一离开 215° 色相的 token（`MosaicComponents/MosaicPalette.swift` 的注释先例），本设计再放行两个：琥珀（等你）与绿（刚完成）。
3. **人与 agent 同一条 `AppFeature` reducer。** MCP 增量保持小、语义、数据向、闭集 enum。

---

## Background & Motivation

### 观察（2026-08-18 讨论）

- Anderson 的实际用法：长住**一间** room——多个 terminal、agent，加新闻等自由 tile；room/workspace 有用，但「总隐隐缺点什么」。
- 同事（未用 Mosaic）：macOS 单屏 + Mission Control 上滑点选。几乎没人用 Spaces（≈ Room），人人每天上百次用 Mission Control / ⌘Tab（= 注意力层）。
- 频率论证：换**项目**一天几次，换**注意力**一天几百次，差两个数量级。Room 切换（flush + load）服务低频；高频动作今天没有专门通道，只能手动 pan/zoom，于是一切都聚在一间房里——这是理性行为，不是工作流简单。
- 已有的定向入口 ⌘1–9 是**预分配**（`MosaicCore/CanvasModels.swift:152`）：「切换前还需要思考一下」。预分配服务刻意布置的工位（prReview 已用 ⌘1/⌘2/⌘3），不服务未经布置的日常。
- 新闻、周刊这类内容不属于任何项目，天然不会为它建结构。

### 三层定位

| 层 | 回答 | 性质 | 现状 |
| --- | --- | --- | --- |
| 组织层（Room / Workspace / tile） | 放在哪 | 冷、持久、SQLite | 完备；recipe 可一键生成（R1） |
| 注意力层（本设计 A–D） | 看哪、谁在等我 | 热、瞬时、runtime | 空白 |
| 地面（本设计 E） | 从哪开始 | 常驻、不可删 | 空白 |

macOS 对照：Spaces ≈ Room（少人用）；Mission Control / ⌘Tab / Dock 角标 = 注意力层（人人用）；桌面 = 门厅。**Mosaic 把很多窗口收进一个窗口，就把窗口管理器的职责收了进来——目前只接了摆放，没接切换。** Campus 是 web 产品，活在浏览器标签页里，不必接管这层，所以照抄抄不到。

### 现状与缺口（代码事实）

- **状态**：`MosaicCanvas/TerminalSessionStore.swift` 已知 shell 退出，但只用于 reap（`:206`、`:320`）；bell 未接；没有任何「谁在等我」表面。
- **总览**：手动缩小是唯一总览；zoom < 0.36 后终端内容进入空白缩略图（Open Issues **T4**）。openSpace 相机已有 fit + floor 先例（`MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift:507-513`）。thumbnail tier 隐藏 chrome 按钮与 ⌘ badge（`MosaicCanvas/TerminalNodeView.swift:181-185`）。
- **切换**：`focusTile` / `focusWorkspace` / `present` 通路齐全（`MosaicFeatures/AppFeature.swift:165,176,187`、`MosaicFeatures/Canvas/CanvasFeature.swift:140`），但没有 MRU。
- **会话跨房存活**：「A session ends only when its tile is deleted or the app exits」（`TerminalSessionStore.swift:14`）——注意力事件可以发生在未加载的 room 里；这是机会，也是范围问题（见 A）。
- **门厅前置条件已在**：free-tile-only room 已支持（**M1**）；room 今天不可删（**C8**）；URL / 文件夹拖放已 shipped（**C17**）；⌘N picker（`MosaicFeatures/NewItemSheetViewController.swift`）就是 quick-start 动作行的词汇表。

---

## Goals & Non-Goals

### Goals

1. **A**：tile 级运行状态、chrome 注意力药丸、「跳到下一个等我的」。
2. **C**：MRU 弹跳——一键回「刚才那个」，不经过思考。
3. **B**：总览模式——fit 全房、glance 身份渲染、点击飞入、Esc 原路返回。
4. **E**：门厅——不可删、置顶、quick start 空态、圈选毕业。
5. **D**：跳转面板 — tile / room / recipe 同一入口（Workflow Recipes 的 command palette）。

### Non-Goals

- 状态持久化、跨重启恢复。
- 系统通知中心 / Dock 角标（app 后台时的唤起另议，见 Open Questions）。
- 永久徽章墙：succeeded / failed 必衰减。
- windowStream 的内容级状态——它只是像素，不 OCR（与既有决定一致）。
- 「等输入」启发式默认开启（只作可选 tier，见 A）。
- 新 tile kind、插件钩子、任意用户脚本。
- Room 删除 / 归档本身（E 只解除其前提障碍，C8 另行处理）。
- D 的实现。（P3 shipped：⌘K 跳转面板。）

---

## Proposed Design

### 状态词汇（唯一的新视觉词汇）

| 状态 | 色 | 进入 | 离开 |
| --- | --- | --- | --- |
| quiet | slate `#626C7A` | 默认；一切衰减的终点 | — |
| running | accent `#4492F2`，呼吸 | 前台进程离开 shell（tcgetpgrp）或近期输出 | 前台回到 shell → quiet |
| waiting | 琥珀 `#F5B441`，呼吸 + 外圈 | BEL / MCP 自报 /（可选启发式） | 该 tile 收到用户输入 |
| succeeded | 绿 `#4FB477`，tag 带相对时间 | 进程退出码 0 | focus 或 5 分钟 → quiet |
| failed | 红（danger），tag 带退出码 | 退出码 ≠ 0 | focus 或 5 分钟 → quiet |

约定：常驻交互 shell 坐在提示符 = **quiet**，不是 waiting——waiting 必须来自明确信号，否则药丸喊狼来了。web / note / sticky / files / git / rain / windowStream 无进程，无状态点。呼吸动画尊重系统减弱动效设置。

### A · Tile 状态与注意力药丸

状态机：

```
          该 tile 收到用户输入
     ┌────────────────────────────┐
     ▼                            │
   quiet ──前台离开 shell──▶ running ──BEL / MCP──▶ waiting
     ▲                            │
     │             ├─ exit 0 ──▶ succeeded ─┐
     │             └─ exit ≠0 ─▶ failed ────┤
     └───────── focus 或 5 min 衰减 ◀───────┘
```

信号分层（可靠优先；可疑的不进 v1 默认）：

| Tier | 信号 | 判别 | 实现点 |
| --- | --- | --- | --- |
| 1 | 进程退出码 | succeeded / failed | reap 处已知退出（`TerminalSessionStore.swift:206,320`），把 wait status 带出来 |
| 1 | 前台进程组（tcgetpgrp） | running / quiet | PTY fd 上轮询或事件时查询；iTerm 同款技术 |
| 2 | BEL | waiting | SwiftTerm 的 bell 回调（实现时确认版本 API；不可用则在输出流拦 `\a`）。Claude Code 可配终端铃 |
| 2 | MCP 自报 | waiting / succeeded / failed + 一行摘要 | 新工具 `mosaic_set_tile_status`，走同一 reducer |
| 3 | 静默启发式（输出突停 + 提示符形状） | waiting 兜底 | 默认关；按 tile 手动开 |

运行时归属：新建 app 级 **`TileAttentionStore`**，tile id 为键，对齐 `TerminalSessionStore` / `WindowStreamSessionStore` 的「runtime 会话不进库」模式。canvas 节点视图与 chrome 药丸订阅它；`CanvasUndo*` 完全不知道它。

UI 落点：

- 状态点住在 tile chrome 标题行左端；**thumbnail tier 不隐藏**（按钮与 ⌘ badge 在 thumbnail 隐藏是对的，状态点像 selected 描边一样必须穿透缩放——先例 `TerminalNodeView.swift:455`）。
- 药丸与配乐药丸同住 chrome（`MosaicFeatures/MosaicRootViewController.swift`）：`● 2 在等你`；0 时整体隐藏；点击 = `focusTile` 到最旧的 waiting；快捷键循环下一个。
- failed tag 带退出码（`exit 65`）；succeeded tag 带相对时间（`2 分前`）。
- **范围 v1：药丸只统计已加载 room。** 会话跨房存活意味着后台 room 也会 waiting——v2 聚合并在跳转时带 room 名（sidebar room 行右侧小计数）。

MCP 增量：

- 读：`mosaic_read_canvas` / `mosaic_overview` 的 tile 条目加 `status`（+ `status_note`）。
- 写：`mosaic_set_tile_status(tile_id, status: waiting | succeeded | failed | clear, note?)`。enum 封死；语义是 agent 对**自己**工作状态的自报。

### C · MRU 弹跳

- app 级 runtime：每 room 一个 focus 栈（相邻去重、上限 10；跨房切换存活，不入库）。
- 记账事件白名单：点击选中 tile、⌘digit、药丸 / 总览 / palette 跳入、`present` 目标。平移路过、框选**不记**。
- 键：单击 = 栈顶两项互换 + 相机滑动（`moveCamera` glide，B7 先例）；按住修饰键连按 = HUD 走列表（glance 卡 + 状态点），松开提交，Esc 取消回原位。与 ⌘Tab 肌肉记忆同构。
- 键位待定（straw man ⌥Tab）；审计时避开系统绑定与 app 现有的 ⌘± / ⇧⌘M（B7）、⌃⌘S（B6）、⌃⌘L（C16）、⇧⌘R（R1）。

### B · 总览（glance）

- 进入：按住即 peek、点按即锁定；trackpad 三指上滑的可得性待查（`NSEvent` swipe 与系统手势冲突，见 Open Questions）；View 菜单兜底。
- 相机：fit 所有节点 ∪ workspace 的并集（`fitZoom` 先例 `CanvasWorkspaceViewController.swift:507-513`），**无 0.36 下限**——渲染换挡了，下限失去意义。
- 渲染：`NodeRenderTier`（`CanvasModels.swift:142`）增 `glance`，或 canvas 层 overviewMode 旗子（实施时定）：只画身份——kind 图标 + 大标题 + 状态点 / 一行状态；workspace 板与色带照常。live 视图在总览期间 deactivate（会话不停——先例：视图 `deinit` 只 `deactivate`）。同时解 T4 与 C14 的性能顾虑：远景本来就不该画真像素。
- 交互：waiting 卡发光；hover 描边；点击 = `focusTile(fit:)` 飞入并退出；Esc = 恢复进入前 viewport（进入时快照）；peek 松手同 Esc。
- 依赖：卡片状态来自 `TileAttentionStore`。无 A 时 glance 只有身份，仍可先行，但推荐 A 先。

### E · 门厅（Lobby）

模型：

- rooms 增 `isLobby`（唯一约束）；首启迁移幂等创建（名「门厅 / Lobby」，图标固定小房子）。改名是否放开见 Open Questions；图标与置顶不随名变。
- reducer 拒绝删除 / 关闭门厅（RoomClose 流程跳过）；sidebar 恒置顶（在 B6 pin 之上）。
- **不设限，只设不灭**：free-tile-only 已支持（M1）；拖文件夹自然成 workspace 也允许。

导航：

- 每个 room 的 chrome 房名左侧加小房子 = 回门厅；快捷键待定（straw man ⌘0，先审计缩放惯例）。
- 启动落点：沿用「恢复上次 room」；首次启动落门厅。门厅不出现在「最近的房间」卡里。

Quick start 空态（0 节点时由 canvas 绘制，非 tile）：

- 一句拖放邀请：文件夹 → 目录 workspace、网址 → 网页 tile、粘贴 → note——全是已 shipped 的路径（C17）。
- 动作行 = ⌘N picker 的平铺（同 `NewItemSheetViewController` 词汇、同一 reducer 入口）+ Worktree…（C2）/ PR Review…（⇧⌘R，R1）。
- 「最近的房间」卡：需要 rooms 的 last-opened 时间（schema 若无则加列，见 Data Changes）；点击走现有 open room 流程。
- 首个节点落地即整体退场；不与 tile 混排。

毕业（「结构后置」的正门）：

- 多选 → 右键：**拆成新 Room…**（默认高亮：建房 + 移入所选 tile；单 memento 撤销——M4 先例；PTY 会话按 tile id 存活不断线；git 身份靠 `rootPath` 跨房销钉——Decisions 既有语义）；**圈成 Workspace**（以选集外接矩形建区，成员按几何归属——既有规则）；**移入 Room ▸**。
- 与 recipe 互补：recipe 是结构**预生成**，毕业是结构**涌现**；两条产房，一个组织层。

C8 关系：门厅承担连续性之后，普通 room 的删除 / 归档才有安全的产品答案。本设计不实现删除，只解除前提障碍。

### D · 跳转面板

- 行 = glance 卡的横排：图标 + 名 + 状态点 + ⌘digit / ↵。
- 源顺序：已加载 room 的 tile → 后台 waiting tile（带 room 名）→ room → recipe 动作。
- 入口：⌘K、View ▸ Jump to…、chrome 右侧放大镜。↵ 飞入；⌘↵ 最大化 tile；Esc 关闭。

---

## API & Data Changes

- `AppFeature`（命名示意）：`attention(.set / .jumpNextWaiting)`、`mru(.bounce / .walkStart / .walkStep / .walkCommit / .walkCancel)`、`overview(.enter / .exitRestore / .pick)`、`lobby(.goHome / .graduate(...))`。相机一律复用 `focusTile` / `present` / `moveCamera` 管线。
- Runtime：新 `TileAttentionStore`；MRU 栈在 AppFeature state 的非持久区；两者都不进 undo。
- MCP：`status` 进读端；新 `mosaic_set_tile_status`。总览 / MRU / 门厅导航**不**暴露给 agent——用户相机主权不变（agent 已有 `mosaic_focus_tile` / `mosaic_present`）。
- SQLite：仅 E 触 schema——rooms `isLobby` + last-opened 时间列（vN 迁移，命名随 MosaicPersistence 惯例）。A–D 零 schema。
- Token：状态色进 `MosaicColorTokens`（amber、green 两个新出圈色相 + 复用 danger / accent / slate500）；在 `MosaicPalette.swift` 的出圈注释处登记。
- 键位：全部待定，见 Open Questions 1。

---

## Phasing & Acceptance

Track 1（注意力）与 Track 2（地面）可并行。

| 阶段 | 交付 | 验收要点 |
| --- | --- | --- |
| **P0** | A：状态 + 药丸 + 跳转（本房） | TestStore 状态机单测（exit / bell / MCP → 状态与衰减）；thumbnail tier 仍见状态点；药丸计数 = waiting 数、0 隐藏；跳转落到最旧 waiting；重启后全部 quiet |
| **P1** | C：MRU 弹跳 | 白名单事件才入栈；单击互换、按住走列表；Esc 取消回原位；栈不入库 |
| **P2** | B：总览 | **Shipped 2026-08-19.** 进入快照 viewport、Esc 精确还原；glance 不渲染内容视图（live 视图 deactivate、会话不停）；点击飞入并退出；waiting 卡发光。**2026-08-20：** ⌥O 点按锁定、按住 peek（松手还原）。不做三指上滑。 |
| **P3** | D：palette | **Shipped 2026-08-19.** ⌘K / View ▸ Jump to… / chrome search. Type-to-filter. Order: loaded-room tiles (waiting first) → background waiting (room name) → other rooms → recipe actions (PR Review, Worktree). ↵ flies in (`focusTile(fit:)`); ⌘↵ maximizes a tile; Esc / second ⌘K closes. Not persisted, not undo, no agent tool. |
| **L0** | E：isLobby + 置顶 + 不可删 + 小房子导航 | **Shipped 2026-08-19.** 迁移 v9 幂等；`RoomClose` / `deleteRoom` / 菜单跳过门厅；sidebar 恒第一（在 B6 pin 之上）；首启落门厅；恢复上次 room（`lastOpenedRoomID`）。Chrome 小房子 + View ▸ Go to Lobby；⌘0 是 Fit，straw man **⌥H**。 |
| **L1** | E：quick-start 空态 | **Shipped 2026-08-19.** 0 节点 + 0 workspace 显示；首个 tile / workspace 退场。动作行是 mock 的精简集（Terminal / Agent / Note / Web / Worktree… / PR Review…），ID 走 ⌘N 的 `handleCreateMenuSelection`；Agent 打开同一工具菜单；PR Review 走 `prReviewTapped`。最近房间排除门厅、按 `lastOpenedAt` 排序。**2026-08-20：** 画布 ⌘V：文件/图片走 drop，http(s) 成 web tile，其余字符串成 note。 |
| **L2** | E：毕业菜单 | **Shipped 2026-08-19.** 右键选中 tile：拆成新 Room…（复用 New Room sheet + 一次 `splitTilesToNewRoom`，留在本房，单 memento 撤销、PTY 按 tile id 不断线）/ 圈成 Workspace（选集外接矩形 + title inset + 12pt，成员按中心）/ 移入 Room（既有 submenu）。 |
| **L3** | room 删除（C8） | **Shipped 2026-08-20.** Sidebar **Delete Room** + `mosaic_delete_room`。硬删除，不可撤销，不做归档。门厅拒绝。删房只关该房 tile 的会话，不 `closeAll`。 |

推荐次序：P0 先行（最小、最独特，B 的 glance 卡正需要 A 的状态作内容）；L0 可与 P0 并行小步。

---

## Alternatives Considered

- **系统通知代替药丸**：拒（v1）。Mosaic 是你住的地方，通知中心是离场信号；权限 + 噪音。app 在后台时的唤起留作后议。
- **状态入库**：拒。重启即 quiet 是特性，不是缺陷。
- **sidebar 每 tile 徽章**：拒。徽章墙违背衰减哲学；聚合到 room 行一个小计数为止（v2）。
- **用「每任务临时 room」代替门厅**：拒。那是 recipe 的工作；门厅的价值恰是「未经预谋」。
- **总览开独立窗口 / Space**：拒。同一画布，只是相机 + 渲染换挡；开新窗口会把注意力层变成另一个要管理的地方。

---

## Open Questions

1. ~~键位三件套（MRU 弹跳、总览、回门厅）审计与最终绑定。~~ **Settled：** ⌥Tab / ⌥O / ⌘K / ⌥H / ⌥`。⌘0 仍是 Fit。
2. claude / codex / grok 的 bell 与提示行为实测（P0 期间填表；决定 Tier 2 覆盖率）。
3. ~~药丸跨房聚合的时机：v1 只本房，还是直接全局。~~ **Settled：** 药丸计数全部 waiting；点击 / ⌥` 可跨房跳转。侧栏房间行小计数仍不做。
4. ~~trackpad 三指上滑在 AppKit 的可得性与系统手势冲突；不可用时总览只留键 + 菜单。~~ **Settled：** 不做三指上滑。⌥O 点按锁定、按住 peek。View ▸ Overview 只切换锁定。
5. ~~门厅改名是否放开~~ **Settled：** 名称与路径都锁死（房子 + `Lobby`，无 room directory）。启动落点（恢复上次 room + 首启门厅）是否最终版仍开。
6. rooms last-opened 列与既有 schema / 迁移惯例的契合。
7. glance 卡是否显示 web favicon / note 首行（v1 否，只有身份 + 状态）。
8. waiting 是否细分「等确认 / 等输入」（v1 不分；MCP note 字段可先承载语义）。

---

## References

- 交互 mock（五张）：`Design/Attention Layer & Lobby Mocks.html`（2026-08-18；claude.ai artifact 的入库副本）
- `MosaicComponents/MosaicTheme.swift` · `MosaicComponents/MosaicPalette.swift`（token 与出圈色注释先例）
- `MosaicCore/CanvasModels.swift:142`（NodeRenderTier）· `:152`（shortcutDigits）
- `MosaicCanvas/TerminalSessionStore.swift:14,206,320` · `MosaicCanvas/TerminalNodeView.swift:181-185,455`
- `MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift:507-513` · `MosaicFeatures/AppFeature.swift:165,176,187` · `MosaicFeatures/Canvas/CanvasFeature.swift:140`
- `MosaicFeatures/NewItemSheetViewController.swift`（⌘N 词汇）
- Docs：`Mosaic · Open Issues.md`（T4 / C6 / C8 / C14 / C17 / M1 / B6 / B7 / R1）· `Mosaic · Workflow Recipes.md`（palette「Later」）· `Mosaic · User-bound Surfaces.md`（runtime / 库边界）· `Mosaic · Campus Feature Inventory.md`（AIWorkstation / cmux 的注意力参考）· `Mosaic · Decisions & Open Questions.md`（rootPath 跨房销钉）
