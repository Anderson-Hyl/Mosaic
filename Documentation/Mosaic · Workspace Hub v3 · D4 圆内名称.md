# Workspace Hub v3 · D4 圆内名称

日期：2026-09-07。承接 H3 静态预览的圆内排版与视觉收敛 V2 的「图标 + 计数居中身份组」。
本步不改产品代码；交付为本文与 `Design/Redesign/` 下三份同日讨论稿（计数语义 → 圆内身份 → 名称入圆）。

决定（Anderson，2026-09-07）：Workspace 名称进入圆内，最多两行、居中、截断；去掉 `square.grid.2x2` 与圆心计数；
圆外不再重复名称（契约 R4）。个数只在成员看不见时以圆下 caption 出现。实现留到下一拍。

## 讨论脉络

三份讨论稿同日递进，前两份的结论被第三份覆盖，保留为放弃项的记录。

| 稿 | 问题 | 结论 | 状态 |
| --- | --- | --- | --- |
| 计数语义 | 圆心光数字读成序号：球衣号码，与相邻 tile 的 ⌘1 / ⌘2 连成序列 | B：圆只放图标，`N tiles` 做名称下 caption | 被圆内身份覆盖 |
| 圆内身份 | 格子每个 Hub 都一样；图标 + 数字一起读成「装了 N 样东西的文件夹」，把 v3 要离开的容器隐喻请了回来 | C：圆空掉，只留颜色、名称、线 | 被名称入圆覆盖 |
| 名称入圆 | 圆心是对比最高、最居中的一块，眼睛先落在那里，那里放的却不是身份 | 名称进圆心，圆外不重复 | 采纳，本文 |

采纳的理由不止「顺着视线」：序号误读和容器隐喻一起消失；圆下 200pt 名称带取消后，往下走的 wire 不再穿过文字；
两行名称把 80pt 用满，「圆是否偏大」的问题不必再问。

## 事实核对

- 绘制点唯一：`MosaicCanvas/WorkspaceCirclePreviewView.swift`。`contentLayout(in:theme:)` 把 20pt symbol 与 `fontHeadline` 计数
  作为一组居中放在圆心；名称在 `circle.maxY + 8` 的 200pt 单行带里，`.byTruncatingTail`；`N waiting` 在名称下 4pt。
- 门限是裸字面量：56（symbol、hover、＋ 手柄、径向按钮、摘要）、36（文字、waiting 弧、折叠背板、键盘遍历）。
  圆是 80 world-pt × zoom，文字是固定尺寸 chrome；远景聚合把代理圆钉在 56pt（`WorkspaceHarnessController.projectCirclePreview`）。
- 名称不参与命中与拖拽；改名走 sheet（Rename workspace…）；双击圆是 Fit（R2）。名称搬进圆内不触碰任何交互。
- 画布上不存在 `N tiles` caption。这句话只在 VoiceOver label（`名称, N tiles, N waiting`）、Inspector `Members`、
  画布 chrome 与 JumpPalette 里；圆下只有 `N waiting`。
- hover 摘要 `detailText` = 折叠信息 + context（summary / 目录 + 快捷键），不含名称。讨论稿写「完整名称仍在 hover 摘要」，现状不成立。
- Inspector 没有示意圆；示意圆只在 `Design/Redesign/Workspace Hub v3 - Functions.png` 里。minimap 画无字色点；⌥O 总览复用同一渲染器。
- 默认名是 `New Workspace`（大写 W）；空名称在 Inspector / JumpPalette 显示 `Untitled Workspace`，圆下画的是空串。
- ＋ 手柄与径向按钮 16×16，中心在圆周内 6pt，只在 hover 出现。
- daily-check 工作区当前有三个未提交的 Swift 改动（总览命中相关），本步没有触碰任何源码、测试或工程文件。

## 方案

### 圆内

- 名称，`theme.colors.text`，居中，最多两行，坐在现有身份色 wash 上（0.26 / 0.12 两档混合不变）。
- 不画 symbol，不画计数，不写 0，不用首字母。空名称显示 `Untitled Workspace`，与 Inspector / JumpPalette 一致。

### 名称框：按弦长取宽

两行文字块高 2L（L 为行高，`ceil(ascender − descender + leading)`：13pt → 16，11pt → 13）。
框以圆心为中心，半宽 = `(floor(2·sqrt(r² − L²)) − 1) / 2`，四角离圆周 ≥ 1pt。

| 屏幕直径 | 字号 / 行高 | 框宽 |
| --- | --- | --- |
| 80 | 13 / 16 | 72 |
| 64 | 13 / 16 | 54 |
| 56 | 11 / 13 | 48 |
| 160 | 13 / 16 | 156 |

