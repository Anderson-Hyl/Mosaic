# Workspace Hub v3 · H3 静态预览

## H3a · Debug-only passive preview

- 曾用启动参数 `-MosaicDebugCirclePreview` 打开 Debug 预览；圆形 Hub 现为产品默认（Debug / Release），不再依赖该参数。
- 80 world-point 圆、glyph、数量与独立单行名称；使用 MosaicTheme 现有颜色，不引入新 palette。
  （2026-09-07 R4：圆内改为两行名称，glyph 与数量退场，见 D4 圆内名称；本节其余为 H3 当时的记录。）
- 使用 H2 路由与中性 wire；圆和线位于 tile 下方。重叠路由暂不画，不能因此推断关系已断开。
- 仅静态观感实验：Hub 不接收鼠标，不启用旧 Hub 卡片、port 或 wire 命中，不提供 hover、
  waiting 动画、拖动、Add、Inspector 行为。Sidebar/既有快捷路径未被重写。
- 保留 explicit membership、folded/revealed 隐藏规则；没有重排 tile 或迁移数据。
- 屏幕圆宽小于 36pt 时只画圆，Overview 不画关系线；这只是预览降级，不代表 H4 LOD 定案。
- 节点按 Workspace 分组，关系先算保守 bounds 再屏幕裁剪；仍逐投影重算预览路径，
  还没有接入增量路径缓存或证明大规模性能。不将这一步标为完整 H3/H4 验收通过。
- 名称单行截断，固定 200pt 标签空间（R4 起名称在圆内，200pt 槽改给 caption）；颜色/层次、密集线可读性和真实遮挡必须手动查看。

测试使用不显示的 NSView，覆盖 0/1/2/8/16 成员、静态数量/命令、fold 隐藏线、无命中、
不修改成员数据、停用与卸载；不录屏、不自动截屏。
日志：`/tmp/mosaic-h3-tests.log`、`/tmp/mosaic-h3-build.log`。
当前未重启、未提交。用户显式要求启动后才带新 Debug 参数启动。
验证结果：7 项测试 / 3 个 suite 完整通过（包括 5 个成员数量场景、32 个路由方向），
Debug app build succeeded，diff check 通过。未运行全量测试，未确认真实窗口观感。

## H4a · 缩放路径缓存

用户手动观察到轻微缩放卡顿与小比例尺连线消失。后者是 H3 的 36pt 临时门限；本切片不改变它，
先独立处理重复计算，不以改变可见内容掩盖性能问题。

- 新世界坐标缓存按 ConnectionID 保存路由结果（含 invalid/occluded）；输入仅含 anchor、tile frame、
  标题栏高度。纯相机变动不重算；移动一个成员只重算一条关系，移动 anchor 更新该 Workspace。
- 删除或改变归属清理旧 key；fold、名称、视距只影响呈现，不使已有路由失效；卸载释放缓存。
- 成员分组随几何来源更新，不在每次投影重新构造；保留每次投影的隐藏成员规则和屏幕裁剪。
- 不再每帧先清空 commands、隐藏/清理旧卡片再重建预览；仅进入/退出预览时执行清理。
  无变化的命令和 Hub 视图内容不再次请求绘制；symbol 与 paragraph style 复用。
- 保留最近 120 次预览投影 CPU 耗时，不写磁盘、不记录用户内容。它不是整帧或 GPU 耗时，
  也不包含上游 fingerprint、tile live view 更新，不能据此宣称全部卡顿已解决。
- 缩放视觉仍不变；下一步再做协调退化与阈值滞回。没有自动收起 tile 或修改 isFolded。

测试以 12/50/1000 成员各连续变更 60 次相机，验证路由重算次数不增长，记录 CPU median/p95；
另检查单 tile、anchor、fold/name、删除与卸载失效。日志 `/tmp/mosaic-h4a-tests.log`、
`/tmp/mosaic-h4a-build.log`。未重启、未提交。
验证结果：8 项测试 / 3 个 suite 完整通过；Debug build succeeded，diff check 通过。
本机 Debug、不显示窗口的投影 CPU median/p95：12 成员 0.088/0.131ms，50 成员
0.318/0.369ms，1000 成员 6.715/7.216ms。没有优化前同条件基线，不声称具体加速倍数；
1000 成员仍有明显 CPU 成本，后续需继续检查裁剪/隐藏集合与真实整帧耗时。

## H4b · 关系线连续退化

- 提取 NodeRenderTierResolver 原有 0.35 zoom / 48pt screen-height 常量，不改变 tile 的层级算法。
  新关系线策略复用两者的归一化尺度，不再按 Hub 圆宽 36pt 提前切断。
- 普通线从完整 0.5 opacity 连续过渡到缩略层级边界的 0.14，再在更远视距降至 0；
  使用 smoothstep，边界连续，不再以独立离散开关切换，因此本步不添加另一套滞回状态。
- selected tile、focused tile、当前选中 Workspace、显式 waiting 关系保持中性可读线；
  不添加 waiting 动画或新状态源。folded/hidden 仍先过滤，Overview 仍使用原独立入口规则。
- 不自动收起 tile、不修改位置或持久 isFolded；相机手势期间既有 tile host 的内容更新节流不变。
  本步是按同一尺度协调连线，不宣称 tile 内容也已实现逐帧交叉渐变。Hub 小尺寸 glyph/name 门限仍待完善（R4 定为 64 / 36，见 D4 圆内名称）。
