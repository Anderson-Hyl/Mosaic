# Mosaic · Workspace Hub v3 会话交接

> 日期：2026-09-06。分支：`workspace-refactor`。
> 交接基点：`b11d491`（Document Workspace Hub v2 design baseline）。
> 状态：圆形星座方案获认可为优先探索方向；D1 的 selection / Inspector 行为已确认，
> 用户已授权逐步进入开发；I1 拆成 selection/navigation（I1a）和原生 Inspector（I1b）。
> 本次设计基线提交先于产品代码修改。

## 1. 从哪里继续

实施进展（2026-09-06）：设计基线已提交为 `a443e5e`；I1a 已实现 selection/navigation
分离，下一步是 I1b 原生 Inspector。具体改动、验证与已知基线失败见
[`I1a 交接`](<Mosaic · Handoff · Workspace Hub v3 I1a.md>)。本文后面的“本次文档交接”
和构建记录描述设计基线阶段，不代表后续实现阶段没有构建或提交。

先按 `AGENTS.md` 读取项目基础文档，再读本文、原重构路线和 S5b / S6 / S7 交接。
本文覆盖本轮会话认可的探索方向；旧文档保留为历史与实现索引。交互提案仍需按
[`Mosaic · Workspace Hub v3 · 设计契约与实施路线.md`](<Mosaic · Workspace Hub v3 · 设计契约与实施路线.md>)
中的决策标签逐项审议，不能因用户提出、概念图出现或 harness 已实现就视为最终需求。
发生冲突时，本轮的圆形 Hub、直接成员连线、自由几何原则优先于旧的单侧梳、方形内核和连接后归位。
本文不是像素级最终规格，也不是实现完成报告。

后续审议确认采用“设计与实现错开一拍”：每个设计切片形成明确决定后，可在单独获得产品
代码授权时进入对应的最小实现切片，不等待所有设计完成。2026-09-06 用户已授权按判断
开始开发，并要求开发前提交设计资料。当前确认：Inspector 显隐由
用户控制且 selection 只更新 subject；canvas 单击 Hub 只 selection，不 Fit。远程控制问答
不属于 Mosaic 功能需求，不得据此恢复 Companion、添加远程服务器或 iOS target。本次未
启动远程服务、未生成配对码。

## 2. 问题根源与成功标准

旧 Workspace 用矩形框包住所有成员，暗含位置、尺寸和布局约束，与 tile 可自由摆放、调整大小冲突。
用户因此几乎不创建 Workspace，但仍然需要明确的上下文归属。

典型场景：修复一个 bug 时开两个不同的 Agent；它们在画布上自由移动后，容易与其他项目的 Agent tile 混淆。
Workspace 的语义可以是任务、主题、某个路径，或没有内容的占位表达；不能强制等同于 Git 仓库或目录。

成功标准：**tile 保持原有自由度，用户仍能一眼看出哪些 tile 属于同一个 Workspace。**
归属首先靠图形关系被感知，而不是逐张阅读 tag。

## 3. 用户反馈的收敛过程

- ComfyUI 只提供视觉参考。Mosaic 没有节点间的数据流、执行顺序或输入输出管线。
- “章鱼”只是最早的比喻，不是拟物造型要求；最终偏向圆形 Hub 的星座结构。
- tile 必须沿用当前真实形态和可调整尺寸，不能为适配概念图而替换 live 内容或统一尺寸。
- Hub 不能像另一张内容 tile；身份连接器必须有明显不同的轮廓。
- 只有 tag、没有线的方案被否定；凭空出线、尾部出线、标签或按钮出线也被否定。
- 图中任何 tile 连 tile 都是错误，不是概念简化。
- 最后一版补充了现有 Workspace 功能；用户认可其整体方向，但后续特别说明其中许多要求
  只是个人提案，需要从最佳实践重新判断，不能直接视为实现授权。

## 4. 收录的概念图

### 功能整合版（主要参考）

![圆形 Hub 功能整合概念图](<../Design/Redesign/Workspace Hub v3 - Functions.png>)

主画面：Auth timeout Hub 直接连接两张不同大小的 Agent/终端示意 tile；Client portal Hub 连接 Web；Scratch 不归组。
右侧是选中 Hub 的详情示意，产品中应落在 macOS 原生 Inspector；底部是创建、Workspace
操作、成员上下文、隐藏与导航四组交互。概念图不表示把 Workspace 加入或重做 Sidebar，
Sidebar 信息架构保持现状。右侧和底部属于说明性展开，不要求同时常驻，也不表示增加
第二个画布 Hub。

