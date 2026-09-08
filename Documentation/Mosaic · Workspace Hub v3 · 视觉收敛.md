# Workspace Hub v3 · 视觉收敛

2026-09-06。用户要求对照仓库概念图认真检查 Hub 观感；允许测试通过后自动进入下一小步，
并在重要节点先提交再继续。此授权不等于自动启动、录屏、发布或切换默认 renderer。

## 对照与判断

参考 `Design/Redesign/Workspace Hub v3 - Functions.png` 与 `Constellation.png`。
当前 Debug circle renderer 仍保留 H3 静态预览的平板绘制，后续主要补了语义与交互。
因此“已有圆形”不等于“已达到概念形态”，不能把差异全部归因于系统材质或 macOS 26。

- 图标：直接 `NSImage.draw` 没有显式颜色，不能像文字或 NSImageView 一样期待继承 tint。
  与成员计数共享 `theme.colors.text`，按 appearance 解析并缓存配置后的 symbol。
- 表面：概念中是轻薄、有轮廓的空间锚点，而非浮动菜单的实心按钮。采用现有中性色阶的
  克制明暗过渡；不引入另一套 palette、实时模糊、逐 Hub 子视图或持续动画。
- 排版：圆内是名称，不再有图标和计数（2026-09-07 R4 改写；原文「图标和计数是一组居中的身份，名称在圆外」）；
  名称与 caption 不用同样字号/权重。
  保持 80 world-point 几何和 56 screen-point 远景聚合，不借放大 Hub 修饰布局问题。
- 状态：selection 和 waiting 分开表达，不能互相覆盖，也不能把 reading 当成确认 waiting。
- 这些是实现候选，不是已通过真实窗口视觉验收；不追求复制生成图中的装饰纹理或错误控件。

## 渐进披露契约（用户再次确认）

1. 常驻：圆形身份与圆内名称、必要的 waiting 提示及关系；成员总数展开时由星座承担，折叠时圆下 `N tiles`（2026-09-07 R4）。
2. Hover / 键盘等价入口：上下文摘要、路径/分支、常用操作；不改变世界几何或自动打开 Inspector。
3. 原生右侧 Inspector：完整 Workspace 信息与操作。保留用户控制显隐、selection 更新 subject。

当前 Inspector 只有基础身份/目录/成员/运行状态、Fit、Fold 和成员导航，**还不完整**。
分支、快捷键、编辑/创建/成员操作需继续按现有语义链分步补齐，不能因为本文写了完整信息就
报告已经实现。概念图的 Sidebar 结构、常驻工具条、第二个详情 Hub 均不直接复制。

## 小步骤

- V1：图标同色与深浅色像素回归。
- V2：静态表面、排版、selection 层次，保护小尺寸与原有命中/路由。
- V3：渐进披露与 Inspector 信息补齐，按字段/动作逐个切片，不整体重写。

完成一组相关切片并验证后提交；不把一次测试通过当作所有视觉、性能和无障碍验收通过。

## V1 / V2 实现记录

- V1 同色修复已落地；用真实 symbol 离屏像素验证 aqua / darkAqua，缓存不随相机重复创建。
- V2 改用 `square.grid.2x2` 表达平等成员，避免叠层图标暗示堆叠/折叠；不使用生成图的自造 glyph。
  （2026-09-07 R4：圆内不再有图标，见 D4 圆内名称。）
- 底面使用 background → canvasBackground 两个不透明 token，渐变按解析颜色缓存；没有模糊、
  阴影采样、计时器或逐 Hub layer。普通细边与选中 2pt accent + 3pt 外圈分层。
- 图标保持宽高比并按 flipped 坐标绘制；图标+计数整体居中。56pt 以下隐藏图标、保留计数，
  36pt 以下沿用极远景圆形降级。名称使用 headline，waiting 使用 caption + waiting token。
  （2026-09-07 R4：以上圆内排版已被圆内两行名称取代，字号三档 64 / 36；见 D4 圆内名称。）
- 标签和外圈纳入绘制裁剪范围，不扩大圆形命中、世界 frame、Fit 或成员路由。
- 完整 Inspector 和 hover 摘要仍按 V3 逐项补齐，不在此切片冒充完成。

验证：V1 深浅色像素测试通过；阶段回归 24 tests / 2 suites 通过，Debug build succeeded。
V2 含裁剪的外观/交互 10 tests / 2 suites 通过，Debug build succeeded，diff check 通过。
日志 `/tmp/mosaic-hub-ink-tests.log`、`/tmp/mosaic-hub-checkpoint-tests.log`、
`/tmp/mosaic-hub-surface-tests.log`、`/tmp/mosaic-hub-surface-build.log`。
没有启动应用、采集用户桌面或运行 Instruments；不能据此声称新材质已通过用户视觉/整帧性能验收。

## V3a · Inspector 快捷键

Shortcut 使用原生 Inspector 的 leading 属性行，展示 Workspace 的 `⌘⇧digit`（0–9），
不误用 tile 的 `⌘digit`。未绑定显示 Not assigned；空/不支持 subject 清空并隐藏整行。
不添加新快捷键注册、编辑副作用或 Hub 常驻文本。

19 tests / 1 suite 完整通过，Debug build succeeded，diff check 通过。
日志 `/tmp/mosaic-inspector-shortcut-tests.log`、`/tmp/mosaic-inspector-shortcut-build.log`。

## V3b · 最小 hover 摘要

圆上 hover 显示一行摘要（没有摘要时用目录），可带既有 Workspace 快捷键。离开即隐藏，
selected 不强制常驻该行；全部原始字段仍在 Inspector，VoiceOver help 同步这行内容。
这是只读渐进披露切片，尚未实现 hover 工具条、分支查询或“键盘 focus 自动展开同一行”。
键盘用户保留原生 Inspector 入口，不增加必须依靠 hover 才能执行的操作。

- 一个共享 tracking area，不为每个 Hub 创建 NSView，不改变 hitTest=nil。
- 命中按圆而不是外接矩形；小于 56pt 不展开上下文。控件/tile 在上方时不透过它们 hover。
- 移动圆、删除、Overview/呈现模式退出摘要；普通状态刷新保留。相机移动后等待新的指针事件，
  不每一帧做鼠标/窗口查询。
- 绘制范围包含摘要，单行截断，不推动世界坐标或新增持久状态；无数据库、Git 或外部查询。
- 真实窗口中的 hover 时机、密集 Hub 标签遮挡仍需手动验收。没有自动重启。

