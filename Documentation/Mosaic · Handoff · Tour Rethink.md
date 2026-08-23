# Handoff · Tour Rethink(「三条线的下午」)

> **Session 2026-08-20.** 主 tour 方向已批:从 rain-check(单任务闭环)改为「三条线的下午」——痛点先行(Act 0 tabs)+ 注意力层作剧情引擎。设计定稿在
> [`Mosaic · Product Tour.md`](./Mosaic%20%C2%B7%20Product%20Tour.md) 第一部分。
> **本文是实现交接:没有任何代码已动工。** 下列 file:line 锚点核对于 2026-08-20 的 `attention` 分支。

**Branch:** `attention`(或从它切出)

**Read in order when resuming:** `AGENTS.md` → this file → Product Tour.md 第一部分 →
[`Mosaic · Handoff · Attention Layer.md`](./Mosaic%20%C2%B7%20Handoff%20%C2%B7%20Attention%20Layer.md)
的 Do not re-do 表(状态机制的既定事实,不要重推)。

裁剪原则贯穿实现:**每个入镜的功能,必须能写出它所回应的那一次打断。** 有人提议加镜头时,先问这个问题。

---

## 已核实的实现事实(写剧本、写代码前必读)

| 事实 | 依据 |
| --- | --- |
| 药丸**今天就能点**:`control.click id=waiting` 已有 alias,触发 `onJump` → `jumpNextWaiting`。⌥` 的按键路径反而不用做。 | `MosaicControl/UIDriver.swift:603`;`MosaicFeatures/MosaicRootViewController.swift`(`jumpNextWaiting`);`UIDriverTests` 已有 pill click 用例 |
| 现有 `key` 命令走 `window.sendEvent`,而 ⌥` / ⌥Tab / ⌥O / ⌘K 由 **NSEvent local monitor** 处理——直投不触发。且 `key` 只发 keyDown、无 keyUp/flagsChanged。**合成按键这条路不通。** | `UIDriver.swift`(key 命令实现)vs `MosaicRootViewController.swift`(addLocalMonitor) |
| ⌥Tab 单击 = 0.22s 内收到 keyUp 才是 bounce,否则进 walk/HUD;⌥O 点按锁定同样依赖 keyUp 时序。新命令必须带完整的 down/up 语义。 | `MosaicRootViewController.swift`(MRU tap window / overview tap-lock) |
| Debug 层直调 handler 有先例:`agentServer.demoCommandDragWorkspace` 闭包。新命令照此挂。 | `MosaicRootViewController.swift:217` |
| 点药丸 / ⌥` **落地即清** waiting(jump 内部调 `attention.focus`)——琥珀点到达瞬间灭。剧本不要写「回复后才回蓝」。 | `MosaicRootViewController.swift`(jumpNextWaiting)→ `MosaicCanvas/TileAttentionStore.swift`(focus) |
| running 点是房间 tint 的 **accent 色**,不是固定蓝。剧本与字幕不要写死颜色。 | `MosaicCanvas/TileAttentionDot.swift` |
| succeeded/failed 聚焦即清、5 分钟衰减。绿点 tile 在镜头里**只入画、不 focus**。 | `TileAttentionStore.swift`(decay / clear-on-focus) |
| zoom < 0.35 或 tile 屏高 < 48px → **非聚焦**终端降为 thumbnail:正文空白、tag 隐藏、只剩状态点。聚焦 tile 任何 zoom 都保持 live(`isFocused` 先判)——跳转落地后的目标 tile 因此在远景也可读。极远景**通览**只能出现在 ⌥O 总览里(glance 卡是 screen-space)。 | `MosaicCore/CanvasModels.swift:281,286`;`MosaicCanvas/TerminalNodeView.swift` |
| agent tile 只跑裸命令(`claude` / `codex` / `grok`),**不自动注入 Mosaic MCP shim**。agent 自报状态要求录制机的 CLI 配好 shim。 | `MosaicCore/AgentTool.swift:16`(`command = rawValue`) |
| agent tile 变绿的唯一途径是 **session 进程退出**(REPL 提示符永远算 running)。brief 必须要求「完成后退出会话」,绿点才真实。 | Attention Layer handoff(Succeeded / failed 行、Grok REPL 行) |
| `mosaic_set_tile_status` 对任何 MCP 会话开放,无「只能报自己」限制,但要求目标是**当前 loaded canvas 上的** process tile(`requireTerminalNode`)。单房 v1 的脚本代报兜底可行;跨房代报得先 `mosaic_open_room` 或放宽校验。 | `MosaicFeatures/Agent/MosaicAgentServer.swift:2177`(requireTerminalNode) |
| 跨房 ⌥` app 侧已 ship(waitingJump `.elsewhere` → `tileSelected`);`require_room` 是 tour 脚本自身的守卫。v2 跨房变体无需 app 改动。 | `MosaicRootViewController.swift`;`Scripts/tour`(require_room) |
| 开场预建三条线被现有机器允许(staging → hide → 倒计时 → activate → take;`--reuse-room` + reset)。 | `Scripts/tour`(record_take 流程) |
| `mosaic_read_canvas` 在 process tile 上带 `status` / `status_note`,可作脚本轮询时机的语义来源,替代猜 sleep。 | `MosaicAgentServer.swift`(read_canvas) |

