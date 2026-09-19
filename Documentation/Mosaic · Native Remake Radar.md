# Mosaic · Native Remake Radar

> 承接 agy 会话 `ac8a4340-6de3-47e8-b73b-7a4a9c721593` 的最后一次请求：
> 「帮我看看 GitHub 上的情况，flutter desktop / electron / tauri 或者手机上的应用都没关系」，
> 并追加两条新方向：「研究设计师和产品经理的工作流」、以及「面向高中生的学习帮助，平台瞄准 iPadOS」。
>
> 扫描时间 **2026-09-16**。本文是**选题雷达**，不是 Mosaic 的路线图（见 §9 边界）。

---

## 0. 数据与可信度

| 项 | 来源 |
| --- | --- |
| star / 语言 / 最近推送 / open issues / 许可证 / 是否归档 | GitHub REST API 实测，2026-09-16 |
| 项目定位与能力 | 仓库 README（原始文件）|
| 技术栈 | 仓库主语言 + README；标 **†** 者为公开资料推断，未逐个核对构建文件 |
| App 规模与定价（教育线）| iTunes Search API + Apple RSS 榜单实测，2026-09-16（评分数是装机量的代理指标，不是下载量）|
| 政策与合规 | 官方文件与官方媒体报道，链接见 §10 |
| 市场信号（闭源竞品、停运公告）| 项目官网/公告页，链接见 §10 |

数字是快照，会动；结论（停更、归档、停运、许可证）比数字更重要。

---

## 1. 五道闸门：什么样的项目值得原生重做

一个「好概念 + 差实现」的项目要同时过五关，才值得一个人投入 3–6 个月：

1. **概念已被验证** —— star / 真实日活证明需求存在，不需要你教育市场。
2. **现有实现被跨平台框架拖累** —— 启动慢、内存高、包体大、手感不对、系统集成做不进去。
3. **macOS 上没有够好的原生替代** —— 或者已有的替代**停更 / 归档 / 太贵 / 太窄**。
4. **你能做出「自己每天用」的 v1** —— dogfood 是唯一的护城河；做不出日常自用就别做。
5. **能复用你已有的资产** —— AppKit 手感、SQLite/SQLiteData 数据层、MCP/agent 语义面、画布与注意力层、ScreenCaptureKit 窗口捕获。

**一票否决（任一命中就放弃）：**

- **许可证红线**：AGPL-3.0 / NOASSERTION / 无许可证的项目，**只读概念，不读代码**。概念不受版权保护，代码和实现受。
- **平台方即将内建**：Spotlight、AirDrop、Apple Books、系统剪贴板历史……凡 Apple 一年内会送的，不做。
- **付费人群不明确**：见 §2 的 vibe-kanban 教训。

---

## 2. 2026 年的三条结构性判断

**① 跨平台框架把「中间地带」做够了，但「最后一公里」普遍欠费。**
Tauri v2 / Flutter / Electron 让概念型应用大量涌现（下表里 40+ 个项目就是证据），但启动速度、内存、菜单栏/停靠栏行为、拖动与焦点、字体渲染这些手感，几乎全在欠费。**你的机会是手感，不是概念。**

**② 原生与 Web 各有必胜战场，选错战场必输。**

| 原生赢在 | Web 赢在 |
| --- | --- |
| local-first 数据主权、隐私 | 多人实时协作 |
| 系统集成（窗口、AX、快捷键、菜单栏、文件系统）| 跨组织分享、零安装 |
| 高频单机操作、毫秒级响应 | 插件生态与网络效应 |
| 性能敏感画布（大量节点/像素）| 设计交付与评论 |

Sketch（原生 Mac）输给 Figma（Web）不是因为手感，而是因为多人协作。**所以别去做协作型设计工具，去做单机、本地、系统级的那一半。**

**③ 商业模式比技术更决定生死 —— 这是本次扫描最重要的读数。**