圆放大时框跟着变宽，名称随缩放自然多露出。讨论稿的固定内边距 12 / 10 只留 60pt 框，放不下默认名：
真实 TextKit 排出 `New / Workspa…`，`Regression` 排成 `Regressi / on`；稿子自己的页面也渲染成 `New / works…` 与 `Investig / ate…`。
72pt 框下这些都完整。

### 字号三档

| 屏幕直径 | 圆内 | 圆外 |
| --- | --- | --- |
| ≥ 64pt（含 80pt 常态） | 名称 13pt semibold（`fontHeadline`），最多两行 | 折叠 `N tiles`；waiting `N waiting` |
| 36–64pt（含 56pt 远景代理） | 11pt semibold，最多两行 | 同上，不重复名称 |
| < 36pt | 无字，只留色圆 | 无 |

56pt 处 13pt 两行只剩 44pt 弦宽，连 `timeout`（48.6pt）都放不下；讨论稿的「≥ 56pt 用 13pt」改为 64。
hover、按钮、摘要的 56 与无字的 36 不动。

### 断行规则

1. 按词填行，最多两行；第二行放不下时尾截断。
2. 单个拉丁词比框宽时独占一行并尾截断，不拆字母：`Onboardin…`，不是 `Onboardin / g`；`Authenticat… / timeout`，不是 `Authenti / cation…`。
3. 无空格的 CJK 串按字换行：`认证超时排 / 查与修复`。

被截断的 Hub 在 hover 摘要第一段给出完整名称，再接现有折叠信息与 context；Inspector 一直有全名。

实测（SF semibold，macOS）：

| 词 | 13pt | 11pt |
| --- | --- | --- |
| Workspace | 70.2 | 60.5 |
| Regression / Investigate | 70.2 / 69.8 | 60.7 / 60.5 |
| Onboarding | 74.3 | 64.1 |
| timeout | 48.6 | 42.0 |
| authentication | 92.0 | 80.0 |

72pt 框、13pt：`New / Workspace`、`Auth / timeout`、`Fix timeout`（一行）、`Regression`、`Investigate / authenticat…`、`Onboardin…`。
48pt 框、11pt：`Auth / timeout`、`Client / portal`、`New / Worksp…`。

### 圆下 caption

一行，11pt `fontCaption`，200pt 宽居中，圆下 8pt，沿用原名称槽。

| 状态 | caption |
| --- | --- |
| 展开，无 waiting | 无 |
| 折叠 | `N tiles`（`1 tile` 单数，同画布 chrome） |
| waiting | `N waiting`，琥珀 |
| 折叠 + waiting | `4 tiles · 1 waiting`，只有 waiting 片段琥珀 |
| 空 Workspace | 无；不写 0 |
| 远景代理（56pt） | 同上，不重复名称 |

个数含隐藏成员；shown / hidden 细节仍在 hover 摘要与 VoiceOver。

### 墨水与状态

- 文字 `theme.colors.text`；不把字涂成身份色；对比不够时略收 wash，不加新 token。
- 选中 accent ring + halo、waiting 60° 琥珀弧、折叠双背板都不变；waiting 弧在圆周外 7pt，与圆内文字不相交。
- hover 的 ＋ 手柄与径向按钮盖在圆周左右，长行两端最多被盖住 10pt；只在 hover 出现，接受。
- VoiceOver label 已是 `名称, N tiles, N waiting`，不改。

### 明确不做

- 不改 80pt 直径、命中、Fit、路由、连线，不改 56 / 36 的其他用途。
- 不做首字母，不做自适应字号，不降到 10pt，不在小圆时把名称移回圆外。
- 不改 sidebar 行尾数字、minimap、Inspector（它没有示意圆）。
- 不做「纯节点」（圆外零文字）：违反契约 §9 折叠常驻成员总数；要换需另立 R 决定。

## 决策标签变更

- 契约 §3.1 常驻身份层「Workspace 身份 glyph / 圆内成员总数 / 圆下方 Workspace 名称」→ 圆内两行名称；个数只在折叠时以 caption 常驻。
  契约 §2.2 新增 **R4（已决定）**；§4 状态矩阵与优先级栈、§5.1、§9、§11、§17 H3 卡对应条目已改写。
- 视觉收敛「图标和计数是一组居中的身份，名称在圆外」与渐进披露第 1 条「成员总数常驻」→ 展开时由星座承担个数，折叠 / waiting 才写 caption。
  V2、V3l、V3q1 各加一条版本提示。