验证：31 tests / 3 suites 完整通过（外观、circle 交互、Inspector），Debug build succeeded，
diff check 通过。日志 `/tmp/mosaic-hub-hover-tests.log`、`/tmp/mosaic-hub-hover-build.log`。
测试技能用于结构化状态断言与深浅色离屏像素检查；未采集用户屏幕。

## V3c · 编辑名称与摘要

Inspector 添加原生 Edit Name and Summary… 按钮，接入既有 rename sheet 与保存/取消链，
不新增草稿或持久化渠道。按当前 subject 发送 ID；根控制器拒绝 stale subject、锁定、总览和
已有 modal，避免旧 Inspector 回调改到另一组或覆盖未提交表单。

21 tests / 1 suite 完整通过，Debug build succeeded，diff check 通过。
日志 `/tmp/mosaic-inspector-edit-tests.log`、`/tmp/mosaic-inspector-edit-build.log`。
测试只检查 action/state 和取消，不实际打开用户编辑窗口。完成后提交并继续下一切片。

## V3d · Inspector 快捷键配置

在现有 Shortcut 属性行下提供原生 Change… 下拉菜单，含 None 与 ⌘⇧0–9，标记当前值；
同房间其他 Workspace 占用项显示名称并禁用，不抢占、不依赖 tile 快捷键集合。
菜单携带 Workspace ID，UI 和根控制器均校验当前 subject；根控制器再校验 modal、锁定、
非法值、冲突和无变化请求。最终调用既有 setWorkspaceShortcut，保持同一 undo/持久化路线。
菜单只在 ID/当前值/占用变化时重建，不因 attention 更新抹掉菜单状态。

24 tests / 2 suites 完整通过，含既有快捷键持久化/undo 回归；Debug build succeeded、diff check 通过。
日志 `/tmp/mosaic-inspector-shortcut-edit-tests.log`、`/tmp/mosaic-inspector-shortcut-edit-build.log`。

## V3e · 身份颜色

Inspector 显示 Identity Color 并提供现有六色的原生菜单，不新增 palette。菜单沿用当前
subject ID，拒绝 stale/无变化请求；状态刷新不重建菜单。最终发送既有 regionAccentChanged
语义 action（名称仍为兼容旧接口），走已有持久化和 undo。
身份色不覆盖 Hub 图标/计数的共同文字色，不覆盖 selection accent 或 waiting 琥珀。

33 tests / 2 suites 完整通过（含 CanvasPersistenceTests 与颜色 reducer），Debug build
succeeded、diff check 通过。首轮新增测试误把系统自动标识的菜单标题项算成颜色，已按原生
pull-down 的标题/选项结构修正并重跑。日志 `/tmp/mosaic-inspector-accent-tests.log`、
`/tmp/mosaic-inspector-accent-build.log`。未重启应用。

## V3f · 按需 Git 上下文

独立 InspectorGitMetadata observable model 保存当前请求身份与状态。Inspector 的 Load Git
Context / Refresh Git Context 显式触发读取；选中、hover、attention、相机更新均不自动读 Git。
使用既有 GitInspect.hubCaption，在共享 worker actor 上串行读取，未新增 shell 拼接或网络请求。
读取结果标为本次快照，可显式刷新；nil/空结果显示 Unavailable，不区分非仓库、权限或读取失败。

更换 Workspace/目录、清空 subject 会取消任务并更换 revision，过期响应不能覆盖新内容。
按钮从排队开始即禁用，防止 task 尚未运行时的状态刷新造成重复点击。图层和数据持久化不变。

30 tests / 2 suites 完整通过，Debug build succeeded、diff check 通过。含控制响应先后次序的
异步测试、取消前不读取、路径归一化、UI 按需读取与切换清空。测试未运行真实 Git 或打开窗口。
日志 `/tmp/mosaic-inspector-git-tests.log`、`/tmp/mosaic-inspector-git-build.log`。

## V3g · 成员导航与断开菜单

成员行提供原生辅助点击菜单：Show on Canvas 复用 reveal/导航；Disconnect from Workspace
复用 setWorkspaceMembership(nil)，不删除 tile、不停止 runtime、不重排已有几何。
菜单携带打开时的 Workspace ID 与 member ID，列表、Inspector 与根控制器逐级验证当前归属。
同一个 tile 已换到另一 Workspace 时，旧菜单不能误操作新 subject；modal/锁定/总览也拒绝写入。
列表新增 workspace ID 输入以隔离跨 subject 的原生选行；同组 attention 刷新仍保留选行。
成员 cell 提供 Disconnect 无障碍自定义操作，实际 VoiceOver 菜单探索仍待手动检查。

42 tests / 2 suites 完整通过（Inspector + WorkspaceMembershipFeatureTests），Debug build
succeeded、diff check 通过。包含既有连接/断开/换接的单次 undo、目录保留、几何和持久化回归。
日志 `/tmp/mosaic-inspector-member-actions-tests.log`、`/tmp/mosaic-inspector-member-actions-build.log`。

## V3h · 成员换接

成员原生菜单按当前 Room 的 Workspace 列表生成 Move to Workspace 子菜单，排除自身。
执行前验证源 Workspace、成员与目标仍存在；目标删除或选中对象切换后，旧菜单失效。
复用 setWorkspaceMembership，既有 tile 几何、runtime、上下文与 undo 规则不变。
无障碍操作可打开同一目标菜单。目标列表变动刷新 cell 的无障碍操作，不重置选行。

44 tests / 2 suites 完整通过，Debug build succeeded、diff check 通过。
日志 `/tmp/mosaic-inspector-member-move-tests.log`、`/tmp/mosaic-inspector-member-move-build.log`。
未打开真实菜单或重启应用，键盘/VoiceOver 的最终系统呈现仍待手动检查。

## V3i · 固定常用操作

Fit、Fold / Unfold、Edit… 移出滚动详情，固定为底部原生横向按钮组；分隔线区分操作与信息。
短标题减少窄 Inspector 的拥挤，辅助功能仍使用完整 Workspace 操作名称，Edit 提供说明。
无 Workspace subject 时隐藏按钮组与分隔线。未改变操作、相机、持久化或 undo 语义。

46 tests / 4 suites 完整通过，包含 270 / 320pt 布局、长内容滚动后按钮位置不变、
折叠辅助功能名称与 Circle 外观/选择回归。Debug build succeeded、diff check 通过。
日志 `/tmp/mosaic-inspector-footer-tests.log`、`/tmp/mosaic-inspector-footer-build.log`。
未重启应用，真实系统呈现待集中手动检查。