---

## 阶段

### T0 · UIDriver 新命令(app 侧,Swift)

新命令挂在 **control socket 面**(ControlServer / UIDriver),**不进 MCP**。注意:该面今天是静态 enum + 手势合成,没有直调 root VC 的管道——需要先新建一条 ControlCommand → root VC 的 hook 通道。闭包模式可参照 `demoCommandDragWorkspace`(`MosaicRootViewController.swift:217`),但那个先例挂在 MCP agent server 上(DEBUG 工具 `mosaic_demo_command_drag_workspace`,`MosaicAgentServer.swift`)——**表面选错了,不要照抄**:camera / overview / MRU 不得出现在 agent 可见的 MCP 面,哪怕 DEBUG-only;demo drag workspace 是历史特例,不是许可。不合成按键:

| 命令 | 行为 | 对应 handler |
| --- | --- | --- |
| `overview.peek {seconds}` | 进总览、按住指定时长、还原快照 viewport(对应 ⌥O hold-peek) | overview enter/exit |
| `overview.toggle` | 点按锁定 / 再次还原(片中「点失败卡片飞过去」走总览自身的 click,已可拍) | overview toggle |
| `focus.bounce` | ⌥Tab 单击语义:交换栈顶两项并滑翔 | MRU bounce |

验收:`UIDriverTests` 各加用例;`ping` 的 commands 列表带新命令(脚本靠它拒绝旧二进制)。walk/HUD(按住 Option 连按 Tab)**不做**——主线用不到,裁剪原则同样约束驱动面。

> **T0 已落地(2026-08-21,branch `tour-rethink`)。** hook 通道 = `ControlCommand.ChordDriver`
> (`MosaicControl/ControlCommand.swift`):三个闭包由 app 在启动时装配
> (`Mosaic/MosaicApplicationDelegate.swift`,与 ControlServer 同一 `#if DEBUG` 块),
> 调 root VC 的 `driverOverviewPeek(seconds:)` / `driverOverviewToggle()` /
> `driverFocusBounce()`(`MosaicRootViewController.swift`,`#if DEBUG`)——它们复用
> 快捷键同一条 handler 路径与 gate(`canToggleOverview` / `canSwitchFocus`),并阻塞到
> 相机落定才回包。peek 的 hold 钳制在 0–10s;driver 未装配回 "not installed"、gate
> 不满足回 "unavailable",都区别于 unknown command。`UIDriverTests` 增 7 例,MCP 面未动。

### T1 · tour 脚本改版(Python,`Scripts/tour`)

