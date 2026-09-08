# Mosaic · Workspace Hub v3 · 设计契约与实施路线

> 日期：2026-09-06
>
> 状态：设计审议稿（Decision Review 2）；D1 已确认，用户已授权按判断逐步进入开发
>
> 基线：`workspace-refactor` / `b11d491` 之后的 S1–S7 harness 能力
>
> 相关：`Mosaic · Handoff · Workspace Hub v3 会话交接.md`

本文把圆形 Workspace Hub 从概念图整理为可逐项审议的产品契约，并把后续实现拆成
可以独立评审、测试和撤回的小步骤。概念图、用户提案和本文作者的建议都只是设计输入，
不会因为被写进本文就自动成为需求；只有标成“已决定”的条目才具有约束力。

2026-09-06 用户授权在适当时机进入开发，并在进入前提交当前设计资料。实现以已确认的
设计切片为边界；尚未确认的候选继续审议，不需要为已授权切片反复请求开发许可。

## 1. 产品角色

Workspace Hub 是 Workspace 在画布上的空间锚点，用来表达：

- 哪些 tile 共享同一个 Workspace 上下文；
- 这个 Workspace 当前是否有需要关注的成员；
- 如何查看详情、添加成员、隐藏成员和导航；
- 如何在不改变 tile 自由几何的前提下操作成员关系。

Hub 不是：

- 新的 tile kind；
- 装下成员的几何容器；
- 数据流节点或执行管线；
- 一张缩小的 Workspace 设置卡片；
- 自动布局或自动整理入口。

一个 tile 最多属于一个 Workspace。关系事实只来自 `CanvasNode.workspaceID`，不从
位置、相交、连线形状或视觉遮挡推导。

## 2. 决策纪律与当前基线

### 2.1 状态标签

| 标签 | 含义 | 如何升级 |
| --- | --- | --- |
| **约束** | 已有架构、数据或项目级规则；本轮默认不能破坏 | 只有显式重开基础决策才能改变 |
| **方向** | 已认可要解决的问题和大体形态；细节仍可改变 | 通过真实场景检查后拆成具体决定 |
| **建议** | 当前较优候选，不代表用户已经同意 | 比较替代方案、风险与可逆性 |
| **待验证** | 静态文档不足以判断 | 用状态表、原型或 Debug smoke 验证 |
| **已决定** | 选择、理由和放弃项均已记录 | 才允许进入对应实现步骤 |

“用户提出”“此前文档写过”“当前 harness 已实现”都不等于“已决定”。已经存在的行为也
可能只是迁移中的临时状态。

### 2.2 当前条目

| ID | 状态 | 条目 | 依据与边界 |
| --- | --- | --- | --- |
| B1 | 约束 | 归属事实只来自 `CanvasNode.workspaceID` | 不从位置、相交或线形推导 |
| B2 | 约束 | membership 改变不移动或缩放既有 tile | 自由几何是 Workspace 重构的根因 |
| B3 | 约束 | 折叠、LOD 与总览不停止 runtime session | 只改变呈现和命中 |
| B4 | 约束 | waiting 来自显式 runtime 信号 | 不持久化、不进 undo、不默认启用静默推断 |
| B5 | 约束 | 复用 `MosaicTheme` | 不新增 palette、10pt 字体或圆角体系 |
| B6 | 约束 | Workspace 详情使用 macOS 系统 Inspector | 位于窗口右侧；不另建 Mosaic panel/overlay，也不改 Sidebar 信息架构 |
| V1 | 方向 | Hub 使用不同于 tile 的圆形连接器 | 直径、内部信息密度仍待真实 renderer 验证 |
| V2 | 方向 | 关系由 Hub 到真实成员的直接连线表达 | 不画 tile–tile、Hub–Hub 或标签尾部出线 |
| V3 | 方向 | 常用信息渐进披露 | 哪些常驻、hover 或进入 Inspector 尚待验证 |
| R1 | **已决定** | Inspector 显隐由用户控制；selection 只更新 subject | 使用右侧 macOS 系统 Inspector；选择 Hub 不自动打开或关闭它 |
| R2 | **已决定** | canvas 单击 Hub 只做 activation/selection | 不发 camera request；双击、Return 与既有导航入口继续 Fit |
| P1 | 建议 | 正常缩放下名称常显，路径与分支延后显示 | 防止 resting 状态失去身份，需做密度 smoke |
| P2 | 建议 | Inspector 先以只读详情 shell 落地 | 写操作按既有语义 action 逐项接入，不在首个切片打包完成 |
| P3 | 建议 | 空白画布辅助点击保留 Workspace 创建入口 | 入口已存在；字段、默认值和创建后反馈仍开放 |
| P4 | 建议 | ⌘拖动从“创建”统一为选择手势 | harness 已是 marquee，legacy 仍是创建；精确选择语法未定 |
| P5 | 建议 | ⌘G 保留为从选区创建 Workspace 的快路径 | chord 已存在且当前会打开编辑 sheet；是否即时创建未定 |
| P6 | 建议 | 普通拖 Hub 只移动 anchor，Option 拖动整组 | 已有行为方向；需保留隐藏成员与 undo 语义 |
| P7 | 建议 | 退出线段拖动与双击归位 | 减少命中冲突且符合自由几何；仍需核对是否失去必要入口 |
| R3 | **已决定** | wire 线形为 circuit 圆角正交 | 2026-09-07；16 直颈、转角 14、Z/L/D 三族最多三个直角、错位 12、`canvasBackground` 4pt knockout；curve 仅 DEBUG 对照，不做用户设置；规则见 [D3 连接线](<Mosaic · Workspace Hub v3 · D3 连接线.md>)；已落地（`39be803`） |
| R4 | **已决定** | Workspace 名称在圆内；圆内不放 glyph 与计数 | 2026-09-07；最多两行、居中、按弦长取框宽（80pt → 72）、整词不拆；≥ 64pt 13pt、36–64pt 11pt、< 36pt 无字；个数只在折叠时以圆下 `N tiles` 常驻，waiting 仍 `N waiting`；规则见 [D4 圆内名称](<Mosaic · Workspace Hub v3 · D4 圆内名称.md>)；圆内绘制已落地 |