### 星座基础版（形态参考）

![圆形 Hub 星座概念图](<../Design/Redesign/Workspace Hub v3 - Constellation.png>)

图片已复制进仓库，不依赖会话临时目录。生成来源为本会话的 Astra 设计讨论与图像迭代。
图片是概念参考：终端输出、waiting/running 示例不构成运行状态推断规则；控件尺寸、字体、图标和菜单以真实实现及 MosaicTheme 为准。
尤其不能从图里的眼睛按钮推导出新的持久化 tile.isHidden 字段。

## 5. 设计与数据契约

### 归属不是容器

- 一个 tile 最多属于一个 Workspace，事实来源是显式 `CanvasNode.workspaceID`，不是 frame 是否相交。
- free tile 指保持自由几何的 tile；加入 Workspace 不会将它变成槽位子视图。未归组 tile 仍可存在。
- Hub 是 Workspace 的画布投影，不是新 tile kind；Workspace 保存 anchor，不用包围矩形定义成员。
- 名称、描述、目录分别表达身份与上下文；目录可空，不要求描述有内容。
- Fit 使用成员和 Hub 的派生 bounds。临时选择框或 Fit bounds 不得重新变成持久的区域容器。

### 圆形 Hub 与直接连线

- Hub 采用圆形连接器，圆内放 Workspace 名称（最多两行），不放图标与成员数；可选路径/分支、快捷键、状态摘要在邻近信息层展示。
- Add、Hide/Show、更多操作与信息层布局协调；完整信息应可在详情中访问，长名称截断、长路径不能撑大连接圆。
- 每条成员关系线的 Hub 端严格落在**圆周**；tile 端落在当前 tile 标题栏附近的可识别锚点。
- 每条线直接连接该 Hub 与其成员，无方向、无箭头。禁止 tile–tile、Hub–Hub、信息尾部或空白位置出线。
- 中性柔和曲线为概念方向；颜色、透明度和选中层级复用 MosaicTheme。身份色不能替代结构识别。
- 普通可读视图必须能看到归属线，不能默认只剩 tag。离屏、遮挡、远景可退化，但须验证仍能识别归属。
- 不做持续数据流动画；注意力动效沿用既有边界，是否保留一次性沿线提示需要验证不会暗示流动。
- 圆直径约 72–84pt 仅为实现起点，尚未冻结；不沿用 v2 的 128×128 方形框、固定正交两弯或单侧端口列。
- 2026-09-07 决定（契约 R3）：线形为 circuit 圆角正交，弯数由 Z / L / D 路由族决定、最多三个直角，curve 仅 DEBUG 对照；
  上两条中的“柔和曲线”与“固定正交两弯”以 [D3 连接线](<Mosaic · Workspace Hub v3 · D3 连接线.md>) 为准。圆角正交 circuit 已落地（`39be803`）。
- 2026-09-07 决定（契约 R4）：名称入圆，圆内无 glyph 与计数；个数只在折叠时以圆下 `N tiles` 常驻，waiting 仍 `N waiting`。
  规则与数值见 [D4 圆内名称](<Mosaic · Workspace Hub v3 · D4 圆内名称.md>)。圆内绘制与 hover Fit / Fold / Edit 已落地。

### 自由几何与会话保持

- 移动、缩放、调整尺寸、改变叠放顺序，不改变 workspaceID。
- 显式连接、断开、换接不自动重排已有 tile，不改变其尺寸；不能复用“连接并归位到正面列”的旧行为。
- Hub 普通拖动只改 anchor；Option 拖 Hub 延续整组平移，隐藏成员也参与同一位移。
- 新建 tile 可提供默认出生位置；拉出创建以用户选择落点为目标，不把已有成员吸回一列。
- 取消手势不提交数据；成员操作复用统一语义 action，保证 undo/redo 和 UI/MCP 一致。
- 连接或换接不重启 Agent/PTY，不注入提示词或隐式 cd；目录只影响适用的新会话默认上下文。
- 保留目录 resolver、断开时 pin 上下文、启动目录不一致提示。Restart here / Send cd 仅在既有 Terminal 条件成立时显示或启用，不泛化到 Agent。

### 隐藏、显示与注意力

