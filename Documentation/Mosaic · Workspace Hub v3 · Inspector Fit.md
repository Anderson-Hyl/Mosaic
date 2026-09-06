# Workspace Hub v3 · Inspector Fit

用户将键盘/VoiceOver 人工检查留待后续，授权继续。本步接入 H8 的第一个动作，不将 H7 的
完整成员列表或此前人工检查标为完成。

## 唯一目标

Inspector 显示 Workspace 时提供原生 Fit Workspace 按钮，显式请求既有 canonical Fit。
不新建第二套 camera 算法；没有 Add、Hide、改名、移动、删除等写操作。

- AppKit NSButton，沿用原生 bezel/control size，位于现有详情内容下方。
- 空 subject/不支持的 tile selection 隐藏并禁用；action 从当前 subject 取 ID，不捕获旧选择。
- 根控制器再次检查当前 subject、ID、锁定与 Overview 状态，再发送既有
  workspaceHubNavigationRequested。按钮不自动开关 Inspector，不改 Sidebar。
- 保留原导航动作的全部语义，包括持久化 active workspace 身份；不新增 persistence/schema、
  undo 或 session 逻辑，不修改 tile 几何和 membership。

## 影响与验证

InspectorViewController、MosaicRootViewController；InspectorTests 新增按钮最新 subject、
empty/unsupported、根控制器 stale-ID/unsupported 零状态变化检查，并运行已有
WorkspaceHubNavigationTests 验证既有导航契约。使用 TCA/testing 技能；不显示测试窗口，
不录屏或自动截图。

手动 smoke：打开 Inspector，选中 A/B 后分别 Fit；确认定位当前 Workspace，面板仍保持打开，
成员布局/折叠不变；清空选择后按钮消失。本步未重启或提交。

回退本步仅移除按钮及 callback，不影响圆形点击、拖动、键盘和 VoiceOver 基础接线。

验证：16 项测试 / 2 suites 完整通过，Debug build succeeded，diff check 通过。日志
`/tmp/mosaic-inspector-fit-tests.log`、`/tmp/mosaic-inspector-fit-build.log`。未进行实际窗口视觉验收。

## Inspector 信息层级与 leading 排版

Fit 经用户重启认可后，用户提出标签对齐需要重新考虑。本步获授权调整布局，不增加功能。

- Workspace 类型标题降为辅助层；名称使用现有 fontTitle，作为详情主标题，不重复 Name。
- 摘要紧随名称，使用次级文字，不重复 About 标签；无摘要时自然收起。
- Directory / Members / Activity 改为 vertical section：caption 上、value 下，leading 对齐。
  移除 64pt 右对齐 caption 列，内容获得完整可用宽度；目录按字符换行且保留完整 tooltip/可选文本。
- section 间距 spacingL，caption/value 间 spacingXS，名称/摘要间 spacingS；沿用 MosaicTheme。
- Fit 保留原生按钮，独立 action group 前加系统轻分隔线；空 subject 隐藏整个操作组。
- 值为空时隐藏整个 section，避免留下单独标题。没有第二套 palette 或新增信息来源。

新增 270/320pt 窄宽度测试检查长名称/路径、多行与 caption/value 的 leading 边缘、完整宽度，
以及空字段/空 subject 收起；窗口不显示、不截图。Fit 的 guard 与 runtime attention 回归保留。
手动视觉检查留给下次用户启动；不修改窗口 Inspector/Sidebar 的宽度或容器策略。

验证：4 项测试 / 1 suite 完整通过（含 270/320pt 两档布局），Debug build succeeded，
diff check 通过。宽度断言使用 NSTextField 的 alignment rect，保留原生外框留白，不添加偏移补丁。
日志 `/tmp/mosaic-inspector-layout-tests.log`、`/tmp/mosaic-inspector-layout-build.log`。
本次排版未重启、未提交。

## Inspector 手动折叠入口

排版经用户重启认可，继续接入已有的手动折叠。此步先补圆形 Hub 当前缺少的明确折叠入口，
不将 H7 完整成员列表/H8 成员导航标为完成；两者留待独立切片。

- Fit 下方新增原生 Fold Workspace / Unfold Workspace，始终读取持久 isFolded。
- 使用 Fold/Unfold 而非 Show/Hide：远景聚合独立于持久折叠，Unfold 不保证小比例尺立刻展开，
  不暗中 Fit 或改变 camera。tooltip 说明远景仍可能聚合。
