# Mosaic · 官网与 Tour 素材更新及 Sparkle 分发设计

日期：2026-09-08 · 状态：总设计草案；阶段 A 整套 Hub 图已出，待审。官网与 Tour 资产目录尚未切换。

调研基线：Mosaic `7c3857b`；独立官网仓库 `../mosaic-web` `c325885`。
本文交付场景、素材管线、下载调查和更新架构。官网、Tour 资产目录与 Sparkle 仍未切换。

## 1. 目标与建议

让官网、应用内 Tour 和实际可下载版本讲同一件事：**几件工作同时推进，关联保持清晰，谁在等你一眼可见。**
本轮以最新的圆形 Workspace Hub 为组织主线，以 waiting / 总览为注意力主线；真实的 terminal、Git diff、note 为内容。

建议分三条交付线：

1. 共用确定性场景，通过 Point-Free SnapshotTesting 生成当前原生 UI 的官网图片与 Tour 图片。
2. 官网直接在 `mosaic-web` 维护，恢复有效的下载出口与版本信息。
3. 在现有 Developer ID / notarization 管线上加入 Sparkle 2；GitHub Releases 放安装包，GitHub Pages 放 appcast 与发布说明。

不为了拍照重做 MosaicTheme、不恢复旧 Workspace 大底板或槽位布局；不恢复 workflow recipes，不加入 Companion。
“最新”指可发布版本中真实存在的能力。官网不得先于安装包宣称尚未发布的功能。

## 2. 已核实的现状

| 范围 | 事实 | 对设计的影响 |
| --- | --- | --- |
| 最新组织方式 | 9 月 7–8 日已提交圆形 Hub、圆内名称、圆角正交 wire、hover Fit/Fold/Edit、显式 membership MCP | 旧矩形 Workspace 场景不能仅换一遍像素；须改 fixture 的语义 |
| 官网 | 纯静态 `index.html` / `styles.css` / `assets`，两处下载按钮都去公开仓库 Releases 列表 | 无需迁移前端框架；先修内容和出口 |
| 旧截图说明 | 官网 README 引用 `HomepageSnapshotTests`、应用仓库 `site/`、`Scripts/publish-site` | 三者在当前 Mosaic checkout 都不存在；旧命令不能执行，需新建有效入口并改 README |
| SnapshotTesting | `MosaicPackage/Package.swift` 已声明 `swift-snapshot-testing` from `1.19.4`；Canvas tests 已依赖该 product | 无需再次引入依赖；实际版本以 lockfile 为准 |
| TourKit 素材 | 当前由自有 `MosaicTourView` / `MosaicTourPage` 和 `Mosaic/WhatsNew.swift` 实现，四页、四张 `WhatsNew*.png` | 本文沿用用户的 TourKit 称呼，不假定还要引入同名第三方框架 |
| Tour 尺寸 | `MosaicTourView.mediaSize` = 660 × 412 pt | 官网与 Tour 共享场景，不强行共享裁切 |
| 现有切图 | `TourImageTests` + `Scripts/tour-images`；真实 Canvas + 测试终端内容，终端层另行合成 | 可复用捕获经验，需明确这属于 fixture 演示图而非真实 agent 执行证据 |
| 切图风险 | 脚本先删旧 snapshots，`swift test ... || true`，最后仅检查四张 PNG 存在 | 可能掩盖其它失败或复制半套图；重构为临时产物、完整验证后统一替换 |
| 新 Hub 参考 | `WorkspaceHarnessSnapshotDump` 已生成深浅色 Hub / wire PNG，但不是 SnapshotTesting 比对套件，含 curve 对照 | 可借场景与显式 ID；正式素材只用产品默认 circuit |
| 版本 | `project.yml` = `0.1.0 (1)`；WhatsNew 依营销版本判定首次展示 | 发版必须递增 build；内容版本不能继续隐式等同包版本 |
| 分发 | `Scripts/release` 已有 archive → export → verify → notarize → dmg → check；无 Sparkle | 保留既有链路，补更新包签名、feed 与发布校验 |

特别需要修正的旧场景：`TourImageTests.beside/glance` 仍用 region frame 布局、成员没有显式 `workspaceID`；“beside” 展示的是 `.code`，不能称为 Git diff。`glance` 的 waiting pill 与画面中的 process tile 也没有一致的场景来源。新 fixture 必须把归属与计数建立在同一份数据上。

