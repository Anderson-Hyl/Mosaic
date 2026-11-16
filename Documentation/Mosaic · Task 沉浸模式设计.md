# Mosaic · Task 沉浸模式设计

> 2026-11-12 体验讨论的设计提案；用户于 2026-11-14 批准 Task-only 范围并开始实施。本文保留设计原貌，原型仍是离线模拟。实际落地、验证与未做细节见 [`Task Immersion handoff`](Mosaic%20·%20Handoff%20·%20Task%20Immersion.md)。
>
> 交付：[`离线交互原型`](../Design/Redesign/Mosaic%20Task%20沉浸模式（离线原型）.html)。不连接真实 Pi、Plannotator 或项目目录。本文不是产品现状说明，也不是整份功能的实施授权。

## 1. 设计结论

**进入的是持续存在的 Task，不是会被收回的计划页面。**

Task 沉浸模式是用户主动进入、可以随时退出的临时呈现。Session 是主场，Review 是短暂访问的评审面。它不创建 Hub、Room、Workspace、Task tile 或第二个 Agent；不把自然对话改成固定阶段，也不增加步骤编排。

基本体验：

```text
画布 ──主动进入──▶ Task / Session
                         │
                  新计划只提示可用
                         │ 主动打开
                         ▼
                    Task / Review
                         │ 明确提交并确认交付
                         ▼
                    Task / Session
                         │ 主动返回
                         ▼
                    原来的画布视角
```

这些是呈现之间的移动，不是任务的强制执行阶段。

### 本次原型采用的推荐答案

- 以临时放大呈现为主，不先做“隐藏无关 tile 后反复 Fit”的新画布模式。
- 进入 Task 默认显示原 Session。有待审阅内容时显示入口，由用户打开。
- Review 提交且向准确会话交付成功后，收回那次评审，回到 Session；沉浸继续。
- 退出恢复进入前的画布视角，不重排已有内容、不重启任何会话。
- 新计划、交付结果或其他任务的 waiting，都不是自动切换画面或第一响应者的许可。

## 2. 用户已确认的理解，与本提案新增部分

### 已确认的产品方向

来源：`plans/task-trial-feedback.md` 与当前体验讨论。

1. Title 和 goal 只是起点；真正讨论在 Session 启动后进行。创建 Task 不等于立即授权探索。
2. 不必特意将任务分步；Agent 可以在自然对话中判断何时写计划并停下等批注。
3. Session 承载持续协作；Plannotator 是临时评审面，不是常驻聊天主界面。
4. 提交评论／批准后的计划应当被收回，不继续在画布上累计已结束页面。
5. 引导不应每轮重新出现；显示偏好应被记住并仍可更改。原因尚未确认，不预设共享整份 Web 数据存储。
6. 用户希望可以主动进入／退出 Task 沉浸，并希望进入与退出更有趣、有空间感。

### 本提案推荐，尚待审阅

- 独立且明确的 `Enter Task` 入口；不悄悄改变普通 Tile maximize 的含义。
- Task 顶部稳定身份、`Back to Canvas`、Session／Review 内容切换。
- 新 Review 被动提示、条件性自动收回、原生交付回执。
- 本文的异常、外部导航、动态效果、返回规则与原型具体排版。

初始 goal 如何引导第一轮澄清，仍单独待讨论。本原型的示例会话展示了期望的先澄清体验，**不表示已修改真实启动 prompt**。

## 3. 已有 Mosaic 能力及真实接缝

