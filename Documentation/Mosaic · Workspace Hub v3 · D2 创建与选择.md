# Workspace Hub v3 · D2 创建与选择

日期：2026-09-06。承接 I1b 与 H1，产品 renderer 仍保持现状。

## 事实核对

- `InfiniteCanvasNSView.mouseDown` 在 tile/resize 命中前拦截全部 ⌘输入。
- harness 的 mouseUp 框选相交且 presented 的 tile，覆盖原 selection；不是新建 Workspace。
- legacy 使用同一手势提交 Workspace 草稿。有效矩形宽高目前均需达到 8 screen points。
- 当前 ⇧点击切换成员；⌘点击会被上游 marquee 路径提前吞掉。
- 当前 marquee 不逐帧更新 selection，只绘制矩形；Esc 路径未清理 marquee。
- ⌘G 经 `encloseSelectionAsWorkspace` 为非空选区打开 Workspace editor；目录取 majority，
  没有 free/same/mixed 分支，不是即时创建。空选区静默不操作。

## 推荐规则（除 D2a 修复外仍待确认）

| 输入 | 推荐结果 | 本步是否实现 |
| --- | --- | --- |
| 空白 ⌘拖动 | mouseUp 替换为相交的可见成员；不创建 | 否 |
| 空白 ⇧⌘拖动 | 原选区与命中集合取并集；modifier 以 mouseDown 为准 | 否 |
| 标题栏 ⌘点击 | 切换该 tile 的选中状态，不激活正文输入 | 否 |
| 标题栏 ⌘拖动 | 移动原选集；未选中的 tile 则先单选后移动，不框选 | 否 |
| live content 内 ⌘操作 | 内容优先，不吞终端/Web/编辑器快捷操作 | 否 |
| 辅助点击空白 → 新建 | 保持 editor、使用点击 world point，不自动生成成员 | 否 |
| ⌘G 空选区 | 菜单禁用；快捷键轻提示，不 mutation | 否 |
| ⌘G 全部 free | 默认名称快建，随后可改名，一次 undo | 否 |
| ⌘G 全部属于同一 Workspace | 选中已有 Hub，不 Fit，不重复建组 | 否 |
| ⌘G 混合归属 | editor 明示来源与转移数量，确认后原子 replug | 否 |

选择框沿用“相交即选”，避免同时改变起手规则与判定规则；沿用 mouseUp 提交，不添加
逐帧 selection/live-host 激活。空白位置即使画有普通 wire，也应由最终 D3/H11 的 wire
非交互规则处理，不能本步偷偷退出既有 wire gesture。

⌘点击 toggle 与 ⌘拖动移动必须在超过拖动阈值后分流；不能 mouseDown 先移除选中项再
把它拖走。当前 ⇧点击的兼容性、Hub chrome 上的 modifier 优先级、单轴细长 marquee
阈值仍需明确；本步不重写这些路径。

## D2a / H5a · Esc 取消（本步唯一产品改动）

目标：活动 marquee 收到 Esc 后立刻丢弃预览和提交意图；后续拖动/松手不提交。
这个取消语义不依赖前述候选选择语法，因此可作为现有手势缺陷修复独立推进。

- 取消优先于退出 Hub focus；一次 Esc 只取消当前手势。
- 不提交 selection、Workspace draft、membership、camera、persistence 或 undo。
- 覆盖 harness 和 legacy 共享状态；不扩展 legacy 功能，不改变正常 mouseUp。
- 在拖动阈值前、预览后都可取消；下一次手势仍正常工作。
- 既有 mouseDown 结束正文编辑行为不在本步重写；“零 mutation”指取消不提交领域操作，
  不声称恢复已退出的 field editor。

影响：`InfiniteCanvasNSView.swift`、`MarqueeCancellationTests.swift`。
不修改 ⌘G、创建 editor、harness 默认开关、几何 renderer、音乐或工具栏。
手动验收：开始 ⌘框选 → Esc → 继续移动并松手，无选区/创建提交；下一次正常框选仍有效。
回退：撤销本切片代码与测试即可，H1 与原生窗口整合不受影响。

验证：修复前 4 个参数组合均复现 Esc 后仍提交（`/tmp/mosaic-d2-cancel-red.log`）；修复后
35 项测试 / 5 个 suite 全部通过，含取消测试的 4 个组合、Workspace 导航/归属与原动画测试。
Debug build succeeded；日志 `/tmp/mosaic-d2-cancel-tests.log`、`/tmp/mosaic-d2-cancel-build.log`。
未重启或录屏，尚未提交本切片；H1 测试改动仍独立保留。

## 后续小步