旧设计和 Handoff 部分内容有时差。优先级为：当前产品代码与实际截图 → 最新已落实决策 → 历史分镜。特别是 ⌥O hold-peek 与 tap-lock 的外观曾不一致，本轮重新检查两种实机行为；静态卡图明确来自锁定总览，不能用一张图证明按住时的动画。

## 3. 下载调查（2026-09-08 实测）

| 查询 | 返回 | 可以得出的结论 |
| --- | --- | --- |
| 官网 HTTPS HEAD | HTTP 200，Last-Modified 2026-08-29；Pages API status `built`，main 根目录发布 | 官网页面在线；不是新 Hub 版本的素材发布证据 |
| `GET /repos/Anderson-Hyl/mosaic-web/releases` | `[]` | 当前公开下载仓库没有 release / DMG 资产；现有按钮没有可下载安装包 |
| 私有应用仓库 releases 查询 | 无 release 条目 | 本次查询也未找到另一份 release 资产 |
| 官网仓库 traffic/views | count 5，uniques 4；返回条目覆盖 2026-08-23 至 2026-09-05 | 这是仓库页面访问数据，不是 GitHub Pages 官网访问量 |
| 官网仓库 traffic/clones | count 18，uniques 13；返回条目覆盖同上 | 这是仓库克隆，不是 Mosaic 下载或安装 |
| 本地 `.build/Distribution` | 有 8 月旧 app 与 notarization 中间文件，未见 DMG | 不是可公开下载的新版本；本轮没有检验旧包签名/公证结果 |

**不能报“0 个用户下载”。** 只能说当前没有可统计的 Release 资产；历史删除的资产、其它分享渠道与手工分发均不在本次数据内。也不能从仓库流量推算官网转化率。