## V3j · 直接值选择器

Shortcut 与 Identity Color 改为原生 pop-up：标题下直接显示当前选项，去掉重复值文本和
Change… pull-down。占用快捷键仍禁用并显示所属 Workspace；无绑定显示 None。
注意力刷新不重建菜单；被拒绝或尚未保存的选择恢复当前 subject 值，避免控件伪装已保存。
空 subject 隐藏整行。选择器使用全宽，保持与其他属性 leading 对齐。

60 tests / 5 suites 完整通过，Debug build succeeded、diff check 通过。
包含窄面板宽度、每行仅标题/控件、当前值同步、拒绝请求恢复与既有成员操作回归。
日志 `/tmp/mosaic-inspector-pickers-tests.log`、`/tmp/mosaic-inspector-pickers-build.log`。
未重启应用。

## V3k · Modal 交互边界

Fit、Fold / Unfold 与成员导航现在与编辑/换接入口一样检查 isModalSheetPresented。
正在编辑身份时，过期 Inspector 回调不能改变相机、折叠或 tile selection。
61 tests / 5 suites 完整通过，Debug build succeeded、diff check 通过。
新增测试逐个触发上述入口并比较完整 AppFeature.State，确认未打断编辑草稿。
日志 `/tmp/mosaic-inspector-modal-tests.log`、`/tmp/mosaic-inspector-modal-build.log`。

## 扩大回归与旧测试修正

WorkspaceRegionTests 的 viewport 创建测试仍等待 outlineLoaded，但当前房间的创建路径已同步
更新 outline，随后 persistCanvasEffect；移除过时 receive，保留 finish 与数据库几何检查。
单组 6 tests 通过；Core / Persistence / Features 的 Workspace 与 Inspector 联合回归
163 tests / 23 suites 通过。日志 `/tmp/mosaic-workspace-region-isolated-tests.log`、
`/tmp/mosaic-workspace-model-regression-tests.log`。

最初跨全部相关原生视图的组合运行没有完成汇总，退出码 0 不算通过；最后输出在 harness
原生窗口动画测试附近，提前结束的具体原因尚未定位。改为分组回归，不声称全套通过。
日志 `/tmp/mosaic-workspace-v3-regression-tests.log`、`/tmp/mosaic-workspace-only-regression-tests.log`。

Circle / Zoom 独立回归 17 tests / 4 suites 完整通过，日志
`/tmp/mosaic-workspace-circle-regression-tests.log`。加入 WorkspaceHubInteractionTests 的组合
仍提前结束（最后输出为 canvasEscapeRespectsEditingBeforeExitingWorkspaceFocus），不能据此
归因于单个 harness 测试；相关日志 `/tmp/mosaic-workspace-canvas-regression-tests.log`。
上述 163 + 17 项为不重复的通过分组，不能替代完整原生窗口测试验收。

## V3l · 折叠身份与按需显隐摘要

圆形 Hub 在持久 isFolded 为真时增加一层中性背板轮廓；圆内仍只保留同色 glyph / 总数，
名称与 waiting 层级不变。（2026-09-07 R4：圆内改为名称，折叠个数写在圆下 `N tiles`；背板规则不变。）背板沿用现有 spacing 和颜色，不加实时材质、持续动画或新 palette。
36pt 以下不绘制背板，56pt 以下仍不展开 hover 摘要。背板计入绘制裁剪但不扩大圆形命中。

Hover 摘要前置 Folded / shown / hidden，完整文字也进入现有 VoiceOver label/help。
隐藏数来自 explicit membership 与 runtime reveal，不把未归组 tile、屏幕外成员或缩放聚合
混为持久折叠；reveal 改变摘要但不改变路线几何。waiting / hidden 单次遍历统计，无临时筛选数组。

60 tests / 8 suites 完整通过，Debug build succeeded、diff check 通过。新增深浅色真实像素、
selection 保留、背板非命中、36pt 降级、空组、露出与远景聚合隔离、路线缓存回归。
日志 `/tmp/mosaic-circle-fold-identity-tests.log`、`/tmp/mosaic-circle-fold-identity-build.log`。
未重启 Mosaic；新背板的实际观感仍待手动检查。

## V3m · 从 Inspector 重新隐藏临时露出成员

仅在 Workspace 持久折叠且成员当前已露出时，成员菜单与 VoiceOver 自定义操作提供
Hide on Canvas。行详情显示 Shown temporarily；未折叠组不提供逐 tile 持久隐藏。
调用既有 workspaceMemberRevealToggled，但根控制器先核对当前 subject、fold、成员可见性、
modal / 锁定 / 总览，确保这是明确的 hide 而非过期回调意外 reveal。

不停止 session、不修改 membership / frame / undo / DB。重复执行不反向露出成员。
Workspace 从 folded 改为 unfolded 时，即使 member value 数组未变，也刷新行说明与无障碍
操作，但不重置列表选行。旧菜单执行前重新检查当前 fold 与归属。

78 tests / 9 suites 完整通过，Debug build succeeded、diff check 通过。含完整状态差异仅
runtime reveal、重复/过期/modal 拒绝、菜单可用性、fold-only 行刷新与原导航/圆形回归。
日志 `/tmp/mosaic-inspector-rehide-tests.log`、`/tmp/mosaic-inspector-rehide-build.log`。
未重启 Mosaic，真实菜单与 VoiceOver 体验待手动检查。

## V3n · Inspector Add Tile

Members 区域提供原生 Add Tile 菜单：Note、Shell、Files、Git 与既有 Agent 子菜单。
选择后立即在 Hub 附近的默认空位创建，不恢复旧 front-column 或自动重排；交互式落点预览
仍是后续独立切片。Web / window binding 继续使用专用流程，不在此处生成未绑定占位 tile。

inspectorAddTileTapped 是单次领域动作，验证当前 subject、类型/Agent 配对、Room 状态、
modal / 锁定 / 总览及唯一 Workspace。菜单捕获 Workspace ID，切换 subject 后的旧菜单失效。
默认落点复用有界 freeFrame 搜索，所有 tile（含隐藏和未归属）及 80pt Hub 投影参与占位；
无效几何或无空位时不创建，根控制器提供现有 toast。80pt 是当前 circle preview 的候选尺度。