- Workspace 折叠使用既有 `isFolded`；单成员临时露出属于 runtime `revealedMemberIDs`。
- 隐藏成员与对应连线一起退出画面及命中，不停止会话；再次显示恢复原有几何，而非重新排列。
- 隐藏成员仍应参与占位计算，但这不承诺用户主动重叠后能无损自动避让。
- Hub 折叠时在圆下显示成员总数；隐藏/露出情况在 hover 摘要与 VoiceOver；注意力摘要须确有来源；点击 waiting 可以按现有机制露出并导航。
- waiting/running 等状态只在 runtime，不写 SQLite、undo；等待必须显式报告，静默或 shell 提示符不是等待证据。
- 总览是临时展示，不应改写持久折叠状态。逐成员眼睛按钮的具体显隐语义仍需和上述模型对齐。

## 6. 现有功能如何保留

| 能力 | v3 落点与边界 |
| --- | --- |
| 创建 Workspace | 保留 Folder / Git worktree 等现有入口；允许无目录的逻辑分组；创建 UI 需验证空值路径 |
| 拉出新 tile | 从明确 Add/连接入口开始，显示真实 tile 类型的创建预览；空白落点创建并显式赋 workspaceID |
| Quick add | Agent / Shell / Files 及其他现有类型沿用创建链；不新增工作流 recipe |
| 身份与详情 | 名称、描述、目录、分支、颜色、快捷键、成员与状态完整可访问；Git 查询不进入 draw/layout |
| 成员菜单 | Connect / Move to Workspace / Disconnect；保持会话与已有 tile 几何 |
| 组级可见性 | Hide all / Show all，以及折叠后的局部露出；眼睛按钮不得偷偷引入另一套数据模型 |
| Fit / 导航 | 沿用 Workspace 快捷键、sidebar、Jump Palette、总览和 waiting 导航；相机使用派生范围 |
| Move to open space | 保留显式整组移动意图，用所有成员（含隐藏）的真实范围求空位，不使用旧矩形尺寸 |
| Move to Room | 保留显式整组搬迁，处理成员关系、相对几何和上下文；不根据空间范围带走其他 tile |
| Rename / Color / Shortcut | 保留现有能力，放入详情或更多菜单；不是为 Hub 发明第二套命令 |
| Delete | 保留确认和“同时删除成员”选项；默认只删除 Workspace、断开成员，不隐式销毁成员 |
| Layout / Wallpaper / region fullscreen | 属于矩形时代能力，不能按“多数功能不变”机械保留；原重构路线已决定退出 Hub v1，本轮未授权恢复 |

保留功能不等于锁定旧菜单的每个位置。旧布局/壁纸数据的兼容处理沿用迁移路线，不在显示重构中破坏性删除旧列。
线段拖动、双击收回、拖 tile 到 Hub 的 arming 等旧手势需要重新核对；不因旧文档写过就自动纳入新版。尤其“收回/归位”不能覆盖自由几何原则。

## 7. 当前代码与待核查差距

交接时工作区原本干净，HEAD 是 `b11d491`，并非另有未提交的新版设计实现。
已有 S3–S7 的 harness、成员关系、导航、折叠、创建与注意力基础；这不表示圆形 v3 已落地。

| 入口 | 下一位开发者检查内容 |
| --- | --- |
| `MosaicCore/CanvasModels.swift` | Workspace anchor、显式 workspaceID 与独立 node frame |
| `MosaicCore/WorkspaceHarnessGeometry.swift` | 现有 expanded frame、单侧端口、front-column 出生策略；替换为圆周端点和直接曲线 |
| `MosaicCanvas/WorkspaceHarnessController.swift` | Hub chrome、模式切换、屏幕/世界坐标、连线绘制、命中、隐藏与导航 |
| `MosaicCanvas/CanvasNodeHostView.swift` | 使用真实 tile 与标题栏锚点；端口不得吞掉内容点击或 resize |
| `MosaicCanvas/InfiniteCanvasNSView.swift` | DEBUG renderer 选择、旧 region 路径、拖入 Hub 后自动归位例外 |
| `MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift` | quick add / 拉出创建必须携带 workspaceID；保留真实类型创建链 |
| `MosaicFeatures/Canvas/CanvasFeature.swift`、`AppFeature.swift` | membership action、frame memento、undo；清理隐式 reflow 的调用 |
| `MosaicPersistence/RoomOutline.swift` | 跨 Room / open-space 的成员选择与占位，避免旧 compatibilityFrame 代替真实成员范围 |
| `MosaicFeatures/Agent/MosaicAgentServer.swift` | MCP update/read/move 的成员、shortcut、fold 一致性 |

以上路径均相对于 `MosaicPackage/Sources/`。下面是本会话早期评审线索，**未在交接阶段重新复现，也未修复**，不可当作已验证回归结果：

