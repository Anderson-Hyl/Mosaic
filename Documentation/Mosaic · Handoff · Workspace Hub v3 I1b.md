# Workspace Hub v3 · I1b 与原生窗口整合

日期：2026-09-06。分支：`workspace-refactor`。承接已提交的 I1a（`8c29621`）。

状态：2026-09-06 用户已确认当前真实窗口外观，并授权提交 I1b 与 N1–N4d 窗口整合改动。
不要把行为测试通过理解为整个 Hub v3 或视觉验收完成。

## 用户反馈与修正范围

最初 I1b 虽使用 `NSSplitViewItem(inspectorWithViewController:)`，但主窗口仍只有普通标题栏，
Inspector 嵌套在 Sidebar/content 列内部；唯一的可见关闭按钮又在 Inspector 内。
用户与 Xcode 并排比较后指出：它看起来像内容区里的卡片，而不是窗口右侧的检查器。

本次修正采用 Xcode 的容器层级方向，不复制其复杂工具栏或信息架构：

- 主窗口采用原生 unified `NSToolbar` 与 `.fullSizeContentView`。
- 窗口最外层为 content/Inspector split；content 内保留原有 Sidebar/canvas 两列。
  `Mosaic.Sidebar` autosave 仍对应原来的两列，`Mosaic.MainWindow.Inspector` 独立保存显隐。
- 右侧使用系统 Inspector 背景与 `.inspectorTrackingSeparator`，延伸到工具栏区域。
  不手绘圆角、玻璃或标题栏分隔线。
- content 的安全区域宿主让画布与原 Sidebar 保持在工具栏下方；Inspector 文字也遵守
  safe area。不能简单启用 full-size 后让画布控件被标题栏覆盖。
- 右上角为普通原生 `NSToolbarItem`，使用 `sidebar.trailing` 系统符号；明确指向当前窗口
  root 的 `toggleMosaicInspector`，与 View 菜单及 ⌥⌘I 共用 guard 和动作。
  系统保留的 `.toggleInspector` 标识会走系统构造/动作，不能假定 delegate 能覆盖它。
- 移除 Inspector 内容区自己的关闭按钮。关闭后窗口右上角仍有入口。
- 内容改为紧凑的 Name / About / Directory / Members / Activity 只读字段；空字段整行隐藏，
  长文字换行、可选择。使用既有 MosaicTheme，未新增 palette 或字号档位。