- v3 交接「圆内放身份图标和成员数；名称在邻近信息层」→ 圆内名称；邻近信息层只剩 caption、摘要与快捷键。
- H3 静态预览「glyph、数量与独立单行名称，固定 200pt 标签空间」→ 历史记录，现行以本文为准。
- 未变：R2 单击选择 / 双击 Fit、R3 线形、B5 不新增 palette 与 10pt、waiting 琥珀只在弧线与 caption。

## 本步验证

- 量测：CoreText 实测 SF 13 / 11pt semibold 词宽；`NSLayoutManager` 在 60 / 68 / 72 / 73 与 40 / 44 / 48 / 50pt 框里排版 11 个样本名称，结论见上表。
- 讨论稿页面在 Chrome 里的真实渲染：60pt 框把 `New workspace` 排成 `New / works…`、`Investigate authentication timeout` 排成 `Investig / ate…`。
- 代码核对：读了 `WorkspaceCirclePreviewView.swift` 的布局、绘制、裁剪、hover 与无障碍段；
  `WorkspaceCircleAppearanceTests` 的 `identityGroupStaysCenteredAndNameStaysOutside`、`symbolPixelsUseCountInk`、
  `cullingIncludesNameAndWaitingButDoesNotExpandHitGeometry` 三项会随实现改写。
- 未构建、未跑测试、未提交；没有修改任何 Swift 文件。

## 验收清单（实现后，真机）

- [ ] 新建 Workspace：圆内 `New / Workspace`，圆下无字。
- [ ] 改名 `Investigate authentication timeout`：`Investigate / authenticat…`，hover 摘要首段为全名。
- [ ] `Onboarding`、`认证超时排查与修复`：一行截断 / 两行按字换行，无孤立字母。
- [ ] zoom 1.0 / 0.8 / 0.7 / 0.5 / 0.25：13pt → 11pt 在 64pt 切换；56pt 代理为 11pt；36pt 以下无字。
- [ ] 折叠：圆下 `N tiles`，展开后消失；有 waiting：琥珀 `N waiting` 与弧；两者共存一行。
- [ ] 选中环、hover 的 ＋ / 径向按钮压在长行两端仍可点。
- [ ] 深 / 浅色文字对比；⌥O 总览同一绘制。
- [ ] VoiceOver label 不变；`WorkspaceCircleSelectionTests` 不变。

## 实施路线（下一拍，待启动）

1. `MosaicComponents/MosaicTheme.swift`：`fontCaptionSemibold`（11pt semibold），放在 `fontCaption` 旁。
2. `MosaicCanvas/WorkspaceCirclePreviewView.swift`：删 symbol 与其缓存；新增 `NameTier`、`nameTier(for:)`、`nameFont(for:theme:)`、
   `nameFrame(in:lineHeight:)`、`NameLines` + `nameLines(_:width:measure:)`、`captionText(for:)`、`hoverSummary(for:theme:)`；
   `ContentLayout` 改为 tier / name / caption；draw 每行单独 `draw(in:)` 沿用 `centered`（`.byTruncatingTail`）；
   caption 用 `NSAttributedString`；`drawingBounds` 与 `contextFrame` 改为 caption 槽。
3. 测试：`WorkspaceCircleAppearanceTests` 改写三项、新增断行 / caption / hover 全名 / 圆内墨水像素四项；全量 `swift test --package-path MosaicPackage`。
4. 快照：`MOSAIC_DUMP_WORKSPACE_HARNESS=<dir> swift test --package-path MosaicPackage --filter WorkspaceHarnessSnapshotDump` 看深浅色。
5. 之后：What's New 四张图与 `mosaic-hub-take-20260906` 仍是方带 chrome，本次落地后一并重录；`Scripts/tour` 的「who's in」文案同步。

## 相关文档

- [设计契约与实施路线](<Mosaic · Workspace Hub v3 · 设计契约与实施路线.md>) §2.2 R4、§3.1、§4、§5.1、§9、§11
- [视觉收敛](<Mosaic · Workspace Hub v3 · 视觉收敛.md>) V2、V3l、V3q1
- [H3 静态预览](<Mosaic · Workspace Hub v3 · H3 静态预览.md>)
- [Workspace Hub v3 会话交接](<Mosaic · Handoff · Workspace Hub v3 会话交接.md>) §5
- `Design/Redesign/Hub 计数语义（离线版）.html`、`Hub 圆内身份（离线版）.html`、`Hub 名称入圆（离线版）.html`
- `Design/Redesign/Hub D4 圆内名称（离线版）.html`：按本文公式与断行规则的 1:1 检查页