| 能力 | 当前事实 | 在本提案中的使用／差异 |
| --- | --- | --- |
| Task／Pi | 一个稳定 Task 关联准确 Session owner；Pi 计划、Ask、修订、批准已跑通同一会话 | 继续用同一 owner。沉浸不是新会话。 |
| Review Web tile | 临时 Review，独立来源身份；到达不自动导航／抢焦点 | 保持普通画布的默认规则；沉浸内仅增加可达入口。 |
| Tile maximize | 视图层临时放大，不修改世界几何；承载 view tree 保持会话 | 复用临时呈现的原则，不直接把 Task 等同于任一子 tile 的最大化。 |
| Overview | 进入时记住 viewport／selection／focus；取消可还原 | 用同样的返回纪律记录沉浸来源。 |
| 最大化窗口 chrome | 当前最大化会隐藏 minimap、waiting pill 与部分窗口导航；快捷键仍经窗口 responder 链工作 | Task 模式拟保留一个轻量 waiting 入口与 Jump，**这是提案差异，不是直接复用就已支持**。 |
| Attention | waiting 是明确信号；全局可跨 Room 跳转；不是静默推测 | 不为 Review Web tile 伪造第二个进程状态；评审可用提示与 process waiting 分清。 |
| MRU／⌘K／导航 | 既有 preview、commit、cancel 与跨 Room 跳转 | 保留语义；外部跳转是显式离开 Task，不在隐藏层偷偷最大化别的 tile。 |
| Sidebar／Inspector | 当前组织层，Workspace membership 有唯一事实来源 | 不新增 Task 列表层级，不自动改 workspaceID。沉浸下压低无关组织 chrome；返回恢复原显隐。 |
| 生命周期 | Review 结束尚未联动原生 tile 收回；当前成功页仍可能留下 | 本设计要补明确 review-ended／owner-handoff 契约。不能用窗口倒计时代替。 |

参考实现：`CanvasFeature.swift`、`CanvasSceneSnapshot.swift`、`CanvasWorkspaceViewController.swift`、`TileOverview.swift`、`Overview.swift`、`PiTaskRuntime.swift`、`TaskReviewRouter.swift`、`Resources/PiTask/extension.mjs`。文档：UI Redesign、Attention Layer、Workspace Hub v3 设计契约。仅提取其已存在的边界，不恢复已删除 workflow recipes。

## 4. 空间与界面

### 4.1 普通画布

Task owner 继续是原来的 Session tile。

- Tile 标题栏／菜单提供明确的 `Enter Task`。原型用一个轻量文字按钮演示；图标与最终密度需原生验收。
- 普通最大化仍叫最大化，不把一个既有按钮变成“有时只放大 tile、有时进入任务”的隐式分支。
- 新计划在 Session 附近可用空位出生，不移动用户内容、不改变焦点与镜头。
- 同一 Task 下一轮评审可优先使用最近释放且仍为空的 Review 位置；若已被占用，走现有不重叠放置，不强行归位。
- 进入 Task 时不自动建立 Hub。已有 Workspace 归属完全保留。

### 4.2 沉浸头部

稳定头部只保留：

```text
[Back to Canvas]     Task name                       Same session · Jump
[Session] [Review ready · vN]                       [global waiting]
```

- `Back to Canvas` 始终是退出沉浸，不与“返回 Session”混用。
- Session 入口常在。Review 入口只在需要处理或有交付异常时出现。
- Task 名称是稳定身份；短 Session 标识只在空间允许或详情中显示，不以标题／项目路径猜绑定。
- 不显示任务步骤进度条、全套工具条、永久历史墙或自动生成的一圈连线。
- 普通产品文案保持英文，设计说明／演示说明用中文；原型不是本地化方案。

### 4.3 Session 呈现

放大承载真实的原会话／终端，不创建 Mosaic 聊天副本、不复制 vendor 转录。

原型用可读的会话示意和输入框表达交互；生产实现仍复用现有 Terminal/Agent view 与其输入、滚动、选择行为。原型文本输入只留在本地页面，不发模型请求。

没有计划时不预留一大块空白 Review 分栏。持续讨论占主要空间。

### 4.4 Review 呈现

主动打开后，当前内容区承载准确的已有 Review Web view，Task 头部不变。

- 标明当前评审版本／快照身份，不把可变文件后来内容当作已批准文本。
- 回 Session 不提交、不拒绝、不销毁 pending review，不清草稿。
- Ask this session 继续只服务当前评审；持续的需求讨论回 Session。
- Plannotator 自有的文档显示模式保持其已有语义。本原型只有 Document／Split 示意，**不重做 Plannotator 编辑器与评论 UI**。
- 不叠一个“子 tile 又最大化”的新层级。Task 沉浸就是当前呈现层，Session／Review 是其中的内容切换。

