# Task Loop · 阅读与 Markdown 设计

2026-10-20：当前 UI 转向 Goal 与步骤 Thread 的 message list。版本、固定计划、历史引用、跨步骤反馈及 UI 交付后的实施契约见 [消息列表与版本反馈流程规划](Mosaic-Task-Loop-Message-Flow-Plan.md)。下文保留已有阅读组件规则和历史验证，旧的 Doc / Code / Verification 页面组织与 Ask / Refine / Rewrite 入口需要结合 UI 交付核对迁移，不能直接视作新流程已完成。

2026-10-15 · 设计讨论稿。依据当前代码、用户提供的 Goal 截图和 [交互与状态提案](Mosaic-AI-Development-Loop-Proposal.md)。2026-10-17 已接入受限的原生 Markdown 阅读层；同日开始接入固定 HTML 阅读面（见下节），完整主题、密度切换和表格横向滚动仍待后续。单目标/多步设计的边界仍以原提案为准。

打开 [离线截图与主题对照](../Design/TaskLoop/2026-10-15/index.html)。页面包含 42 张真实组件快照，可筛选类型与深浅外观；另有可切换阅读密度、宽度、状态和源码的 Markdown 预览。HTML 预览是排版实验，不能视为原生渲染器或 Task Loop 功能已经实现。


## 0. 2026-10-17 原生阅读层状态

### 2026-10-19 修订：稳定的卡片、专用 diff 与逐步对话

本节覆盖下方 v4 的呈现规则；旧截图保留为问题证据。

- 普通 Doc 的顺序是当前判断 → Goal 原话 → 验收摘要 → 步骤导航 → 当前执行决定。导航在独立滚动区，最多占 112 pt；滚出可见区的步骤不借用其他行的出线端口。
- 普通卡片的 preview / focused 使用相同原生布局，聚焦不更换渲染器或阅读密度。HTML 保留给最大化阅读，使用同一任务投影，去掉右侧重复状态、进度与大块嵌套容器；背景、文字与边框从 MosaicTheme 解析。
- 每步组合产出保留共享 attempt 选择和 Overview / Change / Verification。Overview 解释意图和检查摘要；Change 使用独立源码阅读器，不把 patch 当 Markdown 或混入摘要。文件选择、旧/新行号、增删标记、真等宽源码、局部横向滚动与原始 patch 复制均独立呈现。
- Change 的 **Discuss selection** 把所选文件和代码引用放进当前输入，仍由用户选择 Ask / Refine / Rewrite 并发送。选择本身不会调用 agent 或改变任务。非空草稿绑定创建时的版本；后台更新或切换到其他版本会保留草稿并暂停发送，返回原版本或清空后才能继续，不能把旧代码引用归到新 attempt。
- Doc 与每步产出都有原生输入与 Conversation。反馈绑定 task、tile、stable step、计划版本、attempt 与代码指纹；Ask 只读、不改变计划、执行位置或许可。Refine / Rewrite 在当前代码上形成新尝试；历史修改先报告该步骤的问题，再明确开始 repair，不静默修改另一步。
- repair 报告仍不正确时，可以继续定向微调，保留原问题、已有接受记录和原执行位置；只有接受 repair 报告后才恢复原步骤。Doc 在 repair 内不跨范围重规划。
- 对话回复属于原 agent 的对应请求，通过 ACP 消息或 `mosaic_loop_reply` 返回并持久化。断线/关闭会撤销运行时讨论许可；持久化消息不恢复执行许可。发送失败保留输入，忙时说明原因，不排队执行。
- 自动检查通过与人工验收仍分开；需要人工观察的组合产出可从同一输入记录 Observation，不必寻找隐藏的 Verification tile。

验收同时检查实际组件截图、UI 焦点/版本切换、对话协议与人类操作路径。模拟 provider 测试和 fixture 截图不代表真实模型会话已经验收。

### 2026-10-17 HTML 阅读面（历史记录，v2–v4）