1. D2b：确认空白起手、toggle 与 drag 的分流，以及 ⇧兼容；只实现选择，不创建。
2. D2c：对 free/same/mixed 的 ⌘G 状态表和反馈进行确认；先做分类纯逻辑，再接创建。
3. D3：圆形 Hub 静态尺寸与直接关系线验证。不要把候选尺寸直接当成正式 renderer 决定。

## D2b1 · 追加框选（本轮实现）

用户要求跳过重启继续下一步。本切片只落实 harness 的 ⇧⌘追加语法，不一次实现整个 D2b。

- mouseDown 捕获 Shift 和初始选区；mouseUp 只提交一次。途中释放/按下 Shift 不改变意图。
- ⌘替换；⇧⌘取并集。保留的初始选中项也必须仍存在、仍 presented，防止已删除/隐藏项被复活。
- 不做动态选区预览，不改变相交规则与 8×8 screen-point 阈值，不加入减选框选。
- Esc 取消不提交，下一次框选不继承取消手势的缓存。legacy 仍创建草稿，不启用追加选择。
- 沿用现有 marquee 起手路径；“只允许空白起手”、标题栏 ⌘click/drag 分流尚未完成，
  因而本轮并不宣称消除了现有 ⌘优先于 tile 命中的问题。
- 新 `MarqueeSelectionTests` 覆盖替换/追加、相反 mouseUp modifier、Esc 后原选区保留、
  folded 成员排除、预览零 selection callback、无创建与相机变化。
- 无 persistence/undo/MCP 改动；只改 canvas runtime selection。未重启、未提交。

日志：`/tmp/mosaic-d2-additive-tests.log`、`/tmp/mosaic-d2-additive-build.log`。
验证结果：36 项测试 / 6 个 suite 完整通过（追加与取消测试各含 4 个参数组合），Debug build
succeeded，`git diff --check` 通过。未运行全部 package tests。

## D2b2 · Harness 框选只从空白起手

- ⌘ marquee 起手前排除 presented tile、resize handle、tile port、Hub overlay 的可交互
  chrome，以及仍保留的 wire segment hit。由同一套实际命中函数判定，不按整个 Workspace
  的旧矩形排除空白区域。
- 非空白起手继续原有事件路径；测试比较同一输入的普通拖动/⌘拖动，覆盖单 tile、多选、
  resize。此步不把 ⌘click 改成 toggle，也不重写 ⇧点击兼容逻辑。
- Hub 控件和 live content 的事件分发保持现有 AppKit hit testing；本步未替换内容视图或
  转发键盘命令，未扩张 wire 交互。legacy 的 ⌘创建路径不变。
- D2b1 的“⌘优先于全部 tile”现状由本切片修正；旧记录保留为演进说明。
- 未重启、未提交。无 persistence/undo/MCP 改动。日志 `/tmp/mosaic-d2-floor-tests.log`、
  `/tmp/mosaic-d2-floor-build.log`。
验证结果：26 项测试 / 5 个 suite 完整通过（普通/⌘移动与缩放对照含 4 个参数组合），
Debug build succeeded，`git diff --check` 通过。真实手势手动验收仍待用户进行。

## D2b3 · 标题栏 ⌘点击与拖动分流

- 仅 harness、非 maximize 的 tile 标题栏：⌘mouseDown 捕获原 selection，不立刻切换或 raise。
- 小于等于现有 3pt slop 的 mouseUp 执行 toggle，保留其他成员；修饰键以 mouseDown 为准。
- 超过 slop 后选择拖动目标并 raise，走原移动路径；已选 tile 移动原选集，未选 tile 只移动自身。
  一旦进入拖动，即使后来返回起点也不再作为点击 toggle。
- 阈值内的轻微 mouseDragged 不改变 frame。纯点击不编辑正文、不改变 z-order、不 Fit。
- command 修饰的双击不执行普通双击 maximize；普通双击和 ⇧点击路径不变。
- 尚未进入拖动的 pending ⌘点击可用 Esc 取消；不在此步扩展既有 tile 拖动的取消语义。
- 继续保留 legacy 与正文内容事件路径；不实现 ⌘G。
- `CommandTileSelectionTests` 检查已选/未选 toggle、mouseUp 释放 Command、1pt jitter、Esc、
  frame/order/camera/focus；D2b2 的移动/resize 对照作为拖动回归。
- 未提交或重启；日志 `/tmp/mosaic-d2-toggle-tests.log`、`/tmp/mosaic-d2-toggle-build.log`。
验证结果：27 项测试 / 6 个 suite 完整通过（新 toggle 测试含 4 个组合），Debug build
succeeded，`git diff --check` 通过。未运行全部 package tests，真实交互仍待手动验收。