D1 审议新增 R1、R2 两项“已决定”，对应 I1 实现卡已获逐步开发授权；P1–P7 与后续
D2–D4 保留各自状态。后续仍每次只确认少量 ID，不整章打包批准。
D3 线形审议（2026-09-07）新增 R3；圆角正交 circuit 已落地。D3 的圆尺寸、状态矩阵与真机验收仍未完成。
D4 圆内名称审议（2026-09-07）新增 R4；R4 只决定圆内与圆下的内容，不改直径、命中与线形。圆内绘制已落地。

### 2.3 与 S1–S7 的兼容矩阵

当前 `workspace-refactor` 的 HEAD 已包含 S1–S7。v3 是在这条能力链上修改呈现和部分
手势，不是重新开始：

| 已完成阶段 | v3 处理 | 必须保留 | 有意修改或退出 |
| --- | --- | --- | --- |
| S1–S2 · membership / schema | **保留** | `workspaceID` 单一真相、anchor、shortcut、迁移与 round-trip | 无 |
| S3 · harness renderer | **复用架构，替换几何** | AppKit/layer 批量绘制、culling、renderer gate、seed 基础 | 单侧梳/方形卡片、旧端点排序与 wire 路由 |
| S4 · navigation / fold | **部分修改** | Sidebar/⌘⇧digit/⌘K 导航、fold/reveal/overview、Hub drag | canvas 单击不再必然 Fit；selection/activation/navigation 需要解耦 |
| S5a · menu membership | **保留** | batch connect/disconnect/replug、同 Room 校验、undo action | 只调整入口文案与 Inspector 复用 |
| S5b · pointer wiring | **拆分处理** | port drag、candidate highlight、cancel、24pt hit target、Option 整组拖动 | front-column、线段拖动、双击归位、拖入 Hub 后自动重排 |
| S6 · create / context | **保留核心，调整流程** | directory resolver、folder/worktree、quick add、pin、toast、create undo | ⌘G 从 always-editor 改为候选情境快路；marquee 起点规则；front-column 出生 |
| S7 · attention / chrome | **保留状态源，替换呈现** | 显式 waiting、五态数据、restore 不重播、deferred Git、signpost 语义 | 卡片/chip chrome、旧 wire 形状；沿线 pulse 与 Hub ripple 二选一，不叠加 |

这里的“修改/退出”是明确的迁移，不是否认阶段已经完成。旧测试应分成两类：保护语义的
继续通过，固定旧梳状几何、自动归位或 click→Fit 的测试随新决定有针对性地重写。

原路线的 S8（MCP 语义切换）、S9（移除 legacy Region）和 S10（性能、无障碍、rollout）
尚未完成，仍然需要独立阶段，不能塞进一个最终收尾批次。

## 3. 信息架构

Hub 的信息分成四层，避免所有内容永久堆在圆形附近。

### 3.1 常驻身份层

正常可读缩放下始终显示：

- 约 80pt 的圆形 Hub，身份色描边与 wash；
- 圆内 Workspace 名称，最多两行、居中截断（R4）；
- 中性、低对比度的成员关系线；
- 有 waiting 时的圆周状态弧与圆下 `N waiting`；
- 折叠时圆下 `N tiles`；展开时个数由成员与关系线本身承担，不写在圆里。

常驻层不显示：

- 圆内 glyph 或光数字；
- 完整目录；
- Git branch / dirty；
- running 数量；
- Add / Hide / More 工具条；
- 成员列表；
- 危险操作。

### 3.2 Hover / 键盘聚焦层

Hub hover 与键盘 focus 使用同一呈现，不让功能依赖鼠标：

- Hub 轻微放大或浮起，但不改变世界 frame、Fit bounds 或 wire 起点；
- 显示一行截断后的目录或摘要；
- 显示 Add、Fit、Hide/Show、More 轻量工具条；
- 显示成员端点及其可访问命中区；
- 提升本 Workspace 的关系线；
- hover 单个端点时，只突出对应 wire 与 tile 标题栏。

Hover 层使用 screen-space overlay。它不得推动相邻内容、改变锚点、触发持久状态或进入
undo。

### 3.3 Selected 层

选中使用系统 accent，而不是 Workspace 身份色：

- Hub 显示 2pt accent 描边和轻 halo；
- 本组普通 wire 提升，其他 Workspace 的 tile 保持正常可用；
- 若 Inspector 已打开，其内容跟随当前 Hub；
- Inspector 关闭时，选中仍由画布 selection chrome 完整表达；
- Hover 工具条可按 Inspector 可见性去重，但不能因此失去键盘入口。

D1 已决定把 Inspector 当作由用户控制显隐的持久工具，而不是每次单击 Hub 都强制弹出：

- 单击 Hub 只改变 selection，不改变窗口布局；
- 已打开的 Inspector 跟随 selection；
- `Inspect Workspace`、工具条 info、菜单或统一 Inspector 快捷键可显式打开；
- 显式创建 Workspace 后可以提供一次就地改名，但不能依赖 Inspector 必须可见；
- 选中本身不等于 Fit。双击、Return、Workspace 快捷键或 Fit action 才移动相机。

这比“select 必然打开 Inspector”更能避免每次选择都改变窗口 chrome，也保留了用户控制。
实现仍须通过重复选择、空 subject 和系统 Inspector 状态恢复场景验证；验证失败时回到 R1，
不顺势发明自定义 panel。

### 3.4 Attention 层

Hub 只聚合需要用户注意的 waiting。running、succeeded、failed 可以在 Inspector 或
hover 摘要中显示，但不与 waiting 争夺主视觉。

- 新 waiting 事件到达：Hub 可做一次约 600ms 的轻微鼓胀和外扩涟漪；
- 动效结束：保留静态琥珀圆周弧/角标和 waiting 数量；
- 目标成员端点保持琥珀；对应 wire 可以提升，但不做持续流动；
- waiting tile 被现有 focus/input 规则清除后，Hub 聚合立即更新；
- Reduce Motion 下不播放涟漪，直接进入最终静态状态；
- Differentiate Without Color 下增加线宽、外圈或形状差异。