新 tile 使用与普通 createTile 相同的构造函数、目录解析和持久化链。创建 + workspaceID
进入同一 undo；新成员被选中、聚焦，并发出 revealMember 相机请求。折叠组仅露出新成员，
不改变 isFolded、不移动既有成员、不重启旧会话或发送 cd。临时 reveal 仍不写库/undo。
Inspector 继续跟随真实 selection：选择新 tile 后显示现有 unsupported subject，不钉住旧 Hub。

72 tests / 5 suites 完整通过，Debug build succeeded、diff check 通过。每种菜单类型均在
folded / unfolded 下验证目录、内容、成员保存与单步 undo/redo；另测隐藏/未归属占位、
非法配对、旧菜单、modal、空位确定性，以及普通 Note / CanvasPersistence 回归。
日志 `/tmp/mosaic-inspector-add-tests.log`、`/tmp/mosaic-inspector-add-build.log`。
测试不启动真实 PTY/Agent；未重启 Mosaic，真实菜单呈现仍待手动检查。

## V3o1 · 整组空位几何

新增 OpenSpaceTarget.workspace，与保留兼容行为的 region 区分。Workspace 的移动范围来自
80pt Hub 投影与全部显式成员（含隐藏/远离 Hub 的成员）；障碍为其他 tile 和其他 Hub，
不再以旧 compatibility rectangle 推导范围。成员保持尺寸、相对位置、归属与顺序。
anchor 按同一 delta 平移，不错误设置为成员包围框中心。兼容矩形只平移原值，不把新范围
写回为容器；原空矩形保持空。无效/重复/未放置 Workspace 拒绝，已在空处不产生移动。

18 tests / 3 suites 完整通过（含既有 OpenSpace / Undo），Debug build succeeded、diff check
通过。首轮新测试误用仅接受点的 contains API，已改为 union 等值断言并重跑。
日志 `/tmp/mosaic-workspace-open-space-tests.log`、`/tmp/mosaic-workspace-open-space-build.log`。
本切片只添加安全语义；入口接线为下一小步，不切换 legacy 行为。

## V3o2 · Inspector More 与整组移动入口

Inspector 标题行增加原生 More 菜单，首个动作 Move to Open Space；不会继续挤占底部常用
操作行。菜单捕获 subject ID，过期操作拒绝；root 拦截 modal / 锁定 / 总览 / maximize。
Harness 的既有 Workspace 菜单与快捷键由 controller 统一解析为 workspace target，legacy
region 和 tile selection target 保持原路径。

Workspace 移动先同步提交一次结构变化，再把相机移动至实际落点，不先异步拉远再提交，
避免等待动画期间成员变化导致预先计算的落点失效。Reduce Motion 下直接落定。
74 tests / 5 suites 完整通过，Debug build succeeded、diff check 通过。含真实数据库中的
隐藏成员/anchor 保存、单步 undo/redo、目标模式分流、菜单过期与原 Inspector 布局回归。
日志 `/tmp/mosaic-inspector-open-space-tests.log`、`/tmp/mosaic-inspector-open-space-build.log`。
未重启 Mosaic，真实组移动观感待手动验收。

## V3o3 · Inspector 删除确认

More 增加 Delete Workspace…，只打开既有确认面板，不直接删除。菜单与 root 双重验证当前
subject，modal / 锁定 / 总览时拒绝。确认默认保留全部成员，文案改为成员而非几何上的内部
tile，并使用主题字体。保留 Files / Git 成员时固定原继承目录，与 Disconnect 一致；已有
显式目录由公共 helper 保留，其他 tile 内容不变。

60 tests / 3 suites 完整通过，Debug build succeeded。覆盖默认未勾选、取消无变化、旧菜单
拒绝、目录保留与数据库重载。新测试首次误写类型名，修正为 CanvasNodeKind 后重跑通过。
日志 `/tmp/mosaic-inspector-delete-tests.log`、`/tmp/mosaic-inspector-delete-build.log`。
未重启 Mosaic，未删除用户 Workspace 或结束真实会话。

## V3o4 · 跨 Room 整组占位保护

移动 Workspace 的占位范围纳入全部显式成员，包括远离 Hub 与折叠隐藏成员；Hub anchor
和成员采用同一 delta，不把新包围框中心误写为 Hub 位置。保留原 compatibility footprint
以兼容 legacy，不修改目录、成员内容或折叠状态。既有有界 cascade 搜索耗尽时抛出明确错误，
整笔事务不写入，避免默认接受重叠落点；非法几何同样拒绝。

30 tests / 3 suites 完整通过，Debug build succeeded。新增两种折叠状态下的远成员障碍测试，
以及空间耗尽后原 Room / Workspace / tiles 保持不变的测试。新测试首次把 async 查询放进
同步断言 autoclosure，拆开查询后通过。日志 `/tmp/mosaic-workspace-room-move-tests.log`、
`/tmp/mosaic-workspace-room-move-build.log`。本切片不新增 Inspector 入口。

## V3o5 · Inspector 跨 Room 菜单

More 增加 Move to Room 子菜单，来自实时 outline，排除当前 Room。改名/删除 Room 时更新
菜单，attention 刷新不重建菜单。旧菜单若 subject 或目标失效则拒绝，root 再次检查 modal、
锁定、总览、maximize 与唯一 Workspace。没有目标时显示不可操作的 No other rooms。
沿用原跨 Room 动作：留在当前 Room，移动成功清空原有 undo/redo，不添加跨 Room undo 承诺。

68 tests / 4 suites 完整通过，Debug build succeeded、diff check 通过。含目标刷新、过期目标、
attention 下菜单身份稳定及 root 无效上下文回归。日志 `/tmp/mosaic-inspector-room-move-tests.log`、
`/tmp/mosaic-inspector-room-move-build.log`。未重启 Mosaic。

## V3o6 · 跨 Room 失败反馈

安全落点搜索耗尽 / 非法几何通过 runtime failure 状态交给既有 status toast 显示“未移动”，
显示后消费；过期消费不能清除另一种失败。可预期的空间不足不报程序异常，其他底层异常
仍沿用 IssueReporting。失败不触发 movedToRoom，不清空 undo/redo，也不重载当前画布。

62 tests / 3 suites 完整通过，Debug build succeeded、diff check 通过。新增 reducer 集成测试
验证真实数据库拒绝后完整 AppFeature state 可恢复为原值，无部分画布 / 选择 / 历史修改。
日志 `/tmp/mosaic-room-move-feedback-tests.log`、`/tmp/mosaic-room-move-feedback-build.log`。