原生 API 依据：[Apple · What’s new in AppKit, WWDC23](https://developer.apple.com/videos/play/wwdc2023/10054/)
的 Inspector 与 toolbar 章节，以及本机 AppKit SDK 的 NSSplitViewItem / NSToolbarItem 头文件。

## I1b 状态契约

- 单击 Hub 只更新 subject，不自动打开 Inspector，也不 Fit。
- 已打开时跟随 Workspace A/B；空白点击清空 subject，但保留面板显隐和既有目录上下文。
- tile subject 暂时显示不支持的说明，不泄漏旧 Workspace 内容。
- path 为已有绑定字段；不增加 Git probe。member count 包括隐藏成员。
- Activity 只读取现有 runtime attention，不 acknowledge waiting，不增加静默启发式。
- 显隐为 AppKit 窗口状态；不写 SQLite、undo、MCP 或 session。
- 关闭时若焦点在 Inspector（包括共享 field editor），交还原 canvas；不重建 live view。
- Legacy renderer 不启用 Inspector。锁定、overview、sheet、maximize 时沿用 root 的可用性限制。
- 本轮不改变 workspace 位置、Sidebar 模式、创建手势、⌘G、圆形 Hub、hover 或 waiting 动画。

## 文件

- `Mosaic/MosaicWindowController.swift`：调用 root 的窗口 chrome 配置。
- `Mosaic/MosaicApplication.swift`：View → Show/Hide Inspector（⌥⌘I）。
- `MosaicPackage/Sources/MosaicFeatures/Inspector/`：subject、只读内容、系统 split 与 safe-area host。
- `MosaicPackage/Sources/MosaicFeatures/MosaicRootViewController.swift`：组合、subject 接线、toolbar、guard。
- `MosaicPackage/Sources/MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift`：交还 canvas 焦点。
- `MosaicPackage/Sources/MosaicCanvas/InfiniteCanvasNSView.swift`：harness 普通空白点击退出 Hub 选择。
- `MosaicPackage/Tests/MosaicFeaturesTests/InspectorTests.swift`：七项 subject / runtime / native window 测试。

## 验证

使用 pfw-testing / dependencies / custom-dump 的确定性依赖和状态差异断言。

```sh
swift test --package-path MosaicPackage --filter 'InspectorTests|WorkspaceHubNavigationTests|WorkspaceHubSelectionViewTests|SidebarTests|MaximizeWindowTests'
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug -derivedDataPath .build/DerivedData build
```

自动化重点：toolbar 真实 target/action、关闭后保留入口、tracking separator 绑定正确 split、
Inspector 背景高于 contentLayoutRect 而文字/画布位于其下、pin/unpin、resize、选区与
camera/几何不变、field editor 焦点、空字段整行隐藏、attention 刷新不重置文字选区、
native autosave 与独立窗口状态。

临时日志：`/tmp/mosaic-inspector-chrome-regression.log`、`/tmp/mosaic-inspector-chrome-build.log`。
最终定向回归：67 项测试、5 个 suite 通过；Debug 构建成功。没有运行全部 package tests。
已有的 NSLayoutConstraint 超大常量警告仍在；本次未修改其来源。
已知创建测试基线问题见 I1a 交接，本次未顺带修改创建流程。

## 用户手动验收（不要代替用户录屏）

本次仅构建，不终止或重启用户正在运行的 Mosaic。重启最新 Debug 构建后检查：

1. 标题栏/工具栏成为窗口控制区；右上角 Inspector 按钮始终可找到。
2. 打开时右侧背景贯穿工具栏，分隔线对齐；没有原先嵌套在标题栏下的独立卡片观感。
3. 画布左上控件仍在画布内且可点击；原 Sidebar pin / overlay 行为保持。
4. 单击 A/B 跟随详情，点击空白进入 empty，关闭不清除 selection、不 Fit。
5. 在 Inspector 选择文字后用菜单或快捷键关闭，键盘回到画布。
6. 深浅外观、窗口缩放、全屏/退出全屏、maximize/返回、overlay/sheet 共存。

通过这轮反馈后再提交 I1b；下一阶段仍按 D2 / D3 / D4 分步推进。

## QA 安全交接

此前为了视觉 QA 把 `swiftpm-testing-helper` 包装为临时 `MosaicInspectorQA.app`，
造成缺少 Testing/XCTest 运行库的反复崩溃提示。不是产品 Mosaic 崩溃。
该临时入口已取消注册并移走可执行文件；**不得重新启动、重建或重试该包装器**。
只使用正常 `swift test` / `xcodebuild`；真实应用外观由用户手动验证。
InspectorTests 中原先的 45 秒前台预览分支已移除。

## 后续小试版 · N1 导航按钮上移（同日 14:13 用户反馈后）

用户认可容器整合的初步效果，并授权先试工具栏布局。此版只将 Go to Lobby（⌥H）和
Jump（⌘K）放到原生窗口 toolbar，复用现有动作与可用性判断；不新增导航状态或替代搜索框。
Inspector 开关仍在最右侧。

当前取舍：房间 pill 与 Canvas 缩放/设置暂留画布，因为它们分别是 Sidebar overlay 和
Canvas 配置卡的展开锚点；尚未决定是否连同弹出方式一起迁到工具栏。不得把本次试版视为
四个控件的最终布局已定，也不扩大为 Sidebar 重设计。

- main window toolbar 可见：隐藏画布中重复的 Lobby/Jump，收回其占位。
- toolbar 隐藏：通过原生 `isVisible` observation 恢复画布导航；不能只依赖 root layout
  回调，full-size 窗口隐藏 toolbar 时 root frame 不一定变化。
- standalone canvas 默认仍有旧入口；maximize 保持原先的 chrome 隐藏规则。
- pin/unpin 时房间/缩放的左侧约束正确切换，不留下原 Lobby 的空洞。
- 没有新持久化字段、用户风格开关、palette、camera 或 session 操作。

新增/扩展 `CanvasChromeViewTests` 与 `InspectorTests`：移除重复入口后的几何、fallback、
pin/unpin、toolbar target/action、Jump 开闭及 Lobby 的非活动窗口 guard；返回 Lobby 的
reducer 正路沿用 SidebarTests。正常 swift-test runner 不主动激活桌面，真实 Home 按钮点击
仍由用户在活动窗口验证。遵循 pfw-testing 技能，继续
使用内存数据库与隔离依赖。

日志：`/tmp/mosaic-toolbar-navigation-tests.log`、`/tmp/mosaic-toolbar-navigation-build.log`。
最终 90 项测试、10 个 suite 通过，Debug 构建成功；本试版仍待用户实际对比，
不自动重启正在运行的产品或录屏。

## 后续小试版 · N2 房间入口与 Canvas popover

用户进一步提出把展开内容放入 context menu，并明确认可“工具栏房间按钮 → Sidebar 房间
列表”。此次取舍：主入口仍是单击可发现的 toolbar 控件；不把所有内容塞入右键菜单。

- Rooms：工具栏显示当前房间名和 sidebar 图标，长名截断并提供完整 tooltip/AX label。
  点击复用原 Sidebar 的显示/收起；未固定仍是原列表 overlay，固定仍是原 split 列，
  pin 后按钮禁用、显示打开状态。不改变列表、workspace 位置、pin 持久化或导航语义。
- Sidebar 从工具栏打开时直接出现在画布左缘，不再从已隐藏的 room pill 变形。
  点外关闭 monitor 排除 toolbar 房间按钮，避免“先关闭再被按钮重新打开”的竞态。
- Canvas：toolbar 中 `slider.horizontal.3` + 当前缩放百分比，点击打开原生 transient
  `NSPopover`。使用 `show(relativeTo: NSToolbarItem)` 支持 overflow 锚点；系统负责外壳与关闭。
- `CanvasChromeView` 复用原有 zoom / reset / Fit all / background / meta / shortcuts 控件，
  增加 popover 呈现：始终展开、不画第二层浮卡边框阴影、不显示原来的折叠箭头。
  Shortcuts 披露改变 popover contentSize；不改变 toolbar 按钮本身的形状。
- 两种呈现共用 `configureCanvasControls` 的既有 camera/background actions，不另建设置状态。
  toolbar 读数与原 pill 一样由稳定的 canvas state 刷新，不向 TCA 加入逐帧手势事件。
- toolbar 可见时不重复显示画布左上入口；隐藏 toolbar 恢复原入口。maximize 延续隐藏规则。
- 打开 Canvas popover 时收起 Sidebar overlay；打开 Sidebar、隐藏 toolbar、切房间、进入
  modal/overview/lock/maximize 时关闭 Canvas popover，避免留下失去上下文的临时设置。
- 右侧原 Room Settings、soundtrack、attention/path 信息暂不迁移，后续按各自职责审议。

参考：Apple [Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers)、
[Context menus](https://developer.apple.com/design/human-interface-guidelines/context-menus)、
[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)。Context menu
面向当前对象的相关快捷命令，不等于“只放低频命令”；主要能力仍须有其他可发现入口。

验证日志：`/tmp/mosaic-toolbar-popover-tests.log`、`/tmp/mosaic-toolbar-popover-build.log`。
自动化覆盖 room 按钮接线与重复开闭、点外判定排除 opener、Canvas 设置动作、popover
内容与 disclosure 尺寸、无双层 plate、toolbar fallback 及既有 Inspector/Sidebar/maximize。
最终正常收尾的定向回归：92 项测试、10 个 suite 全部通过；Debug 构建成功。
Popover 的原生资源延迟到首次显式点击创建，后台 room/root 加载只更新控件内容。
缩小时使用内容的 intrinsic size，避免继承旧 popover frame 而留下多余高度。

**真实 popover 开闭仍待用户手动验收。** 在正常 swift-test helper 中尝试实际呈现一次
popover 后，关闭检查未同步满足，运行器没有输出完整 suite 收尾（退出码也不能作为通过
证据）。未发现对应新崩溃报告，也不把它判定为产品崩溃；不再通过 helper 展示 popover。
改为测试原生容器配置、尺寸及动作，再由用户在正常 Debug app 检查弹出、Escape、点外关闭、
焦点恢复与 overflow。没有包装/重启临时 QA app，也没有录屏。
自动按钮测试使用真实 target/action 分发，不调用带原生点击跟踪的 `performClick`；
最终测试日志必须包含完整 suite/总数收尾，不能只看命令的退出码。

### N3 · Room Info toolbar（2026-09-06，待手动验收）

- Room Info 使用原生 `info.circle` toolbar item，位于内容区、Inspector tracking separator 之前。
- 与画布回退按钮共用入口，仍发送现有 `roomSettingsTapped`，打开原房间设置；不改变 Inspector subject。
- 打开前收起 Canvas popover 和 Rooms overlay；锁定、modal、maximize、overview 时禁用。
- toolbar 可见时隐藏画布 Room Info，Soundtrack/attention 集群贴右，去掉隐藏按钮占位；隐藏 toolbar 后恢复原布局。
- Soundtrack 尚未迁移。候选交互：toolbar 点击打开 Now Playing popover，hover 仅提示；卡片包含播放/跳曲/进度与明确的“更换音乐…”入口，空绑定直接选曲，⌘U 继续直达 picker。此项待确认，不改 MusicKit 或 app-wide binding。
- `InspectorTests|CanvasChromeViewTests`：19 tests / 2 suites 完整通过；Debug build succeeded。日志：`/tmp/mosaic-room-info-tests.log`、`/tmp/mosaic-room-info-build.log`。未启动或录屏，真实窗口验收由用户进行。

### N4 · Soundtrack toolbar（2026-09-06，待手动验收）

- 原生固定尺寸音乐 item 放在内容侧，与 Room Info 用 standard space 分组；播放时使用 waveform，其他状态 music.note，tooltip 显示当前曲目与状态。不会因歌名长度改变 toolbar 布局。
- 有绑定时点击切换 native transient Now Playing popover；无绑定直接打开原选曲 sheet。Hover 只用 tooltip。
- 新 `SoundtrackPopover` 延迟创建原生呈现资源，复用 `SoundtrackTransportView` 的播放、跳曲、进度与封面；新增 popover presentation mode，不因 hover 收起、不将整张卡片点击转发到 picker，移除双层 plate，文字适配原生明暗背景。
- “Change Soundtrack…” 先关闭 popover，再打开现有 picker；⌘U 不变。回调仍连接原 root musicSession，不改变 MusicKit、队列、持久化或 app-wide 生命周期。
- modal/锁定/maximize/overview/toolbar 隐藏/绑定清除时收起；打开 Canvas、Room Info 或 Rooms 时也关闭，避免重叠临时面板。
- toolbar 隐藏恢复旧画布 hover transport；toolbar 可见时 attention 直接贴画布右边，不保留音乐按钮空位。
- 65 tests / 4 suites（SoundtrackTransport、Inspector、CanvasChrome、RoomMusicSession）完整通过，Debug build succeeded。日志 `/tmp/mosaic-soundtrack-toolbar-tests.log`、`/tmp/mosaic-soundtrack-toolbar-build.log`。新增测试覆盖固定展开、原生背景、右侧回退布局与 toolbar 接线；未在测试 helper 中弹出原生 popover。
- 未重启产品、未录屏。待用户手动检查点击/点外/Escape、播放/跳曲/拖进度、Change Soundtrack 到 sheet、浅色外观及 toolbar overflow。画布设置拆分为 sheet 尚未实现。

### N4a · Playing symbol emphasis（待手动验收）

- 原生 NSButton 中托管 NSImageView，使用 Symbols `.pulse` 低速循环强调正在播放的 waveform；不是音量可视化，不改变按钮大小。
- 只有真实 `.playing` 状态动画；暂停/加载/停止等使用静态 music.note。Reduce Motion 保留静态强调色；禁用或移出 window 时移除 symbol effect。
- 播放进度 tick 不重新添加 effect，子 image view 不拦截点击，保留 native button target/action 与 popover toolbar anchor。
- 使用 MosaicTheme accent，不引入第二套色板。31 tests / 3 suites 完整通过，Debug build succeeded；日志 `/tmp/mosaic-symbol-tests.log`、`/tmp/mosaic-symbol-build.log`。未重启、未录屏，真实符号动效待用户手动验收。

### N4b · Playing bars + AM red（取代 N4a 的 pulse）

- 用户验收反馈 waveform 看起来未动，要求播放时按钮背景为 AM 红色。原 `.pulse` 只是透明度动画，并不改变波形柱高；不能以添加 effect 的布尔值证明视觉生效。
- 改为五条显式 Core Animation 高度关键帧，复用既有 AM mark 的层动画思路，不读取真实音频，不用 timer 或逐 tick 重建动画。静态图标仍用 SF Symbol music.note。
- 播放时按钮背景复用 `MosaicBrand.appleMusicTint`、白色柱条；这是用户明确要求的品牌红使用范围扩展，picker 其他控件仍使用 app accent。暂停后恢复原生普通按钮。
- Reduce Motion 时静态柱条；禁用/移出 window/暂停均清除动画。保留原生按钮键盘、点击和 popover anchor。
- 32 tests / 3 suites 完整通过，包括未显示测试窗口内五条实际 animation key、暂停和移出时清除；Debug build succeeded。日志 `/tmp/mosaic-playing-bars-tests.log`、`/tmp/mosaic-playing-bars-build.log`。未重启产品或录屏，实际红底/柱条效果待用户验收。

### N4c · Playing button outline correction

- 用户确认颜色和动画可用，但截图显示椭圆红底及额外外框。原 36×28 + radius 14 产生胶囊，`super.draw` 的 native bezel 与自绘底叠加。
- 改为 32×32、inset 2 的圆形红底；播放时不画 NSButton 原生底座，toolbar item 不额外加 bordered chrome；暂停仍用普通 native button。
- 显式关闭 image frame，焦点 mask 使用圆形，保留键盘焦点反馈而非禁用 focus ring。
- 定向测试与 Debug build 日志：`/tmp/mosaic-music-shape-tests.log`、`/tmp/mosaic-music-shape-build.log`。本轮未重启或录屏，外框实机效果待用户确认。

### N4d · Native macOS 26 toolbar appearance（取代 N4c）

- N4c 用户反馈仍然椭圆，暂停仍有额外外框；不能把方形 fittingSize 测试视为实机玻璃外观验证。
- 按 Apple Adopting Liquid Glass 指南撤掉自绘红底、focus mask 与按钮宽高常量。按钮保留 automatic bezel，macOS 26 使用 `.circle` borderShape；只对内部 symbol 保留 18pt 尺寸。
- 播放使用 `NSToolbarItem.style = .prominent` + `backgroundTintColor`（已有 AM red），暂停 `.plain` + nil；旧系统退回 native bezelColor，不叠加手绘底。
- SDK 确认 item.image 会转发给 custom view.setImage；移除每个播放 tick 的 item.image 赋值。按钮以空白 image 提供稳定原生 image-only 尺寸，显示内容由原 symbol view / bars 提供。
- 动画、播放、popover 行为不变。测试增加 native style/tint 恢复、circle shape、无外形固定尺寸约束。验证日志 `/tmp/mosaic-native-music-tests.log`、`/tmp/mosaic-native-music-build.log`；真实玻璃外形仍需用户验收，未录屏或重启。

最终验收：N4d 重启后用户反馈“看起来不错”，授权提交并继续 Workspace 改造。最新定向测试 12 项通过、Debug build succeeded。前述各次“待验收”是历史记录；并不代表已完成全部 VoiceOver、性能或整个 v3 验收。