事件策略仍待验证：首次加载已有 waiting 不应伪装成“刚刚到达”；短时间连续事件应合并，
避免多个 Hub 反复弹跳；从 0→1 的提醒可以强于 1→2。动效只影响 presentation transform，
不得改变世界 frame、圆周端点、hit target 或 culling bounds。

不增加常驻呼吸、电流、声音或无限循环动画。

## 4. Hub 状态矩阵

| 状态 | Hub | 邻近信息 | Wire | Inspector | 持久化 |
| --- | --- | --- | --- | --- | --- |
| Resting | 圆、圆内名称 | 无 | 中性低对比 | 关 | 否 |
| Hover / Focus | 轻浮起、端点出现 | 摘要 + 工具条 | 本组提升 | 不自动开 | 否 |
| Selected | accent ring + halo | 可省工具条 | 本组清晰 | 若已开则跟随 | 否 |
| Waiting | 静态琥珀标记；到达时一次涟漪 | `N waiting` | 对应成员增强 | 不强制开 | 否 |
| Folded | 轻双层背板 | 圆下 `N tiles` + waiting；shown / hidden 在 hover | 隐藏成员不画 | 可开 | `isFolded` |
| Revealed | Folded Hub 保持 | `1 shown · N hidden` | 只画已露出成员 | 可开 | 否 |
| Empty | 圆内名称，不写 `0` | 无 | 无 | 可开 | Workspace 本身 |
| Overview | 同 Resting（同一渲染器）+ waiting | 无 | 普通线隐藏 | 关 | 否 |

状态可以组合，视觉优先级为：

```text
键盘焦点 / selected 外圈
          ↓
waiting 状态弧与角标
          ↓
圆内 Workspace 名称
          ↓
普通 hover 与 resting chrome
```

selected 与 waiting 同时存在时，两者必须同时可辨：外侧使用 selection halo，内侧或
局部圆周使用 waiting 琥珀，不能互相覆盖。

## 5. 圆形几何与关系线

### 5.1 初始尺寸

- 设计起点：直径 80pt；验证范围 76–84pt。
- 尺寸不随成员数量增长。
- 名称在圆内，最多两行、按弦长取框宽并截断；长名称不撑大圆（R4）。
- 可见端点约 8–10pt；命中区不小于 24pt screen-space。

最终直径在真实 Debug renderer 中根据空 Workspace、1、2、8、16 个成员共同确定，
不能只根据两成员概念图冻结。

### 5.2 Hub 端点

每条 wire 的起点是“从 Hub 中心指向目标 tile 标题栏锚点的射线”与圆周的交点。
因此：

- 成员在任意方向移动时，wire 仍从正确圆周位置出发；
- 不需要单侧端口列或可增长的 Hub frame；
- 普通移动只重算受影响关系；
- 圆周排序只负责键盘与命中稳定性，不改变 membership。

多个端点过近时，呈现可以聚合，但事实关系不能合并：

- resting：仅保留必要端点，普通端点可弱化；
- hover / selected：恢复目标及相邻端点；
- waiting：目标端点始终可见；
- 密集端点命中采用最近角度 + 稳定 member order，不依赖 6px 精确点击。

### 5.3 Tile 端点

- 优先落在标题栏朝向 Hub 的边缘位置；
- 不进入正文、终端输入区或 resize handle；
- tile resize 后重新计算；
- tile 与 Hub 重叠时显示可见短颈/端点，不能让路径穿过 tile 正文。

### 5.4 Wire

- 普通 wire 为中性 slate，不使用 Workspace 身份色；
- 无箭头、无方向、无持续动画；
- 使用确定性的 circuit 圆角正交走线（R3，2026-09-07 决定；此前的“柔和 cubic curve”作废）：16 直颈离开圆周，
  轴对齐走线，转角 14 圆弧，垂直插入标题栏；Z / L / D 三个路由族最多三个直角；curve 仅 DEBUG 对照；
- 线画在 tile 下方；
- resting 仍需看得出归属，不能默认全隐藏；
- wire 默认不参与 hit testing，避免抢走终端、标题栏与 resize；
- connect / disconnect / replug 从显式 port 或菜单开始；
- 规则、常量、状态梯度与实现路线见 [D3 连接线](<Mosaic · Workspace Hub v3 · D3 连接线.md>)。

历史的“拖动 wire 移动 tile”和“双击 wire 将 tile 归位”建议从 v3 退出，因为它们：

- 与普通拖动 tile 的直接操作重复；
- 会让关系线抢夺命中；
- 暗中恢复已被否定的自动归位语义；
- 难以提供清晰的键盘与 VoiceOver 等价入口。

## 6. Inspector

Inspector 是通用的上下文详情表面，先支持 Workspace，但结构不命名为
`WorkspaceOnlyInspector`，避免未来 tile 详情再建立第二套面板。

### 6.1 打开与布局

- Inspector 的 visible/hidden 是用户控制的窗口 chrome 状态；选择 Hub 只更新其 subject；
- 使用 macOS 原生 Inspector，作为窗口右侧的 trailing 系统表面；
- 不自建 overlay、独立 panel、breakpoint 或第二套响应式状态机；系统负责适应当前环境与恢复显隐状态；
- 可以验证 280–320pt 的 preferred flexible width，但它只是偏好，不能假定系统始终采用；
- Sidebar 保持现状，不因 Workspace Inspector 改变信息架构、模式或宽度策略；
- 打开 Inspector 不自动 Fit，不移动 tile，不改 viewport center；
- 关闭 Inspector 不清除 Workspace selection；显式 Inspect 可恢复；
- 进入 Overview、Jump Palette 或模态 sheet 时按既有 chrome 层级暂时隐藏或降级。

Inspector 不能成为选中状态的唯一反馈，也不能因为选中一张普通 tile 就自动创建第二套
详情面板。未来若支持 tile subject，应复用同一 selection/subject 模型。

### 6.2 内容顺序

1. 名称、摘要；
2. 可选目录与 Git branch；
3. Workspace 色与快捷键；
4. member 列表：kind、名称、状态、隐藏/露出；
5. Add tile、Fit、Hide all / Show all；
6. Move to open space、Move to Room；
7. Rename/Color/Shortcut 的细节编辑；
8. Delete Workspace 危险区。