- 新运行表落地为 `--story three-strands`(默认);rain-check 保留为 `--story rain-check`。**可直接共用的是机器层**:Director / Camera / ownership(`claim_tour_room` 等)/ TourSound。`record_take` 与 `finish_story` 是 rain-check 剧情硬编码(固定分镜、写死的 verdict 文案与 tile 引用)——先抽出 story 框架(每个 story 一个运行表函数,verdict 文案参数化),两个故事再各自落位。
- `REQUIRED_TOOLS` 加 `mosaic_set_tile_status`;时机判定改为轮询 `mosaic_read_canvas` 的 per-tile `status`。
- **Act 0 tmux 机器**:宿主侧 `subprocess` 驱动 `tmux new-session / select-window`;tile 跑 `tmux attach`。三个窗口:`refactor`(短真 claude 任务)、`upgrade`(真实脚本,做完可见工作后 `read` 阻塞 + `printf '\a'`)、`release`(真实聚焦 `swift test`)。转场时 `mosaic_delete_tile` 收走 prop。
- **测试在 take 内启动**(镜头在 A/C 线时经 `mosaic_send_terminal_input` 发出),时间轴由此对表 glance 段;沿用 `__MOSAIC_TEST_EXIT` marker harness。
- **Two asks 的等位模式**:镜头停在 C/会议 note 的持机段落内轮询两个 agent 的 `waiting`;超时按三层保险降级(见 T2),Review note 写明降级,不假装。
- preflight 增项:`command -v tmux`;构图校验——三线全景所需 zoom ≥ 0.35 且最小 tile 屏高 ≥ 48px,不满足即报错。
- 房间 ownership 文件换名(不再是 `rain-check-tour-rooms.json` 专属语义,或加 story 字段),`--adopt-room` 语义不变。

> **T1 已落地(2026-08-21,branch `tour-rethink`),待真机 smoke。** `Scripts/tour --story three-strands`
> 为默认,rain-check 原路保留为 `--story rain-check`。机器层(Director / Camera / ownership /
> TourSound+bell / MCPSession / Control)共用;三条线运行表在 `record_three_strands_take`,
> 布景在 `stage_three_strands`(三 workspace 语义预建 + 构图校验 zoom≥0.35 / tile≥48px +
> 两个真 agent session 预热)。Act 0 = `TmuxStage`(专用 `-L mosaic-tour` server,
> `bell-action none` + `monitor-bell on`:铃标只亮在状态栏,不惊动 Mosaic 注意力层;
> 三窗口命令在开拍瞬间 send-keys 启动)。brief 在 Act 0 持机段经 MCP 终端输入离屏发出
> (`Scripts/agent-brief-strand-{a,b}.md`,单行折叠;v0 草稿,T2 定稿),防止 ask 提前把药丸带上镜。
> 时机判定 = 轮询 `read_canvas` per-tile `status`;waiting 超时走脚本代报(层③)并写进
> Review note 的 `[degraded]` 行。跳最旧落地的判定 = 「谁的 waiting 被清了」(落地即清)。
> glance 卡点击 = 总览态下对 tile world 中心发 `click {worldX,worldY}`(canvas 自身的 pick 路径)。
> ownership 迁移:新文件 `tour-rooms.json`(带 story 字段),旧 `rain-check-tour-rooms.json`
> 只读兜底。**遗留**:`--release-filter` 默认 MusicAppPlaybackTests(通过=绿,失败 fixture
> 选题仍开放);真机 smoke 需先重建并替换 /Applications/Mosaic Debug.app(T0 命令是 ping 门槛)。

### T2 · agent brief 与 waiting 信号

- 新 brief(参照 `Scripts/agent-tour-brief.md` 的占位符模式):两个 agent 各领真实小任务,要求「动手前 `mosaic_set_tile_status`(tile id 由脚本填入 brief)置 waiting 并提出确认问题;收到回复后继续;**任务完成后退出会话**」——不退出就永远不变绿(REPL 提示符算 running)。禁改仓库源文件的边界沿用 rain-check 的 prompt 约束。
- **三层保险**:① brief + MCP shim 自报;② 实测 claude/codex 的 BEL(BEL → `MosaicTerminalView.bell` 已通;实测结果**顺手关闭注意力层 Handoff 的 Q2**,把结论写回那份文档);③ 脚本代报 `mosaic_set_tile_status` 兜底,take 日志与 Review note 注明。
- 失败 beat 的 fixture:预备一个聚焦测试目标,真实执行、确定性失败(候选:fixture 分支或专用 fixture 测试;定题时记入 Product Tour.md 第一部分)。真实执行是底线,选题公开在文档里。