## 5. 计划的出现与收回

### 到达

- 无论 Session 正在输入还是暂时闲着，都只更新 `Review ready` 入口。
- 不移动镜头、不切主内容、不激活 HTML、不抢键盘、不改变原滚动位置和 IME 组合。
- 点 `Open review` 才进入；首次焦点不落在 Approve 上。
- 在画布外／其他 Task 中收到新计划，按已有明确注意力规则提示，不强行进入沉浸。

### 暂时返回

- `Session` 只切换当前表面。相同 Review 的批注、未提交反馈和阅读位置应保留。
- `Back to Canvas` 离开沉浸但不结束评审。回到 Task 后默认 Session，并可主动恢复原评审。
- 只要还存在未提交草稿，就不能为了释放 Web view 而悄悄销毁。若真实承载无法保留，必须先提供明确保存／丢弃策略，不能假称“已保存”。

### 提交

三个事实分开：

1. 用户按下明确的 Approve／Request changes。
2. 当前 Review 已记录这个决定。
3. 结果已向准确绑定的 Session owner 交付并被宿主接受。

本提案只有第 3 项成立，才显示 `Sent to this session` 并收回这一次 Review。不要求模型已开始回应，更不能把它标成 Task complete。

- 按钮进入 sending，防止同一次提交被重复点击。
- 仍可看 Session、返回画布；这些导航不取消已经记录的决定。
- 若用户仍在这个被提交的评审里：直接回 Session，留下可读回执；不强制等待三秒或再按 Continue。
- 若用户已主动离开：只更新结果，不把人拉回 Task／Session。
- 收回使用 Task ID + reviewID + 准确 owner，旧结果不得关掉后续新版本。
- 自行 window.close、服务退出、网络失败都不是交付成功证据。

### 结果留下什么

Session 中保留紧凑回执：决定、版本、交付结果与可展开的反馈／hash 身份。

这不是新增一套完整历史系统。生产回执要复用现有可验证的会话消息或原生关联记录；如果当前 API 不能确认持久写入，应诚实显示未确认。只读回看、跨重启保留和旧 HTML 再打开不在首版中假装存在。

批准后看回执仍不能打开旧决定表单重新批准。待评审面与已提交结果分开。

## 6. 少量关键异常

| 情况 | 呈现与操作 | 不允许 |
| --- | --- | --- |
| 明确未交付 | 保留文档／反馈，显示 `not delivered`；只有同一决定的明确 Retry | 假装成功后关页；新建 review 替代重试 |
| 交付结果不明 | 显示 `delivery unconfirmed`；先查询已有尝试结果，不能盲目重发批准 | 把 timeout 当拒绝或批准；重连自动重发 |
| Session 不可用 | 保留绑定；内容可读，禁用无法验证／交付的操作；显式恢复同一身份 | 新 Session fallback；离线吞普通终端按键 |
| 编辑中的 Review 被明确作废 | 保持旧内容与草稿可见，禁用决定，说明原因并提供返回／复制 | 在光标下换文档、删除批注或自动宣布成功 |
| 新版本明确替代旧版本 | 提示 `newer version ready`，用户主动打开；旧草稿不自动迁移；Session 留一个轻量 `Open old draft` 恢复／复制入口 | 按 URL／到达顺序猜同一版本；把旧批准套到新文本 |
| 手动收起评审 | 只是回 Session，待评审入口仍在 | 推断拒绝、取消 Task 或停止 Agent |

本原型用演示控件模拟这些情况。真实的决定记录、可查询交付、版本作废与草稿保留能力仍需独立核实，不因原型按钮存在而算实现。

## 7. 与现有导航配合

### 主动进入／退出