## V3o · Inspector actions 交叉回归

MoveToRoom、WorkspaceRoomMove、WorkspaceDelete、WorkspaceMembershipFeature、
WorkspaceOpenSpace、WorkspaceMemberCreation、WorkspaceCreationSelection、
WorkspaceFoldPersistence：43 tests / 8 suites 完整通过。
日志 `/tmp/mosaic-inspector-actions-regression-tests.log`。连同上述各切片的原生 Inspector
回归与 Debug build，确认本批 action 接线没有要求下一步补救才能使用。未声称全量 package
测试通过；真实菜单呈现、toast 与移动观感仍待后续手动验收，不自动重启、不切默认 renderer。

## V3p1 · 无障碍上下文动作

可读圆形 Hub 的原生 AX custom actions 增加 Show Context / Hide Context，复用 hover 摘要。
显式显示不执行 selection / Fit，不打开 Inspector。动作幂等；空间移动、指针接管、Overview、
删除或不可读小圆使临时披露失效。只保留一个显式披露目标，无 timer / 独立视图 / 数据查询。
状态刷新保留摘要，系统 action 对象仅在无障碍查询时建立，不进入逐帧投影。

Apple 的 accessibilityFocused 表示键盘焦点，不能据此声称检测到 VoiceOver 光标：
https://developer.apple.com/documentation/appkit/nsaccessibility-c.protocol/accessibilityfocused
因此本步采用显式动作，不宣称自动焦点等价或真实 VoiceOver 验收完成。

19 tests / 3 suites 完整通过，Debug build succeeded。首轮遇到 NSAccessibilityCustomAction
不可 Sendable 的编译约束，改为仅把布尔计划经过 MainActor 隔离检查，不使用 unchecked。
日志 `/tmp/mosaic-hub-context-action-tests.log`、`/tmp/mosaic-hub-context-action-build.log`。
未重启应用，仍只用于 Debug circle preview。

## V3p2 · 摘要视口边界

上下文摘要仅做 screen-space 布局：保留正常下方位置，左右受窗口可用宽度约束；底部不足时
放到 Hub / folded backplate 上方，并纳入绘制裁剪范围。上下都不足时不绘制摘要，不改变
Hub / tile 世界几何、相机或命中。此时 AX 不提供无法显示的 Show Context，但 help 仍有
完整摘要。窗口 resize 和视图卸载清理临时披露；陈旧动作不能操作卸载对象。

22 tests / 3 suites 完整通过，Debug build succeeded、diff check 通过。涵盖左右底部边缘、
折叠 backplate、正常位置不变、窄窗口截断与极小窗口退化。首轮新增测试误用了非公开的
CGRect.center，改用 midX / midY 后通过。日志 `/tmp/mosaic-hub-context-layout-tests.log`、
`/tmp/mosaic-hub-context-layout-build.log`。未重启，密集 Hub 互相遮挡与自动键盘焦点披露
仍未宣称解决；这两个切片没有新增 hover 工具条或等待动效。

## V3q1 · Waiting 静态弧线

明确 waitingCount > 0 的可读 Hub（直径至少 36pt）增加外侧 60° 琥珀弧线，使用 waiting
token 与固定 2pt screen-space 线宽；和 selection halo 留出间距，保留 waiting 数量文字。
图标 / 成员数仍使用同一中性 ink，不把整个 Hub 染黄。（2026-09-07 R4：圆内文字改为名称，同一中性 ink；弧线与 caption 规则不变。）折叠状态不改变弧线语义，极小圆
继续既有 LOD；远景聚合的 56pt Hub 可显示。命中与世界几何不扩大。

裁剪与摘要上方避让使用纯 CGRect 外包范围，只有实际绘制 waiting Hub 时构造弧线；不加
循环动画、timer、独立 layer 或第二个状态源。Reduce Motion 下同样是静态提示。
24 tests / 3 suites 完整通过，Debug build succeeded、diff check 通过。含深浅色离屏像素、
selection / identity 不变、LOD 与绘制范围回归。日志 `/tmp/mosaic-hub-waiting-arc-tests.log`、
`/tmp/mosaic-hub-waiting-arc-build.log`。未重启，实际辨识度待手动验收；arrival 动效未实现。

## V3q2 · Waiting 投影与旧脉冲隔离

检查发现旧 pulseWaitingWire 仍可能在 circle preview 中沿兼容矩形的曲线播放。圆形模式
现在拒绝该旧动画，进入圆形投影时也移除残留 pulse layer；legacy 路径仍保留原 S7 行为。
当前圆形用静态弧线 + waiting 文本提供状态，arrival one-shot 待独立设计，不叠加旧路径。

24 tests / 3 suites 完整通过，Debug build succeeded、diff check 通过。新增明确成员 / 重叠
free tile、folded / revealed、56pt 聚合、running / succeeded / failed / clear、路线缓存不变
与 legacy → circle 清理回归；并重跑旧 renderer 的沿线脉冲测试。固定测试时钟，无真实 PTY、
BEL 声音或用户数据修改。日志 `/tmp/mosaic-hub-waiting-projection-tests.log`、
`/tmp/mosaic-hub-waiting-projection-build.log`。未重启应用或切换默认 renderer。

## V3r1 · 用户反馈：身份色与成员图标

Identity Color 原先只保存到 Workspace，没有进入圆形 Item 投影。现由 Workspace accent
驱动圆形轮廓，选中继续由加粗轮廓与 app accent 外圈区分；身份图标 / 数量保持中性同色，
waiting 弧线仍用独立 token。改色只刷新投影，不重算世界路线。

Inspector 色值使用原生 popup 的 imageOnly 呈现六种已有颜色样本，菜单保留颜色名称，
AX value 与 tooltip 保留可读名称；不扩展 palette，不引入自由颜色或第二个持久字段。
成员行在名称前加入 CanvasNodeKind.systemImage，复用原有 SF Symbols，16pt 图标对齐
第一行；装饰图标不单独朗读，保持行级名称、状态和动作。

64 tests / 3 suites 完整通过，Debug build succeeded。含深浅色改色像素、选中/身份/waiting
隔离、路线缓存，以及所有 tile kind 的图标映射。日志 `/tmp/mosaic-identity-member-icons-tests.log`、
`/tmp/mosaic-identity-member-icons-build.log`。未重启，原生色样实际显示仍待手动验收。