- `MosaicCanvas/LoopHTMLReading.swift` 为 **focused 或 maximized** 的 Doc / Code / Verification 正文提供固定 HTML 模板；普通 `.preview` 和缩略图仍使用原生视图。
- v2 采用过居中的 1040 pt sheet；v3 改为开放式 workspace；当前 v4 进一步改成 canvas 上的三块 framed panel：左侧 Plan、中间阅读文档、右侧上下文。标题与 Goal 使用 serif，正文使用 14/23 的阅读比例，面板使用 Mosaic 的 radius 14 和 slate 表面。页脚和右侧 Progress 补足短文档的空白；Plan rail 底部说明 Key 只是阅读标记。参考了 Linear Method、Fumadocs、Nextra 和 Starlight 的层级与留白，但没有复制模板或第二套色板。
- 默认 560 × 460 Doc 不再复用完整文档正文：native compact projection 先显示 serif Goal、状态、Acceptance 和 Checks 摘要；步骤列表仍由 native spine 负责，不重复渲染 Plan。这样既保留输出端口和原生菜单，又避免默认 tile 变成一块未排版的文本。
- 默认 Code / Verification tile 也改用 compact projection：Code 显示 Intent、变更统计、文件、diff preview 和 checks；Verification 显示 Acceptance、check 命令/结果和证据提示。完整 diff / 证据仍只在最大化 HTML 面里展开。
- `LoopRevision` 增加可选 `title`；Doc tile 的 native 标题和最大化标题优先使用它，旧计划没有标题时退回 `stepTitle`。
- 最大化 Doc 的 HTML 包含完整 plan；focused 但未最大化的 Doc 不重复 plan，顶部 native step spine 继续负责跳转、右键 Dependencies / Report 和输出端口。这样普通画布树和连线不变。
- 标题栏、revision/attempt 控件、主操作、输入框、确认流程仍由 AppKit 负责。HTML 只读；步骤点击和右键菜单通过 `WKScriptMessageHandler` 回到 Swift，由 Swift 校验 task/step 后再调用现有动作。
- 固定模板只接受应用生成的标签和 CSS。Markdown 先转义 `<`，再由 `swift-markdown` 的 `HTMLFormatter` 输出；原始 HTML、图片和 `javascript:` / `data:` 链接被移除。WebView 禁止远程导航，没有外部字体、脚本或网络资源。
- 当前 HTML 状态：`Accepted`（划线）、`Checks passed`、`Current`、`Needs review`、`Recheck pending`、`Blocked`、`Failed`、`Removed`、`Not started`。`Key` 已进入领域模型和 Plan rail，带理由、按计划版本读取；`Gates N` 只在显式依赖边存在时作为行内说明。
- 测试：`MosaicCanvasTests/LoopHTMLReadingTests.swift` 覆盖 Doc plan/状态、HTML 转义、Code diff 和 Verification checks。HTML 视图只在 focused/maximized 时创建，避免每个 preview tile 都常驻 WebKit 进程。
- 这次实现修订了本文件第 7 节“不以每 Tile 一个 WebView 作为默认方案”：仍不把 WebView 作为所有 tile 的默认渲染器，只在 reading presentation 中启用，并保留 native fallback。

- Doc / Code / Verification 的说明正文现在由 `MarkdownReading` 渲染；标题栏、状态带、步骤行、diff、检查行和操作区仍由结构化数据渲染，不经过 Markdown。
- 支持 CommonMark 的标题、段落、强调、行内代码、链接、引用、有序/无序嵌套列表、分隔线、fenced code；支持 GFM 表格、删除线和只读任务列表。
- 用户原话（Goal、问题报告、放弃原因）使用 `raw` 文本显示，`*`、`#` 等不会改变原话。
- 当前限制：表格已提供独立横向滚动；链接可打开安全的 `http` / `https` 页面；代码块可复制，仍没有语法高亮；只有一档阅读密度，字号调节尚未接入。
- 实现：`MosaicPackage/Sources/MosaicCanvas/MarkdownReading.swift`；测试：`MosaicCanvasTests/MarkdownReadingTests.swift`。
- 仍需：两档密度、可选字号、代码复制、表格横向滚动、链接路由、VoiceOver/跨块选择验收，以及代表性快照对照。