> **T2 已落地(2026-08-21,branch `tour-rethink`)。**
> ① **Brief 定稿**:`Scripts/agent-brief-strand-{a,b}.md`(A 写 `.tour/strand-a-notes.md`
> 供 diff tile 滚动、结论以 "A:" 行写回 Review note;B 纯只读;两份都要求
> ask 前置 waiting、答后完成、**完成即退出会话**;MCP 不可用时改为提问同帧打 `\a`)。
> 脚本 Collect 改为**追加**Review note,agent 写回的行存活。
> ② **BEL 实测关闭 Q2**(结论在注意力层 Handoff):claude/grok 都在**启动期**响铃
> (2/3 声),提问与回复完成时刻**未观测到** BEL——原生 BEL 反向覆盖。因此层②只保留
> brief-instructed `\a`(无需 shim 即可用);脚本在布景后与开拍前各做一次
> `mosaic_set_tile_status clear` 清扫启动铃噪声,防止药丸提前上镜。
> ③ **Fixture 定题**:分支 `tour/fixture-release`(f0607af)——`TileFocusMRU.record`
> 被「优化」掉全量去重,`TileFocusMRUTests.recordingAnOlderTileMovesItToTheFront`
> 真实失败(已在 worktree 验证,退出码非零)。Release 线在持久 worktree
> (App Support/`tour-fixture`)跑该套件,preflight/布景预热构建;
> `--release-filter` 默认 `TileFocusMRUTests`,`--no-fixture` 退回工作树(降级注明)。
> 分支永不合并。**遗留**:codex 未装、grok 的 ask 时刻未测(探针进不了其 TUI prompt);
> 真机 smoke 仍待重建安装 Debug app。

### T3 · 性能与像素验收

- feature inventory 要求的 **0 / 5 / 10 个 live terminal** 基准借此补上;三线 + diff + tmux 同屏是本片的常态负载。
- **1080p 试渲是 take 验收项**:逐帧检查每句字幕、状态点、药丸、glance 卡的可读性。字幕排版预案(每段专属 caption tile 的世界坐标与字号)写进运行表,不留到剪辑时发现。

