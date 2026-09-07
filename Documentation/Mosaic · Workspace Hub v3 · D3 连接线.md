# Workspace Hub v3 · D3 连接线

日期：2026-09-07。承接 H2b（`WorkspaceCircleRouting`）与设计契约 §16 D3 的线形部分。
本步不改产品代码；交付为本文与 `Design/Redesign/Workspace Wire 路由.html`（交互设计稿，同时是路由算法的参考实现）。

决定（Anderson，2026-09-07）：wire 线形采用 **circuit 圆角正交**（契约 R3）；curve 只作 DEBUG 对照，不做用户设置。
本轮只交付方案文档与设计 HTML，实现留到单独授权的切片。

参考：[StitchDesign/Stitch](https://github.com/StitchDesign/Stitch) 的 `Stitch/Graph/Edge/`（CircuitLine、ForwardEdgeHelpers、
BackwardEdgeHelpers、CurveLine、DrawnEdge、EdgeUtils、PortDragActions、EdgeEditingState、NodesView、NodeConstants）。

## 事实核对

- circle preview 现在的线由 `MosaicCore/WorkspaceCircleRouting.swift` 生成：一段 cubic，control1 在弦上 1/3，control2 沿接收边
  外推 min(弦长/3, 48)；Hub 在 tile 正下方时两段 C1 连续 cubic 绕侧边。端点由 `WorkspaceCircleGeometry.endpoints` 在标题栏
  top / left / right 三边取最近锚点，corner inset 6。`WorkspaceCircleRouteCache` 以 (anchor, frame, titleHeight) 失效。
- 渲染：`WorkspaceHarnessLayer.draw(in:)` 每个 command 一段 cubic 一条 path，round cap，没有设置 lineJoin，没有底描边。
  circle 模式颜色 `grayText` × `WorkspaceRelationLOD`，1.5pt screen-space 常量；comb 模式用 Workspace 身份色。
- 拖线预览：`WorkspaceCirclePreviewView` 从 ＋ 手柄到指针画直虚线（6/4，2pt，身份色）；经过无归属 tile 时吸附到描边边缘。
- 文档冲突：v2 规范 §3/§4.2 冻结过"16 直颈、圆角正交 ≤2 弯、转角 14、主线 1.5、底描边 4"；v3 契约 §5.4 写"柔和 cubic curve"；
  v3 交接写"不沿用固定正交两弯"；契约 §16 把 wire 形状留给 D3。以上都不是已决定的线形。
- Stitch 的边画在节点之下（`NodesView` 的 `.background`），与 Mosaic 线在 tile 之下一致；但 Stitch 的边可点选。
- 工作区当前有大量未提交改动（legacy region 移除等），本步没有触碰任何源码、测试或工程文件。

## Stitch 对照

| 项目 | Stitch | Mosaic 现状 | 本方案 |
| --- | --- | --- | --- |
| 线形 | `EdgeStyle` 用户设置：circuit / curve（默认）/ line | 直连 cubic | circuit；curve 仅 DEBUG 对照 |
| 正向路由 | H‑V‑H：`from → (midX, from.y) → (midX, to.y) → to`；midX = 半程 ± 24·输出序号，钳到离两端 ≥20（拖动中 8） | — | 族 Z：直颈 → 入口轴走线 → 分割 → 垂直插入；分割 ± 12·序号 |
| 反向 / 绕行 | 目标在源左侧 <40 时 H‑V‑H‑V‑H：先外伸 40(+24·序号)，在两节点连接端口最大 y 距离的一半横穿 | Hub 在正下方时两段 C1 cubic | 族 D：侧向圆周点出发，绕出 24，上到标题栏带底端，横插 |
| 圆角 | 几何是尖角折线；圆角来自 12pt 粗线 + `lineJoin .round` | 无折线 | 几何圆弧，半径 min(14, 相邻段一半)，每弧一段 cubic |
| 直颈 | curve 12 / line 14 | 无 | 两端各 16，空间不够按比例收缩 |
| 端点 | 固定端口行（输入左、输出右），anchorPoint 由 view 上报 | 标题栏 top/left/right，锚点随 Hub 滑动，inset 6 | 同现状，inset 改 10 |
| 线宽 | 12pt（`NODE_ROW_HEIGHT`），随画布缩放 | 1.5pt 常量 | 1.5pt 常量 + 4pt `canvasBackground` knockout |
| 层级 | 节点之下 | tile 之下 | tile 之下（不变） |
| 颜色 | 端口状态：noEdge 灰 / edge 主题色 / loop 蓝 / highlighted（选中节点或边） | `grayText` × LOD | `grayText` × LOD；hover / selected / waiting 本组 0.65 |
| 动画 | 节点位移时 midX/midY/外伸线性 0.3s，拖动中关闭 | 无 | 无 |
| 命中 | 边可点选，选中边 zIndex 提升 | 不命中 | 不命中（不变） |

借：直颈 + 轴对齐走线 + 垂直入口的插头感；同源多线错位；正向 / 绕行两个路由族；拖动中收紧最小段长；
"选中节点则它的边一起提升"。不借：粗线、可点选的边、随缩放的线宽、方向语义（Mosaic 的线是归属，不是数据流）。

## 方案

### 骨架：一套 waypoint，两种线形

世界坐标（100% 相机，y 向下）。Hub 圆心 C、半径 r；tile 矩形 R、标题栏高 h；锚点 corner inset i。

1. **入口边与锚点 T**。可用边：left 当 C.x ≤ R.minX；right 当 C.x ≥ R.maxX；top 当 C.y ≤ R.minY；多边可用取锚点最近者，
   平局按 top、left、right 固定顺序（与 H2a 相同）。锚点在允许区间内朝 Hub 滑动：left/right → (edge.x, clamp(C.y, R.minY+i, R.minY+h−i))；
   top → (clamp(C.x, R.minX+i, R.maxX−i), R.minY)。Hub 与标题栏同高时线是 0 弯直线。
2. **出发与直颈**。u = normalize(T−C)，圆周点 S = C + r·u，直颈末端 N = S + n·u；入口内法向 d_in，入口直颈起点 E = T − e·d_in。
3. **路由族**。第一段的轴向取 u 的主导轴，保证直颈到轴向的转角 ≤ 45°：
   - 族 Z（主导轴与入口轴相同，两个直角）：`N → (m, N.y) → (m, E.y) → E`（横向入口；纵向入口对称）。
     m = 入口轴中点 + 错位，钳到离 N、E ≥ ρ；N 与 E 同高时退化为直线。
   - 族 L（主导轴与入口轴垂直，一个直角）：`N → (N.x, E.y) → E`；若 N 已越过 E，缩短入口直颈到 N.x。
   - 族 D（绕行，三个直角）：Hub 在标题栏带之下且 C.x ∈ [R.minX−c, R.maxX+c] 时，从侧向圆周点出发（u = (∓1, 0)），
     `N → (x_s, C.y) → (x_s, E.y) → E`，x_s = min(R.minX−c, N.x)（右侧对称）；N 已在 x_s 外侧时去掉第一段横走。
     较近侧优先，平局取左；T 取该侧标题栏带底端。
   - 错位：offset = (k − (K−1)/2)·p，k 是成员在 Workspace 内的稳定序号（实现取 UUID 字符串序，与 `GeometryFingerprint` 一致，
     不用 `nodes` 数组序），K 是成员数。只随 membership 变化。
   - 迟滞：上一次的 (edge, family) 参与下一次计算。最近候选只比上一次好不到 max(16, 8%) 且上一条边仍可用时保持 edge；
     |u.x|/|u.y| 在 [0.85, 1.18] 内保持 family。只存在 runtime 缓存，不进 Input 相等性，不持久化。
   - 退化：可用长度 avail = |T−C| − r。avail ≤ 8 只画 S→T 短桩；否则 n、e 取 min(16, 0.4·avail)，ρ 取 min(14, 0.25·avail)。
   - 遮挡：圆与 tile 相交返回 occluded，不画线；proxy 另议。
4. **圆角**。每个内部 waypoint 换成切弧：半径 = min(ρ, 相邻两段各一半)，切点离顶点 r·tan(φ/2)，一段弧一段 cubic
   （handle = 4/3·tan(φ/4)·r）；直段是退化 cubic；转角 < 3° 略过。输出仍是 `[CubicBezier]`：`CubicBezier.bounds`、culling、
   采样测试全部复用。Route 额外暴露 `hubPoint`、`tilePoint`、`family`、`waypoints`、`corners`。
5. **curve 对照**。同一骨架，圆角半径不设上限（只受相邻段一半限制），直颈不变；即 Stitch `CurveLine` 的观感。
   只通过 DEBUG 启动参数 `-MosaicDebugWireShape circuit|curve` 切换，默认 circuit。

### 数值

| 常量 | 值 | 来源 |
| --- | --- | --- |
| Hub 半径 r | 40 | H3 80pt 圆，尺寸未冻结（76–84 验证） |
| 直颈 n / e | 16 / 16 | v2 §3 接口直颈 |
| 转角半径 ρ | 14 | v2 §3；等于 `MosaicTheme.cornerRadiusLarge` |
| 绕行 clearance c | 24 | H2b 现值 |
| 错位 pitch p | 12 | Stitch 24 的一半：线细 8 倍 |
| 锚点 inset i | 10 | 等于 `cornerRadiusMedium`；原 6 会落在 tile 圆角弧上 |
| 标题栏高 h | ≈34 | `TileChrome.titleBarHeight(theme:)` |
| 主线 / knockout | 1.5 / 4 screen pt | v2 §3；knockout 用 `canvasBackground` |
| 短桩阈值 | 8 | 本文 |

### 墨水与状态

- 中性 `grayText`，1.5pt screen-space 常量线宽；`lineCap` 与 `lineJoin` 都是 round；每条线一条 path。
- 先用 `canvasBackground` 画 4pt knockout 底描边（把点阵网格从线下清掉，深浅色都成立），再画主线；waiting 线最后画。
  这是 v2 §3 的"底描边"，用现有 token 实现，不加颜色。
- 透明度：resting 沿用 `WorkspaceRelationLOD`（100% 相机 0.5，向缩略阈值降到 0.14）；hover Hub、selected / focused /
  expanded、waiting 成员都把本组提升到 0.65。waiting 的琥珀只在 Hub 弧线、数量文字和 tile 端点，不染线。
- 无箭头、无流动动画、不命中、不做障碍物绕行、不做用户级线形开关；Reduce Motion 与 Differentiate Without Color 下无差别，
  因为本方案没有动画，也不用颜色编码状态。
- 端点：hub 端从圆盘下方露出，tile 端直插轮廓；端口圆点与 hover 披露属于 H6 / H11。

### 拖线预览

有候选 tile（V3r13 待接入态）时，虚线改走真实路由到候选锚点，松手前就看到最终线形；无候选时保持直虚线到指针。
路由在世界坐标计算（controller 提供候选 tile 的世界 frame 与 Hub anchor），变换到视图坐标后交给 `WorkspaceCirclePreviewView`。

### 缓存与失效

`WorkspaceCircleRouteCache.Input` 增加 siblingIndex（UUID 序）；上一次 (edge, family) 从已有 entry 的 result 读取，
不放进 Input 相等性，否则第一次几何变化会让所有 entry 重算。纯相机变化不重算；移动一个 tile 只重算它自己；
成员增减重算序号受影响的成员；线形切换清空该缓存。

### 明确不做

- 不画箭头，不做流动动画，不做整条线命中，不做障碍物绕行，不做用户级线形开关。
- 不改 tile 端口、hover 披露、Hub 端口圆点（H6 / H11）。
- 不切换默认 renderer，不改 comb harness 的线形（只做 command 结构的机械改动）。

## 决策标签变更

- v3 契约 §5.4"使用确定性的柔和 cubic curve"→ 确定性的 circuit 圆角正交走线；curve 仅 DEBUG 对照。
  契约 §2.2 新增 **R3（已决定）**，§5.4 对应条目已改写；原重构路线的"Wire 路由"节与 v3 会话交接各加一条版本提示。
- v3 交接"不沿用 v2 的固定正交两弯"→ 弯数由路由族决定：Z 两个直角、L 一个、D 三个；不是固定两弯。
- v2 §3 的直颈 16、转角 14、主线 1.5、底描边 4 恢复使用；底描边是 `canvasBackground` knockout，不是暗色 token。
- 锚点 corner inset 6 → 10。
- 未变：不命中、无箭头、无流动动画、画在 tile 之下、中性色、LOD、waiting 琥珀只在 Hub 弧线与端点。

## 本步验证

- `Design/Redesign/Workspace Wire 路由.html` 自检：固定 tile (100,100,300,240)，32 方向 × 半径 500/120 × circuit/curve，
  加 4 项专项（正下方走 D/left、重叠 occluded、迟滞保持 left、错位 12）。结果 **PASS · 132 通过 / 0 失败**。
  断言：采样点不进入 tile 内部、都在 bounds 内、直角数 ≤ 3、弧半径 ≤ 14、出线沿圆周外向、段连续、末端落在锚点、确定性。
- Chrome 手动检查：深 / 浅色各一遍；拖 Hub 到 tile 正上方变为 occluded、拖到右侧四条线分别切换为 L/right、Z/right、L/left、
  L/left（其中 Preview 因迟滞保持 left）；zoom 2 时线宽不变；waypoint 叠加、hover 手柄、waiting 弧线、错位、knockout 均可见；
  circuit / curve / 现状直连三种线形同一几何对照。控制台无错误。
- 未构建、未跑测试、未提交；没有修改任何 Swift 文件。
- 2026-09-07 10:45 工作区曾被另一会话回滚，本文与 HTML 曾整体丢失，已按同一内容重建；复核时以磁盘上的文件为准。

## 验收清单（实现后，真机）

- [ ] 单成员四向、拖 Hub 绕 tile 一圈：线始终从圆周出、垂直入标题栏，不穿正文；跨 45° 不抖。
- [ ] Hub 在 tile 正下方走 D；平局取左。
- [ ] 两张同向堆叠 tile 的分割点错位 12，不重叠。
- [ ] 8 / 16 成员在真实 tile 尺寸下仍能读出归属；穿过非成员 tile 的段不被误读为插入（专项目视）。
- [ ] 深 / 浅色 knockout 在点阵上成立；zoom 0.5 / 2 线宽不变。
- [ ] 拖线预览在候选 tile 上沿真实路由；无候选时直虚线。
- [ ] Reduce Motion / Differentiate Without Color 无差异。
- [ ] 1000 成员投影耗时不高于 H4a 基线（12/50/1000 成员各 60 次相机变更，重算次数不增长）。

## 实现方案与 Stitch 借鉴

Stitch 的边是 SwiftUI 视图：每条边一个 `Shape`，在 body 里按当前端口位置现算折线，靠 `@AppStorage` 的 `EdgeStyle`
切换线形，靠 `animatableData` 让分割点在节点位移时插值。Mosaic 的线是一个 CALayer 的批量绘制，几何在世界坐标缓存，
每帧只做变换。架构不同，可借的是规则和几个机制，不是视图结构。

| 层 | Stitch（`Stitch/Graph/Edge`） | Mosaic 现状 | 本方案落点 |
| --- | --- | --- | --- |
| 关系模型 | `PortEdgeUI(from, to)`；`GraphState.cachedConnectedEdges` 在图变化时重建，每条带兄弟端口的锚点数据 | `ConnectionID(workspaceID, nodeID)` 由 membership 派生，无 wire 行 | 不变；缓存 Input 增加 siblingIndex（UUID 序） |
| 路由计算 | 每条边在视图 body 里现算（`halfXPoint` / `halfYPoint` / `from_extends`），视图坐标 | `WorkspaceCircleRouting` 纯函数，世界坐标，`WorkspaceCircleRouteCache` 按 ConnectionID 缓存 | `WorkspaceWireRouter` 纯函数 + 同一缓存；previous 从 entry 读取 |
| 端点 | 端口视图通过 preference 上报 `anchorPoint`（视图测量） | 由 `frame` + `TileChrome.titleBarHeight` 推导 | 保持模型推导；批量层不需要测量 |
| 绘制 | 每边一个 `Shape.stroke`，12pt、round join，随 scroll view 缩放；选中边 zIndex 提升 | 一个 layer 一次 CG pass，视图坐标 command，1.5pt 常量 | 每线一条 path，两遍（knockout、主线），顺序 普通 → 提升 → waiting |
| 线形切换 | `EdgeStyle` 存 UserDefaults，`@AppStorage` 读，用户设置 | 无 | `-MosaicDebugWireShape` 进 NSArgumentDomain，DEBUG only，不做用户设置 |
| 状态与颜色 | 每个端口一个 `PortColor` 状态机，选中变化时级联更新上下游端口；选中边 zIndex 提升 | 投影时按 LOD 与 isImportant 算透明度 | 保持投影时计算；hover 本组提升；用绘制顺序代替 zIndex |
| 拖线 | `OutputDragGesture` + `EdgeDrawingObserver.nearestEligibleEdgeDestination`；拖动中的边就是同一个 `DrawnEdge`，`isActivelyDragged` 把最小段 20 收到 8、反向阈值加 6 偏置；`areNear` 用矩形邻近盒找候选 | `WorkspaceCirclePreviewView.connectionPreview` 直虚线；候选来自 `hitTestNode` | 有候选时走同一 router；拖动参数收紧（直颈 8、无迟滞） |
| 换接 | 拖一个已连接的输入端会先移除该边，再作为输出拖线继续（`inputDragged`） | comb 有 `beginTilePortWire`；circle 无 | H11：tile 端端口拖动 = 换接，复用同一 session 模型 |
| 键盘连线 | `EdgeEditingState`：悬停输出端口后，向东最近节点的输入端显示带标签的 possible edges，按键提交/撤回（0.15s 伸缩动画），Tab 切换目标节点 | 无 | H11 候选：悬停 Hub 后按键给无归属 tile 打数字标签，按数字接入；预览用同一 router |
| 动画 | `animatableData` 让 midX / midY / 外伸线性 0.3s；拖动和相机移动时 `edgeAnimationEnabled = false` | 无 | v1 无动画；将来如加，只插值 waypoint 骨架，拖动/相机期间关闭 |
| 命中 | 边可点选（`EdgeTapped` 选中该边） | 不命中 | 不命中（契约） |
| 数值稳定 | `useBackwardEdge` 先把 x 取整再比较，避免 39.999 / 40.003 抖动 | 无 | 决策输入取整到 0.5pt，再叠加迟滞 |

### 明确借鉴

1. **同一路由器画拖线**：Stitch 的拖动边与静态边共用 `DrawnEdge`，只切换 `isActivelyDragged`。Mosaic 的拖线预览有候选 tile 时
   直接调用 `WorkspaceWireRouter`，`Parameters` 加拖动档（直颈 8、短桩阈值 4、不带 previous），松手前后线形一致。
2. **骨架是一等输出**：Stitch 把 midX / midY / 外伸暴露为 `animatableData`。Route 暴露 `waypoints` 与 `corners`，
   测试直接断言骨架而不是 cubic；将来若做路由切换动画，只插值骨架。
3. **决策先取整再比较**：`useBackwardEdge` 的取整解决过实际抖动。edge / family 的判定输入先取整到 0.5pt，再走迟滞。
4. **同源错位**：`halfXPoint` 按输出序号错位 24 并按总数居中。Mosaic 改为按 UUID 序错位 12、按成员数居中；
   不借 `largestYDistance` 那种依赖兄弟几何的走廊，因为它会让移动一个 tile 使整组重算，破坏 H4a 的缓存不变量。
5. **强调靠绘制顺序**：Stitch 用 `SELECTED_EDGE_Z_INDEX_BOOST`；单 layer 里等价于把提升组和 waiting 放到最后画。
6. **线形开关的形态**：`EdgeStyle` 用 UserDefaults 的做法直接对应 `-MosaicDebugWireShape`，但只在 DEBUG，不做用户设置。
7. **键盘连线**（后续 H11）：`EdgeEditingState` 的"悬停 → 标签 → 按键提交"是契约 §15.4 要求的键盘等价入口的现成范式。
8. **拖 tile 端换接**（后续 H11）：`inputDragged` 的"拔出即开始换接"与 comb 时代的 `beginTilePortWire` 语义一致。
9. **动画门控**：`edgeAnimationEnabled` 在拖动与相机移动时关闭；Mosaic 若加任何 wire 动画，用同一门控。

### 不借鉴

- 每条边一个 SwiftUI 视图或 `Shape`：Mosaic 要在 1000 成员下批量绘制，已经是单 layer 一次 pass。
- 视图上报锚点：Mosaic 的锚点由模型推导，避免测量往返。
- 粗线加 round join 造圆角：1.5pt 的线看不见 join；用几何圆弧。
- 线宽随缩放：Mosaic 的关系线是 screen-space 常量。
- 可点选的边：契约 §5.4 / §15.4。
- `largestYDistance` 兄弟走廊：见上。

## 实施路线（未授权，仅路线）

由 Plan agent 依据当前工作副本整理，行号以当时为准。依赖顺序：

1. `MosaicCore/WorkspaceCircleGeometry.swift`：把三个标题栏候选抽成 `anchorCandidates(center:tile:titleBarHeight:cornerInset:)`，
   `endpoints` 调用它，行为不变；router 需要全部候选距离做迟滞。
2. `MosaicCore/WorkspaceWireRouter.swift`（新，纯函数）：`Family { z, l, detour }`、`Shape { circuit, curve }`、
   `Previous { edge, family }`、`Parameters`（radius、neck、cornerRadius、staggerStep、detourClearance、cornerInset、
   hysteresisFloor 16、hysteresisFraction 0.08、minimumArcDegrees 3、titleBarHeight）、`Route`（id、segments、tileEdge、family、
   hubPoint、tilePoint、waypoints、corners、bounds）、`Result { invalid, occluded, routed }`；
   `route(id:center:tile:siblingIndex:previous:shape:parameters:)`。最终护栏：所有控制点有限且在入口边外侧半平面，否则 occluded。
   14 不能从 MosaicComponents 取，用 canvas 侧测试钉住 `cornerRadius == MosaicTheme.standard.cornerRadiusLarge`。
3. `MosaicCanvas/WorkspaceCircleRouteCache.swift`：Input 增加 siblingIndex（UUID 序）；Entry.result 改为 router 结果；
   previous 从已有 entry 读取；增加 shape 字段，切换时清空。
4. `MosaicCanvas/WorkspaceHarnessController.swift`：`WorkspaceHarnessWireCommand` 改为每线 `segments` + 可选 knockout，
   加 Equatable 以简化 circle command 比较；`WorkspaceHarnessLayer.draw` 设 lineJoin round，每线一条 CGPath，先画全部 knockout
   再画主线，waiting 最后，记录 `lastDrawStrokeCount` 供测试；comb 侧机械改为单段 command；`-MosaicDebugWireShape` 走
   `UserDefaults`（`-Key value` 进 NSArgumentDomain，同 `MosaicDebugSynthesizeRightClick`）；`projectCirclePreview` 先 apply items
   再读 `hoveredWorkspaceID` 提升本组；knockout 宽 lineWidth + 2.5，culling inset −3；新增
   `circleConnectionPreviewSegments(workspaceID:tile:transform:)`。
5. `MosaicCanvas/WorkspaceCirclePreviewView.swift`：`ConnectionCandidate` 增加 `segments`；`onHoverChanged` 回调；
   有段时沿段画虚线，否则保留 `wireEnd` 直线契约。
6. `MosaicCanvas/InfiniteCanvasNSView.swift`：只改 `circleConnectionCandidate(at:)` 一处，传入 segments。该文件有大量未提交
   改动，需在其落地后再套用。
7. 测试：新 `WorkspaceWireRouterTests`（32 方向 × 两线形、直颈、弧半径、错位、族、绕行、迟滞含"上一条边不再可用则回退"、
   occluded/invalid、近距短桩、curve 三段）；新 `WorkspaceHarnessLayerTests`（每线一条 path、knockout 先于主线的像素断言、
   waiting 最后）；更新 `WorkspaceHarnessRendererTests` 的 `collapsedWiresConvergeAtFacingCapsuleEdge` 读 `segments[0]`；
   `WorkspaceCirclePreviewTests` 的相机缓存测试改为删除 UUID 最大的成员，另加只重算一条 / hover 提升 / 线形切换重算；
   `WorkspaceCircleAppearanceTests` 增加沿段虚线像素断言；`WorkspaceCircleSelectionTests` 比较 candidate 的 nodeID / frame。
8. 快照：`WorkspaceHarnessSnapshotDump` 目前只渲染 comb；在 `dumpHarnessRooms` 内循环 comb / circuit / curve，
   翻转 `circlePreviewEnabled` 与 `circleWireShape`，每个 room 加一张 free tile 并触发拖线候选，文件名带线形。
   运行：`MOSAIC_DUMP_WORKSPACE_HARNESS=<dir> swift test --filter WorkspaceHarnessSnapshotDump`。

风险：迟滞让路由依赖历史，`WorkspaceCircleSelectionTests` 的拖动前后相等断言可能变脆，必要时比较 hubPoint / tilePoint / tileEdge；
`nodes` 数组序不稳定（raise 会重排），序号必须用 UUID 序；`metrics.visibleWireCount` 含义从段数变为线数；
每线 5–8 段的 `transform.curve` 在 1000 成员下仍远低于 H4a 的 6.7ms，但需重跑 12/50/1000 计时。

## 相关文档

- [设计契约与实施路线](<Mosaic · Workspace Hub v3 · 设计契约与实施路线.md>) §2.2 R3、§5.4、§12、§15.4、§16 D3
- [H2 圆形几何](<Mosaic · Workspace Hub v3 · H2 圆形几何.md>)、[H3 静态预览](<Mosaic · Workspace Hub v3 · H3 静态预览.md>)
- [视觉收敛](<Mosaic · Workspace Hub v3 · 视觉收敛.md>) V3r6 / V3r13（拖线预览与待接入态）
- [Hub v2 设计规范](<Mosaic · Handoff · Workspace Hub v2 设计规范.md>) §3 / §4.2（直颈、转角、底描边数字的来源）
- `Design/Redesign/Workspace Wire 路由.html`