## 1. 先明确本轮设计方向

**Markdown 渲染是基础能力，主题负责阅读层级，Mosaic 负责状态与操作。** 当前不是只缺一个更好看的字体；缺少从“模型输出”到“可核对工作文档”的阅读结构。

- Doc：理解目标、边界、验收与步骤，决定是否开始。
- Code：理解某次尝试的意图，并检查实际差异。
- Verification：判断证据证明了什么、属于哪个版本、还缺什么。
- Agent：继续对话、补充信息、答复工具权限。完整计划由 Doc 承载，避免在聊天里寻找最新有效版本。

保留 Agent → Doc → Code / Verification 的树。Markdown 用于这些 Tile 内的解释正文，不能把整张 Tile（状态、按钮、版本、执行许可）变成模型可生成的 Markdown。文档里的 `- [x]` 也不能变成一次真实验收或用户批准。

不要求用户用 Markdown 输入，不要求 Agent 的段落格式完美。普通文本也必须有正确的段间距；旧记录无需补生成、无需改写就能读取。没有标题与段落的原始长文本，渲染器不能凭语义擅自拆解成新的验收条件。

## 2. 快照记录与可确认的问题

快照调用 SnapshotTesting 1.19.4 的 `Snapshotting<NSView, NSImage>.image`，直接渲染当前 `LoopNodeView`、`ManagedAgentNodeView`、`TerminalNodeView` 和 `InfiniteCanvasNSView`。使用隐藏窗口，不激活应用；测试数据与连接状态只存在于测试进程，验证比较读取独立临时 Git 仓库。没有读取用户的会话存档。

| 问题 | 证据 | 后果 |
| --- | --- | --- |
| 内容块只有一次换行，没有段落样式 | `LoopNodeView.attributed` 只设置字体和颜色；[长计划](../Design/TaskLoop/2026-10-15/Snapshots/doc-long-dark.png) | 目标、理解、验收和步骤连成一块，扫读困难 |
| 标题 11 pt，正文 12 pt，缺少空间层级 | `MosaicTheme` 与同一快照 | 用户截图看起来整体同重；不能简单归因于“正文全部加粗”，代码实际使用 regular |
| Markdown 原样呈现 | [同源 Markdown 快照](../Design/TaskLoop/2026-10-15/Snapshots/doc-markdown-dark.png) | 标题、代码围栏、表格和勾选框仍是标记文本 |
| 目录说明比目标更早出现 | `LoopPresentation.doc` 的顺序 | 第一屏先读实现说明，长目标的关键动作被挤到下面 |
| Fold 和版本行使用固定布局 | [计划就绪](../Design/TaskLoop/2026-10-15/Snapshots/doc-plan-dark.png) | 没有版本切换时仍保留一块空位；英文 Fold 与中文正文混杂 |
| 旧版只显示 v1/v2 | [旧计划](../Design/TaskLoop/2026-10-15/Snapshots/doc-history-dark.png) | 不能快速知道哪一版正在被执行、为什么开始按钮不可用 |
| 差异字体使用 `fontMonoCaption` | 该 token 实际是 `monospacedDigitSystemFont`，不是完整等宽字体 | diff 字符、缩进与对齐没有专门保障；不能按 token 名称判断能力 |
| 验证结论在日志之后，失败与未知合并 | [失败](../Design/TaskLoop/2026-10-15/Snapshots/verification-failed-dark.png)、[未知](../Design/TaskLoop/2026-10-15/Snapshots/verification-unknown-dark.png) | 用户需要先读日志，才能推断发生了什么 |
| 当前树不一致也使用 accent | [历史通过、当前变化](../Design/TaskLoop/2026-10-15/Snapshots/verification-stale-dark.png) | 容易将“正在核对/不可覆盖当前”与成功结果混淆 |
| 缩略层只剩标题 | [thumbnail 内容](../Design/TaskLoop/2026-10-15/Snapshots/doc-thumbnail-dark.png) | 远看无法判断任务在规划、执行、等待还是停止 |
| 受控会话使用系统默认样式 | [权限确认](../Design/TaskLoop/2026-10-15/Snapshots/agent-permission-dark.png) 与 Doc 对照 | 字体、背景、标题按钮与相邻 Tile 不一致；命令说明还需要内部滚动 |