- 只由用户入口、菜单等明确动作进入；不由 `mosaic_submit_plan` 自动进入。
- 进入时记下**当前可见**的 viewport、selection、focused tile、原窗口/chrome 以及返回目标。
- 退出恢复视图，不恢复一份旧世界数据：关闭的 Review 不复活，用户真实编辑不撤销，被删除对象不能成为焦点。
- 不写世界几何、不改 membership，不为沉浸建立 undo 项；会话的输入和真实内容编辑照常保留。

### Tile maximize

Task immersion 与单 Tile maximize 是替换关系，不建立任意深度的全屏栈。

推荐从已最大化 owner 进入时就地换成 Task 呈现，但 `Back to Canvas` 仍一步回到底层画布；避免一个按钮退出一次回到另一个隐藏最大化层。最终规则须原生验证，不把现有 focusTile 最大化任意目标的逻辑直接照搬。

### Attention、Jump、MRU、Overview

- 保留轻量全局 waiting 入口。其他任务在等你时只更新提示，不自动切走。
- 明确选择同 Task owner：在沉浸内回 Session。
- 明确选择其他 tile／Room：离开沉浸并执行既有跳转；不先恢复旧镜头再跳造成两次移动。
- ⌘K 搜索与 MRU 预览取消：留在原 Task 表面，草稿不动；提交外部目标才离开。
- Overview 的 peek／取消回原 Task；明确挑选外部目标才导航。展示层不能把 Review orphan 在旧最大化状态里。
- 不为 Task 新造一组快捷键。首版通过已知菜单／明确按钮可达，具体 chord 另行审计；不能拦截终端的 Escape 来退出整个模式。
- Escape 优先由当前 Web／terminal editor 处理，其次关闭临时菜单／导航预览。可见 `Back to Canvas` 永远可用，避免为了便捷破坏 TTY 的 Escape。
- 外部任务继续运行。沉浸不是系统免打扰，也不隐瞒全局 waiting。

离线原型只模拟 Jump 的取消／提交语义，不重建真正的 Overview／MRU 相机系统。

## 8. 让进入／退出有趣，但工作时安静

### 方向选择

| 候选 | 优点 | 取舍 |
| --- | --- | --- |
| 隐藏无关 tile + Fit | 空间连续，适合多种长期产物 | 当前只有 Session 与临时 Review，容易放大空白；成员变化会诱发相机跳动。先不选。 |
| 淡入一个普通全屏面板 | 最直接、实现风险小 | 连续感偏弱，像换页面。作为减弱动态版本。 |
| **从当前会话进入一处空间** | 起点清楚、有返程感，复用 Mosaic 的“视图不是搬家” | 只做一次短过渡；不能把输入与存储绑到动画完成。推荐。 |

### 推荐动效

- **进入**：以 owner 的实际可见位置为起点。周围画布轻退、对比降低；一个沿 Mosaic 边框语法的短暂边界展开，Task 内容稳定接手。
- **停留**：背景仍是 slate950，内容用 tile900、panel800。边界安静，没有星空、烟雾、持续旋转、随机粒子、呼吸灯或默认音效。
- **退出**：反向交还空间。背景回到原位，来源会话的位置再次明确；不飞到另一个布局。
- **新计划**：只出现静态 `Review ready`；不再“过门”一次。
- **评审收回**：一次短而克制的内容交接，Task 头部保持不动；不炸彩带、不宣称整个任务完成。

原型试验参数：进入总长 **560 ms**；退出 **420 ms**；背景轻退到 **0.95**；慢放为 **2.5×** 便于检查。它们仅为本原型参数，不是生产常量，未更改 MosaicTheme 或 app 行为。

### 不得牺牲

- Reduce Motion：不做缩放／纵深／边界运动，直接切换或短淡入；原型遵守系统值并可手动开关。
- 转场不播放声音，不修改现有应用配乐。
- 不覆盖还在输入的字段、不把提交键透传给回到前景的 terminal。
- 不使用真正的黑屏等待；没有人为的“载入神秘空间”倒计时。
- 操作与焦点应可靠。动画可取消／立即完成，模型或页面生命周期不依赖动画计时。
- VoiceOver 说明是 `Enter Task`／`Back to Canvas`，不用隐喻当唯一操作名。return 与 review 导航不混用。