> **T3 工具已落地(2026-08-21,branch `tour-rethink`);执行在录制机上进行。**
> 新增:control 面 `window.shot {path}`(DEBUG,`cacheDisplay` 存 PNG,自渲染像素、
> 无需录屏权限;rain 的 Metal 层可能拍平,不影响字幕/状态点/药丸/卡片的判读);
> `Scripts/tour --bench`(0→5→10 个真实滚动终端,每相位:相机四段滑翔 + 8s 稳态,
> 采样 Mosaic 进程 %cpu/rss,每相位存一张 still,报告写到 `$TMPDIR/mosaic-tour-bench-*/report.md`;
> Instruments 仍是深查工具,报告里注明);`Scripts/tour --stills [dir]`(每个 act 与每句
> caption 落定后各存一帧,take 结束补一帧 final——1080p 验收就翻这套图)。
>
> **录制机 runbook(按序):**
> 1. 前置:`brew install tmux`;claude CLI 已登录(可选:配好 Mosaic MCP shim,层①才有);
>    checkout `tour-rethink` 并 `git fetch origin`(fixture 分支本地不存在时,脚本会自动从 `origin/tour/fixture-release` 建出 worktree)。
> 2. 构建安装:Xcode Debug 构建 → 替换 `/Applications/Mosaic Debug.app`,退出旧实例。
> 3. `Scripts/tour --preflight`——校验 socket/命令/工具/tmux/agent 对,并创建+预热
>    fixture worktree(首次构建几分钟)。preflight 与 take 现在都**阻塞等它编译完**
>    (`await_fixture_build`,每 15s 报一次进度),不再后台放着就开拍。
> 4. `Scripts/tour --bench`——基准报告存档(0/5/10 相位)。
> 5. `Scripts/tour --smoke`——全链路快跑(无 agent、假测试标记,验机器不验剧情)。
> 6. 试渲:`Scripts/tour --stills`(真 take,同时逐拍存帧)。**不要再传 --width/--height**:
>    1920 在 1728 宽的屏上会被夹回去,take 3/4 就是这样出成 1.59:1 与 1.60:1 的。
>    脚本现在自己问屏幕有多大、取能放下的最大 16:9(本机 1728×972)、再量一次实际画布并
>    按误差修正;若 Mosaic 处于 macOS 全屏(setFrame 被忽略),它会在倒计时前明说。
>    stills 现在经 ScreenCaptureKit 截合成像素(终端/Metal 所见即所得);首次会弹
>    Screen Recording 授权,给 Mosaic Debug 授权后重跑——仍是平板黑块说明权限没给,
>    此时自动退回 cacheDisplay(终端会黑块/镜像,是伪影不是渲染问题)。
> 7. **逐帧验收清单**(翻 stills 目录):每句 caption 完整入画、无被 tile 遮挡;
>    Act 0 的 tmux 状态栏铃标可辨;琥珀点/accent 点在各自 zoom 下可辨;药丸文字可读、
>    计数变化帧存在;glance 卡名称与状态行可读、红卡可辨;sticky 与 Review note 文字可读;
>    发现排版问题改 `TS_FRAMES` 的世界坐标(注释里有各拍相机 zoom 依据),不改剪辑。
> 8. 基准若要深查:Instruments 挂 `Mosaic Debug`,按 inventory 第 7 条跑拖拽/缩放/
>    Core Animation/卡顿,结论补回 Campus Feature Inventory。
> 9. 裁头尾:`Scripts/tour-cut <录像>`。录制是手动开的,片头总带着操作者摸到录制键
>    那几秒。score log 现在在 Mosaic 上前台的瞬间打一个 `roll` 事件,并用 `clock` 块
>    把 events 的 monotonic 钉到墙钟(= 录像 `creation_time` 所在的钟),两者相减就是
>    切点。默认从 `$TMPDIR` 取最新的 score log 与 stills;stills 只用来复核——抽 5 张
>    跨全片的帧去匹配,取漂移中位数,偏差超过 2s 就报警(单张会栽在静止段:take 3 的
>    release 线卡锁 90 秒,那一段每一帧都同样匹配)。默认 stream copy,不重编码,
>    片头落在目标之前的关键帧上,宁可多留不肯切进正片;`--reencode` 换逐帧精确,
>    `--dry-run` 只打时间码。

> **take 3 验收(2026-08-21 20:03)与随后的修复。** 证据在
> [`Design/Redesign/mosaic-three-strands-take-20260821-2003/`](../Design/Redesign/mosaic-three-strands-take-20260821-2003/)
> (25 张 stills + `score.json` + 逐帧 README)。机器层过了:ScreenCaptureKit 拍到真实
> 合成像素(含锁屏 Metal 雨)、tmux 铃真的亮、Act 0 转折提前到 48.9s、strand B 整条
> brief 跑通。修掉的三条:
> ① **fixture 冷构建**——worktree 开拍瞬间才建,首次构建跑了 3 分钟,镜头里的
> `swift test` 排在这把 SwiftPM 锁后面等了约 100 秒。现在 `warm_fixture_build` 返回
> 进程、`await_fixture_build` 在倒计时前阻塞;Act 0 的 release 窗口同时澄清为**纯道具**
> (跑工作树,绝不碰 fixture 的 `.build`),filter 改用 `--release-filter`,不再是
> rain-check 遗留的 `MusicAppPlaybackTests`。
> ② **药丸剧透 Act 0**——brief 从「switch to release」挪到 Act 0 最末、转折之前,
> 让 agent 约 9s 的提问延迟落进 The strands。
> ③ **exit 码显示不一致**——`TerminalNodeView.processTerminated` 现在走
> `TileAttentionStore.normalizedExitCode`,tile 不再写 "exited (256)" 而 glance 卡写
> "exit 1"。
> ④ **撤销卡片压在转折上**(复查时才发现,第一遍漏了):删 tile 会弹 "Deleted … Undo"
> 卡片,停留 6 秒(`undoToastDuration`),而转折一次删三块(tabs 道具 + 两句 Act 0 字幕)
> —— 录像里 `Deleted "Which one was waiting? For how long?"` 从第 40 秒挂到 47 秒之后,
> 横跨整个 The turn。新增 DEBUG control 命令 `toast.dismiss`(挂在既有 `ChordDriver`
> 通道上的第四个闭包,MCP 面未动),脚本侧 `strike_scenery` 删完顺手收掉卡片;
> `toast.dismiss` 进了必需命令集,旧 Debug 构建会被直接拒。
> ⑤ **药丸点击是竞态**——`control.click id=waiting` 靠 accessibility label 找控件,
> 而每个 waiting tile 的状态点 label 也是 "Waiting"(`TileAttentionDot`)。药丸没挂上去
> 就点会落在状态点上,静默失败。现在改成最多点三次、每次确认是否真有 waiting 被清掉。
> 值得在 app 侧根治:driver alias 不该能匹配到布景。
> ⑥ **stills**:完全相同的重复帧会被丢掉并复用编号;`hold_peek` 改为在按住期间用第二条
> 连接抢一帧(`during-hold-peek`),take 4 就能回答上面那个 peek 到底出不出 glance 卡的问题。
> ⑦ 构图校验会在窗口不是 16:9 时告警(take 3 是 3456×2168 全屏拍的)。
>
> **仍未修(要决定,不要默默改):** 进程退出后 tile 会 `detachTerminal` 并整块换成
> empty state,失败输出当场消失——收尾镜头因此落在空 tile 上。留住 scrollback 会碰
> session 回收那条既定路径(见 `TerminalNodeView.swift` 的 `.live` 分支注释),值得单独
> 定夺。其余排版类问题(caption 压工具栏/堆到片尾、房间默认空 workspace 占据画面正中、
> Collect 没写进 Review note、hold-peek 与锁定总览渲染不一致、未按 1920×1080 拍、
> stills 有重复帧且拍不到 hold-peek)清单在那份 README 里。