### V3r2 用户反馈：显式放射排列

Inspector More 增加 Arrange Radially，View 菜单提供 Arrange Workspace Radially（⌥⌘L）。
作用于当前 Inspector 的 Workspace，不把保留的 active directory 当作选中对象；旧目标、
锁定、模态、overview、maximize 和非 harness 状态不执行。默认新建仍在 Hub 右侧。

独立计算按成员顺序绕固定 Hub 排列，保留尺寸与归属，包括 folded 成员；不改变折叠状态。
使用成员包围圆保证间距，避开其他 tile / 已放置 Hub，最多尝试 16 个半径。
无安全位置或非法几何时拒绝；重复执行已满足的排列不写入。提交沿用 nodesMoved，
一次 Undo / Redo 与既有持久化，不引入持久 layout mode 或自动重排。

81 tests / 4 suites 通过；补充旧目标/模态保护 1 test 通过；Debug build succeeded。
日志 `/tmp/mosaic-radial-integration-tests.log`、`/tmp/mosaic-radial-gates-tests.log`、
`/tmp/mosaic-radial-build.log`。未重启，视觉密度仍待手动验收。
Hub 拖线创建仍是后续独立手势切片，本步未实现。

### V3r3 Inspector 手动验收修正

Identity Color 改为横向 NSScrollView 内的直接色样按钮，当前值以外圈区分，保留颜色名称
tooltip / AX label 与选中值。仍为六种既有色，不用 popup，不改持久化；旧 Workspace
按钮拒绝写入新目标。成员表格显式使用 plain style，移除图标自身 leading padding，
避免系统 automatic table style 带来的额外缩进。

⌘⇧0 无响应的原因是 charactersIgnoringModifiers 保留 Shift，实际会得到 `)`；旧测试
直接构造 `0` 掩盖了问题。数字解析保留已有数字输入，同时使用
characters(byApplyingModifiers: []) 恢复当前键盘布局下未修饰的数字，不硬编码生产键码。
精确 modifier 门禁、⌘0 Fit 和已有 Workspace 选择/镜头路径保持不变。
参考 https://developer.apple.com/documentation/appkit/nsevent/charactersignoringmodifiers 。

62 tests / 2 suites 通过，包含十个真实 Shift 符号/对应数字键码、成员 icon leading、
色样选择及旧目标保护；Debug build succeeded。日志
`/tmp/mosaic-inspector-refinements-tests.log`、`/tmp/mosaic-inspector-refinements-build.log`。
按 pfw-testing / CustomDump / Dependencies 规范补充回归；未自动重启，视觉待手动复核。

### V3r4 选中 / Fold 辨识与 Inspector 收敛

选中环在既有 muted halo 上增加独立 2pt app accent 外描边，身份色继续属于内轮廓。
手动 Fold 改为两层小圆角卡片背板，替代原单层圆形背板；缩放聚合仍不产生 Fold 装饰。
复用现有主题色 / cornerRadiusSmall，不新增图层、计时器或路线计算。扩大绘制裁剪范围，
hover context 的上方避让使用两层并集，点击范围仍为原圆形。

Inspector More 以 ellipsis 图标显示，保留 tooltip / AX 名称与原菜单；色样滚动区域与
document 高度统一为 32pt，去除空白高度与按钮额外偏移。

60 tests / 2 suites 通过，Debug build succeeded；深浅色检查分别验证外环、折叠背板、
不变的圆心内容、waiting 和非 Fold 聚合。日志 `/tmp/mosaic-hub-fold-inspector-tests.log`、
`/tmp/mosaic-hub-fold-inspector-build.log`。未重启。
本切片仅落实静态形态，收拢动画和 Hub 拖线创建尚未实现，避免与缩放性能及既有拖动混在一起。

### V3r5 双圈身份色与圆形 More

按手动反馈，More 使用原生 circular bezel，约束为 32 × 32，保留原菜单与辅助功能名称。
选中 Hub 的外环及圈间淡色改用 Workspace identity color，内外双圈同色；Waiting 不变。
此条替代 V3r4 的 app accent 外环约定，选中辨识依靠双圈形状而非第二种色相。
60 tests / 2 suites 与 Debug build 通过；日志 `/tmp/mosaic-identity-rings-tests.log`、
`/tmp/mosaic-identity-rings-build.log`。尚未重启，圆形系统控件待手动验收。

### V3r6 圆形 Hub 连接入口：仅预览

用户同意先做连接入口与预览，尚不创建成员。Hover 的 Hub（直径至少 56pt）右侧出现
16pt 加号连接手柄；无 modifier 从手柄拖动显示身份色直线预览。仍在单一圆形绘制层内，
不新增 per-Hub view、路线重算或持久状态。Tile / resize 命中优先，Option 等修饰键不进入
新手势；圆心普通拖动及现有整组拖动保留。

使用独立 preview 状态，不调用旧 harness finishWire，防止提前触发创建 / membership。
松手取消；Esc 后维持本次鼠标序列已取消，继续移动不恢复。Hub 几何变化、移除、视图
resize / detach、交互不可用时清理预览。功能仅位于现有 DEBUG circle preview 路径。

29 tests / 3 suites 通过，Debug build succeeded；覆盖事件级取消 / 松手零提交、原快照
不变，以及 hover、尺寸与几何失效护栏。日志 `/tmp/mosaic-circle-wire-preview-tests.log`、
`/tmp/mosaic-circle-wire-preview-build.log`。未重启，尚无类型菜单、落点创建或已有 tile 吸附。

V3r6 手动反馈补充：未确认的拖线预览改为 6pt 实段 / 4pt 间隔的静态虚线，保持身份色与
2pt 线宽；已有关系线不变，不增加动画计时器。29 tests / 3 suites 与 Debug build 通过，
日志 `/tmp/mosaic-dashed-preview-tests.log`、`/tmp/mosaic-dashed-preview-build.log`。未重启。

### V3r7 空白落点创建成员

圆形连接手柄拖到 canvas 内空白处松手，超过点击 slop 后打开既有类型菜单，提供 Note、
Shell、Files、Git 与三种 Agent。松手在 Hub / 可见 tile 上不创建；已有 tile 连接仍待后续。
Esc 取消的序列不打开菜单。菜单捕获 Workspace UUID 与松手 world point，不随鼠标变化；
关闭菜单没有创建 action。菜单选择时检查当前 Workspace 是否仍存在，Reducer 再检查
ready / harness / room / modal / overview / lock / maximize、合法类型与可用几何。