- 内容层传递目标 folded 值，不乐观更新 subject。根控制器再次验证当前 Inspector ID、成员数、
  目标是否已满足及 lock/Overview 状态，才调用既有 workspaceFoldToggleRequested。
- 空 Workspace 禁用；empty/unsupported 隐藏操作。旧 ID/重复目标请求整体忽略。
- 复用既有持久化、undo、fold/reveal 与 session 门控；不移动几何，不新增 schema/MCP 或状态源。

测试覆盖按钮文案/intent、空 Workspace、unsupported、陈旧与已满足请求；回归现有 navigation、
fold/undo 与远景聚合/session 用例。沿用测试技能；不显示窗口、不录屏或截图。
手动 smoke：选中有成员的 Hub，Fold 后成员隐藏，Unfold 恢复；Undo；运行终端继续；缩小时
聚合与该按钮的持久状态相互独立。未重启或提交。

验证：22 项测试 / 3 suites 完整通过，Debug build succeeded，diff check 通过。
日志 `/tmp/mosaic-inspector-fold-tests.log`、`/tmp/mosaic-inspector-fold-build.log`。

## 成员列表与定位

用户授权继续，补 H7 的最小成员列表及 H8 的成员导航入口，不新增成员编辑操作。

- InspectorSubject 增加显式成员 DTO（ID、title、kind、persistent fold/reveal 可见性），
  只按 workspaceID 筛选，不保存 node frame/content 或另设 selection。顺序沿用当前节点序。
- Members 下使用 NSTableView 可复用行，最多六行高度，超出内部滚动；不是每成员常驻一个按钮。
  名称/类型分两行，长文本截断并提供 tooltip；persistent 隐藏成员标 Folded。
- 点击行或 Return 使用既有 workspaceMemberNavigationRequested，隐藏成员按现有规则 reveal，
  不展开整组、不重排，也不改变持久 fold。方向键只改变表格选行，Return 才执行键盘导航。
- 内容层和根控制器双重核验当前 Workspace/成员；成员移出或 subject 清空后旧回调无效。
- 导航会选中/focus tile，Inspector 按已有 subject 规则变为 unsupported tile 提示；此步没有
  为保留列表而新建 pinned subject。未来 tile Inspector 仍须独立设计，不在这里隐式引入。
- 不增加 runtime attention 来源、schema、undo 或 MCP；每行五态/Waiting 定位仍待后续。

影响 InspectorSubject、InspectorMemberListView、InspectorViewController、MosaicRootViewController。
测试覆盖 fold/reveal/membership、1/1000 成员固定高度、导航当前成员、清空/旧 ID guard，
并回归 leading 排版、Fit/Fold 和原有成员 reveal 导航契约。未自动重启、录屏或截图。
手动检查：列表宽度/两行截断、嵌套滚动、点击/Return 后 focus、折叠成员 reveal，均待下次启动。

验证：22 项测试 / 2 suites 完整通过，Debug build succeeded，diff check 通过。
日志 `/tmp/mosaic-inspector-members-tests.log`、`/tmp/mosaic-inspector-members-build.log`。
未提交；没有进行真实窗口观感或成员列表 VoiceOver 走查。

## 成员行运行状态

- 汇总与行状态读取同一份 TileAttentionStore 快照，只查询 processMemberIDs；普通 tile 不推断状态。
- 行副标题追加 Quiet / Running / Waiting / Succeeded / Failed；Waiting 使用既有 waiting 主题色，
  同时保留文字，不依赖颜色。无动画、无排序跳动、无新的提醒/确认规则。
- 状态仅存在 Inspector 的呈现快照，不加入 InspectorSubject 持久字段、SQLite 或 undo。
- 纯状态变化使用 NSTableView 行级 reload，保留当前选行/滚动，不执行导航；清空或更换 subject
  不保留旧状态。成员的 Folded 标记继续独立表达持久折叠/reveal。
- 查询不清 waiting；点击导航后的确认仍由既有 focus 路径负责。

测试技能用于五态更新、选行保持、零导航、普通 note 忽略状态输入，以及 runtime 读取不确认
waiting 的回归。未重启、未提交；实际狭窄列表中状态文字与截断仍待用户手动检查。

验证：7 项测试 / 1 suite 完整通过（含五态参数），Debug build succeeded，diff check 通过。
日志 `/tmp/mosaic-inspector-status-tests.log`、`/tmp/mosaic-inspector-status-build.log`。