---

## 已决定

- 失败 beat 必拍;做法是「真实执行、选定会失败的目标」(与 rain-check 选定 MusicKit 场景同一种选题纪律)。
- Act 0 窗口名与三条线 Workspace 名押韵(同一种工作),字幕不声明「同一批进程」——它们不是。
- ⌘K 不入主线(单房三线场景里它不回应新的打断)。驱动面也不做。
- 单 Room v1;跨房 ⌥` 是 v2 变体(跳转 app 侧已 ship,只动脚本守卫;但跨房**代报状态**受 loaded-canvas 校验限制,见事实表)。
- 总览两次入镜分工:第一次 hold-peek(真 glance),第二次点按锁定(才能点卡片——peek 期间点击行为未定义)。
- soundtrack 降为布景;雨、地板、建房、配乐 picker 段落删除。
- rain-check 不删,降级为 `--story rain-check`。

## Open questions

- ~~Q2(注意力层 Handoff):claude / codex / grok 的 BEL 覆盖率实测~~——已关(2026-08-21,结论在注意力层 Handoff;codex 与 grok 的 ask 时刻仍是空白,不阻塞)。
- ~~失败 fixture 的具体选题~~——已定:`tour/fixture-release` 上的 `TileFocusMRUTests`(见 T2 落地注)。
- ~~Act 0 `refactor` 窗口成分~~——按三窗口拍(2026-08-21 拍板);若试渲拍不出层次再裁。
- 新片片名/story id 定名(暂用 `three-strands`)。

## Do not

- 不合成按键去触发 local-monitor 快捷键(`window.sendEvent` 到不了)。走 Debug hook 直调。
- 不给 agent 暴露任何 driver 命令或 camera/overview/MRU/palette 工具(注意力层 Handoff 的既定边界)。
- 不摆拍任何状态:waiting 必须来自 BEL / `mosaic_set_tile_status` / 真实 stdin 阻塞;失败必须来自真实退出码。
- 不在镜头里 focus succeeded/failed tile,除非剧情就是要清掉它。
- 不在 zoom < 0.35 拍**非聚焦** tile 的终端正文(空白 thumbnail;聚焦 tile 例外,任何 zoom 都 live);极远景通览只在 ⌥O 总览里。
- 不按功能覆盖率验收镜头;不因「某表面 ship 了」给它加戏。
- 不声称 Act 0 的 tmux 进程搬进了画布。