圆形路径使用专用 callback / workspaceWireCreateTileTapped，不复用旧 front-column 创建。
WorkspaceMemberCreation 支持可选 near point：无碰撞时 tile 中心在落点，有碰撞时找邻近
空位，无安全几何则拒绝。不移动现有成员。复用 CanvasFeature.newTile、目录继承、
持久化与 undo capture，创建及归属一次撤销；折叠时临时显示新成员，不改变 fold 状态。
按 TCA 技能使用明确用户 action；Inspector 既有创建路径和旧 Hub 菜单保持原行为。

30 tests / 3 suites 与 Debug build 通过，包括 7 种创建选项、准确空白落点、原成员不变、
fold reveal、数据库保存、单步 Undo / Redo、非法目标 / 坐标零 mutation，以及松手目标
与菜单分发、Esc 取消。日志 `/tmp/mosaic-circle-create-integration-tests.log`、
`/tmp/mosaic-circle-create-build.log`。尚未重启，实际类型菜单与交互待用户手动验收。

### V3r8 创建后 Inspector 与 Empty Workspace

创建成员会选择 / focus 新 tile；旧 InspectorSubject 无条件把 tile selection 视为 unsupported，
导致仍选中的 Hub 和空白 Inspector 不一致。现以当前 expandedWorkspaceID 为唯一 Hub
上下文：当前选中 / focused IDs 全属此 Workspace 时保留 Workspace Inspector；无关、混合、
失效成员仍 unsupported，不回退到旧 active directory。拖线创建显式保留来源 Hub presentation。

Workspace 创建面板新增 Empty 类型，名称可留空；WorkspaceDraft.Source.empty 明确映射 nil
directory，不读取隐藏 folder 字段，不执行 worktree 创建，且不允许 Open as new room。
不自动创建成员；成员自行指定目录或继承 Room。Folder / Git worktree 默认行为不变。
Empty 复用既有 Workspace 创建及持久化路径，不增加模型中的绑定类型字段。

80 tests / 3 suites 与 Debug build 通过，覆盖创建后 Inspector、同组 / 无关选择、Empty 表单
无需输入且忽略预填目录、无目录 / 无成员 / 不创建 Room，以及原有创建回归。日志
`/tmp/mosaic-empty-inspector-tests.log`、`/tmp/mosaic-empty-inspector-build.log`。未自动重启。

### V3r9 放射排列显式入口与旧 Layout 选项退场

复用 V3r2 的放射算法 / nodesMoved 单次 Undo，在 Inspector Members 区增加直接的
Arrange Radially 按钮，保留 More 和 ⌥⌘L；空 Workspace 禁用。圆形 / harness Workspace
上下文菜单用 Arrange Radially 替换旧矩形 Layout 子菜单，按捕获的 Workspace ID 执行，
不依赖 Inspector 恰好选中谁。既有 guard 检查 ready、modal、lock、overview、maximize。

harness 拒绝旧 layoutPrefix 命令且不再打开矩形快捷布局面板。legacy renderer 的菜单、
WorkspaceLayout 数据模型和持久化兼容保留，未进行破坏式删列或旧数据迁移。这是 UI 选项
清理，不宣称整个矩形布局引擎已经移除。放射排列仍是显式一次操作，不引入持久布局模式。

69 tests / 3 suites 与 Debug build 通过；涵盖新菜单无矩形选项、legacy 兼容、直接 Inspector
按钮与旧目标保护、放射几何和单次撤销回归。日志 `/tmp/mosaic-radial-entries-tests.log`、
`/tmp/mosaic-radial-entries-build.log`。尚未重启。

### V3r10 Hub Hover 放射快捷按钮

Hover 时在有成员、直径至少 56pt 的 Hub 左侧显示放射图标按钮，与右侧加号连接手柄
分开。保持批量绘制，不增加每 Hub 子视图；tooltip 标明 Arrange Radially / ⌥⌘L。
点击通过既有 radial callback / Root guard 执行原排列与 Undo。超过拖动 slop 或 Esc
取消本次点击，不转为 Hub 拖动或创建；tile 命中和 Option 原路径优先。连接预览期间隐藏
放射按钮，避免操作交叠。

28 tests / 3 suites 与 Debug build 通过，包括真实 mouseDown / drag / mouseUp / Esc
分流、hover 入口、原拖线与放射几何回归。日志 `/tmp/mosaic-radial-hover-tests.log`、
`/tmp/mosaic-radial-hover-build.log`。尚未重启。

### V3r11 身份色渐变与方向排列菜单

Hub 底面从中性渐变改为 identity color 与已有底色混合的静态双 stop 渐变（26% / 12%）。
按六种身份色缓存 NSGradient，底色 / appearance 改变时清理缓存；不新增 view、layer、
blur 或动画计时器。身份符号和数字保持原中性同色，选中双圈与 waiting 仍独立。

左侧 Hover 按钮改为点击打开排列菜单，图标配短标签：Radial、All Top、All Left、All Right、
All Down。不自动 hover 弹窗，不预览 mutation；选择时校验捕获的 Workspace ID，再进入
Root 状态护栏。沿用现有直接 radial 按钮与 ⌥⌘L。
新增非持久化 WorkspaceArrangement 操作类型；上下为横排，左右为竖排，整组沿 Hub 居中，
保留成员尺寸 / 顺序 / 归属与 fold，避开其他 tile / Hub，最多 16 次向外寻找空位。
所有排列复用 nodesMoved 单次 Undo / Redo，不保存模式，不自动重新排列后续新增成员。

52 tests / 5 suites 与 Debug build 通过：六种色 × 深浅模式底面不透明、渐变及文字对比度
至少 4.5；五种排列位置 / 间距 / 幂等性、fold 状态下保存与单步撤销；Hover 菜单点击分流。
日志 `/tmp/mosaic-gradient-arrangement-tests.log`、`/tmp/mosaic-gradient-arrangement-build.log`。
尚未重启，实际色彩强度和菜单交互待手动验收。

### V3r12 小地图 Hub 标记

Circle preview 的小地图改为真实 Hub 锚点上的圆形标记，复用主画布 identity 渐变，
直径限制在 8–14 pt，身份色描边，选中追加外圈并绘制在其他 Hub 上方。
Tile 标记先画，Hub 后画，不追加标题、数量或连接线；密集时不人为移动锚点。
旧矩形不再参与 circle 小地图的绘制或范围计算，legacy 路径保持原样。