成员行的点击只选中/导航成员；等待成员遵循现有 reveal + focus 路径。Inspector 不实现
第二套 attention、membership 或 session 控制逻辑。

## 7. 创建与选择交互

### 7.1 空白画布辅助点击

现有 create menu 保留 tile 类型，并在分隔线后保留：

```text
New workspace…
```

选择后继续使用 Workspace editor，但先遵循“完成创建所需的最少字段”：

- Name：允许可靠默认值，创建前可改；
- Folder：optional；不把 Workspace 强制等同于目录；
- Git worktree 等已有专用流程继续使用自己的入口；
- Color / Shortcut 等低频属性优先在 Inspector 或后续编辑中完成，是否放在首屏待验证；
- Create / Cancel。

创建位置是辅助点击的 world point。创建完成后选中新 Hub；若 Inspector 已打开则跟随新 Hub，
否则提供就地改名或 toast，不强制打开面板。不自动生成成员，也不自动创建
Files/Terminal/Agent，除非用户随后选择 Add。

### 7.2 ⌘拖动

现状不是单一行为：harness 下 ⌘拖动已经是 marquee selection；legacy renderer 仍会画
Workspace draft。v3 需要消除这个分叉，但不应为即将退出的 legacy 单独扩大改动。

当前建议的选择语法：

| 起点与手势 | 候选结果 | 理由 |
| --- | --- | --- |
| 空白处 ⌘拖动 | marquee 替换 selection | ⌘在 Mosaic 中临时进入选择模式，普通空白拖动仍用于 pan |
| 空白处 ⇧⌘拖动 | marquee 与原 selection 取并集 | 明确提供 additive marquee，不让单一手势承担两种结果 |
| tile 标题栏 ⌘点击 | toggle 该 tile | 符合 macOS 非连续选择习惯 |
| tile 标题栏 ⌘拖动 | 移动当前选集或该 tile，不启动 marquee | 防止 selection 手势抢走直接操作 |
| tile live content 内 ⌘手势 | 内容优先，除非已有明确 chrome 规则 | 不吞终端、Web 和编辑器快捷操作 |
| 拖动不足阈值 / Esc | 不提交 marquee 变化 | 取消零 mutation |

共同边界：marquee 不创建 Workspace、不进入 persistence/undo，不选中 folded 且未 reveal
的成员。最终选中集合使用与 hit testing 一致的 presented-node 规则。

仍需验证两点：marquee 是“接触即选”还是“完全包围才选”，以及动态预览 selection 是否会
造成大量 live view 激活。未验证前不写成实现要求。

### 7.3 ⌘G 快速成组

⌘G chord 和菜单入口已经存在，当前行为是打开 Workspace editor，并非尚未实现。要审议的
是“始终打开 sheet”是否应改成更快但仍安全的路径。

三个候选：

| 方案 | 优点 | 风险 |
| --- | --- | --- |
| A · 始终 editor | 名称、目录与 membership 在提交前可见 | 高频动作偏慢，重复确认较重 |
| B · 始终即时创建 | 最快，可用 undo 和后续改名 | 混合 membership 时会无提示地从旧 Workspace 抽走 tile |
| C · 情境化快路径 | free tile 快速；replug 时保持明确 | 分支更多，需要清楚反馈 |

当前推荐 **C**：

1. selection 为空：菜单禁用；快捷键触发时显示 `Select tiles first`，不改变状态；
2. 所选 tile 已全部属于同一个 Workspace：不重复创建，选中该 Hub 并提示
   `Already connected to …`；
3. 所选 tile 全部为 free：立即创建 Workspace，使用可预测默认名称，并提供就地改名；
4. selection 包含既有 Workspace 成员或跨多个 Workspace：打开 editor/确认摘要，明确列出
   将被 replug 的数量和来源；
5. 成功后所有 tile frame、尺寸和 z-order 保持不变；
6. Hub 在选集附近的可用位置出生，不占住 tile；
7. 一次 ⌘Z 同时删除新 Workspace 并恢复全部旧 membership；
8. 无效集合整体拒绝，不部分成功。

这种分支承认 Workspace 是“上下文归属”而非普通几何 Group。⌘G 可以作为熟练用户快键，
但 UI 文案继续使用 `Connect as New Workspace…`，避免把语义简化成 Group。

默认名称建议按以下顺序生成：

1. 所有成员解析到同一个目录：使用目录末级名称；
2. 否则使用 `New Workspace`；
3. 同 Room 重名时使用现有唯一化规则；
4. 不使用 Agent 输出、terminal 内容或启发式任务摘要自动命名。

### 7.4 选中后的上下文菜单

在一个或多个 tile 上辅助点击：

- Connect as New Workspace…（⌘G）；
- Connect/Move to Workspace；
- Disconnect from Workspace（适用时）；
- Split to New Room…；
- Move to Room…。

菜单动作和快捷键进入同一个语义 action，不各自维护 mutation。

## 8. 添加成员

Add 只在 Hub hover/focus、Inspector 和上下文菜单中出现，不作为常驻大按钮。

推荐行为：

- 点击 Add：显示现有真实 tile 类型菜单；
- 选择类型后进入“在画布上放置”的预览；
- 点击落点后创建 tile，并显式写入该 Hub 的 workspaceID；
- Esc 取消，零持久变化；
- 新 tile 的默认目录由既有 `TileDirectory` 解析；
- 已有 PTY/Agent replug 时不重启、不发送 cd；
- 可以保留显式端口拖出创建，但不作为唯一入口。

不要恢复“所有新成员自动排到 Hub 正面列”或“连接后归位”。建议默认落点只用于新建
内容，不能移动既有成员。

## 9. 折叠、隐藏与 reveal

- Workspace 折叠继续使用持久 `isFolded`；
- hidden = 显式成员 ∧ Workspace folded ∧ 不在 runtime revealed 集合；
- 隐藏成员及其 wire 一起退出画面和 hit testing；
- session 继续运行，attention 继续聚合；
- waiting 导航只 reveal 对应成员，不自动展开整组；
- Show all 清除 folded；Hide all 设置 folded；
- 单成员眼睛操作只修改 runtime reveal，不给 tile 增加 `isHidden`；
- Overview 不写 `isFolded`。