用户截图顶部出现半行，可能与滚动位置有关。本轮另记录了从顶部和滚动到底部两种情况；不能仅凭那张图就判定标题栏遮挡正文。后续原生阅读器应检查滚动边界和行截断提示。

42 张图覆盖：Doc 14 个深色场景与 3 个浅色场景；Code 3+1；Verification 6+1；Agent 7+1；Terminal 开关 4 个深色场景；画布树 2 个深色场景。宽阅读视口为 1080×820 pt，常规 Tile 为 560×460 pt；具体逻辑尺寸、像素尺寸以 [manifest](../Design/TaskLoop/2026-10-15/Snapshots/manifest.json) 为准。PNG 在本机为 2×，看图缩放不代表应用字号。

## 3. 共用骨架与阅读顺序

每张产出 Tile 分为四层：

1. **标题栏**：类型、目标简称、版本入口；沿用现有 Tile chrome。
2. **状态带**：当前主状态、原因和影响；停止、历史版本、证据过期始终能看到。
3. **滚动正文**：Markdown 解释与按角色专门渲染的内容。标题栏、状态和主操作不随正文滚走。
4. **操作区**：当前唯一主动作，以及不能执行的具体原因；较低频操作放入菜单。

路径/来源压成一行，可展开完整固定目录、会话和记录信息。长路径支持复制和完整查看，不能只截断且无法找回。没有版本切换时收起版本工具行；折叠控制命名为“收起分支 / 展开分支”，只改变画布展示，不暗示停止执行。

第一屏应回答“目标是什么、现在怎样、我能做什么”，不是要求用户先理解快照、检出和桥接。技术细节在它们确实有助于核对时再展开。

## 4. Markdown 支持范围与主题契约

首版支持 CommonMark 的标题、段落、强弱强调、行内代码、链接、引用、有序/无序嵌套列表、分隔线与 fenced code；补齐 GFM 表格、删除线和只读任务列表。代码块显示语言、复制入口，保留空格与换行；第一版可以没有彩色语法高亮，不能没有正确的块排版。

### 排版参数（待实际原生预览校准）

| 项目 | 阅读 | 紧凑 |
| --- | --- | --- |
| 正文 | 13 pt regular，目标行高 22 pt | 13 pt regular，目标行高 20 pt |
| 文档主标题 | 16 pt semibold | 16 pt semibold |
| 小节标题 | 13 pt semibold；前 24、后 8–12 pt | 13 pt semibold；前 16、后 8 pt |
| 段间距 | 12 pt | 8 pt |
| 内容边距 | 24 pt | 16 pt |
| 代码 / 原始日志 | 12 pt 真等宽，约 20 pt 行高 | 同左；以滚动与折叠控制体积 |
| 来源与时间 | 11–12 pt，仅用于次要元信息 | 同左 |
| 正文最大行宽 | 约 680 pt，窄 Tile 自适应 | 约 560 pt，窄 Tile 自适应 |

这些是主题参数，不是另建字号/颜色系统。生产实现从 `MosaicTheme` 扩展阅读 token，保留其 11/12/13/16 字号、4/6/10/14 圆角和 Slate 颜色。深浅外观共用语义；预览只使用现有 Slate 与 accent 色阶。暗色链接采用现有 accent300，浅色采用 accent500；作为可读性候选，落地时仍需确认与动态 tint 的映射。

先提供一套默认阅读主题，紧凑作为密度偏好。暂不开放任意 CSS 或大量主题选择；主题切换不能改变执行状态、折叠历史或重置滚动位置。支持用户调节文字大小，不能只靠画布 zoom 放大所有控件。

### 细节必须作为渲染行为处理