范围仍包含全部成员，fold 只隐藏成员标记（runtime reveal 除外），避免折叠时地图比例跳变。
选中 / reveal 变化即时同步；Hub 拖动沿用交互发布节流，结束时刷新最终位置。
当时保持被动概览，不增加点击导航。未改变默认 renderer。

21 tests / 3 suites 与 Debug build 通过，覆盖尺寸上下限 / 边缘、矩形范围隔离、
fold 与 reveal、深浅模式颜色，以及原 Hub 外观回归。日志
`/tmp/mosaic-minimap-hub-tests.log`、`/tmp/mosaic-minimap-hub-build.log`。
尚未重启，密集场景下实际辨识度待手动验收。

### 小地图点击导航

小地图点击把镜头中心移到对应世界坐标，当前缩放不变；点在 Hub 标记上则对准该锚点。拖过 slop 时跟手平移，松手再 settle。⌥O 俯瞰里点击不导航。未改持久化、undo、MCP。

### V3r13 拖线接入已有 tile

用户指出：圆形 Hub 缺少把已有 tile 快速加入的手势，右键 Connect to Workspace… 不算快速。
现在 ＋ 拖线经过**无归属**且已呈现的 tile 时进入待接入态：tile 外侧出现身份色圆角描边，
线端吸附到描边边缘（仍是虚线）；离开 tile、经过 Hub 或其他 Workspace 的成员则退回普通预览。
松手在待接入 tile 上连接，松手在空白处仍打开原类型菜单；已归属成员上松手取消，不换接、不创建。
描边画在既有圆形层（位于 tile 之下），不新增 per-tile view、layer、计时器或命中范围。

新增 workspaceWireConnectTileTapped：校验 ready / harness / room / modal / 锁定 / 总览 /
maximize、唯一 Workspace 与 tile 当前无归属，复用 applyWorkspaceMembership。tile 的几何、
内容、runtime、selection 与相机不变；expandedWorkspaceID 指向该 Hub；折叠组临时露出新成员，
与 V3r7 一致。一次 Undo / Redo，走既有持久化。Esc 取消的序列不连接。

51 tests / 3 suites 与 Debug build 通过：真实 mouseDown / drag / mouseUp 三种分流（连接、
他组成员、Esc）、候选进出、线端吸附几何、深浅色描边像素与清除、folded / unfolded 下数据库
保存与单步撤销、成员 / 未知目标零 mutation。日志 `/tmp/mosaic-wire-connect-tests.log`、
`/tmp/mosaic-wire-connect-build.log`。未重启，真实观感待手动验收。反向手势见 V3r15。

### V3r14 Hub tour 实拍与驱动修正

按 main 的 `Scripts/tour` 流程新增 `--story hub`，用真实 app 录制 Hub 讲解片（见 Product Tour 第三部分）。
实拍暴露并修掉一个真实 bug：圆形层 `circlePreview` 的 frame 停在安装时的尺寸，绘制不裁剪所以看不出，
但 hover / 手柄 / 摘要在初始尺寸之外全部失效；现在随画布 layout 同步（含回归测试）。
驱动面新增 hover / workspace.shortcut / inspector.show / window.record，NSButton 用 performClick。
Inspector 的 Git 按钮补 accessibility label。相关测试 10 tests / 1 suite 通过，Debug build 通过；
smoke 与真实 take 各跑通一次，日志 `/tmp/mosaic-hub-tour-smoke.log`、`/tmp/mosaic-hub-tour-take1.log`。

## 2026-09-07 · R4 圆内名称

圆内改画最多两行的 Workspace 名称，去掉 `square.grid.2x2` 与圆心计数；圆外不重复名称，折叠才写 `N tiles`，
waiting 仍 `N waiting`。名称框按弦长取宽（80pt → 72），整词不拆；≥ 64pt 13pt、36–64pt 11pt、36pt 以下无字。
上面 V2、V3l、V3q1 中关于圆内图标与计数的句子以 [D4 圆内名称](<Mosaic · Workspace Hub v3 · D4 圆内名称.md>) 为准。

绘制已落地：`WorkspaceCirclePreviewView` 按弦长取框、按词断行；空名称画 `Untitled Workspace`；
截断名称进入 hover 摘要。Inspector 底部仍有 Fit / Fold / Edit；hover 在直径 ≥ 56pt 时提供同一组
动作加原有 Arrange，Members 区不再放 Arrange Radially 按钮（More 与 ⌥⌘L 保留）。
拖出 slop 或 Esc 取消 hover 点击。90 tests / 5 suites（WorkspaceCircle + Inspector）通过。

### V3r15 拖 tile 到 Hub 接入

V3r13 只从 Hub 拉线接到自由 tile。反向：拖动**全部无归属**的选中 tile，指针落到圆形 Hub 上时 Hub 出现身份色虚线环；松手接入，并把这次拖动的 frame 与 membership 写进同一次 undo。已归属成员上松手只移动，不换接。Esc 取消接入，移动仍提交。单击不接入。折叠组临时露出新成员，与拉线接入相同。电路圆角正交走线不变。

线形已是产品现状（`39be803`，契约 R3）；本步不改路由。

## 圆周操作自动等分（2026-09-08）

用户确认：放大 hover 按钮，将包含连接入口的全部可用操作按数量等分；
新增第六个入口时不再手动调整角度或坐标。

- 按钮使用 28pt（`MosaicTheme.controlHeight`），SF Symbol 13pt；普通中性描边，
  仅指针所在按钮使用强调描边和 hover 洗染。
- `hoverControls(for:)` 是可见入口列表，连接入口排第一并固定在右侧；其余由
  `HoverAction.allCases` 按成员条件过滤后生成。空组为三个入口，有成员为五个。
- `radialControlFrames(count:in:)` 使用 `2π / count`，5 个为 72°、6 个为 60°；
  不含按数量分支的坐标表。新增动作需实现其行为，但无需修改圆周布局算法。
- 小 Hub 上按相邻按钮弦长预留 4pt 间隔，必要时仅扩大屏幕上的操作环半径；
  不改变 Hub 世界几何、成员 frame、Fit bounds 或既有关系线端点。
- 连接命中、操作命中、绘制与裁剪范围共享入口 frame。caption/context 为按钮
  预留底部空间，悬停不会推动文字。小于 56pt 时保持原有控件隐藏策略。
