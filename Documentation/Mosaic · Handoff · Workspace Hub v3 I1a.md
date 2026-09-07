# Workspace Hub v3 · I1a 实施交接

日期：2026-09-06。分支：`workspace-refactor`。设计基线：`a443e5e`。

## 当前落点

I1a 只分离 Hub 的选择与导航，不是整个 I1 或圆形 Hub v3 的完成报告。
继续沿用 S3–S7 的 harness、成员关系、折叠、Tab 与 canonical bounds；没有重写这些阶段。

- Canvas 单击 Hub：激活 Workspace 上下文，清空 tile 选择/焦点，展开 Hub 操作态并交接键盘焦点；不发 Fit。
- Hub 操作态展开与成员持久折叠是两个概念；单击不改 `isFolded`、reveal、成员 frame、anchor、viewport 或 undo。
- 双击、Return、数字键盘 Enter：走新增的显式导航 action，使用既有 canonical Fit；忽略键盘 repeat 和第三次连击。
- 屏幕边缘 clamped Hub proxy 保持相同选择/导航分工。
- Accessibility Press 只选择；提供独立的 `Fit Workspace` custom action，并更新帮助文字。
- Sidebar、跨 Room 导航和其他既有显式导航继续 Fit。普通 presentation 刷新不能抢走 first responder。
- 单击会清除尚未被 canvas 消费的旧 camera request，不新增 request revision；不承诺中止已开始的相机动画。

没有新增持久化契约：激活身份仍使用既有 persistence effect。不改 schema、session、MCP、
创建方式、Sidebar 结构、默认 renderer 或视觉 token。

## 实现位置

路径均相对于 `MosaicPackage/`：

- `Sources/MosaicFeatures/AppFeature.swift`：显式 `workspaceHubNavigationRequested` 与选择的 reducer 分流。
- `Sources/MosaicCanvas/WorkspaceHarnessController.swift`：鼠标、键盘、无障碍入口。
- `Sources/MosaicCanvas/CanvasSceneSnapshot.swift`、`InfiniteCanvasNSView.swift`：语义 callback。
- `Sources/MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift`、`MosaicRootViewController.swift`：桥接与单击后的同步焦点交接。
- `Tests/MosaicFeaturesTests/WorkspaceHubNavigationTests.swift`、`WorkspaceHubSelectionViewTests.swift` 和
  `Tests/MosaicCanvasTests/WorkspaceHubInteractionTests.swift`：reducer 契约及真实 NSWindow 自动化检查。

遵循 TCA/testing skill，本切片新增关键状态测试开启 TestStore exhaustivity；使用完整状态差异
约束“选择不改变几何与历史”，而不是只检查新增 action 被调用。

## 验证记录

定向回归命令（不代表全测试套件通过）：

```sh
swift test --package-path MosaicPackage --filter 'WorkspaceHubNavigationTests|WorkspaceHubSelectionViewTests|singleAndDoubleClickHaveSeparate|clampedProxyDoubleClick|returnAndKeypadEnter|accessibilityPressSelects|hubDragKeepsFramesLocal|portsAndScopedTab|firstTabFromAFocusedMember|freshWorkspaceFocusResets|overviewGroupsWorkspace|canvasEscapeRespects'
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug -derivedDataPath .build/DerivedData build
```

定向回归 24 项测试、3 个 suite 全部通过；Debug 构建成功。构建产物在
`.build/DerivedData/Build/Products/Debug/Mosaic.app`；未覆盖
`/Applications` 中的应用，未终止或重启用户会话。最终日志：
`/tmp/mosaic-i1a-final-tests.log`、`/tmp/mosaic-i1a-final-build.log`（临时文件，不随 Git 保存）。

NSWindow 自动化验证了选择后的 first responder、Return、无关刷新不抢焦点及 viewport 不变。
无障碍测试调用真实 AX action handler；未进行人工 VoiceOver、视觉截图或完整多窗口走查。
窗口测试仍输出 NSLayoutConstraint 超大常量警告；本切片未修改布局约束，后续窗口 QA 需继续关注。

扩大回归时 `WorkspaceRegionTests.newWorkspaceIsPlacedInTheViewport` 在第 166 行等待
`.outlineLoaded` 失败。已在设计基线 `a443e5e` 的独立临时 worktree 复跑，失败一致，
不是此次 I1a 引入。临时 worktree 已移除。基线日志：`/tmp/mosaic-i1a-baseline-test.log`。
将该测试与当前创建事件流的差异纳入 D2 核查，不为让本切片全绿而修改旧断言或创建流程。

## 下一步：I1b

1. 在现有 AppKit split 中加入右侧系统 Inspector，优先使用
   `NSSplitViewItem(inspectorWithViewController:)`；不替换 Sidebar 或 live canvas。
2. 明确窗口级显隐和 Workspace/empty subject：选择只更新 subject，不自动打开 Inspector。
3. 初版只读 identity、可选目录、member/status 摘要；动作与 tile subject 不进入本步。
4. 验证 A/B 选择、空白取消、显隐、焦点、resize 和相机契约，再独立提交。

⌘drag、⌘G 和辅助点击创建属于 D2，hover/圆形信息层与 waiting 动效属于 D3/D4；不要借
Inspector 实现顺带推进未确认设计。最终外观仍需截图评审，不能用本次行为测试代替。