- `BloopAI/vibe-kanban`，28,090 star、几千人每天使用，2026-04-10 公司关闭。创始人原话：*"the vast majority are free users and we couldn't find a business model that we could get excited about"*（[公告](https://www.vibekanban.com/blog/shutdown)）。
- 反面：Mac 上真正收到钱的 AI 工具几乎全是**原生 + 买断/订阅**——Granola、MacWhisper、superwhisper、Screen Studio、Vibe Island（官网写明 one-time purchase）、Craft。
- 推论：**不要做「开发者基础设施的免费上层」**（用户多、不付钱）；要做**身份明确的个人/小团队的第二大脑或走查工具**（付费意愿由同类原生工具验证过）。

---

## 3. 扫描结果 A：Agent 时代的开发工具（离 Mosaic 最近）

| 仓库 / 产品 | star | 栈 | 最近推送 | open issues | 许可 | 读数 |
| --- | ---: | --- | --- | ---: | --- | --- |
| [BloopAI/vibe-kanban](https://github.com/BloopAI/vibe-kanban) | 28,090 | Rust + React (Tauri) | 2026-09-15 | 540 | Apache-2.0 | **已停运**，转社区维护 |
| [superset-sh/superset](https://github.com/superset-sh/superset) | 14,269 | 闭源 Mac 客户端为主 | — | — | — | 「并行 100+ agent 的 IDE」，商业产品 |
| [winfunc/opcode](https://github.com/winfunc/opcode) | 22,400 | TS (Tauri 2) | **2025-10-16** | 332 | AGPL-3.0 | 停更 11 个月，用户被留在原地 |
| [siteboon/claudecodeui](https://github.com/siteboon/claudecodeui) | 13,703 | TS (Web/Node) | 2026-09-15 | 224 | AGPL-3.0 | 「手机上看 agent」需求真实存在 |
| [Dimillian/CodexMonitor](https://github.com/Dimillian/CodexMonitor) | 4,304 | TS (Tauri) | **2026-03-26** | 93 | MIT | 停更半年，Codex 单栈 |
| [graykode/abtop](https://github.com/graykode/abtop) | 3,557 | Rust (TUI) | 2026-09-14 | 26 | MIT | 终端里的 agent htop |
| [Javis603/token-monitor](https://github.com/Javis603/token-monitor) | 2,160 | JS | 2026-09-16 | 92 | MIT | 本地 token/成本统计 |
| [Octane0411/open-vibe-island](https://github.com/Octane0411/open-vibe-island) | 2,015 | **Swift（原生）** | 2026-09-15 | 201 | GPL-3.0 | 菜单栏/刘海 agent 控制面，**已有人占位** |
| [tddworks/ClaudeBar](https://github.com/tddworks/ClaudeBar) | 1,491 | **Swift（原生）** | 2026-09-14 | 53 | 无 | 菜单栏额度监控 |
| Conductor（conductor.build） | 闭源 | Mac 原生 | — | — | — | 并行 agent + git worktree，**有人在做且收费** |
| Vibe Island（vibeisland.app） | 闭源 | Mac 原生 | — | — | — | 刘海常驻监控/审批，**买断制** |

**读数：**

1. **「谁需要我审批 / 跳回哪个终端」这个需求已经被验证到能收钱**（Vibe Island 买断、Conductor 商业版），开源侧 Open Island / ClaudeBar 正在追赶，且都是 Swift。
2. **平台型 kanban 是陷阱**：vibe-kanban 用 28k star 换来了停运，因为它服务的是「免费开发者团队」。
3. **头部开源项目正在烂尾**：opcode（22k）与 CodexMonitor（4.3k）都已半年以上未推送，MIT 许可的 CodexMonitor 尤其适合接手其用户。

---

## 4. 扫描结果 B：设计师 / 产品经理的工作流

### 4.1 设计师工作流（7 段）与原生机会

| 阶段 | 现在用什么 | 真实痛点 | 原生机会 |
| --- | --- | --- | --- |
| ① 需求/简报 | Notion、飞书、Slack | 简报与设计稿、决策记录分离 | 决策上下文聚合（与 PM 段共用）|
| ② 探索/素材收集 | **Eagle**（闭源 Electron）、Pinterest、Billfish | 素材库巨大但检索靠手动标签；跨设备同步弱 | ⭐ **原生素材库**：本地 SQLite + AI 自动打标（Eagle 的付费市场已验证十年）|
| ③ 设计 | **Figma**（Web，事实上垄断；Sketch 原生已退守）| 大型文件卡顿、版本/分支弱、离线差 | ❌ 不要碰协作设计器 |
| ④ 设计走查/QA | 截图 + 手动比对、Chrome 插件 [OverlayQA](https://chromewebstore.google.com/detail/overlayqa-%E2%80%93-design-qa-web/pbnjikbncbjaaimelhlkfihgdkocmmei)、肉眼 | **实现与设计稿的漂移无人系统化检测**；浏览器插件看不到原生 App | ⭐⭐ **原生走查器**：ScreenCaptureKit 抓运行中的窗口 → 对齐 Figma 帧 → 几何/像素 diff（你的 SCK + 画布 + diff 资产直接复用）|
| ⑤ 交付/Handoff | Zeplin（萎缩）、Figma Dev Mode | 这是一个**坟场**：InVision、Avocode、Abstract、Marvel、Sympli 全死；Figma 把 handoff 吸收进 Dev Mode | ❌ 不要做 handoff，做 **QA/漂移**（Figma 吸收不了运行中的 App）|
| ⑥ 迭代/回归 | 手动、局部截图 | 无版本化对照 | 与 ④ 同一产品 |
| ⑦ 资产沉淀（组件/字体/图标/tokens） | IconJar（原生，老）、**Eagle**、FontBase（Electron）、style-dictionary（4,807★）| 组件库与代码 token 双向漂移 | 中等机会，依附于 ④ |

**关键判断：整个设计师链路里，唯一「Web 做不了、Figma 吸收不了、且付费人群身份明确」的位置是 ④ 走查（QA）。** 它需要操作系统级能力：抓任意 App 的窗口、读 AX 树、做像素/几何 diff——正好是你在 Mosaic 里已经做过一遍的事（`Documentation/Mosaic · Window Stream Investigation.md`）。

### 4.2 产品经理工作流（6 段）与原生机会

| 阶段 | 现在用什么 | 真实痛点 | 原生机会 |
| --- | --- | --- | --- |
| ① 输入（反馈/数据/访谈/会议） | Canny（闭源）、Granola（原生闭源）、[meetily](https://github.com/Zackriya-Solutions/meetily) 30,827★、[anarlog / 原 hyprnote](https://github.com/fastrepl/anarlog) 9,317★ | 输入散落在 5 个工具，会议记录→决策断链 | 本地 ASR + 决策提取（meetily/anarlog 都是 Tauri/Rust，原生可打）|
| ② 综合（洞察/机会点） | Dovetail（闭源）、Looppanel、手工 Notion | 定性研究的编码与合成全靠人肉 | ⭐ 本地「研究库 + 语义检索」，与开发者侧的 context index 是同一套引擎 |
| ③ 决策（优先级/roadmap） | Linear、Jira、Productboard、Notion | 决策依据不可追溯；「为什么砍了这个需求」半年后无人记得 | ⭐⭐ **Decision log（决策账本）**：把会议、反馈、指标、设计稿绑到一个决策上——**这正是 Mosaic「空间化上下文容器」的原语** |
| ④ 表达（PRD/spec/原型） | Notion、Linear docs、Figma | 写 spec 仍是纯手写；AI 生成后无人校对 | 与 ③ 合并，不要单独做文档工具（红海）|
| ⑤ 协同/分发 | Linear/Jira + Slack | 任务与上下文分离 | ❌ 别做 PM 平台（见 §2 ③ 与 vibe-kanban 教训）|
| ⑥ 验证/复盘 | Amplitude、Mixpanel | 上线后无人回看当初的假设 | 依附于 ③ |

**关键判断：PM 侧没有「单人能赢的平台位」，但有「决策上下文」这个空位 —— 而它恰好是 Mosaic 已经建成的东西（画布 + 房间 + 注意力层 + 本地 SQLite + agent 语义面）。PM 方向应该作为 Mosaic 的一种用法/一种视图，而不是第 7 个独立产品。**

### 4.3 设计 / PM 方向的候选项目（含横向对照）

| 仓库 | star | 栈 | 最近推送 | open issues | 许可 | 备注 |
| --- | ---: | --- | --- | ---: | --- | --- |
| [excalidraw/excalidraw](https://github.com/excalidraw/excalidraw) | 132,064 | TS (Web) | 2026-09-15 | 3,475 | MIT | 白板，无官方桌面原生版；issue 债极高 |
| [toeverything/AFFiNE](https://github.com/toeverything/AFFiNE) | 72,646 | TS (Electron†) | 2026-09-15 | 743 | NOASSERTION | 文档+画布+本地优先，体量重 |
| [usememos/memos](https://github.com/usememos/memos) | 63,088 | Go | 2026-09-16 | 69 | **MIT** | 轻笔记，自托管，可参考数据层 |
| [penpot/penpot](https://github.com/penpot/penpot) | 60,029 | Clojure (Web) | 2026-09-15 | 811 | MPL-2.0 | 开源 Figma 替代，**无桌面端** |
| [makeplane/plane](https://github.com/makeplane/plane) | 59,452 | TS (Django+React，Tauri 桌面†) | 2026-09-15 | 1,116 | AGPL-3.0 | 开源 Jira 替代 |
| [laurent22/joplin](https://github.com/laurent22/joplin) | 56,389 | TS (Electron) | 2026-09-15 | 639 | NOASSERTION | 笔记，重 |
| [tldraw/tldraw](https://github.com/tldraw/tldraw) | 50,379 | TS (Web) | 2026-09-15 | 658 | NOASSERTION | 画布 SDK，无桌面产品 |
| [khoj-ai/khoj](https://github.com/khoj-ai/khoj) | 37,350 | Python | 2026-08-02 | 150 | AGPL-3.0 | AI 第二大脑（服务端形态）|
| [Zackriya-Solutions/meetily](https://github.com/Zackriya-Solutions/meetily) | 30,827 | Rust (Tauri†) | 2026-09-15 | 374 | **MIT** | 本地会议转录，隐私优先 |
| [hcengineering/platform](https://github.com/hcengineering/platform) | 27,691 | TS (Electron†) | 2026-08-27 | 850 | EPL-2.0 | Huly 全家桶 |
| [onlook-dev/onlook](https://github.com/onlook-dev/onlook) | 26,742 | TS (Next/Electron†) | 2026-08-25 | 380 | **Apache-2.0** | 「给设计师的 Cursor」，设计→代码 |
| [mattermost-community/focalboard](https://github.com/mattermost-community/focalboard) | 26,464 | TS | 2026-05-18 | 784 | NOASSERTION | 半停更的看板 |
| [super-productivity](https://github.com/super-productivity/super-productivity) | 22,058 | TS (Electron†) | 2026-09-14 | 1,450 | **MIT** | 任务+计时，1,450 open issues |
| [wekan/wekan](https://github.com/wekan/wekan) | 21,084 | JS | 2026-09-15 | 165 | MIT | 看板 |
| [motion-canvas](https://github.com/motion-canvas/motion-canvas) | 19,109 | TS (Web) | 2026-07-02 | 173 | MIT | 代码驱动动效 |
| [opf/openproject](https://github.com/opf/openproject) | 16,110 | Ruby | 2026-09-15 | 239 | GPL-3.0 | 重型 PM |
| [Leantime](https://github.com/Leantime/leantime) | 11,588 | PHP | 2026-09-07 | 333 | AGPL-3.0 | PM |
| [kanboard/kanboard](https://github.com/kanboard/kanboard) | 9,868 | PHP | 2026-09-11 | 160 | MIT | 极简看板 |
| [fastrepl/anarlog](https://github.com/fastrepl/anarlog)（原 hyprnote）| 9,317 | TS (Tauri†) | 2026-09-16 | 30 | **MIT** | 本地会议笔记，增长中 |
| [reorproject/reor](https://github.com/reorproject/reor) | 8,557 | JS (Electron) | **2025-05-13** | 127 | AGPL-3.0 | **已归档**，本地 AI 笔记孤儿 |
| [go-vikunja/vikunja](https://github.com/go-vikunja/vikunja) | 5,411 | Go | 2026-09-16 | 229 | AGPL-3.0 | 待办 |
| [tagspaces/tagspaces](https://github.com/tagspaces/tagspaces) | 5,283 | TS (Electron†) | 2026-07-24 | 79 | AGPL-3.0 | 本地文件标签管理（素材库近亲）|
| [style-dictionary](https://github.com/style-dictionary/style-dictionary) | 4,807 | JS | 2026-09-10 | 242 | Apache-2.0 | design token 编译 |
| [astuto/astuto](https://github.com/astuto/astuto) | 2,344 | TS | **2026-01-09** | 80 | AGPL-3.0 | **已归档**，反馈收集孤儿 |

### 4.4 手机 App 这一支的结论

手机优先的概念（Immich 114,351★、LocalSend 91,712★、Ente 28,912★）**在 Mac 上的 dogfood 价值低**：它们的数据源和使用场景在手机上，Mac 版只能当附属客户端；而 AirDrop / Photos 已经覆盖了其中最日常的部分。
真正可迁移的是**「手机当遥控器」**那一类——`claudecodeui`（13,703★，用手机看 agent）证明了这个需求。也就是：**手机端不是产品主场，而是你原生 Mac 产品的远程视图。**

---

## 5. 场景线 C：高中生学习 · iPadOS 原生

> 这是第三条线，与 A（agent 开发工具）、B（设计师/PM）在**平台能力、合规、付费人**三方面完全不同，必须当成独立产品线评估。
> **它不能是 Mosaic 的 iOS target**（AGENTS.md 明确「Companion is parked. Do not add an iOS target」）——见 §9 边界。

### 5.1 为什么这个场景在结构上成立

| 维度 | 事实（2026-09 实测） |
| --- | --- |
| 设备 | 高中生手里真正有低延迟手写的设备是 iPad；中国学习平板 2026 年 618 线上全渠道销量 36 万台、科大讯飞领跑线下（7 月线下渠道同比 +13.9%）——「学习用平板」已是家长接受的品类 |
| 行为 | 错题本 / 刷题 / 复习是每天发生的事，且已被大规模数字化：App Store 中国区 小猿AI 3,219,277 评分、作业帮 2,865,293、试卷宝 158,394、橙果错题本 12,061 |
| 付费 | 家长付费且接受买断：AnkiMobile **¥168 买断**（中国区 1,245 评分）；Goodnotes 689,819 / Notability 624,302 评分说明原生手写笔记是 iPad 主战场，不是边缘场景 |
| 平台 | iOS 26 已给第三方端侧模型（Foundation Models）、PencilKit/Scribble、Vision 文档扫描、Widget/App Intents、Stage Manager——**能力齐了** |

### 5.2 但 2026 年有三条红线（直接决定产品形态）

1. **「拍照搜题」在中国是禁区。** 教育部等五部门 2026-04《「人工智能+教育」行动计划》要求 AI 进校园管理、评估备案，防「学术造假 / 应试内卷 / 隐私泄露」；2026 年高考期间豆包、千问、元宝、Kimi、DeepSeek、文心一言统一限制了拍题识图、试题解答、试卷解析。
   → **产品不能以「给答案」为核心**；安全区是「整理我自己的错题 + 归因 + 复习调度 + 变式训练」。
2. **未成年人合规是硬成本。** 国家标准《网络安全技术 移动互联网未成年人模式技术要求》（2026）叠加 App Store Kids 分类要求（隐私清单、无第三方广告/分析、家长门）。
3. **Apple 会持续吞掉底层能力。** iPadOS 的 Math Notes 已经能解手写方程（PCMag：「genius on iPad」，但 iPhone 版很糟）；Foundation Models 是端侧模型，官方文档明确写它 **"Not suited for complex math"**。
   → **手写识别与解题本身不要当卖点**，要做「解题之后的事」；复杂数学交给符号引擎/云端模型，端侧模型只做分类、归因、摘要、出题文案。

### 5.3 竞争地形（App Store 实测 + GitHub 实测）

| 产品 | 规模（评分数） | 定位 | 弱点 = 你的入口 |
| --- | ---: | --- | --- |
| 小猿AI（CN） | 3,219,277 | 题目+答案+题库平台 | 广告与推送重；答案中心；考试期受限；无端侧隐私承诺 |
| 作业帮（CN） | 2,865,293 | 家长检查作业 | 同上；服务家长而非学生自用 |
| 试卷宝（CN） | 158,394 | 拍卷还原空白 + 错题整理 | 工具向、非手写原生、无复习算法 |
| 橙果错题本（CN） | 12,061 | 老牌错题本 | 交互与设计陈旧 |
| Gauth（US，字节） | 1,487,714 | AI 拍照解题 | 纯答案导向，学校普遍禁用 |
| Quizlet（US） | 1,115,404 | 卡片记忆 | 无手写、无错题本、无题目结构 |
| Photomath（US，Google） | 733,074 | 解题 | Google 自家；被 Apple Math Notes 挤压 |
| Mathway / Chegg Study（US） | 424,605 / 204,671 | 解题+人工答疑 | **Chegg 被 LLM 重创**——答案型生意的现成教训 |
| Khan Academy（US） | 111,340 | 内容 | 内容强、工具弱（无手写闭环） |
| AnkiMobile（CN ¥168） | 1,245 | 间隔重复 | SRS 强、无手写、无题目识别、UI 老 |
| Goodnotes / Notability | 689,819 / 624,302 | 手写笔记 | **笔记做了不会复习，没有学习闭环** |
| MarginNote 3 / CollaNote / Flexcil | 172,934 / 16,721 / 1,197 | 阅读 + 手写 | 面向阅读标注，不是错题-复习闭环 |
| [Saber](https://github.com/saber-notes/saber) | 4,806★ | 开源跨平台手写笔记（Flutter，GPL-3.0）| 跨平台 = Pencil 延迟与系统集成劣势 → 典型「概念好、手感欠费」|
| [Anki](https://github.com/ankitects/anki) | 30,604★ | SRS（Rust，NOASSERTION）| 桌面强，iPad 端要靠付费第三方 |
| [FSRS 算法](https://github.com/open-spaced-repetition/free-spaced-repetition-scheduler) | 717★ | 调度算法（MIT）| **算法可直接用，别抄 App** |
| [LaTeX-OCR / pix2tex](https://github.com/lukas-blecher/LaTeX-OCR) | 16,568★ | 公式图 → LaTeX（MIT，2025-01 后停更）| 数学题结构化的现成积木 |

**一句话结论：这个市场里「答案」已经饱和（正被政策与免费模型双向挤压），但「我的错题 + 我的手写 + 我的复习计划」这一格，被一个跨平台开源项目（Saber）和一屋子老 UI 占着，没有原生强手。**

### 5.4 机会假设与评分

| 假设 | 概念已验证 | 原生优势 | 单人可交付 | 付费意愿 | 复用资产 | 竞争压力 | 获客难度（低=好） | 加权 |
| --- | :--: | :--: | :--: | :--: | :--: | :--: | :--: | ---: |
| **H1 手写错题本 + FSRS 复习闭环** | 5 | 5 | 5 | 5 | 2 | 4 | 2 | **28** |
| H2 端侧苏格拉底式辅导（不直接给答案）| 4 | 4 | 4 | 3 | 3 | 3 | 2 | 23 |
| H3 家长周报 / 学习可见性 | 3 | 3 | 4 | 5 | 1 | 4 | 2 | 22 |
| H4 自习室 / 专注（Focus + SharePlay）| 3 | 4 | 4 | 2 | 3 | 2 | 2 | 20 |
| H5 变式题生成（AI 出题）| 3 | 3 | 3 | 4 | 2 | 3 | 2 | 20 |

**H1 是这条线唯一值得做的核心**：H3/H5 是它的增值层，H2 是它的对话层，H4 是留存玩具。
H1 的产品力其实接近全表第一，把它压到第 ④ 位（见 §6）的唯一原因是**获客**：K-12 流量被题库平台与学习机硬件垄断，独立开发者冷启动难。

### 5.5 H1 的 MVP（一个学期内可交付）

1. **录入**：Pencil 直接书写 / 拍照（VisionKit 文档扫描）→ 裁切题目区域
2. **结构化**：Vision 文本识别 + 公式识别（可参考 MIT 的 pix2tex 思路，不要抄其代码）→ 题干 / 我的错误答案 / 正确解法 三段
3. **归档**：按学科 / 知识点 / 错误类型自动打标（端侧模型做标签与归因摘要，复杂数学交给符号引擎或云端）
4. **复习**：FSRS 调度（MIT 算法直接用），每天 10 分钟「今日错题」
5. **变式**：同知识点变式生成（必须可审核，避免退化成「搜题」）
6. **导出**：A4 PDF 错题本 —— 中国高中仍然要交纸质错题本，这是被所有 App 忽略的真需求
7. **合规**：默认本地、识题能力可一键关停（考试期硬开关）、未成年人模式、无第三方广告/分析

### 5.6 风险（反向论证）

- **获客 > 技术**，这是本条线最大的风险，也是最诚实的结论。两条路：走国际市场的 "study workflow" 定位（避开中国获客红海），或走小红书/抖音家长内容冷启动。
- **政策风险**：识题/解题能力必须能一键关停，且不能作为主卖点宣传。
- **平台吞并**：Math Notes 继续扩张、端侧模型继续变强，会让「识别/归因/摘要」本身贬值 —— 护城河必须落在**三年错题轨迹的数据积累 + 复习调度 + 家长可见性**上，而不是模型能力上。
- **内容成本**：不能自建题库（版权 + 成本 + 政策）→ 只服务「用户自己的题」。

### 5.7 技术可行性（已核实的关键点）

- PencilKit / Scribble 手写；Vision 文本识别；VisionKit 文档扫描
- Foundation Models（iOS 26+）：端侧、支持 `@Generable` 结构化输出与工具调用；**官方明确不适合复杂数学**
- SwiftUI + Stage Manager / Split View（错题与课本 PDF 左右对照）
- WidgetKit + App Intents（复习提醒、Siri 快速记错题）
- 数据层：SQLiteData（与 Mosaic 同栈）+ 可选 iCloud 同步 + Family Sharing / Ask to Buy

---

## 6. 机会清单（三条线合并打分）

评分 1–5。「获客难度（低=好）」是上一版缺的、也是教育线最关键的一列。

| 机会 | 概念已验证 | 原生优势 | 单人可交付 | 付费意愿 | 复用既有资产 | 竞争压力（低=好） | 获客难度（低=好） | 加权 |
| --- | :--: | :--: | :--: | :--: | :--: | :--: | :--: | ---: |
| **① 原生设计走查器 / 设计漂移检测** | 4 | **5** | 4 | 4 | **5** | **5** | 3 | **30** |
| **② 本地上下文索引（⌘K 上下文收集器）** | 4 | **5** | **5** | 3 | 4 | 4 | **4** | **29** |
| **③ Agent 注意力 HUD（菜单栏/刘海）** | **5** | **5** | **5** | 4 | 4 | 2 | **4** | **29** |
| **④ 手写错题本 + FSRS（iPadOS · H1）** | **5** | **5** | **5** | **5** | 2 | 4 | 2 | **28** |
| ⑤ 原生素材库（Eagle 替代）| **5** | 4 | 3 | **5** | 2 | 2 | 3 | 24 |
| ⑥ Figma → AppKit/SwiftUI 工作台 | 3 | **5** | 3 | 2 | 4 | 4 | 3 | 24 |
| ⑦ PM 决策账本 | 2 | 4 | 3 | 2 | **5** | 4 | 3 | 23 |
| ⑧ 端侧苏格拉底辅导（H2）| 4 | 4 | 4 | 3 | 3 | 3 | 2 | 23 |
| ⑨ 家长周报 / 学习可见性（H3）| 3 | 3 | 4 | 5 | 1 | 4 | 2 | 22 |
| ⑩ 自习室 / 专注（H4）· 变式题生成（H5）| 3–4 | 3–4 | 3–4 | 2–4 | 2–3 | 2–3 | 2 | ~20 |

### 我的排序与理由

**① 原生设计走查器（Design QA / Drift Detector）—— 唯一「Web 物理上做不到」的位置。**
- 空白证据：Chromatic / Percy / Applitools 证明了视觉回归是**能收钱**的品类；但它们只覆盖 Web/Storybook。原生 App 的走查至今靠人眼截图，浏览器插件（OverlayQA）看不到原生窗口。
- 你的独有资产：ScreenCaptureKit 单窗口捕获（已在 Mosaic 里落地）、画布叠加与对齐、diff 检阅手感、SQLite 存基线、MCP 让 agent 直接读走查结果。
- MVP：选一个 App 窗口 → 选一帧 Figma/Sketch/PNG 基线 → 叠加对齐（比例/DPI/AX 定位）→ 几何 diff + 像素 diff → 生成可分享的走查报告 → （第二版）把 diff 直接发给 coding agent 让它改。
- 风险：需要处理 DPI/滚动/动效/字体渲染差异，误报控制是产品核心；Figma 插件生态可能先做轻量版本（但做不了原生窗口）。

**② 本地上下文索引（Local Context Index / ⌘K Context Collector）—— 孤儿市场 + 你的数据层。**
- 空白证据：`spyglass-search/spyglass`（2,719★，"personal search engine"）**已归档**（2025-06-27）；`reorproject/reor` 8,557★ 也已归档。需求在，作者走了。
- 你的独有资产：SQLiteData、本地优先、MCP 语义面。索引对象不是通用文件，而是**开发/agent 产物**：仓库、`~/.claude`/`~/.codex` 会话记录、终端输出、设计稿、会议转录。
- MVP：索引 3 类源 → ⌘K 全局检索 → 「复制为上下文」一键喂给任意 agent（MCP server 形态）；对你是每天用十几次的工具。
- 风险：与 Spotlight/Raycast 相邻，必须死守「agent 上下文」这条窄缝。

**③ Agent 注意力 HUD —— 已被验证能收钱，但已有人占位。**
- 证据：Vibe Island 买断、Conductor 商业版、Open Island（Swift，2,015★）与 ClaudeBar（Swift，1,491★）正在长。
- 你比他们多什么：Mosaic 已有的**TTY 归属判定、running/waiting/BEL 语义、跨房间注意力聚合**（见 `Documentation/Mosaic · Attention Layer & Lobby.md`）—— 别人要做的是「状态图标」，你能做的是「真正的状态判定」。
- 判断：如果 Mosaic 继续存在，这更适合作为 Mosaic 的菜单栏伴侣（`MosaicCompanion`），而不是第 4 个独立 app。

**④ 手写错题本 + FSRS（iPadOS · H1）—— 产品力全表最强，风险全在获客。**
- 为什么强：错题本是高中生**已经每天在做的事**（不需要教育市场）；「答案」正被政策与免费模型双向挤压，但「我自己的错题 + 手写 + 复习计划」没人做好；AnkiMobile ¥168 证明这个人群接受买断；原生 Pencil 延迟与端侧隐私是跨平台项目（Saber 4,806★）给不了的。
- 为什么只排第四：K-12 获客被题库平台（小猿 322 万评分）和学习机硬件垄断，独立开发者没有自然流量；Math Notes 与端侧模型会持续吞掉底层能力。
- **必须独立立项**：AGENTS.md 明确「Do not add an iOS target」—— 它不能是 Mosaic 的 iPad target，必须是新仓库、新 app（最多共用 SQLiteData 的建表习惯与「复习队列 = 注意力队列」的思路）。
- **待你拍板的分叉**：① 中文错题本（付费最强、合规最重、获客最难）；② 英文 "study workflow"（避开中国获客红海，但要正面面对 Gauth 1,487,714 评分与 Quizlet 1,115,404 评分）。两条路的 MVP 前 5 项完全一样，只有合规/导出与渠道不同。

**⑤ 原生素材库**：付费意愿最强（Eagle 十年买断验证），但要赢需要同步+团队，单人只能吃「个人版」，且要跟闭源的 Eagle/Billfish 拼导入兼容。

**⑥ Figma → AppKit/SwiftUI 工作台**：对你个人最爽（你正天天手搓 AppKit），但市场窄——同时用 Figma 又写 AppKit 的人很少。建议做成开源工具/内部工具，换声誉而不是换收入。

**⑦ PM 决策账本**：概念对、付费弱、频次低。**建议内嵌为 Mosaic 的一种房间模板，不做独立产品。**

---

## 7. 陷阱清单（看起来性感，实际上别碰）

| 陷阱 | 为什么 |
| --- | --- |
| Obsidian / Notion / AppFlowy 级知识库 | AppFlowy 76,745★ 配 1,030 open issues，是组织级工程；单人无法在体验上形成代差 |
| Design handoff（Zeplin 一类）| 坟场：InVision / Avocode / Abstract / Marvel / Sympli 全死，被 Figma Dev Mode 吸收 |
| 通用剪贴板管理器 | macOS 已有 Maccy/Paste + Apple 自家；`EcoPaste` 7,414★ 也在 |
| 代理 / 网络客户端 | `clash-verge-rev` 144,729★，且买家被平台生态绑死，不是产品力竞争 |
| PM 看板平台 | vibe-kanban 的 28k star → 停运；`plane` 59k★ 已是 AGPL 巨物 |
| 聊天壳（Cherry Studio 51,841★ / Jan 44,488★）| 用户多但会被下一次模型更新抹平；agy 原话：「套壳生成器死得最快」 |
| 电子书阅读器 / 音乐播放器 | Apple Books / Music + Calibre 覆盖；付费意愿低 |
| **自建题库的解题产品** | 版权 + 内容成本 + 政策（「拍照搜题」在 K-12 受限）；Chegg（204,671 评分）已被 LLM 重创，答案型生意的现成教训 |
| **学习硬件（学习机 / 错题打印机）** | 渠道在线下经销商与教育采购，不在 App Store；单人碰不了 |
| **通用手写笔记 / 白板** | Goodnotes 689,819、Notability 624,302 评分的原生强手已在位，正面打不过 |
| **纯聊天式 AI 家教** | 政策敏感 + 会被下一次模型更新抹平；只能当产品的对话层，不能当产品本体 |
| 从 AGPL/无许可证仓库抄实现 | 法律风险；只读概念 |

---

## 8. 把这张雷达变成每月可跑的动作

**① 按栈扫描高星应用（找出「概念已验证」的池子）**

```bash
gh search repos --topic tauri-app     --sort stars --limit 30 \
  --json fullName,stargazersCount,pushedAt,description
gh search repos --topic flutter-desktop --sort stars --limit 30 --json ...
gh search repos --topic electron-app    --sort stars --limit 30 --json ...
gh search repos --language Dart --stars ">3000" desktop --json ...
```

**② 猎「孤儿」：用户还在、作者走了（最高价值信号）**

```bash
# 半停更
gh search repos --topic tauri-app --stars ">2000" --updated "<2025-09-01" --sort stars
# 已归档
gh api repos/OWNER/REPO --jq '.archived'
```

本次就猎到三只：`spyglass`（归档）、`reor`（归档）、`astuto`（归档），外加半停更的 `opcode`、`CodexMonitor`、`focalboard`。

**③ 挖痛点证据（写进你的立项文档，而不是靠感觉）**

```bash
gh search issues --repo OWNER/REPO "slow OR startup OR memory OR beachball OR \"not native\"" --limit 20
gh search issues "native macOS" --state open --limit 20
```

**④ 判断付费信号：看有没有人在用原生闭源版本收钱**

有 → 市场已验证（Conductor、Vibe Island、Granola、MacWhisper、Screen Studio）。
只有开源免费版本 → 小心 vibe-kanban 陷阱。

**⑤ 消费/教育线必用：App Store 侧证据（本次新增，全部实测可用）**

```bash
# 单个 App 的价格 / 评分量 / 开发商 —— 这是「装机量」最便宜的代理指标
curl -sG "https://itunes.apple.com/search" \
  --data-urlencode "term=错题本" --data-urlencode "country=cn" \
  --data-urlencode "entity=software" --data-urlencode "limit=5"

# 免费榜（注意：/education.json 这个类型路径已 404，要用 apps.json 再按 genre 过滤）
curl -s "https://rss.marketingtools.apple.com/api/v2/cn/apps/top-free/25/apps.json"
```

用它能一眼看出「这个需求有多少人在用」与「别人怎么收费」：
中国区 小猿AI 3,219,277 评分 / 作业帮 2,865,293 / 试卷宝 158,394 / 橙果错题本 12,061；
AnkiMobile **¥168 买断** —— 这是「学习工具能收买断费」的直接证据。

**⑥ 长期信息源（星标数已实测）**

| 来源 | star | 最近更新 |
| --- | ---: | --- |
| [tauri-apps/awesome-tauri](https://github.com/tauri-apps/awesome-tauri) | 8,078 | 2026-08-24 |
| [tortuvshin/open-apps](https://github.com/tortuvshin/open-apps)（每日自更新目录）| 4,350 | 2026-09-16 |
| [fluttergems/awesome-open-source-flutter-apps](https://github.com/fluttergems/awesome-open-source-flutter-apps) | 3,133 | 2026-09-13 |
| [leanflutter/awesome-flutter-desktop](https://github.com/leanflutter/awesome-flutter-desktop) | 1,711 | 2025-03-30（停更）|

**⑦ 立项评分模板**（复制到每个候选）

```
概念验证（star/日活/评分量）  /5
原生优势（系统能力依赖度）    /5
单人 3–6 个月可交付          /5
付费意愿（同类原生收费证据）  /5
可复用既有资产               /5
竞争压力（越低越好）          /5
获客难度（越低越好）          /5
许可证是否可安全借鉴         Y/N
合规红线（未成年人/考试期）   Y/N
一句话差异化：_______________
我明天会不会自己用？          Y/N
```

---

## 9. 与 Mosaic 的关系（边界）

1. **这份文档不进 Mosaic 路线图。** Mosaic 是「开发者的空间化工作台」；雷达里的候选是独立产品，最多共享 `MosaicKit` 一类库（画布宿主、SCK 捕获、SQLiteData 层、MCP 语义面）。
2. **不要为了雷达给 Mosaic 加新 tile kind 或新菜单。** 既有铁律仍然有效：不恢复 workflow recipes / PR Review，不加音乐 tile，不动注意力层的判定语义。
3. **注意力层是可以复用的知识，不是可以直接搬的产品。** 若做 ③，应新建 target，宁可复制判定逻辑也不要让 Mosaic 长出第二个形态。
4. **iPadOS 那条线（§5）必须是独立仓库、独立 app。** AGENTS.md 写明「Companion is parked. Do not add an iOS target, a Remote server, or transcript tailing」——不要把教育产品塞进 Mosaic 当 iOS target；可以复用的只有 SQLiteData 的建表习惯和「复习队列 = 注意力队列」这一层思路。
5. **优先级建议**：① 设计走查器 > ② 本地上下文索引 > ③ Mosaic Companion > ④ 手写错题本（若你决定走国际化渠道，④ 可以升到第一）。前三个都能让你「每天都用」，且不需要团队、不需要服务器、不需要协作功能。

---

## 10. 来源

- vibe-kanban 停运公告：<https://www.vibekanban.com/blog/shutdown>
- Vibe Island（闭源买断，刘海 agent 控制面）：<https://vibeisland.app/>
- Superset（闭源 Mac，并行 agent IDE）：<https://superset.sh/>
- Conductor（闭源 Mac，并行 agent + worktree）：<https://codepick.dev/en/guides/conductor-build-intro/> · <https://www.conductor.build/docs/concepts/git-worktrees>
- open-vibe-island（原生 Swift 开源替代）：<https://github.com/Octane0411/open-vibe-island>
- CodexMonitor（Tauri，编排 Codex 多 agent）：<https://github.com/Dimillian/CodexMonitor>
- opcode（Tauri 2，Claude Code GUI）：<https://github.com/winfunc/opcode>
- Eagle 替代品对比（素材库付费市场）：<https://www.theodorehq.com/muse/compare/eagle-alternatives>
- OverlayQA（浏览器插件形态的设计走查）：<https://chromewebstore.google.com/detail/overlayqa-%E2%80%93-design-qa-web/pbnjikbncbjaaimelhlkfihgdkocmmei>
- Figma 设计→代码闭环（官方口径，说明 handoff 已被吸收）：<https://www.figma.com/blog/what-the-design-to-code-loop-unlocks/>
- 设计技术栈分裂讨论：<https://radar.zurb.com/article/your-design-stack-is-about-to-split-heres-where-to-draw-the-lines>
- Screen Studio 收费争议（原生付费工具也需警惕口碑）：<http://www.screenkite.com/zh-TW/blog/screen-studio-complaints-2026-why-creators-switch>
- 教育部等五部门《「人工智能+教育」行动计划》与高考期间 AI 功能限制（2026-04 / 2026-05 报道）：<http://www.cnnb.com.cn/yongpai/static_pages/news/2026/05/27/6a16889ee4b0a1dbc68397e8.html>
- 未成年人模式国家标准解读（2026）：<https://www.samr.gov.cn:8083/bzjss/bzjd/art/2026/art_7e1a1d7e871543aab1b0416a84a820c6.html>
- 地方落实未成年人模式要求（江苏，2026-04）：<http://www.js.gov.cn/art/2026/4/11/art_84323_11756523.html>
- Math Notes 在 iPad 上很强、在 iPhone 上很糟（PCMag）：<https://uk.pcmag.com/ios/166272/math-notes-is-genius-on-ipad-so-why-is-it-such-a-nightmare-on-the-iphone>
- Apple Foundation Models 框架（端侧模型、官方「不适合复杂数学」）：<https://github.com/dpearson2699/swift-ios-skills/blob/main/skills/apple-on-device-ai/references/foundation-models.md>
- 学习平板市场月度数据（2026 线下渠道 +13.9%，科大讯飞领跑）：<https://www.sohu.com/a/1066936002_339916>
- 学习平板 618 销量 36 万台（2026）：<https://imgs-b2b.100ec.cn/detail--6660681.html>
- 小猿 AI「诊学练测评」全链路拆解（竞品形态）：<https://www.100ec.cn/detail--6662210.html>
- 错题本 App 实测对比（中文市场，5 款主流工具）：<https://m.toutiao.com/article/7672743436440666659/>
- AnkiMobile 定价与收费方式：<https://www.mintdeck.app/blog/is-anki-free-on-iphone>
- GoodNotes vs Notability（2026，手写笔记竞争格局）：<https://affine.pro/vs/goodnotes-vs-notability>
- 学校共享 iPad 的 MDM 分发约束（Apple School Manager）：<https://www.apptec360.com/zh-hans/blog/shared-ipad-management-schools-mdm-apple/>
- 全部 star / issue / 许可证数据：GitHub REST API，2026-09-16 实测
- 全部 App 评分数与定价：iTunes Search API / Apple RSS，2026-09-16 实测