Folded Hub 在圆下常驻 `N tiles`（含隐藏成员）与 waiting 数，隐藏数在 hover 摘要与 VoiceOver；
不在圆内塞入成员 chip 列表；成员列表由 Inspector 承担。

## 10. 相机与导航

建议把 selection 与 navigation 分开：

- 画布单击 Hub：只 select；已打开的 Inspector 跟随；
- `Inspect Workspace` / info action：打开 Inspector，不 Fit；
- 双击 Hub：Fit Workspace；
- Return（Hub keyboard focus）：Fit Workspace；
- ⌘⇧1…9：导航并 Fit；
- ⌘K Workspace 结果：导航并 Fit；
- Sidebar Workspace：导航并 Fit；
- Inspector `Fit workspace`：导航并 Fit；
- Esc：先退出编辑/菜单/Inspector transient，再按既有层级释放 Workspace focus；
- ⌥O：保持现有 Overview snapshot/restore 契约；
- ⌥`：保持全局最旧 waiting 跳转，并在 folded 时 reveal 目标成员。

Fit bounds = Hub 圆形世界 bounds ∪ 所有显式成员真实 frame。隐藏成员仍计入普通
Workspace Fit，除非未来单独提供 `Fit visible members`，本轮不新增隐式差异。

## 11. LOD

不建立独立 Hub 缩放数字体系，优先复用现有 `NodeRenderTierResolver` 语义。

### Preview / Live 范围

- 完整圆、圆内名称（≥ 64pt 13pt，36–64pt 11pt）、普通 wire；
- hover/focus 信息层；
- selected 与 waiting；
- 可交互端点。

### Thumbnail 范围

- 屏幕空间最小身份标记：36pt 以下只留色圆，不写字；
- 名称只在圆内，不做圆外短名称与碰撞抑制；
- waiting 与 selected 穿透；
- 普通端点和普通 wire 退场；
- 不激活 live tile view。

### Overview

- 每 Workspace 一个 glance 身份：同一渲染器的圆内名称；
- waiting 聚合保留；
- 普通成员只用现有 footprint/identity 表达；
- 不打开 Inspector；
- 点击 Hub 退出 Overview 并导航。

## 12. 层级、命中与遮挡

绘制层级：

```text
canvas floor
  → ordinary wires
  → waiting/selected wire emphasis
  → tile surfaces
  → Hub core and ports
  → hover overlay / Inspector / menus