后续最小统计：发布后定期读取 GitHub Release asset 的 `id/name/download_count/size/created_at/updated_at`，按时间存档。按安装包类型分别统计，排除校验文件。若官网与 Sparkle 复用同一个 DMG，计数含首次下载、更新下载和重复下载，不能视作独立用户或安装成功数。[GitHub Release assets API](https://docs.github.com/en/rest/releases/assets)

本轮不增加应用遥测。官网访问/CTA 点击分析如后续需要，另做明确选择；当前数据不能支持漏斗分析。没有安装包时，过渡文案应为“安装包准备中”，发布通过后才显示可点击的“下载 Mosaic”。

## 4. 素材的统一故事

### 4.1 场景：三条工作线 + 一个自由上下文

使用固定的演示仓库与无敏感信息的数据：`Payments`（agent + Git diff + note）、`Web`（terminal / tests）、`Release`（待确认的 agent），以及一张不属于 Workspace 的会议 note。

- Hub 名称在圆内；归属用中性 circuit wire 表达；成员依 `workspaceID`，不依矩形位置推断。
- 画面最多一个主要问题：看清关系、发现等待、展开/收起、查看依据，各自独立成图。
- Hero 以展开成员为主，可有一个折叠 Hub 对照。不要把所有成员缩成无法阅读的远景来追求“功能很多”。
- 折叠表示收起呈现；不宣称停止进程。连线表示成员关系；不画箭头暗示执行顺序或 agent 数据流。
- waiting 是显式 runtime 信号；计数从同一 attention 场景推导。REPL 未退出仍为 running。
- Git 内容来自临时 fixture repo 的真实 diff。不要把 code viewer 的源码截图称为 diff。
- 初版不让 MusicKit、联网网页、录屏授权成为切图前置条件。配乐不承担主线；以后补拍时仍是应用属性。

### 4.2 官网页面与资产清单

保留当前双语语气，中文主叙事、原生应用内英文标签。建议主标题：“多条工作线，一张画布。”副文案：“把终端、agent、改动与笔记留在一起。谁在等你，随时看见。”

| 页面顺序 / ID | 画面 | 要回答的问题 | 建议逻辑尺寸 |
| --- | --- | --- | --- |
| Hero / `hero-hubs` | 当前圆形 Hub、两组展开成员、一张自由 note；完整当前 canvas chrome | 多项目同时推进是什么样子？ | 1440 × 900 pt，2× |
| 组织 / `hub-membership` | 一个 Hub + terminal / Git / note；清楚的接线落点 | 哪些工具属于同一件事？ | 1080 × 720 pt，2× |
| 收起 / `hub-folded` | 与上一图相同 ID 与几何，展示折叠状态 | 临时不看的工作如何收起来？ | 1080 × 720 pt，2× |
| 注意力 / `attention-waiting` | 2 waiting pill 与对应两条 process 状态；一个等待属于折叠 Hub | 谁需要我的回答？ | 1080 × 720 pt，2× |
| 总览 / `overview` | 锁定总览，能读到名称、waiting / failed；Hub 保持现行表达 | 不逐个切换，能否看清状态？ | 1080 × 720 pt，2× |
| 依据 / `session-diff` | 一个问题旁边是真实 Git diff 与结论 note | 回答前需要的依据在哪？ | 1080 × 720 pt，2× |
| 开始 / `lobby` | 当前空门厅快速入口 | 第一次打开怎么开始？ | 1080 × 720 pt，2× |
| 补充 / `tile-maximized` | 单 tile 放大后的实际 UI | 需要专注时如何看细节？ | 1080 × 720 pt，2× |

旧 `workspace-maximized` 图及“Workspace 铺满窗口”文案退场，改为当前 Hub Fit/Fold/成员关系；若未来另有同名能力，需当前实现证据后再纳入。旧 terminal/Git/glance 小图可重录后保留；未被 HTML 引用的图片移入归档或删除，不靠 README 的旧清单永久携带。

桌面 Hero 使用一张完整主图，避免装饰叠图遮住 Hub 与 wire。手机使用同场景专门的近景导出，不能硬裁掉归属圆或等待 pill。正文图片用 `picture/srcset`、正确固有宽高、alt；首屏优先加载，其余 lazy。PNG 保留为原始基线，网页派生 WebP（保留 PNG fallback）；文字清晰优先于压缩率。

初始性能预算：首屏主图传输 ≤ 600 KB，页面全部图片 ≤ 3 MB；在 390/768/1440 CSS px 宽度检查，必要时减少场景信息而不是继续缩字。预算是实施目标，当前尚未实测新素材。

### 4.3 TourKit：四页重新构图

保持四页节奏与现有 660 × 412 pt media well。导出 1320 × 824 px，应用内按照 660 × 412 pt 显示；asset scale 声明必须与文件像素匹配。浅色 / 深色各一套，先保留现有 asset 名称，避免无谓修改加载接口。

| 页 / 现有 asset | 建议标题 | 核心画面与正文方向 |
| --- | --- | --- |
| 1 / `WhatsNewGround` | Every thread has a home | 圆形 Hub 连着三类成员；“Keep a session, its diff, and its notes connected in one workspace.” |
| 2 / `WhatsNewWaiting` | See who needs you | 真正对应两名等待者的 pill 与 Hub；“The waiting pill counts explicit asks. Click it to jump to the oldest.” |
| 3 / `WhatsNewBeside` | Keep the answer nearby | 一组更大的 terminal + Git diff，note 简短；“Inspect the change beside the conversation, then leave the decision where it belongs.” |
| 4 / `WhatsNewGlance` | Return without searching | 锁定总览，清晰的身份与状态；“Press ⌥O for an overview. Choose a tile to return to its context.” |

这些是拟定文案，随最终真实截图检查。第 4 页不以锁定卡片图声称 hold-peek 的样式。无需新增第五页展示雨或音乐。

每图只讲一个动作，660 pt 宽内不塞三个 200 pt 的长终端；正文说明放在 Tour 文本 panel，不烘进图里。完整 Tour card 再验标题两行、正文三行上限及 Back/Continue/Done、Esc、方向键、最后一页行为。

新增独立 `contentRevision`（例如 `hub-v1`，最终命名在实施时定）用于已读记录：首次安装展示，内容 revision 改变才重播；仅 bump build 不反复弹。迁移已有版本记录，Help 菜单始终可手动重看。发布版本、Tour revision、asset revision 记入同一发布 manifest。

## 5. SnapshotTesting 生产与回归管线

### 5.1 结构与职责（拟新增，不是已有命令）

```text
MosaicPackage/Tests/MosaicCanvasTests/
  Support/MarketingScene.swift        固定 ID、membership、内容与状态
  Support/MarketingCapture.swift      原生视图挂窗、settle、像素捕获
  HomepageSnapshotTests.swift         官网取景与断言
  TourImageTests.swift                四页取景与断言，更新已有文件
  __Snapshots__/...                  可审核基线
Scripts/marketing-assets             record / verify / export
Design/Marketing/<revision>/         manifest + contact sheet + review notes
../mosaic-web/assets/                 已审核网页派生图
Mosaic/Assets.xcassets/WhatsNew*/      已审核 Tour 图
```

场景数据共用、视图真实、取景不同。测试 helper 不进应用 product，不增加 MCP 的 camera / screenshot 工具。

新导出入口明确接收 `--web-root /Users/anderson/Developer/mosaic-web`，核对目标 repo 与允许写入路径；不自动 commit/push，不整体覆盖官网目录。`mosaic-web` 是网页源码的唯一维护点，删除旧 README 的 `site → publish-site` 指引。

### 5.2 稳定性契约

- 固定 UUID、顺序、时间、locale、appearance、窗口尺寸、backing scale、相机、焦点与选择；选定 macOS / Xcode / 字体环境并记录完整版本。`.serialized` 不能替代全局 NSApp 隔离，视觉套件独立进程串行运行。
- 用临时目录/临时数据库/临时 Git repo，屏幕路径使用中性演示名；不读用户真实数据库、shell profile、agent 历史或音乐资料库。
- 显式构建 Workspace anchor 与 node membership，固定 wire 的初始历史，避免随机 ID/迟滞导致路由变化。
- 终端 fixture 内容写入真实 terminal renderer；禁用 blink、光标闪烁与随机输出。若仍需 shell，使用隔离配置、明确 cleanup，所有窗口、进程、临时文件在失败路径也释放。
- 通过条件等候布局完成、Git 内容加载、目标 attention 状态以及动画落定，设超时；避免仅加固定 sleep。
- 捕获 helper 如需终端分层合成，须一次与实际窗口截图对照，校验坐标、缩放、裁切、z-order。出现黑块/翻转不能通过模糊阈值验收。
- Web/Metal/外部窗口等不能由 `cacheDisplay` 忠实捕获时，改用实机集成拍摄并记录来源，不能用合成内容冒充真实外部窗口。

SnapshotTesting 支持把值转为 image 等表示并保存/对比基线；版本、平台与渲染环境应保持一致。需要 inline snapshots 时只能用 record 生成或更新 trailing closure 内容，不手工写入。[SnapshotTesting 官方说明](https://github.com/pointfreeco/swift-snapshot-testing)

### 5.3 三阶段，避免“有 PNG 就算成功”

1. **Record**：写入本次临时输出；限定 suite / 场景；保存日志及预期文件清单。record 引起的测试 issue 单独识别，编译错误、崩溃、缺图等仍判失败。不要用无条件 `|| true` 隐藏错误。
2. **Verify**：关闭 record，对新基线再跑一遍必须通过；检查图像数、像素尺寸、透明度、可解码性、场景 revision。常规测试不能因没有设置切图环境变量就静默“通过”；应明确标记跳过或在独立视觉任务中强制运行。
3. **Export**：人工检查 contact sheet 与关键全尺寸图通过后，导出全部目标到 staging，再替换目标素材；任何图缺失时不动已发布素材。校验 manifest 对应的 SHA-256，避免跨批混图。

首轮以固定机器严格比较为基线；如系统文字抗锯齿有稳定噪声，先定位原因再设局部容差，不用全局宽松 precision 掩盖变化。Release 不参与 record。

manifest 最少记录：source commit、fixture revision、shot ID、用途、appearance、logical size、pixel size/scale、OS/Xcode/库版本、捕获方式、输出路径、SHA-256、审核状态。旧图不要求每次 hash 改变，但必须证明本次执行了生成与验证。

静态 fixture 图可公开展示产品能力，配套 README 明确它们是确定性演示数据。影片仍按 `Scripts/tour` 的真实执行规则单独验收；不可把 fixture 中的 waiting / success 作为真实 agent 运行证明。

## 6. 下载体验与发布契约

官网 CTA 展示实际版本、日期、macOS 下限、实际架构与体积，旁边给发行说明。首个包上线前不继续无条件声称“已签名并公证”。项目最低目标为 macOS 15，但最终以产物 `LSMinimumSystemVersion` 与 `lipo -archs` 验证；当前配置未显式限定 Release arm64，不能仅凭官网旧文案判断产物架构。

推荐先维持单一 stable 渠道。发布元数据写入 `mosaic-web/releases/latest.json`（拟新增）：version、build、tag、publishedAt、minOS、architectures、DMG URL、bytes、sha256、releaseNotesURL、appCommit、assetRevision。网页构建/发布时从它生成静态 CTA，避免每个访问者查询 GitHub API，也保留禁用 JS 时的下载路径。

DMG 使用带版本和 build 的不可变文件名，例如 `Mosaic-<version>-<build>.dmg`；固定 tag URL 指向该文件，不能覆盖已签名资产。官网“最新”信息可以变，某个版本的包和校验和不可变。

## 7. Sparkle 更新方案

接入细节（版本钉死、Info.plist、退出协调器、`generate_appcast`、明确不做的事）见 `Documentation/Mosaic · Sparkle Integration.md`（2026-09-08 调研）。下面保留总设计里的产品约束。

### 7.1 选择与接入点

选 Sparkle 2.9.6 的标准 AppKit UI，使用 SPM（`exactVersion`），不要用 2.10 beta。依赖加入 XcodeGen `project.yml` 的 app target，不让 MosaicCore / 持久化 / canvas 依赖 updater。新增 `Mosaic/AppUpdater.swift` 负责生命周期，`MosaicApplicationDelegate` 持有它，应用菜单新增 Check for Updates…。标准 controller 的 menu action 与 `canCheckForUpdates` 联动。[Sparkle 程序化接入](https://sparkle-project.org/documentation/programmatic-setup/)

Release 配置嵌入 `SUFeedURL` / `SUPublicEDKey`；建议 feed 为：

`https://anderson-hyl.github.io/mosaic-web/updates/appcast.xml`

这只是拟议地址，本轮未创建。Debug 不启动 updater、不请求 stable feed、不尝试替换用户的 Mosaic；自动更新只作用于 `com.stareraadaspace.mosaic`。

Sparkle 支持 DMG 更新，可复用官网包；采用 HTTPS、Developer ID、公证与独立 Ed25519 更新签名。私钥留在签名机 Keychain 并安全备份，公钥入 app。沿用 archive/export，验证包中 Sparkle framework/helper 的嵌套签名，不能只验证源码配置。[Sparkle 安装与签名指南](https://sparkle-project.org/documentation/)

### 7.2 用户行为

首次 Tour 完成后才启动 updater，避免首次体验与更新弹窗叠加。保留手动检查；自动检查使用 Sparkle 的选择机制并在设置中允许更改，不开启无提示安装。保持本地优先，不附带工作目录、tile 名称、终端内容或自定义用户 ID 到 feed 请求。[Sparkle updater delegate](https://sparkle-project.org/documentation/api-reference/Protocols/SPUUpdaterDelegate.html)

Mosaic 的 PTY/agent 会话不是可恢复持久化数据。**自动检查可以后台做，更新重启不能悄悄终止工作。**

- 用户选择安装时列出运行中会话数量，允许稍后安装；明确重启会结束这些会话。
- 开始重启前完成 note / canvas / preference 的待写入数据，失败时取消安装重启并保留当前 app。
- 设计一个共享的退出协调器，供普通 Quit 与 Sparkle 安装共用；实现时核对 Sparkle 的 install/relaunch delegate 调用路径，不能假定现有 `applicationShouldTerminateAfterLastWindowClosed` 足以兜住更新。
- 不把进程仍持有 TTY 判断为“空闲可重启”；不伪造会话续接。恢复房间与几何不等于恢复进程。

### 7.3 版本与迁移

`CFBundleVersion` 全渠道单调递增（即使营销版本不变），禁止重复 build。`CFBundleShortVersionString` 用于展示；tag、DMG、feed、官网 metadata 与包内字段必须一致。具体下个营销版本暂不代定。

目前无 updater 的旧安装无法自动获得 Sparkle：用户需要手工安装一次含 Sparkle 的版本 A；只有之后 A → B 才能走自动更新。这个事实要写入首个 Release 的说明。

数据库迁移独立验证：从现有 Release 数据副本升级，先备份再测试；不能用 Debug 的清库策略证明兼容性。撤下有问题的 feed 只能阻止后续更新，不能逆转已安装或已迁移的数据；修复发布使用更高 build，不提供自动降级。

### 7.4 发布顺序

1. 冻结 app commit / asset revision，完成包版本递增与测试。
2. 运行既有 archive/export/verify，公证 app，生成、签名、公证并 staple DMG；所有校验失败必须使发布中止。
3. **DMG 字节最终不再变化后**运行 Sparkle `generate_appcast` / 签名工具，记录 bytes/hash/signature。不得先签更新包再 staple 或重新压缩。
4. 初版只发完整 DMG，不启用 delta；后续有可靠历史包与回归后再评估。工具生成 feed，包含包 URL、build、展示版本、系统下限、长度、签名与 release notes。[Sparkle 发布指南](https://sparkle-project.org/documentation/publishing/)
5. 先准备 draft Release 与经审核的说明；公开发布资产后检查无登录下载、重定向、完整 hash，再发布 appcast，最后切换官网 latest metadata / CTA。feed 永远不能提前引用不可下载的包。
6. 远端重新下载 feed 与 DMG，检查缓存/HTTP/签名/版本；存档 archive、dSYM、公证日志、manifest。Pages 有缓存，验收看实际响应内容而不是只看 git push 成功。

`Scripts/release` 的现有 `check` 段没有逐项 `die`，后续成功的 print 可能覆盖先前失败状态；接发布前须补严格失败传播、包版本/架构检查、DMG Gatekeeper 检查、更新签名验证、禁止将 `--skip-notarize` 产物发布。仅本地 build 可保留 skip 模式。

feed/release notes 的额外签名与分阶段 rollout 可第二阶段评估；第一版必需项是完整包签名、公证、不可变 URL、正确版本和可延期重启。不要把 updater 的标准 UI 重做成一套 Mosaic 安装器。

## 8. 验收矩阵

| 交付 | 必须通过 |
| --- | --- |
| 场景真实性 | 圆内名称、默认 circuit、显式 membership；真实 Git diff；无旧 region 隐喻；waiting 与 process 状态同源 |
| 像素与可复现 | 固定环境两次 verify 通过；深浅色关键图；无空白 terminal、翻转、文字遮挡；图和 manifest 一一对应 |
| Tour | 四页图片加载、2× 尺寸正确、面板无截断、键盘行为、Help 重播、revision 迁移不重复打扰 |
| 官网 | 手机/平板/桌面检查；alt 与功能相符；无不存在的 Workspace 最大化/任意 App 嵌入承诺；下载 metadata 与包一致 |
| 首次下载 | 未登录浏览器可下载完整 DMG；另一台未构建过 Mosaic 的 Mac / 干净环境通过 Gatekeeper、安装、首次启动 |
| Sparkle A→B | 两个独立签名构建；旧版本发现新版本；下载、校验、安装、重启；重开数据可用 |
| 失败处理 | 无网络/404/坏签名/损坏下载/相同 build/较低 build/OS 不支持不会误装，当前 app 仍能用 |
| 活跃会话 | 运行中 agent、waiting、note 未落盘；稍后不退出；明确安装才安全落盘并结束会话；flush 失败不重启 |
| 渠道隔离 | Debug 不检查或安装 stable；旧无 Sparkle 版本的手工迁移说明完整；DMG 只读挂载运行提示与恢复路径验证 |

本轮仅文档调研，以上均是未来验收项，不是已经通过的测试。本轮没有运行 app 测试、制作新包或修改个人数据。

## 9. 实施次序与范围

| 阶段 | 文件/仓库边界 | 完成标志 |
| --- | --- | --- |
| A · 统一场景 | Mosaic Canvas test Support、TourImageTests、拟新增 HomepageSnapshotTests | 一组真实新 Hub 图、contact sheet 与可复现 manifest。整套见 `Design/Marketing/hub-v1/` |
| B · 素材与内容 | Mosaic assets / WhatsNew / 已读记录；mosaic-web HTML/CSS/assets/README | 两套构图审核通过，网页与应用里的能力措辞一致 |
| C · 分发基线 | project.yml、Scripts/release、版本 metadata | 第一个可独立安装验证的 DMG；可获得真实 asset 下载计数 |
| D · Sparkle | app target 依赖、AppUpdater、退出协调、菜单/设置、appcast 工具 | A→B 及失败/延期/数据迁移测试通过 |
| E · 联合发布 | 公共 Release、Pages updates/notes/latest、对应截图 | 下载版本包含展示能力；远端验证通过，发布记录可追溯 |

建议先完成 A 的 Hero 与第一张 Tour 小样，再扩展整套，避免批量重录后才发现 660 pt 构图不可读。C/D 可在素材定稿后推进；本站暂未有 DMG，第一份公开包可直接含 Sparkle，省去一次公众手工迁移。

仍需在实施前落定的少数产品选择：下个营销版本；Apple Silicon only 还是经过实测的 Universal；是否立即使用自定义域名。默认建议是当前 GitHub Pages 地址、单 stable、已验证架构，并且官网素材随对应包一起上线。音乐专页、长影片重拍、统计服务均不作为此次主线的前置条件。

## 10. 证据与后续维护

本地主要依据：`project.yml`、`MosaicPackage/Package.swift`、`Mosaic/WhatsNew.swift`、`MosaicTour.swift`、`TourImageTests.swift`、`WorkspaceHarnessSnapshotDump.swift`、`Scripts/tour-images`、`Scripts/release`，以及官网 `README.md/index.html/assets`。

产品依据：Vision & Scope、Architecture & Data Model、Decisions & Open Questions、UI Redesign、Tile/Canvas/Sidebar 设计、Attention Layer、Product Tour/Tour Rethink、Workspace Hub v3 契约与 D3/D4、Release & Notarization。历史 mock 中旧 10pt、旧快捷键、region membership 与待实现描述不得覆盖当前实现。

可重复的只读查询：

```sh
gh api repos/Anderson-Hyl/mosaic-web/releases --paginate
gh api repos/Anderson-Hyl/mosaic-web/pages
gh api repos/Anderson-Hyl/mosaic-web/traffic/views
gh api repos/Anderson-Hyl/mosaic-web/traffic/clones
curl -I https://anderson-hyl.github.io/mosaic-web/
```

本文下载与流量数字是查询时快照，应在正式发布前重查。实现完成后将本文件的草案状态改为逐项交付状态，并把有效生成命令写入官网 README，避免再留下无法运行的历史路径。

## 11. 实施记录

2026-09-08：阶段 A 小样。共用 `MarketingScene` / `MarketingCapture`，`HomepageSnapshotTests` 录 Hero 与 Tour 第一页（深浅色，2×）。命令是 `Scripts/marketing-assets record|verify|export`。审核包在 `Design/Marketing/hub-v1/`。官网 `mosaic-web` 已改用 Hub Hero / Tour 近景，下载出口为「安装包准备中」。应用内 Tour 资产仍是旧四页。

2026-09-08：阶段 A 整套。同一 fixture 扩到官网八图与 Tour 四页（深浅色，2×）：`hero-hubs`、`hub-membership`、`hub-folded`、`attention-waiting`、`overview`、`session-diff`、`lobby`、`tile-maximized`，以及 `tour-ground` / `tour-waiting` / `tour-beside` / `tour-glance`。`Scripts/marketing-assets verify` 在录制机通过。应用内 `WhatsNew*.imageset` 与 mosaic-web 正文图仍待阶段 B 在构图审核后替换。

2026-09-08：Tour 第二版。参考 TourKit 的视觉层级，原生 `MosaicTour` 改为有留白的完整媒体区、居中标题/说明、胶囊主按钮、可点击进度、常驻关闭与返回按钮；支持方向键、Return/Space、Escape 和减少动态效果。快速翻页同步更新文案，边框窗口可获得键盘焦点。`TourComposition` 单独安排四页的 native canvas 构图，移除邻接 Hub 截断、导航杂项与格网；真实 Git fixture 改用适合小画面的短行文件。8 张深浅色 2× 素材已写入应用资产，内容 revision 为 `tour-v2`。

反馈：侧边栏底部的 Send Feedback…（固定列和浮层均可用），以及 Help → Send Feedback by Email…，打开默认邮件应用，收件人为 `lamberthyl@gmail.com`，预填主题、app/build/macOS 版本及报告骨架。用户编辑后自行发送；不采集会话、文件路径或日志。无法打开邮件应用时提供复制邮箱地址。官网导航与页脚也提供邮件反馈入口，无运行时依赖或服务端。

2026-09-08：按用户提供的 TourKit 组合图继续调整为 `tour-v3`。前两张截图保留；后两张改为独立原生截图组成的透明叠层：第三页把会话、放大的真实 Git preview 和 Handoff 放在一起，第四页展示 ⌥O 总览中的同一 tile 到具体会话的跳转关系。`TourArtworkStage` 只在素材录制测试中运行；发布包仍使用 PNG。`MosaicTourPage.artworkStyle` 区分普通截图与透明组合图，后者不铺第二层 canvas 背板。原生 `MosaicTourBackdropView` 使用现有 accent/slate 颜色做静态多点径向渐变，底部融入说明区，无新增动效或定时器。渐变不覆盖截图文字。