## 9. 视觉语言

沿现有 `MosaicTheme`：

- 画布 slate950 `#15191F`；tile slate900 `#1E242B`；panel slate800 `#29303A`。
- Accent 使用既有蓝；waiting 用 attention amber，成功／错误用既有语义色，不另造第二 palette。
- 字号只用 11／12／13／16／22，最小 11。正文与 terminal 的真实字体由原承载保持。
- 圆角 4／6／10／14；控件 28。内层选择与外层 Tile chrome 语义分清。
- Light／Dark、键盘 focus ring 与 Reduce Motion 都可从原型检查。
- 原型入口符号只是提案，生产可选可访问的现有 SF Symbol；不引入一套专属品牌图标。

## 10. 原型范围与验收

原型内实现的是本地交互，不是应用能力：

1. 从普通画布主动进入／退出 Task。
2. 在 Session 留下输入草稿，生成计划不抢焦点或内容。
3. 打开 Review，写批注、切回 Session，再打开保留同一草稿。
4. 模拟 Request changes／Approve → sending → confirmed → 回原 Session，沉浸不结束。
5. 模拟未交付与结果不明，不伪装成功。
6. 交付期间先退出，再确认结果，不自动拉回 Task。
7. 明确失效旧版本时保留旧草稿，主动打开最新。
8. 断开绑定、显式恢复；其他任务 waiting、主动外跳。
9. Light／Dark、Reduce Motion、慢放进入／退出。

显示模式／主题／减弱动态在这个离线原型用本地用户偏好记忆；草稿只在当前页面内存中保留。页面刷新或关闭并没有跨重启保存草稿的承诺。所有演示控制集中在 app mock 上方，明确不属于正式界面。

### 待审阅的五个决策

1. 是否接受以 Session 为主的临时呈现，而非首版 task-filtered canvas？
2. 是否接受“新 Review 只提示，始终主动打开”？
3. 是否接受已确认交付后的条件自动回 Session，无倒计时？
4. 是否接受平层 maximize／Task 呈现和明确外跳退出规则？
5. 是否采用一次短暂的空间边界过渡，工作状态保持安静？

### 实施前必须确认的能力边界

- 什么官方／宿主 ACK 足以证明“交给准确会话”，如何查询结果不明的尝试。
- Web 承载切换时草稿与 scroll／selection 可保留到哪里；过期或重启如何诚实处理。
- 暂时结果回看复用哪一份事实来源，不复制两套会话／审批历史。
- 多个独立评审与同一评审的新版本如何明确区分；首版不凭到达顺序发明调度器。
- 来源 Session 丢失后的原生恢复入口，不能隐藏 fallback。

## 11. 暂不做

自动 Task hub／Room、重写 Workspace 归属、自动整理原布局、多 Agent 指挥台、固定任务阶段、流程编排、通用 artifact 框架、完整审批历史中心、新聊天客户端、后台消息转录、远程服务、额外模型接入。

## 12. 变更与验证记录

- 只新增本说明与离线 HTML，不改产品源码、配置、依赖、数据库或运行中的会话。
- 无新安装、无模型调用。浏览器验证使用本机已有 Playwright 与已有 Chromium，只加载本地 HTML。
- 已通过本地 Chromium 交互检查：原型输入／焦点不被新计划抢走、批注保留、同一 DOM 表面切换、成功／失败／未确认交付、旧版草稿恢复、退出后的原 tile 几何与阅读位置、后台交付不重新进入、连接／waiting 导航、明暗／窄窗口。
- 已通过普通／慢放过渡和系统 Reduce Motion 检查；额外覆盖 ACK 在退出动画中到达，不能重新聚焦 Session。
- 验证脚本及截图：`/tmp/mosaic-task-immersion-prototype-check.mjs`、`/tmp/mosaic-task-immersion-motion-check.mjs`、`/tmp/mosaic-task-immersion-proof/`。0 个浏览器 JS 错误。仅验证离线模拟，**不等同于原生实现或真实交付 ACK 已支持**。