```

Hub 与 tile 完全重叠时不能自动移动任一对象。建议：

- resting Hub 可以被 tile 遮挡；
- 从 Sidebar、⌘K 或快捷键选中 Workspace 时，显示临时 screen-space Hub proxy；
- proxy 只用于找回与拖动 anchor，不改变持久位置；
- overlap 状态必须进入真实 UI 验收，不靠静态图推断。

任何 wire、端点或 proxy 都不能吞掉：

- terminal 输入；
- tile 标题栏拖动；
- resize handle；
- Web live interaction；
- Canvas pan/zoom。

## 13. Accessibility

- Hub 使用 button/group 合适语义，并提供名称、成员数、折叠与 waiting value；
- hover 信息必须可由 keyboard focus 获得；
- Add、Fit、Hide/Show、More 有键盘与 VoiceOver action；
- 每个成员关系可通过 Inspector/member menu 操作，不要求精确拖线；
- 端点可见尺寸与命中尺寸分离，hit target ≥ 24pt；
- Increase Contrast 提升 Hub/线边界；
- Reduce Transparency 使用实色 surface；
- Differentiate Without Color 为 waiting 增加形状/线宽；
- Reduce Motion 移除 ripple、scale 与 spring，保留最终状态；
- 所有文字仍使用 Mosaic 11/12/13/16 等既有字号。

## 14. 数据与运行时边界

### 持久

- Workspace identity、directory、anchor、accent、shortcutDigit、isFolded；
- tile.workspaceID；
- tile frame、size、z-order 与内容。

### Runtime only

- Hub hover、selected chrome、keyboard focus；
- Inspector visible/selection presentation；
- port hover 与 hit cache；
- wire path cache；
- waiting/running/succeeded/failed 与 arrival ripple；
- revealedMemberIDs；
- marquee 与 create placement preview。

### Undo

- create/delete Workspace；
- Hub anchor move；
- connect/disconnect/replug；
- fold/unfold；
- Option 整组移动；
- ⌘G 的创建 + membership 作为一个 memento。

### 不进 undo

- hover/selection chrome；
- Inspector 开关；
- camera animation；
- waiting 与 ripple；
- marquee 本身；
- reveal 单成员 runtime 状态。

## 15. 关键交互审议

### 15.1 Selection 与 Inspector（D1 已决定）

| 场景 | D1 行为 | 不采用的默认行为 |
| --- | --- | --- |
| Inspector 关闭，单击 Hub | 只选中；画布显示 accent chrome | 自动改变窗口 chrome 并打开 Inspector |
| Inspector 打开，单击另一 Hub | 面板跟随新的 subject | 为每个 Hub 建独立详情 UI |
| Inspector 打开，单击空白 | 清空 subject，面板保留 empty state | 自动关闭再打开造成闪动 |
| Inspector 打开，选择暂不支持的 subject | 显示 empty/unsupported state；不能保留过期 Hub 内容 | 假装仍在检查旧 Workspace |
| 显式 Inspect | 打开 Inspector，不 Fit | 把 inspect 与 navigation 绑在一起 |
| 双击 Hub / Return | Fit Workspace | 用双击控制 Inspector 显隐 |

决定理由：selection、details 和 navigation 是三个不同状态。Inspector 可以合理利用空间，
但它不应成为唯一 selection chrome，也不应劫持每次单击。

D1 交互原型的初步观察：

- `Follows selection + Select + Fit` 会在一次单击中同时改变 selection、camera 和窗口 chrome，
  反馈过重，不应作为默认行为；
- `User controlled + Select only` 允许先看清画布 selection，再由用户决定是否查看详情；
- Inspector 已经打开时跟随另一个 Hub，不再产生 chrome 开关或 camera 动画；
- 显式 Fit 仍可复用 S4 的导航能力，因此分离并不会损失功能。

基于原型检查与本轮确认，上述行为升级为 R1、R2。D1 不决定 Inspector 写操作、最终 Hub
selected chrome、tile subject 详情或多选动作。

### 15.2 Inspector 的系统形态

这里不再比较 Mosaic 自建的 column、overlay 或独立 panel。原生 Inspector 会在适合的 macOS
环境中出现在 trailing column，并由框架按上下文决定呈现；显隐状态的恢复也属于系统行为。
Mosaic 只负责：

- Inspector 的内容层级与 selection subject；
- 用户控制的 visible binding，以及 Inspector 已打开时的 subject 跟随行为；
- preferred flexible width（候选 280–320pt），接受框架按环境调整；
- 打开/关闭后不额外发出 camera request，selection chrome 仍留在画布上；
- 与现有 Sidebar、Overview、maximize 和 sheet 的共存验证，但不借机重做 Sidebar。

因此 D1 撤回 720pt canvas breakpoint、300pt 固定宽度和 Sidebar 模式组合；这些都不是产品
决策。系统行为依据 Apple 的 [`inspector(isPresented:content:)`](https://developer.apple.com/documentation/SwiftUI/View/inspector%28isPresented%3Acontent%3A%29)
与 [`inspectorColumnWidth(min:ideal:max:)`](https://developer.apple.com/documentation/swiftui/view/inspectorcolumnwidth%28min%3Aideal%3Amax%3A%29?changes=_6)。

### 15.3 创建与选择手势

当前建议形成一条有层级的路径：

```text
空白辅助点击 → 明确创建空 Workspace（完整但精简的 editor）
⌘拖动空白   → 只选择 tile
选区 + ⌘G   → free tile 快建；replug 进入确认
成员菜单     → Connect / Move / Disconnect
Hub Add      → 新建并直接加入这个 Workspace
```

这些入口共享语义 action，但不必共享相同的 UI。辅助点击适合“先有 Workspace”，⌘G 适合
“先有 tile”，Add 适合“已有上下文再补 tile”。状态为 **建议**。

### 15.4 Wire 是否可交互

退出 wire segment drag 和双击归位的前提是以下任务均有等价入口：

- connect：圆周 port、tile/selection menu、Inspector；
- replug：port drag 或 `Move to Workspace`；
- disconnect：member menu 或 Inspector；
- navigate：member row、port、快捷键，不依赖点细线。

若这些入口在 keyboard 和 VoiceOver 下成立，wire 就应保持 presentation-only，避免抢终端、
标题栏和 resize。若 prototype 证明 port discoverability 不足，应加强 port/菜单，而不是恢复
整条线命中。状态为 **建议 + 待可访问性验证**。

### 15.5 Waiting 的气泡感

“气泡感”只描述注意力反馈的气质，不预先指定持续动画。建议分为：

1. arrival：一次、可合并、Reduce Motion 可跳过；
2. unresolved：静态弧/角标/数量；
3. selected + waiting：selection 外圈与 attention 内弧同时可辨；
4. restored session：只显示 unresolved，不重播 arrival；
5. cleared：安静退场，不播放庆祝动画。

需要用真实 waiting tile、全局 waiting pill 和 folded Hub 同屏检查，避免三个提醒同时争夺
注意力。状态为 **方向 + 待验证**。

## 16. 设计阶段的小颗粒路线

以下步骤都不修改产品代码：

### D0 · 事实与假设分离

- 标记现有行为、项目约束、用户提案和设计建议；
- 记录 harness/legacy 的已知差异；
- 删除“写进文档即确认”的表述。

停止点：本文 Revision 0。当前已完成文字审计，真实 UI 截图仍未重跑。

### D1 · Selection / Inspector 状态原型（已完成）

- 只做 resting、selected、Inspector open/closed、empty subject、multi-selection；
- 比较 auto-open 与 sticky user-controlled 两种行为；
- 固定使用右侧 macOS Inspector 表面，不触碰 Sidebar；
- 不设计编辑 actions。

原型已覆盖推荐与替代行为，并在 736px/360px 对话呈现宽度下验证点击、Inspector
open/closed 和 camera 状态；没有控制台错误。本轮只将 R1、R2 升级为“已决定”。

停止点已满足：selection 不控制 Inspector 显隐；系统表面本身不再作为候选设计。

### D2 · 创建与选择状态表

- 覆盖右键创建、⌘drag、⇧⌘drag、⌘click、⌘G；
- 覆盖 empty/free/same-workspace/mixed-workspace selection；
- 写出 mouse-down、阈值、Esc、mouse-up 与 undo；
- 不讨论 Hub 视觉。

停止点：每个输入组合只有一个结果，没有隐式 replug。

### D3 · Hub / Wire 静态状态原型

- 0 / 1 / 2 / 8 / 16 members；
- resting / hover / selected / folded / waiting / overlap；
- Light / Dark / Increase Contrast；
- 76 / 80 / 84pt 三个圆尺寸；
- 不加入 Inspector actions 或连续动画。

停止点：确认圆形和直接线在真实 tile 上确实优于当前 harness。

线形部分已在 2026-09-07 决定为 circuit（R3，见 D3 连接线文档与 `Design/Redesign/Workspace Wire 路由.html`）；
圆尺寸、状态矩阵与真机验收仍未完成，本步不改产品代码。

### D4 · Attention 与可访问性原型

- arrival 合并与 0→1 / 1→N 强度；
- Reduce Motion / Differentiate Without Color；
- keyboard focus、VoiceOver actions、24pt port hit target；
- global pill、folded Hub、selected Hub 同屏。

停止点：waiting 可发现但不持续打扰，且不依赖颜色或 hover。

### D5 · 全局一致性复核

D5 不再是所有实现开始前的总闸门。每个 D 步骤只要把对应条目升级为“已决定”，就可以在
获得产品代码授权后进入它自己的最小实现切片；下一项设计可以与上一项实现错开一拍。

D5 在切换默认 renderer 和清理 legacy 之前进行全局复核：只保留有证据的 P/DR 条目，检查
各切片组合后是否冲突。未通过的条目保留现状或选择更小的可逆实验，不以“实现后再看”
替代设计判断。

## 17. 获得授权后的实施路线

每一步只解决一个可见或语义问题。每步都必须能独立通过测试、截图评审，并且不要求下
一步才能回到可用状态。

### I1 · D1 最小垂直切片（已授权）

I1 只实现 R1、R2；开始时先补与本切片直接相关的现状断言，不等待 D2–D4 或完整 H0。

代码核对发现 S4 当前所有 Hub 选择都进入 Fit，Hub 还没有独立的双击 / Return 导航通道。
因此 I1 拆成两个可分别验证的提交单元：

- **I1a · selection 与 navigation**：先新增显式 Hub 导航通道，双击 / Return 使用它；
  单击只激活并展开当前 Hub，不发 camera request。保留现有折叠、成员 reveal、Tab 和
  Overview 导航。使用当前 harness chrome 验证，不切换默认 renderer。
- **I1b · 系统 Inspector**：接入右侧 macOS 原生 Inspector、窗口级显隐与只读 subject。
  当前根窗口是 AppKit `NSSplitViewController`，接入时优先核对 AppKit 的系统 Inspector
  支持；不为使用 SwiftUI modifier 而替换 Sidebar 或重建 live canvas。

I1a 验收通过后可以独立交付；I1b 完成前不能报告整个 I1 已完成。

2026-09-06：I1a 已实现并通过定向自动化验证，见
[`I1a 实施交接`](<Mosaic · Handoff · Workspace Hub v3 I1a.md>)；I1b 已实现并获用户窗口外观验收，见
[`I1b 与窗口整合交接`](<Mosaic · Handoff · Workspace Hub v3 I1b.md>)。
没有更改默认 renderer，也没有完成最终圆形外观或人工 VoiceOver 走查。

**包含：**

- 将 canvas Hub 单击路径与 camera Fit request 解耦；
- 保留双击、Return、Sidebar、⌘⇧digit、⌘K 与显式 Fit 的既有导航语义；
- 接入窗口右侧的 macOS 原生 Inspector，显隐由用户控制；
- Inspector 打开时跟随当前 Workspace subject；空白或暂不支持的 subject 不显示过期内容；
- 只读 shell 仅放足以验证 subject 的 identity、可选 path、member/status 摘要；
- selected Hub 在画布上保留独立反馈，但不在此步冻结最终圆形尺寸和视觉 token。

**明确不包含：**

- Inspector 内的动作接入（包括 Fit），以及 Add、Hide/Show、Rename、Move、Delete 等修改操作；
- tile subject、多选共同动作或 Inspector 内容架构扩展；
- ⌘drag、⌘G、创建、connect/replug、wire 命中和 waiting 动效；
- persistence/schema、undo、runtime session 或 MCP 变化；
- Sidebar 的结构、模式、尺寸或状态管理改动。

**通过条件：**

| 场景 | 必须观察到 |
| --- | --- |
| Inspector 关闭，单击 Hub A | A selected；Inspector 仍关闭；camera 不变 |
| 显式打开 Inspector | subject 为 A；不触发 Fit |
| 单击 Hub B | B selected；Inspector 保持打开并切到 B；camera 不变 |
| 单击画布空白 | selection 清空；Inspector 保持打开并进入 empty state |
| 关闭 Inspector | 当前 selection 不变 |
| 双击或 Return | 对当前 Workspace 执行一次既有 Fit |
| 从 Sidebar/⌘K/快捷键导航 | 继续使用既有导航与 Fit，不改变 Sidebar |

I1a、I1b 各自形成可单独回退的改动，不迁移数据，也不要求后续切片才能恢复旧行为。测试、真实
窗口 smoke 和无障碍焦点检查全部通过后才结束；若原生 Inspector 暴露架构问题，返回 D1
修订 R1，而不是扩张成自定义 panel。

### H0 · 回归基线

- 列出当前 ⌘drag、⌘G、wire 命中与 attention 行为；
- 记录当前 harness Debug 截图和关键测试结果；
- 建立 0 / 1 / 2 / 8 / 16 member fixtures；
- 固定 free tile、folded waiting、Hub/tile overlap 场景。

停止点：仍是当前产品行为；后续差异有可比较基线。

### H1 · S1–S7 契约回归与缺口修补

- 先盘点现有测试，不重复建设已经覆盖的 S1–S7 契约；
- 只补仍缺失或会被 v3 触及的护栏：membership 不改 frame/size/z-order、tile move 不改
  workspaceID、quick add 携带 workspaceID、hidden wire 不可命中；
- 保留 create + membership memento 原子性、invalid replug 整体拒绝；
- 把固定单侧梳、front-column、wire reflow 的测试标为“迁移候选”，此步不删除。

停止点：当前 renderer 和行为不变；知道哪些测试保护语义，哪些只保护旧呈现。

### H2 · 圆周端点纯几何

先以并行纯函数/数据结果存在，不覆盖当前 harness：

- 80pt 仅作已选验证尺寸的起点；
- Hub ray/circle intersection；
- tile title-bar anchor；
- direct cubic curve；
- overlap、零距离、非有限值与密集角度；
- path bounds 与 incremental invalidation identity；
- 只改纯函数与测试，不接产品 renderer。

停止点：新几何尚不进入产品 renderer，可与 S3 旧几何并排比较。

### H3 · 静态圆形 renderer

使用 Debug-only v3 gate 接入 resting presentation，不增加用户可见的风格开关：

- 圆、glyph、数量、名称（2026-09-07 R4 起改为圆内名称，见 D4）；
- 中性 wire；
- 无 hover、Inspector、创建和 attention 动效；
- S3/S7 当前 harness 在通过 smoke 前仍可回退。

停止点：能判断圆形与直接连线是否真的改善归属阅读。

### H4 · LOD、culling 与命中隔离

- thumbnail/overview 退化；
- 24pt port hit targets，但默认非交互；
- wire 不 hit-test；
- Hub/tile overlap 与 viewport edge proxy；
- 3 Hub / 12 tile、8/50 与 1,000 node 指标。

停止点：静态 renderer 已具产品级性能和输入安全，不依赖后续功能。

### H5 · Selection 语法修正

- 复用 I1 已拆开的 selection/navigation 语义，不重复改写 camera 契约；
- 保留 active Workspace、fold/reveal/overview 的既有数据契约，不先发明第二套持久 selection；
- 修改现有 harness marquee，只允许空白起手；
- ⌘click toggle、⇧⌘drag additive；
- tile 标题栏拖动与 live content 不被抢；
- cancel、阈值、folded/hidden/filter 规则。

停止点：只改变选择与相机的耦合，不创建或 replug Workspace；S4 的非画布导航不回归。

### H6 · Hub hover / keyboard focus

- screen-space 渐进信息；
- 摘要、Add/Fit/Hide/More；
- port disclosure 与 single-wire emphasis；
- keyboard focus parity；
- 不引入 Inspector 架构。

停止点：轻操作可发现且不移动世界几何。

### H7 · Inspector 只读 shell

- 复用 I1 的右侧系统 Inspector、visible binding、Workspace/empty subject 与 camera 契约；
- 完成 identity、path、member/status rows 的信息层级与真实数据接线；
- 增加 multi-selection / unsupported subject 的只读说明，不加入写操作；
- 验证 preferred flexible width，但不自建响应式逻辑；
- maximize/overview/sheet 共存行为；Sidebar 保持现状。

停止点：先确认空间与状态模型，没有写操作风险。

### H8 · Inspector actions

按 Fit → member navigate/reveal → Add → Hide/Show → Rename/Color/Shortcut → Move → Delete
的顺序逐个接入既有语义 action。每个 action 单独测试和评审。

### H9 · 创建入口整理

- 空白辅助点击的 editor 只保留必要字段；
- click world point、create/cancel/undo；
- 创建后 selection、就地改名和 Inspector-follow 规则；
- 不改变 ⌘G。

停止点：空 Workspace 正路独立完成。

### H10 · ⌘G 情境化快路径

- 在现有 chord/action 上增加 empty/free/same/mixed guards；
- free selection 即时创建；mixed membership 继续复用 S6 editor，但增加明确 replug 摘要；
- 默认命名、Hub birth、single memento、toast/Undo；
- 不更改 tile frame 或 session。

停止点：快捷创建和 replug 都不会产生隐式结果。

### H11 · Port connect / replug 对齐 v3

- 把 S5b 的 wire session、target highlight、24pt hit target 和 cancel 契约迁到圆周 port；
- 保留 S5a menu action 与 S6 disconnect directory pin；
- 增加 Inspector 等价入口；
- 移除 wire segment drag/double-click reflow、hub-card arm 后自动归位与 front-column placement；
- 取消零 mutation。

停止点：关系编辑符合自由几何，不依赖 Add 创建。

### H12 · Waiting 气泡与聚合

- 复用 S7 `TileAttentionStore`、`knownWaitingIDs` 与五态数据，不建立第二个状态源；
- 静态 waiting 弧/角标先行；
- arrival one-shot、coalescing 与 restore 抑制；
- 若采用 Hub ripple，则替换 S7 沿线 pulse，不同时播放；
- folded/revealed、global pill 与 selection 组合；
- global pill 跳转不回归；
- Reduce Motion / Differentiate Without Color。

停止点：attention 完整，且仍只有一个 runtime 状态来源。

### H13 · 原 S8 · MCP 与下游语义切换

- read/create/update/move/delete/focus 使用 anchor 与显式 membership；
- tile workspace、workspace shortcut、fold/hidden 输出与 UI 一致；
- 批量 replug 原子成功或失败；
- 不切默认 renderer，不删除 legacy Region。

停止点：UI、Sidebar、Room outline 与 MCP 只共享一套关系真相。

### H14 · 原 S9 · 删除 legacy Region 产品语义

- 只在 v3 renderer 和回退证据稳定后删除 region hit-test、resize、layout、wallpaper、fullscreen
  与 geometry membership 兼容路径；
- 删除 legacy ⌘drag 创建，保留 marquee layer；
- 旧 schema 列继续兼容读取，不做破坏性迁移。

停止点：产品路径不再存在两套 Workspace 交互语法。

### H15 · 原 S10 · 性能、无障碍与 rollout

- 8 Workspace / 50 tile 与 1,000 node profiling；
- Light/Dark/Increase Contrast/VoiceOver/Reduce Motion smoke；
- 完整 package 与 Debug app 回归；
- 最后才切换默认 renderer，并移除临时 Debug v3 gate。

停止点：v3 成为默认 Workspace 表达；后续想法在稳定语义层上独立迭代。

## 18. 每步统一验收格式

每个实现步骤开始前写清：

- 本步唯一目标；
- 明确不做；
- 影响文件；
- 新增/修改测试；
- 手动 smoke 场景；
- 回退开关或恢复方式；
- 是否改变 persistence、undo、runtime 或 MCP；
- 下一步依赖，但不得以“下一步会修”作为本步通过理由。

每步完成后只报告：

1. 用户能观察到的变化；
2. 契约测试证据；
3. 尚未进入的后续能力；
4. 是否发现需要回到设计阶段的新问题。

## 19. 下一次只审议什么

D1 已收敛为 R1、R2，I1 已获授权并拆成 I1a / I1b。先提交设计基线，再实现 I1a；下一项设计
进入 D2：

1. ⌘drag 是否统一为从空白起手的 marquee；
2. ⌘click 与 ⇧⌘drag 的增减选语法；
3. 选区 + ⌘G 在 free、同 Workspace、mixed Workspace 三类输入下分别做什么；
4. 辅助点击空白创建与 ⌘G 快建如何共享语义 action，但保持不同 UI；
5. mouse-down、拖动阈值、Esc、mouse-up 与一个 undo memento 的边界。

圆尺寸、hover 工具条、wire 形状和 waiting 动效仍留给 D3/D4。I1 可以与 D2 设计错开一拍
推进；D2 的未决内容不得借 I1 进入代码。