- 这仅作用于 Debug circle preview，非预览 renderer 不变。未重启、未提交。

验证日志：`/tmp/mosaic-h4b-tests.log`、`/tmp/mosaic-h4b-build.log`。
验证结果：11 项测试 / 4 个 suite 完整通过，Debug build succeeded，diff check 通过。
包含纯策略连续性/单调性/短 tile/非法输入，以及真实 renderer 在 44% 保留淡线、10% 普通线退场、
选中线保留且 fold 后隐藏的回归。未运行全量测试，缩放观感和完整帧耗时仍待用户手动复测。

## H4c · Debug 远景聚合

用户复测仍有卡顿，且指出“只删连线会丢失归属”。改为协调隐藏整个成员呈现，而不是进一步淡化线。

- 新 transient zoom state：≤28% 进入远景，≥40% 恢复，区间内保持上一状态；不是持久 isFolded。
- 只聚合有 anchor 且 anchor 在视口内的 Workspace；当前 focused tile 或显式 revealed 成员所在组
  不聚合。未归属 tile 保持独立。offscreen Hub proxy/collision 尚未实现，因此不隐藏其成员。
- 复用现有 suppressed-node 门控：聚合成员没有 host、hit target 或 wire；扩大聚合 Hub 到最小
  56pt screen-space，保留名称、数量、waiting 文本摘要。没有飞入动画，不移动世界 frame。
- 未聚合的可见成员关系线保留最低 0.14 opacity；取代 H4b 的“深度缩放普通线归零”，避免孤立卡片。
- 临时聚合不清 selection；只有持久 fold 继续执行既有 selection/focus release。放大恢复原布局，
  已显式折叠的成员仍折叠。当前输入 Workspace 被保护，不因聚合结束编辑。
- TerminalNodeView.detachTerminal 只移除 superview，TerminalSessionStore 保留实例；复用现有
  host removal 路径，没有 closeSession 调用。测试另验证跨聚合/恢复的 session 实例身份。
- 整个 applyInteractiveViewport 同步路径保留最近 120 个 CPU 耗时样本，涵盖 host 更新与投影；
  不包括异步 draw、GPU 与最终呈现，也不等同端到端帧时间。不能宣称聚合代替性能定位。
- 视口边缘的聚合资格尚无空间滞回，标签碰撞、proxy 和完整输入交互仍待后续小步。

日志：`/tmp/mosaic-h4c-tests.log`、`/tmp/mosaic-h4c-build.log`。未重启、未提交。
验证结果：8 项测试 / 3 个 suite 完整通过，Debug build succeeded，diff check 通过。
真实同步相机入口、不显示窗口的远景 30 次更新：50 成员 median 0.463ms / max 0.965ms；
1000 成员 median 9.280ms / max 10.514ms（包含首次聚合）。成员 host 数均为 0，放大后恢复。
因此聚合减少了 host 维护，但大场景仍存在约 9ms 同步 CPU 成本；还需定位 source fingerprint、
隐藏集合、空间查询等路径。该测试不含 GPU，不与 H4a 的局部投影耗时直接比较。
另覆盖 selection/frame/domain 不变、终端 session 实例存活、阈值滞回、free/reveal/offscreen 例外。

## H4d · 视口边缘聚合缓冲

用户在 Instruments 修复后手动确认当前缩放体验暂可接受，继续开发。性能调查见
`Mosaic · Workspace Zoom · Instruments.md`；不将该确认等同于 H4/H15 全部性能验收。

本步唯一目标：避免 Hub 中心在视口边缘轻微往返时，成员反复聚合/恢复。

- 新聚合要求 anchor 距四边至少 40 screen points（按当前 zoom 换算），作为可逆实验值。
- 已聚合的 Workspace 保持到 anchor 离开视口；出界立即恢复成员，不把它们藏在不可见 Hub 下。
- 返回视口后必须重新满足 40pt；focus/reveal、删除、退出远景始终优先，不受保留集合豁免。
- 只复用上一帧聚合集合，不增加持久状态、计时器、动画或后台任务。
- 非 circle-preview、Overview、maximize 清空该集合；没有新增边缘 proxy 或标签避让。

影响：WorkspaceZoomAggregation、InfiniteCanvasNSView 的聚合调用与纯策略测试。
测试覆盖屏幕距离换算、进出边缘序列、保护/删除/退出远景，以及既有 host/session 恢复回归。
手动 smoke：远景下沿视口边缘来回平移，刚进入边缘的 Hub 不立即吞掉成员，深入后聚合，
出界恢复；放大与显式 reveal 仍可恢复原布局。不自动重启或录屏。
回退：移除此步 entry buffer 与 previous-ID 参数；Debug preview 总开关仍可回到旧 harness。
不改变 persistence、undo、runtime session 或 MCP。完整边缘 proxy、hover 与键盘交互尚未进入本步。

验证：5 项测试 / 2 个 suite 完整通过（含 3 档 zoom 与 50/1000 成员参数场景），Debug build
succeeded，diff check 通过。日志 `/tmp/mosaic-h4d-tests.log`、`/tmp/mosaic-h4d-build.log`。
未重启、未提交；边缘手动 smoke 待下一次用户启动。测试技能用于保持纯策略与 session 回归可重复，
未新增依赖或调用外部服务。