1. quick add 可能漏传 workspaceID。
2. 隐藏线可能仍命中；某些 tile→Hub 换接路径不可达；线段可能抢走 tile 点击。
3. MCP 只更新 shortcut 的请求可能静默不生效。
4. 跨 Room 避碰可能仍只看旧矩形。
5. legacy size/layout/wallpaper 的 round-trip 与新模型不一致；先判断应保留的兼容义务，不恢复已退出的功能。
6. `WorkspaceRegionTests`、`CanvasPersistenceTests` 等旧测试可能保留旧语义，需逐项映射而非直接删除。

## 8. 建议实施顺序与验收

1. 先锁定 membership 不改 frame、quick add 有归属、隐藏不可命中的测试；修复基础语义缺口。
2. 在 harness 下实现圆形 Hub、直接圆周连线及真实 tile 标题栏端点；维持 AppKit/layer 批量绘制、culling 和现有 live view 生命周期。
3. 接入信息层、详情、Add/拉出创建、Hide/Show、成员菜单、整组平移、Fit 和跨 Room；不要同时重写 tile 内容。
4. 验证浅色、密度、可访问性、会话保持和持久化，再决定切换默认 renderer；清理 legacy 另按原路线进行。

- [ ] 两个 Workspace 的不同尺寸 tile 交错摆放，另有未归组 tile；无需逐张读 tag 即能看出归属。
- [ ] 任意方向、resize、拖动与缩放后，线仍从圆周到正确标题栏端点，无 tile–tile 或尾部出线。
- [ ] Hub 与 tile 重叠、端点拥挤、长名称/路径、空 Workspace、单成员、离屏成员均有真实 UI 检查。
- [ ] 连接/换接/断开前后 frame 不变；取消无修改，undo/redo 完整，跨 Room 无效连接拒绝。
- [ ] 新建 Agent/Shell/Files 的 workspaceID、落点和目录正确；已有会话不重启、不收隐式 cd。
- [ ] Hide/Show、局部 reveal、waiting 跳转、重开 Room、删除组后恢复可见均正常；隐藏线不响应鼠标。
- [ ] 普通拖 Hub 与 Option 整组拖动语义不同，隐藏成员参与后者；Fit/open-space 不遗漏成员。
- [ ] 线不会抢走终端输入、标题栏拖动和 resize；菜单、键盘和 VoiceOver 有等价入口。
- [ ] 深色/浅色、Increase Contrast、Differentiate Without Color、Reduce Motion、远景仍能辨认关系。
- [ ] 先以 3 Hub / 12 tile 验证，再看 8 / 50 密度与 1,000 node 性能；记录实际结果，不能用概念图代替。
- [ ] Core / Features / Persistence / Canvas / MCP 回归通过后，才报告实现完成。

待确定：圆的最终尺寸、文字布局、Inspector 内容与打开策略、圆周密集端点排序和命中、遮挡策略、LOD 阈值、逐成员可见性按钮的确切动作。
这些不重新打开已确认的“显式归属、圆形连接器、直接连线、自由 tile”方向。

## 9. 构建与安装的会话记录

本会话早期曾生成工程、构建 Debug 并安装到 `/Applications/Mosaic Debug.app`；那是旧实现，不是 v3。
当时的构建命令供后续复用，不能视为本次验证：

```sh
xcodegen generate
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug -derivedDataPath .build/DerivedData build
```

Harness 有单独启动参数，不能只打开普通 Debug App 就判断新版不存在：

```sh
open -n '/Applications/Mosaic Debug.app' --args -MosaicDebugWorkspaceSeeds YES
```

Seeds 是调试数据入口；后续先检查 seed 实现和当前应用实例，避免把真实 Room 与测试场景混淆。
不应为了传参自动杀掉正在运行的会话。当前运行实例是否带参数，交接时未重新确认。
此次文档交接不运行构建、不覆盖 Applications、不提交或推送 Git。

## 10. 历史索引

- [原重构路线](<Mosaic · Workspace Connector Refactor.md>)：阶段安排与迁移背景；形态冲突以本文为准。
- [Hub v2](<Mosaic · Handoff · Workspace Hub v2 设计规范.md>)：方形候选历史，不再是最新显示基线。
- [S5b](<Mosaic · Handoff · Workspace S5b.md>)、[S6](<Mosaic · Handoff · Workspace S6.md>)、[S7](<Mosaic · Handoff · Workspace S7.md>)：已存在实现的交接。
- [UI redesign](<Mosaic · Handoff · UI Redesign.md>)：主题 token、真实 tile chrome 与视觉纪律。
- [Attention Layer](<Mosaic · Handoff · Attention Layer.md>)：注意力的来源、runtime 与导航边界。