## D2c1 · ⌘G 安全分流

- 新纯分类器只读 explicit membership：empty、invalid、existing、free、mixed；不看 tile
  相交或目录多数，不根据画布位置推断是否已同组。
- harness 已同组：复用 `focusWorkspaceInLoadedRoom(..., fit: false)`，选中现有 Hub、清除
  tile selection，Inspector 若已开则跟随；不重复创建、不改变 fold、frame、camera 或 undo。
- 空选区不操作；缺失 tile ID 或失效 membership 整体拒绝，不取剩余项部分创建。
- free 与 mixed 本切片仍打开现有 Workspace editor，不即时创建，不暗中 replug。
- legacy 仍保持原有 editor 路径。未添加 toast，已有 Hub selected 反馈作为本切片结果；
  空选区提示、混合来源摘要和 free 快建保留后续小步。
- 按 TCA 技能复用现有状态转换函数，避免为 ⌘G 单独建立另一套 Hub selection。
- 未提交、未重启。验证日志 `/tmp/mosaic-d2-group-tests.log`、`/tmp/mosaic-d2-group-build.log`。
验证结果：44 项测试 / 7 个 suite 完整通过；新增 pure 分类、同组（含 folded）完整状态断言、
free/mixed 保留 editor 和 invalid 整体无变化测试。Debug build succeeded，diff check 通过。

## D2c2 · 混合归属确认

- Harness 混合选区的创建面板列出原 Workspace 名称与各自转移数量，并单列未归属 tile 数量。
  摘要放在有界滚动区域，按钮明确为 Create and Move；free 和 legacy 面板不变。
- 捕获待确认的 explicit membership；提交前和实际创建前再次检查，成员被删除或重新归属时
  保留面板并提示取消重选。Folder 模式也在摘要区域显示错误，不依赖隐藏的 worktree notice。
- 取消不修改 canvas 或 undo；实际转移仍复用现有创建与批量 membership 路径，不改变布局规则。
- 异步 worktree 若已创建 checkout，再发现归属变动，只拒绝 Workspace 提交，不自动删除 checkout。
- 本步不实现 free 快建，不重启、不提交。真实面板布局仍待用户手动验收。
- 验证日志：`/tmp/mosaic-d2-transfer-tests.log`、`/tmp/mosaic-d2-transfer-build.log`。
验证结果：32 项测试 / 6 个 suite 完整通过，Debug build succeeded，diff check 通过。
按测试技能补充摘要快照匹配、取消无副作用及提交时归属变化拒绝的回归断言；未运行全量测试。

## D2c3 · 未归属选区快建

- Harness 全部 free 的有效选区使用 ⌘G 直接创建；复用 WorkspaceBirth 和 appendCanvasWorkspace，
  不经过创建面板、不 Fit，选中新 Hub 并清除 tile selection。mixed、same、invalid 和 legacy 分支不变。
- 全部成员解析到同一目录时以末级目录名命名，否则 New Workspace；同 Room 重名按 2、3…递增。
  不从无关 active Workspace 借目录；不同路径时以 Room 作为继承上下文，保留 tile 自身配置。
- 创建和归属纳入同一 undo capture；无实际结构变化的 ⌘G 不生成 undo。
- 不强制弹出改名面板，继续使用现有 Rename 入口；真正的就地改名仍未实现。
- 不重启、不提交。验证日志：`/tmp/mosaic-d2-quick-tests.log`、`/tmp/mosaic-d2-quick-build.log`。
验证结果：34 项测试 / 6 个 suite 完整通过，Debug build succeeded，diff check 通过。
新增默认名称/重名/混合目录测试，以及快建后的 frame、z-order、camera、DB membership、
单步 undo/redo 回归。未运行全量 package tests，真实交互待手动验收。

## 提交检查点 · 2026-09-06

用户重启查看后反馈整体效果不错，并授权提交。H1 护栏与 D2 实现/测试作为一个提交，H2a 独立提交。
提交前 Debug build succeeded；48 项测试 / 9 个 suite 完整通过（含 H2a），另隔离运行新增折叠
连线护栏。日志 `/tmp/mosaic-checkpoint-main-tests.log`、`/tmp/mosaic-checkpoint-fold-tests.log`、
`/tmp/mosaic-checkpoint-build.log`。
含完整旧 WorkspaceHarnessRendererTests 的联合运行在 normalCollapsedHubIsCompactNumericAndReservesLampsOnce
开始后退出，虽退出码为 0 但没有结束汇总，不能算作整套通过。保留该限制，不宣称全量验收。
