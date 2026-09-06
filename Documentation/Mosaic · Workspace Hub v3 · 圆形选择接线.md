# Workspace Hub v3 · 圆形选择接线

## 检查点与本步边界

用户授权提交后，H2b–H4d、相机内容延迟构造与异步 Git 探测提交为 `b2b499f`。
原始 Instruments trace 未加入仓库。本步建立在该检查点上，仍只启用 Debug circle preview。

唯一目标：把 I1 已确认的 selection/navigation 契约接回圆形 Hub。D2 的空白 marquee 与 ⌘G
已在前序完成，不重复改写；H4 的完整 edge proxy 和 H6 的 hover 工具条仍未完成。

## 行为

- 单击在 mouse-up 提交 Workspace selection，复用既有 callback 和 Inspector subject 链路；
  不主动打开 Inspector，不发 Fit，不改变成员持久 fold。
- 双击、无修饰 Return/数字键盘 Enter 走既有 navigation callback；忽略三击与按键 repeat。
- 当前 Workspace 使用现有主题 accent 的 2pt 描边；仍由既有 expandedWorkspaceID 投影，
  不引入第二套持久 selection。名称、数量与 waiting 摘要保持。
- 命中使用屏幕圆形而非外接矩形；小圆提供至少 24pt 直径目标，远景聚合使用实际 56pt 圆。
  名称不参与命中，重叠 Hub 按绘制次序取最后一个。
- 绘制 NSView 继续 hitTest=nil，由 canvas 在 tile/resize 优先判断后处理圆；wire 不命中。
  ⌘拖动不能把 Hub 当空白 marquee 起点；Space-pan 仍优先。
- 拖动超过既有阈值、Esc、mouse-up 离开目标均不提交选择。此步不移动 Hub；拖动交互后续接入。
- Overview/maximize 不使用新增点击路径；非 preview renderer 不变。

## 实现与验证

影响 WorkspaceCirclePreviewView、WorkspaceHarnessController、InfiniteCanvasNSView。
新增 WorkspaceCircleSelectionTests：圆形/聚合命中、禁用、选中投影、callback 分流、
真实但不显示的 NSWindow 中 click-count、Esc、拖动阈值、Return/repeat 与 tile 遮挡。
测试技能用于断言分流、几何和取消行为；不调用录屏、截屏或外部服务。

手动 smoke：单击 A/B，确认 Inspector 已开才跟随；双击/Return Fit；圆角外空白仍平移；
tile 覆盖圆时优先操作 tile；远景聚合圆可选。未自动重启。

不改变 schema、undo、membership、runtime 或 MCP；不改 Sidebar。回退本步或移除 Debug
circle-preview 参数即可恢复此前行为。Tab 遍历、VoiceOver 圆形元素、hover 工具条、Hub 拖动与
port 编辑仍需独立切片，不把本步称为圆形 Hub 完整交互/无障碍验收。

验证结果：9 项测试 / 4 个 suite 完整通过（含参数化密度与 zoom 场景），Debug build succeeded，
diff check 通过。日志 `/tmp/mosaic-circle-selection-tests.log`、
`/tmp/mosaic-circle-selection-build.log`。本步未提交、未重启，实际 Inspector 跟随和视觉 smoke
留待用户手动确认；没有声称全套测试或人工无障碍走查通过。

## 下一切片 · 圆形 Hub 拖动

用户重启后认可基础选择，授权继续。本步接回已有 HubDrag，不改业务 action 或 undo 模型。

- 超过既有 3pt screen-space 阈值开始；普通拖只改 anchor，Option 拖携带全部成员（含 folded）。
- Option 在跨阈值时冻结，沿用旧 Hub 语义；后续修饰键变化不切换模式。
- mouse-up 把最终位置提交一次；回到原点不提交；拖动不同时触发 selection 或 Fit。
- Esc 恢复 anchor、成员位置和关系线，零提交；没有自动整理、改变 membership 或关闭 session。
- 圆形路线缓存现在也随本地几何预览失效，不只随外部 snapshot 失效。取消后恢复原路线。
- 仍仅 Debug circle preview；hover/ports/VoiceOver 与默认 renderer rollout 不在本步。

影响：InfiniteCanvasNSView 的 pending gesture、WorkspaceHarnessController 对已有 HubDrag 的
小型适配与缓存失效。新增普通/Option 两组测试：屏幕到世界坐标、预览无提交、取消完整恢复、
folded 成员、单次提交与关系线更新；保留选择/缩放回归。未新增依赖。

手动 smoke：正常拖圆，tile 不动；Option 拖整组，包括折叠后再展开的成员；拖动中 Esc；
松手后 Undo；确认不会意外 Fit。新拖动代码尚未重启或提交。

