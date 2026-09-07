# Mosaic · Product Tour

> **状态(2026-08-20)**:主 tour 方向已重定。旧片 rain-check(单任务闭环)没有拍错功能,拍错了初衷——Mosaic 的立身之本是**多个上下文交错时依然整洁**,而旧片从头到尾没有一秒需要「切换」。新主 tour「三条线的下午」设计定稿见第一部分,尚未开拍;实现交接见
> [`Mosaic · Handoff · Tour Rethink.md`](./Mosaic%20%C2%B7%20Handoff%20%C2%B7%20Tour%20Rethink.md)。
> rain-check 仍是当前唯一可拍的 take,保留在第二部分,落地后降级为 `--story rain-check` 变体。

---

# 第一部分 · 新主 tour:「三条线的下午」(设计定稿,pre-production)

## 一、为什么重拍

旧片讲「一个任务从开始到交接」:雨、建房、配乐、一个 Workspace、测试加一个 agent、写结论。它只覆盖了**组织层**(东西放在哪)。但产品的创始问题是另一件事,《Attention Layer & Lobby》动机段原话:

> 「换**项目**一天几次,换**注意力**一天几百次,差两个数量级。」
> 「Mosaic 把很多窗口收进一个窗口,就把窗口管理器的职责收了进来——目前只接了摆放,没接切换。」