- 中文、英文标识符和 emoji 混排，不强行按英文词长计算行宽；长标识符可在必要位置换行，复制仍得到原字符串。
- 列表使用悬挂缩进；编号与多行正文对齐。嵌套列表控制缩进，不能把窄 Tile 吃成一列字。
- 表格有独立横向滚动；不能把整张 Tile 撑宽。提供线性阅读/复制途径，避免只有视觉布局。
- 代码块保留真实缩进。默认横向滚动，可显式切换软换行；自动折行不插入真实换行。
- 原始 HTML 按文本或受支持的安全子集展示；不执行脚本、不自动加载远程图片。链接由应用解析并交给既有打开动作，正文不能触发 shell/MCP。工作区相对链接以任务固定目录为基准，而非 Agent 后来的 `cd`。
- 复制正文默认得到可用文本，另提供“复制 Markdown”；代码块复制原文。查找、跨段选择、VoiceOver 的标题/列表/链接语义应纳入组件验收。
- 未闭合代码围栏、超长行、空文档、无法解析的内容有稳定退路。解析失败显示原文和可理解的提示，不丢内容。

## 5. 三种内容不能共用一份长字符串

### Doc：目标 → 验收 → 计划 → 依据

默认先呈现目标与范围、可核对的验收、步骤列表；详细调查作为可展开的“依据”。保留原始请求入口，并区分用户原话和 Agent 的理解。长解释可以折叠，但不可隐去范围限制、尚待回答的问题或与下一动作有关的条件。

计划中的每个步骤将来有稳定身份和明确状态；未执行步骤保持“未开始”。当前原型只实现首步，所以主动作应清楚写“开始第 1 步”，结束时写明其余步骤未执行。排版不能让五项计划看起来已经获得五步实施许可。

先不把复杂语义改写交给渲染器。旧字段 `goal / understanding / acceptance / steps` 可以逐字段渲染 Markdown，并由应用提供统一标题；逐步将验收和步骤升级为结构化记录。不能用标题字符串或任务列表的勾选状态解析出真正的执行状态。

### Code：行为意图 → 文件组 → diff

意图说明用 Markdown，文件路径与 hunk 独立显示。diff 使用专用渲染器，保留 `+/-`、上下文、空格与原始文本；不要将 patch 当 Markdown，也不要将模型总结冒充差异。

默认文件级分组、展开当前关注文件，提供文件计数和变更量。超长 diff 分段载入并注明未展示部分，完整原文仍可读取。历史尝试固定显示“查看尝试 1 / 当前尝试 2”，反馈绑定查看中的版本；若要修改当前代码，必须在行动前说明这一差别。

### Verification：结论与适用范围 → 检查清单 → 原始证据

顶部同时呈现历史结果和当前适用性，例如：“该版检查通过 · 当前代码已变化，尚未复验”。检查行区分通过、失败、未执行、运行中、未知；每行给出用途、代码版本、退出状态与可展开证据。

短失败摘要默认展开；长日志按需展开。验收约定与已执行检查建立可见关联，尚未覆盖的行为列为缺口。退出码 0 只证明命令正常退出，不能自动升格为“整个目标验收通过”。当前任务模型尚无完整覆盖关系时，诚实显示“尚未核对覆盖”，不要生成假的完成百分比。

## 6. 更新、关闭与历史阅读

| 事件 | 展示规则 |
| --- | --- |
| 规划进行中 | Doc 保留输入和“正在规划”；可以展示明确标注的草稿，完整发布后才成为可批准版本 |
| Markdown 流式到达 | 仅更新草稿尾部，合并频繁更新；半段代码围栏不反复闪烁。默认先采用完整发布，之后再做流式草稿 |
| 新版本到达 | 若正在看当前页且停在底部，可跟随；阅读旧版或已经向上滚动时，保留位置并提示“新版本可看” |
| Loop 关闭 | 开关表达关闭意图；状态带说明正在停止。收到可靠回执后才写已暂停，未知时给出核对入口 |
| 关闭后的结果到达 | 追加到原检查/原尝试，标明晚到与归属；不更换当前版本、不触发下一步 |
| 旧步骤发现问题 | Doc 聚合问题和影响，受影响步骤标待复核；历史通过保留。该能力需要领域模型支持，主题不能自行推断 |
| 用户查看旧计划 | 固定历史提示、当前版本入口和批准不可用的原因；不悄悄将“开始”绑定到另一版 |
| Tile 缩小 / 移出视口 | 收起昂贵渲染，保留正文和位置；不改变会话与执行许可 |