验证：8 项测试 / 3 个 suite 完整通过（含普通/Option、密度参数场景）；Debug build succeeded，
diff check 通过。日志 `/tmp/mosaic-circle-drag-tests.log`、`/tmp/mosaic-circle-drag-build.log`。
这里只验证既有提交 callback 的单次调用与取消，无新增 reducer/undo 实现；实际拖动和 Undo
手动 smoke 尚待用户确认。

### Option 拖动回显修复

用户实测发现 Option 拖动中 Hub 只在松手时更新。原因是 transient member frames 回调进入
canvas.syncHostViews 后，用尚未提交 anchor 的 snapshot 再次刷新 controller，覆盖了临时锚点。
refreshGeometryIfNeeded 现在对仍存在且正在拖动的 Workspace 叠加 latestAnchor；提交/取消后
释放该覆盖，不修改 canvas 的持久源 anchor，也不复活已删除的 Workspace。

新增真实 InfiniteCanvasNSView 同步链路回归：连续三个 drag 更新均验证 Hub screen position、
成员 frame 同步移动，源 anchor 尚未提交；取消完整恢复。此前 controller-only 测试未覆盖此回调。
6 项测试 / 2 suites 通过，Debug build succeeded，diff check 通过；日志
`/tmp/mosaic-drag-echo-tests.log`、`/tmp/mosaic-drag-echo-build.log`。修复未重启、未提交。

## 圆形键盘巡览

Option 拖动修复经用户重启实测认可，继续最小键盘接线；仍不进入 hover 工具条或 VoiceOver。

- 圆形选中后的 Tab / Shift-Tab 复用既有 canonical member order、navigationCursor 和 member
  navigation callback，支持首尾循环；不引入第二套成员状态或排序。
- 显式 claimNavigationFocus 在圆形模式把焦点交给 canvas，Return 保持既有 Fit 通道。
  普通 project/刷新不调用此焦点交接，编辑器仍持有自己的按键。
- 只有选中、可见且直径至少 36pt 的圆可巡览；远景聚合的 56pt 圆也可用。空 Workspace
  不吞 Tab，Overview/maximize、不可读小圆、未选中不启用。Command/Option/Control-Tab 不截获。
- 没有修改 legacy Hub 的导航条件；仍由既有回调负责成员 focus/reveal，不直接操作 session。
- 测试覆盖真实但不显示的窗口中前后/循环、显式焦点交接、编辑器刷新保焦点、远景与 Overview
  门控，另跑圆形选择/拖动/缓存回归；不录屏或自动截图。

影响 WorkspaceHarnessController、InfiniteCanvasNSView 与 WorkspaceCircleSelectionTests。
不改 persistence、undo、MCP、Sidebar；回退本切片不影响已有圆形点击/拖动。手动 smoke：
选中有成员的 Hub，Tab/Shift-Tab 巡览；回到终端输入 Tab，确认内容侧行为不变。
本步未重启、未提交，完整键盘可发现性与 VoiceOver 仍待独立实现。

验证：7 项测试 / 2 suites 完整通过，Debug build succeeded；日志
`/tmp/mosaic-circle-keyboard-tests.log`、`/tmp/mosaic-circle-keyboard-build.log`。

## 圆形无障碍基础入口

采用 Apple 自绘控件的 NSAccessibilityElement 方案：
https://developer.apple.com/documentation/appkit/nsaccessibilityelement-swift.class

- 圆形批量绘制不增加可见 NSButton，也不改变 pointer hitTest。父层作为 Workspaces group，
  可见圆按 Workspace ID 缓存 button-role 元素，名称包含成员数/waiting 数，提供选中状态。
- Press 只选择，独立 Fit Workspace custom action 才导航；选择后复用显式键盘焦点交接。
- parent-space frame 随投影读取；隐藏、出视口、Overview、移除/卸载后旧元素 action 返回 false。
- 元素按需建立；未使用无障碍树时不为每帧创建元素。身份、名称和动作没有第二套持久模型。
- NSAccessibilityElement 的非隔离 ObjC 回调经主线程检查访问 MainActor context；不使用
  unchecked Sendable、不从后台线程同步阻塞主线程，异常后台调用返回空值/false。

测试技能用于稳定身份、label/frame/selected 更新、Press 与 Fit 分流及陈旧元素保护测试。
真实 VoiceOver 的朗读顺序、焦点高亮和动态通知仍需人工验证，本切片不宣称完整无障碍验收。
不改数据/undo/runtime/MCP；不重启、不录屏、不自动截图。

验证：8 项测试 / 2 suites 完整通过，Debug build succeeded，diff check 通过。日志
`/tmp/mosaic-circle-ax-tests.log`、`/tmp/mosaic-circle-ax-build.log`。本切片未提交。