具体病灶(按脚本运行表预算,合计约 209s):前约 77 秒是氛围与布置(雨、地板、建房、配乐、画 Workspace),第一件真实工作(Gather)77 秒后才出现;并发度最高只有 2,且两者从不争夺注意力;注意力层六个已 ship 的表面(状态点、药丸、⌥`、⌥Tab、⌥O、⌘K)一个都不在运行表里。

## 二、命题(一句话)

**几件事同时推进时:谁在等你,一眼可见;每条线的一切——session、diff、笔记——都留在原地等你回来;没有一条线被落下。**

前半是线与线的分离(注意力层),后半是一条线之内的聚合(diff 与 session 同在)。

## 三、裁剪原则(唯一的验收标准)

**每个入镜的功能,必须能写出它所回应的那一次打断。写不出,就不拍。**

不按功能覆盖率验收——「注意力层 A–D 全出镜」和「雨加配乐全出镜」是同一种错误。按此原则,⌘K 被裁出主线(单房三线的场景里,它不解决 ⌥Tab/⌥O 之外的新打断);雨、地板、建房、配乐 picker 全部删除;soundtrack 降为布景(开场即已在播,不给镜头)。

## 四、结构:痛点先行

片子先让观众**看到病,再看到药**。Act 0 用真实像素演出 tab 世界的三种痛:一次只能看见一个;铃响在看不见的地方;结果滚走了要去找。然后一个拉镜头完成转场——同样的三种工作,摊在画布上。

### Act 0 的机制

一块 free terminal tile 跑 `tmux attach`,里面三个窗口:`refactor`(真实 claude 短任务,流式输出)、`upgrade`(真实脚本:做完可见的工作后 `read` 阻塞在 stdin 并响 BEL)、`release`(真实聚焦 `swift test` 滚动)。窗口切换由 tour 脚本在宿主侧 `tmux select-window` 驱动,tile 内像素与真人按键完全一致。相机紧框这块 tile(不用 tile.chrome 全屏,字幕 Text tile 要留在画框下沿)。

诚实规则:三个窗口都是真实进程、真实等待(stdin 阻塞)、真实 BEL;窗口名与后面三条线的 Workspace 名押韵(同一**种**工作),但字幕不做「同一批进程」的声明——它们不是。转场时 tmux tile 被删除(prop 退场,session 随之结束,这是删除 tile 的既有语义)。

## 五、运行表(约 2:45)

| 时间 | 段落 | 画面与动作 |
| --- | --- | --- |
| 0–8s | **Tabs · one** | 相机紧框 tmux tile,窗口 `refactor`:agent 真实流式输出。字幕:`Three sessions. One visible at a time.` |
| 8–14s | **Tabs · switch** | 切到 `release`:测试在滚。`refactor` 从视野里消失。 |
| 14–26s | **Tabs · the bell you missed** | tmux 状态栏上 `upgrade` 亮起铃标——它在看不见的地方响过。切过去:提示符已经坐在那里,等了多久无从知道。字幕:`Which one was waiting? For how long?` |
| 26–45s | **The turn** | 相机从 tmux tile 拉出:它只是房间里的一格,周围是三条线的地面——A「Refactor」(claude + diff tile 并排滚动)与 B「Upgrade」(第二个 agent)**已在跑**,C「Release」整装待发(安静灰点,测试将当着镜头启动)。拉镜途中 tmux tile 退场(删除)。字幕:`Give every session its own ground.` 拉镜停在中景(zoom ≥ 0.35,终端正文可读)。 |
| 45–70s | **The strands** | 巡线,配速不均:A 12s——diff tile 紧贴 session,agent 每改一步 diff 跟着滚,字幕:`The agent edits. The diff answers.`;B 6s——第二个 agent 在自己的地面上工作;C 7s——**当着镜头**经真实终端输入启动聚焦测试(时间轴由此对表),字幕:`Tests run where you left them.` 掠过自由区会议 note:`A meeting at 3.` |
| 70–100s | **Two asks** | 镜头正对 C 时,A 的 agent 需要确认:**BEL 铃声先于画面**,药丸浮现 `1 waiting`;停约 1.5s,第二声铃——B 也在等,`2 waiting`。光标漂向药丸、**点击**(点击可拍,且 `control.click id=waiting` 今天即可驱动)→ 相机滑翔到最旧的 A(app 自己的 glide,不另配镜头)。落地后镜头先停在旁边 diff 刚滚出的新增行——确认的依据就在手边——再逐字打一行真实回复。字幕:`The answer was already beside the question.` 再点药丸(`1 waiting`)→ 滑到 B,回一个 `y`。药丸熄灭。「跳最旧」的语义在镜头里被真正行使。 |
| 100–130s | **The glance** | 镜头落回会议 note,真实打字记笔记——注意力在别处,有画面证据,不靠字幕宣布画外事件。**⌥O 按住 peek 约 2s**:全房降为 glance 身份卡(screen-space,远景下唯一清晰可读的状态载体),一切仍在跑。松手回笔记。几秒后第二次进总览改用**点按锁定**(peek 期间点击卡片的行为未定义):B 卡**绿色 `done`**(agent 完成任务后按 brief 退出会话,session 真实 exit 0),Release 卡**红色 `exit 65`**(fixture 聚焦测试真实失败)——一好一坏,坏消息也第一时间被看见。字幕:`One done. One failed. Seen without moving.` 点红色卡片(锁定态总览自带的 click)飞到 C。 |
| 130–150s | **Collect** | 只做三件事:失败终端里真实退出码在屏;当着镜头写一张 sticky(`exit 65 — look after the meeting`)贴上;A 的 agent 此时也已完成并按 brief 退出会话(绿点 + `done · n min`,**镜头只让它入画、不聚焦**——聚焦即清),结论写回 Review note。 |
| 150–165s | **Close** | 拉远到中景收整个房间:完成的、失败的、留言的,各归其位。字幕:`Many threads. One surface. Nothing lost.`(失败被看见、被留档,这句是挣来的)→ Mosaic Lock。 |

> **拍摄现实(take 4,2026-08-22)。** 本表两处与镜头不符,证据在
> `Design/Redesign/mosaic-three-strands-take-20260822-0932/README.md`:
> ① ⌥O peek **不**降为 glance 身份卡——房间整体入画但 tile 仍是活的,卡片只出现在
> 点按锁定的总览里,两者相差约 25 秒且渲染不同(两帧已存档);
> ② strand B 到收尾时通常仍在跑,「B 卡绿色 done」不能当既定画面,收尾字幕按实际状态
> 选择(take 4 落在 `Still thinking. It'll keep.`)。脚本不再为此等待。

## 六、Text 文案

全部经 UIDriver 向真实 responder chain 逐字符输入,typewriter/click 音效体系沿用 rain-check。

```text
Three sessions. One visible at a time.
Which one was waiting? For how long?
Give every session its own ground.
The agent edits. The diff answers.
Tests run where you left them.
A meeting at 3.
The answer was already beside the question.
One done. One failed. Seen without moving.
Many threads. One surface. Nothing lost.
```

片尾按真实结果分支(继承 rain-check 的五分支纪律):

```text
Many threads. One surface. Nothing lost.        # 主线:测试有结果(含预期的失败)、两个 agent 都完成
Still thinking. It'll keep.                     # agent 未完成:留在原地不是丢失
Didn't catch a result — it's all still here.    # marker 未捕获
```

**排版预案是排片表的一部分,不是执行细节**:每个段落有专属 caption tile,预放在该段镜头的世界坐标内、按该段 zoom 定字号;总览段的字幕在拉远**之前**于可读 zoom 下打完,或用为远景定制的大字号 tile。开拍前出一版 1080p 试渲,逐帧验每句字幕和每个状态载体(点/药丸/卡片)的可读性——像素层面成立是 take 的验收项。

## 七、舞台设定

- **三条线** = 两个 agent session + 一条真实测试(创始场景是「几个 tab,每个 tab 一个 agent session」——复数 agent,一个不够)。自由区一块会议 note 是**用户自己**的第四个上下文,glance 段落的注意力锚点。
- **单 Room**:对应真实用法。跨房 ⌥` app 侧已 ship(`require_room` 只是脚本守卫),留作 v2 变体。
- **失败 beat 必拍**:它是全片最接近创始动机的一拍(失败被看见,而不是切 tab 后才发现)。做法:某条线跑**真实执行、但选定了会失败的目标**(fixture 分支上的聚焦测试)——与 rain-check 选定 MusicKit 场景是同一种「选题不造假」。
  **选题已定(2026-08-21)**:分支 `tour/fixture-release` 上种了一个逼真的坏合并——`TileFocusMRU.record` 的去重被「性能优化」掉,重聚焦旧 tile 会留下重复项;聚焦套件 `TileFocusMRUTests`(纯逻辑、亚秒级)真实抓住它(`recordingAnOlderTileMovesItToTheFront`),退出码非零。叙事上正中动机:release 检查抓到的回归,坏在注意力层自己的 ⌥Tab 机器上。Release 线在持久 worktree(App Support/`tour-fixture`,preflight 预热构建)里跑该套件;分支永不合并,提交信息自带 fixture 声明。
- **实现事实要点**(细节与依据见 Handoff · Tour Rethink):点药丸/⌥` **落地即清** waiting,琥珀点到达瞬间灭;running 点是房间 tint 的 accent 色;succeeded 聚焦即清,镜头别对绿点 tile 做 focus;agent tile 变绿的唯一途径是 **session 进程退出**——REPL 提示符永远算 running,所以 brief 必须要求「完成后退出会话」,绿点才是真的;**非聚焦** tile 在 zoom < 0.35 或屏高 < 48px 时正文变空白 thumbnail(聚焦 tile 任何 zoom 都保持 live,所以跳转落地后的目标在远景也可读)——极远景通览全片只出现在 ⌥O 总览里(glance 卡是 screen-space)。
- **waiting 的时点,三层保险**:agent brief 要求「动手前 `mosaic_set_tile_status` waiting + 提问」(需录制机 claude 配好 Mosaic MCP shim);并行实测 claude 的 BEL(顺手关闭注意力层 Handoff 的 Q2);都不稳时脚本代报兜底。三条路都是真实信号,不摆拍。
- **保留**:真实结果政策、单驾驶员与 room 保护、ownership 机制、typewriter/click 音效、片尾 Lock。约 80% 脚本机器可复用。

## 八、Previz(概念分镜,2026-08-21)

本片已有可播的 HTML 概念分镜:[`Design/Redesign/Tour Shots · Index.html`](../Design/Redesign/)——七个单镜 + 一部 87s 合成影片(自包含单文件,配音内嵌)。分镜按「痛点先行」逐拍演练了上面的运行表,并对其做了两处增补,重拍运行表时应吸收:

- **「Scrolled Away」把 Act 0 第三痛(结果滚走了要去找)拍成了独立 beat**:翻 scrollback 找不到昨晚的结果 → 结论(退出码 + sticky)钉在事发地。运行表目前只在 Collect 里给了"药",没有先给"病"。
- **「Mission to Canvas」是 The turn 的 Mission Control 变体**(窗口堆 → 三条线落位),与 tmux 版转场二选一或叠用。

Previz 用配音代替 caption tile(概念载体所限);**正片维持无旁白 + caption tile**,previz 的 VO 台词库(`Design/Redesign/tour-shot-audio/README.md`)可作 caption 备选文案。配乐参考:`tour-music.js`(corporate 风格,112 BPM,WebAudio 合成)。单镜文件是剪辑母版,合成影片从它们改后重灌。

---

# 第二部分 · Rain-check take(现行可拍;落地后降级为 `--story rain-check`)

`Scripts/tour` 目前实现的是本部分描述的 take。它用一个完整任务讲 Mosaic:一位程序员在下雨的周末清晨,打开应用,整理昨天合并的 MusicKit 改动,运行测试、邀请 Agent 复核,并把结论留在原处。约三分半的无旁白短片(运行表预算约 209s,实际随测试与 Agent 浮动);所有叙事发生在真实 Text tile 中,所有结果来自当次运行。

## 一、核心命题

**Room 保存工作的氛围,Workspace 保存任务的边界,tile 保存完成任务所需的上下文。**

功能只在任务需要时出现:

- 清晨下雨,所以开场白刚落,画布上就出现 Rain tile,并在镜头里被拨到 Heavy、点亮雷暴。
- 需要进入工作状态,所以给 Mosaic 绑定 Apple Music soundtrack。
- 需要审查合并,所以画出一个 Workspace。
- 需要证据,所以加入 Note、Files、Git、Terminal、Agent 和 Web。
- 需要继续工作,所以这些资源同时运行,而不是轮流替换窗口。
- 需要交接,所以真实结果写回 Note 与 Sticky,Room 留下完整空间记忆。

主线不声称 Agent 会自动生成 findings;当前 findings 自动化尚未实现。脚本要求 Agent 只读审查,并根据真实终端输出更新结论。这个约束来自 prompt,tour 不会替外部 CLI 强制只读 sandbox。

## 二、运行表

| 时间 | 段落 | 画面与动作 |
| --- | --- | --- |
| 0–5s | Open | Mosaic 被激活,停在当时已经打开的 Room。 |
| 5–27s | Morning | 清晨字幕落下,Rain tile 立即出现;镜头里点 Heavy、点亮雷暴,再写今早的计划。 |
| 27–35s | Floor | 打开左上角 Canvas 控件,把地板从 grid 换成 dots,再收起卡片。 |
| 35–51s | Room | 侧栏 + 打开 New Room sheet,建好工作用的房间并进去;暴雨和字幕留在原来的房间,新房间同样是点阵地板。 |
| 51–65s | Soundtrack | Text 问 How about some music?;UIDriver 点开右上角配乐药丸,搜索/点选一张封面,再 Done。 |
| 65–77s | Place | 真实 ⌘-drag 画出 Workspace,在 sheet 中输入 `MusicKit release check`。 |
| 77–101s | Gather | Review、Files、Git、Focused tests、Reviewer、MusicKit docs 逐步到位。 |
| 101–109s | Arrange | 原本略有重叠的工作材料切换为 `grid3x2`。 |
| 109–139s | Work | 真实运行聚焦测试;Agent 同时进行只读复核。 |
| 139–161s | Inspect | 全屏走查证据并上手:滚动 MusicKit docs、点开 README、选中一条提交。 |
| 161–181s | Verdict | 测试与 Agent 的真实状态写回 Review;Sticky 在镜头里从菜单创建、逐字打出,再拖动吸附。 |
| 181–191s | Close | 片尾 Text 打出结论,镜头拉远收下整个 Room。 |
| 191–203s | Rest | 「该休息了」打进最后一块 Text,然后 Mosaic Lock。 |

Agent 或编译时间会让实际片长浮动。`Scripts/tour --list` 输出当前脚本中的准确 running order。

## 三、Text 文案

所有文案都通过 UIDriver 向真实 responder chain 逐字符输入,不是 MCP 连续改写内容。

```text
Saturday, 6:42 AM ☕️
Rain on the window. Easy morning.

One small thing before breakfast:
check yesterday's MusicKit merge 🎵

How about some music? 🎧
Mosaic can keep a song.

Source, history, tests, context —
all sitting with the work ✨

That's enough for one morning 🌧
The room will keep it. Time to rest.
```

片尾根据结果五选一:

```text
Tests and review are in 🌿
Nice — ready to hand off.
Tests are green 🌱
The rest is ready for a human look.
One check wants a second look 🔍
That's okay — it's all still here.
Didn't catch a result 📎
The evidence stayed together anyway.
Review is still thinking 💭
Everything's waiting right here.
```

打字期间,脚本用 Python 标准库实时合成短 WAV:每个非空格字符是一下短促的打字机敲击(回车稍重)。菜单、Room 按钮、表格行和 Save 另外有一下短促的鼠标点击。`--mute-typewriter` 与 `--mute-clicks` 可分别静音。

## 四、任务闭环

### 1. 建立场景

默认 take 先在**当前已经打开的 Room**里打出清晨字幕,紧接着从 Fun 菜单落下 Rain tile,并点它自己的天气控制板:Heavy → 雷暴;然后写下今早的计划。再镜头建房:侧栏 **+** → New Room sheet → 打出房间名和仓库路径 → **Create** → 点开新房间。暴雨和两块字幕留在原来的房间里,所以切换瞬间画布明显一次清空;配乐 picker / Workspace 之后都发生在新 Room。脚本在切换后还会用 `canvas.tiles` 校验画布视图确实清空,避免把旧房间误拍成新房间。`--reuse-room` 和 `--smoke` 跳过建房 UI。

房间 id 和目录记入 `~/Library/Application Support/<Mosaic>/rain-check-tour-rooms.json`;以后只有 id、名称和目录同时匹配才会被当成可清空的 tour Room。一个恰好同名、同目录但未被脚本认领的 Room 仍会被拒绝。

从旧版 tour 迁移已存在的专用 Room 时,只能显式运行一次 `--adopt-room`。这个参数表示"我确认它是可清空的巡演 Room",不能用于普通工作 Room。

开场 Text 与 Rain 是 free tiles。Soundtrack 默认搜索 **Voyages Thrupence**(可用 `--soundtrack-match` 改);Voyages 是专辑,脚本按专辑处理,停在默认的 Albums 分区搜索,不再误切到 Songs 后被分区过滤清空结果。然后 **UIDriver 打开 soundtrack picker**:点右上角配乐药丸 → 搜索 → 点选一张封面(点标题,不点封面播放钮)→ 等 status 变成 Playing → Done。点封面即绑定并开播,没有草稿 / Save。MusicKit 解析在 app 内有 10 秒超时:超时会提示、清掉失去意义的选中行,脚本因此可以重点一次同一行重试。

Soundtrack 是应用属性,由进程内 `ApplicationMusicPlayer` 播放,不创建 music tile,也不把 Music.app 拉到前台。列表加载失败时脚本会警告并回退到 `mosaic_set_soundtrack`,避免整条 take 停在空表上。`--no-music` 仍会打开 picker 看一眼,然后 Done。

### 2. 画出任务边界

Workspace 通过 UIDriver 的真实 Command-drag 创建。脚本随后在 Workspace 内加入六个 layout-slot tiles:

| 位置 | Tile | 用途 |
| --- | --- | --- |
| 左上 | Review Note | 初始清单与最后结论。 |
| 中上 | Files | 浏览当前仓库。 |
| 右上 | Git | 本地 diff 与提交历史。 |
| 左下 | Focused tests | 运行 `MusicAppPlaybackTests`。 |
| 中下 | Codex / Claude / Grok | 只读检查播放边界与风险。 |
| 右下 | MusicKit docs | 一步绑定公开的 Apple 文档。 |

Files 与 Web 使用 UIDriver 打开真实菜单和 sheet;其余 durable state 通过 MCP 建立。完成后一次切换 `grid3x2`,让布局变化本身成为一个清楚的镜头。

### 3. 做真实工作

测试终端运行:

```sh
swift test --package-path MosaicPackage --filter MusicAppPlaybackTests
```

脚本在命令结束时打印私有 marker,并从 Terminal 的可见 screen text 读取退出码;marker 未出现时,结论会写成 `RESULT NOT CAPTURED`,不会猜测测试仍在运行或已经失败。Agent prompt 只允许读取两个文件并明确禁止编辑:

```text
MosaicPackage/Sources/MosaicFeatures/MusicAppPlayback.swift
Documentation/Mosaic · Handoff · Room Soundtrack.md
```

Agent 的完成 token 不会以字面量出现在输入 prompt 中,因此终端回显不会制造假完成。如果 Agent 不存在或未进入输入状态,tour 继续运行,Review 与 Sticky 会写明 Git context fallback;如果 Agent 已接收任务但超时,最终 verdict 会保持 `REVIEW STILL RUNNING`。它不会把"启动了 Agent"误写成"审查完成"。

### 4. 留下结论

测试退出码、Agent marker 和已确定的产品边界共同写回 Review Note。结论 Sticky 在镜头里诞生:右键菜单选 Sticky note,逐字符打出 verdict(首行自动成为标题),Esc 收起编辑,再从 title strip 被真实拖动,在 Review 的水平中心附近触发 alignment guide 与吸附。

最后一块 Text tile 打出真实结论,镜头以所有 tile 的实际 frame 计算边界并拉远,不依赖写死的最终 zoom。

## 五、MCP 与 UIDriver 的分工

| 表面 | 在 tour 中负责 |
| --- | --- |
| Semantic MCP | Room / soundtrack、持久化 tile、layout、shortcuts、presentation、camera state、terminal runtime、读回结果。 |
| UIDriver / control socket | 右键菜单、Fun submenu、Rain 天气控制板(Heavy / 雷暴)、Text 与 Sticky 真打字、⌘-drag、Workspace / Web sheet、chrome 配乐药丸选歌、tile 内表格行点击(Files / Git)、Web 滚动、⌘数字键、Sticky 真拖拽。 |

这个分工是产品边界,不是实现偶然:MCP 表达 Agent 可以依赖的语义操作;UIDriver 只用于 tour 和 UI 证明,不暴露给 Agent。

完整 take 需要安装的 **Debug app**。Release app 有 MCP,但不会打开 `control.sock`,因此无法完成真打字、菜单和拖拽。`Scripts/run` 只更新 DerivedData;UIDriver 改完后必须把 Debug 产品覆盖到 `/Applications/Mosaic Debug.app`,并退出已经在跑的 Mosaic Debug,否则会在开场报 `Broken pipe`(旧 control server 接受连接后立刻关掉),或在开房段落报 `unknown command: control.click`。脚本默认按顺序查找:

1. `/Applications/Mosaic Debug.app`
2. `/Applications/Mosaic.app`

若同一台机器同时运行两份 Debug app,它们会争用同一 support-folder socket。脚本通过 Unix socket 的 peer PID 校验实际进程;socket 若属于 DerivedData 中的另一份 app,会在改动任何 canvas state 前停止并说明冲突。

一次只允许一个 `Scripts/tour` 进程驱动所选安装版。正式 take 开始后,脚本还会在每个可见变更的检查点核对当前 Room id;若用户从 sidebar 切走,或另一个 MCP 客户端打开了别的 Room,tour 会在下一个检查点停止,而不会跟随"当前 Room"连续写入。这个保护位于脚本侧,不是 app 内的原子锁;录制时不要同时操作 sidebar 或运行其他 Mosaic driver。

## 六、运行方式

先做预检。第一次会在录制前完成 Apple Music 授权请求:

```sh
Scripts/tour --preflight
```

查看结构或做快速回归:

```sh
Scripts/tour --list
Scripts/tour --smoke
```

录制正式 take:

```sh
Scripts/tour --countdown 8 --soundtrack-match "Voyages Thrupence"
```

常用变体:

```sh
Scripts/tour --speed 2 --no-music --agent none   # 安静排练
Scripts/tour --keep                              # 片尾留在 tour Room
Scripts/tour --adopt-room                        # 仅迁移旧的、可清空 tour Room
Scripts/tour --web-url https://example.com       # 换 Web 参考页
Scripts/tour --mute-typewriter --mute-clicks     # 只保留画面
Scripts/tour --no-lock                           # 排练:不锁,便于回到原来的 Room
```

`--soundtrack-id` 与 `--soundtrack-kind song|album|playlist` 可固定 catalog 项。未传 `--soundtrack-match` 时默认搜索 **Voyages Thrupence**;这首不必出现在 recently added 里。

默认 take 在最后一块「该休息了」之后进入 Mosaic Lock,并隐含 `--keep`。Lock 没有 MCP unlock,拍完必须用 Touch ID 或密码解锁;音乐与雨声会随 Lock 暂停。`--smoke` 与 `--no-lock` 不锁。

## 七、舞台与恢复

正常运行顺序:

1. 明确打开所选 `.app`。
2. 校验 MCP 与 control socket 的 peer PID。
3. 保存当前 Room、active Workspace、camera、background、selection 与 fullscreen presentation。
4. 校验并清空专用 tour Room。
5. 固定 soundtrack 选择、窗口尺寸与开场 camera。
6. 隐藏 Mosaic,开始倒计时。
7. 用 `open` + AppleScript `activate` 唤醒同一个安装版,并等到 control socket 再次回答 `ping`,形成开场镜头。
8. 先打出清晨 Text,再开始操作。
9. 除成功完成的 `--keep` / `--lock-ending` 外,恢复拍摄前状态;失败的 `--keep` 也会恢复。

`--preflight` 不改 canvas。`--smoke` 会完整走 UI,但自动关闭音乐、Agent、打字声和真实测试,改用确定性终端 marker;它仍只清空专用 tour Room。

当前 `mosaic_open_room` 在 Room 有 Workspace、但起始 `active_workspace_id` 为 `nil` 时会默认激活第一个 Workspace;MCP 暂时无法恢复"Room 行被选中、没有 active Workspace"这一种 sidebar 焦点。Room 内容、camera、selection、background 与 fullscreen 状态仍会恢复。

## 八、没有塞进主线的功能

"完整"指一个任务从开始到交接的完整闭环,不是把所有 tile kind 都点一次:

- Window Stream 依赖 Screen Recording 权限,会让可重复拍摄变脆;保留在 `Scripts/demo-video` 专项演示。
- White Noise 与 Apple Music 会争夺听觉焦点;主线只保留 Rain 视觉和 app soundtrack。
- PR Review recipe 是一键建房能力;本片需要观众看见空间逐渐形成,因此有意逐步搭建。
- 自动 findings 尚未实现,不进入镜头。
- Agent 的只读边界目前由 prompt 约束;正式拍摄应使用可信 CLI 配置。`swift test` 会正常写入 `MosaicPackage/.build`,但 tour 编排本身不改源文件。
- Mosaic Lock 是片尾的休息镜头。排练请加 `--no-lock`。

`Scripts/tour-cards`、`Scripts/demo-video` 与 `Scripts/demo-terminal-codex` 仍可用于各自的专项证明;它们不再是主产品 tour。

---

# 第三部分 · Hub story（2026-09-06，可拍，`--story hub`）

Workspace Hub v3 的讲解片。不比较、不先演病：tile 是自由的，很多时候它们却属于同一个主题
（几个 agent 修同一个项目的不同功能），Hub 让这种关联一眼可见、一拉即成。
运行表 `Scripts/tour --list --story hub`，约 84s + agent 浮动；take 1 实拍 110s。

| 段落 | 画面与动作 |
| --- | --- |
| Free tiles | 两个 Hub、六块 tile：三个 agent 做同一个 bug，只有 Login fix 连着 Hub。 |
| The wire | hover Hub → 右侧 + 手柄拖虚线到自由 tile → 待接入描边 → 松手成为成员，两次。 |
| On nothing | 拖线到空白处 → 类型菜单 → Shell，新 tile 落在松手点，已是成员。 |
| One circle | 拉远；hover 摘要行；agent A 收到 brief 后真实提问（BEL）→ 琥珀弧 + `1 waiting`。 |
| Around the hub | hover 左侧排列按钮 → Radial。放射前先撤掉常驻字幕，字幕 tile 也是障碍。 |
| Its color | 点 Hub → Inspector（`inspector.show`）→ Orange 色样 → Load Git Context。 |
| Fold, and back | Fold → 镜头移开 → `workspace.shortcut 1`（⌘⇧1 路径）飞回 → Unfold。 |

字幕（Text tile，逐字符真打）：

```text
Three agents on one bug. Each tile is free.
Pull the wire to a tile. Let go. It belongs.
Drop it on nothing. What you start is already inside.
One circle. Who's in, what it's on, who's waiting.
Arrange them around the hub.
Give it a color. Everything that belongs follows.
Fold it away. The sessions keep running.
One key, and it's back where it was.
```

## 与三条线 take 的差异

- **录制不再手动。** `--record [path]` 让 app 用 ScreenCaptureKit 录自己的窗口
  （`window.record` / `window.record.stop`，H.264，仅在画面变化时出帧，停机时补最后一帧）。
  score log 多一个 `record` 标记，`Scripts/tour-audio` 据此自动算 `--lead`，不再需要 `tour-cut`。
  开场的隐藏/浮现镜头因此不拍（窗口录制拍不到窗口出现）。
- 圆形 Hub 需要 Debug 圆形预览：tour 以 `-MosaicDebugWorkspaceRenderer harness -MosaicDebugCirclePreview`
  启动 app；已在跑的旧实例要先退出（`open --args` 只对新启动生效，控制面命令检查会直接拒绝旧二进制）。
- 驱动面新增 `hover`（tracking area 收不到合成事件）、`workspace.shortcut`（⌘⇧数字挂在本地监视器上）、
  `inspector.show`（工具栏项不在 contentView 里）；`control.click` 对 NSButton 改用 `performClick`，
  否则合成 mouseDown 会卡在 AppKit 的追踪循环里直到真实鼠标事件到来。
- 字幕落点必须离画面顶部足够远：右键落在工具栏上会弹出系统菜单并阻塞驱动。
- 配音默认中文（`tour-audio --voice -zh`），英文读法保留；配乐仍是 `tour-music.js`。

## 运行

```sh
Scripts/tour --story hub --preflight
Scripts/tour --story hub --smoke --stills            # 无 agent 快跑，验机器
Scripts/tour --story hub --record --stills --no-lock --keep --countdown 0
NODE_PATH=<node_modules> Scripts/tour-audio --score <score.json> --mux <film.mp4> --voice -zh
```

take 1 证据：[`Design/Redesign/mosaic-hub-take-20260906/`](../Design/Redesign/mosaic-hub-take-20260906/)。