通用“有一次记入发生在循环关闭之后”应替换为可定位事件，例如“检查 A 在关闭后返回；归属尝试 1，目标仍暂停”。现在没有可靠时间或事件细节时不能捏造；先给明确已知归属，再补数据契约。

## 7. 技术实现建议

保留 AppKit Tile 外壳，增加独立、可测试的阅读层：

```text
持久化原始 Markdown / 结构化 Task Loop 记录
              ↓
按字段解析与缓存（内容版本，而非每次心跳）
              ↓
语义块 + 来源范围 → Mosaic 阅读主题
              ↓
原生正文 / 专用 diff / 专用日志
```

优先做一个受限原生 spike，验证长中文、列表/表格、跨块选择、复制和滚动稳定性，之后再确定具体渲染库：

- [Swift Markdown](https://github.com/swiftlang/swift-markdown) 提供基于 cmark-gfm 的语法树，适合需要来源范围、块级更新和 AppKit 控制的方案；它本身不是现成的 UI。代价是表格布局、附件和无障碍等渲染工作需要自己完成。
- [Textual](https://github.com/gonzalezreal/textual) 提供 SwiftUI 的块文档、主题和文本选择能力，值得作为 NSHostingView 内的候选。需要先验证与 Mosaic 的缩放、culling、跨段复制和长文性能配合；不能只看示例截图就确定采用。
- [MarkdownUI](https://github.com/gonzalezreal/swift-markdown-ui) 官方已标为维护模式并指向 Textual，不建议仅因为熟悉它就作为新的默认依赖。

不以每 Tile 一个 WebView 作为默认方案：当前画布更重视视图数量、选择、滚动和本地语义控制。也不自行写正则 Markdown 解析器。离线预览使用 Marked 仅为让排版方案可交互对比，未添加到 Mosaic 的运行时依赖。2026-10-17：focused/maximized 的 reading presentation 已使用固定 HTML 正文；preview/thumbnail 仍为 native，步骤导航和端口仍走 native spine。

当前 `LoopBlock(tone,text)` 适合过渡输出，但丢失段落语义，不适合长期承载完整 Markdown、代码与检查状态。先在表现层拆分内容类型，保持任务数据和执行控制稳定；再按完整提案演进多步状态，避免把这轮可读性工作扩大成一次全模型重写。

## 8. 落地顺序与验收

1. **原生阅读组件**：Markdown 块级渲染已接入；两档密度、可选字号、代码/表格溢出策略和快照对照仍待补齐。
2. **三种 Tile 的信息顺序**：固定状态与操作区，当前/历史提示，目录降级，明确禁用原因。先覆盖单步原型已有状态，不添加无后端支撑的进度和动作。
3. **差异与证据**：真正等宽 diff、按文件分组、检查清单与日志折叠、覆盖缺口。
4. **更新与空间阅读**：保留滚动/选择/历史位置，草稿更新、thumbnail 摘要，再衔接多步问题传播。

原生验收应包含：560 pt 与更窄边界、最大化、深浅主题、长中文混排、嵌套列表/长代码/宽表格；跨块复制与键盘/VoiceOver；查看历史时收到新结果；关闭时出现晚到结果；多张 Tile 与 100 KB 文本的重绘/内存表现。性能目标应先记录当前机器基线再定预算，不虚构已经达到的指标。

现状截图是设计证据，目前用显式环境变量导出，不把这些粗糙布局直接固化为所有 CI 必须通过的 golden。确定新阅读规则后，再挑代表性稳定场景建立像素回归；行为状态测试仍独立运行。
