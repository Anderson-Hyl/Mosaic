# Mosaic · Product Tour

`Scripts/tour` 是当前主产品 tour。它不再逐项介绍工具，而是用一个完整任务讲清 Mosaic：一位程序员在下雨的周末清晨，打开应用，整理昨天合并的 MusicKit 改动，运行测试、邀请 Agent 复核，并把结论留在原处。

这是一支约 2 分 30 秒的无旁白短片。所有叙事都发生在真实 Text tile 中；所有结果都来自当次运行，测试失败或 Agent 超时时不会被写成成功。

---

## 一、核心命题

**Room 保存工作的氛围，Workspace 保存任务的边界，tile 保存完成任务所需的上下文。**

功能只在任务需要时出现：

- 清晨下雨，所以开场白刚落，画布上就出现 Rain tile，并在镜头里被拨到 Heavy、点亮雷暴。
- 需要进入工作状态，所以给 Room 绑定 Apple Music soundtrack。
- 需要审查合并，所以画出一个 Workspace。
- 需要证据，所以加入 Note、Files、Git、Terminal、Agent 和 Web。
- 需要继续工作，所以这些资源同时运行，而不是轮流替换窗口。
- 需要交接，所以真实结果写回 Note 与 Sticky，Room 留下完整空间记忆。

主线不声称 Agent 会自动生成 findings；当前 findings 自动化尚未实现。脚本要求 Agent 只读审查，并根据真实终端输出更新结论。这个约束来自 prompt，tour 不会替外部 CLI 强制只读 sandbox。

---

## 二、运行表

| 时间 | 段落 | 画面与动作 |
| --- | --- | --- |
| 0–5s | Open | Mosaic 被激活，停在当时已经打开的 Room。 |
| 5–27s | Morning | 清晨字幕落下，Rain tile 立即出现；镜头里点 Heavy、点亮雷暴，再写今早的计划。 |
| 27–35s | Floor | 打开左上角 Canvas 控件，把地板从 grid 换成 dots，再收起卡片。 |
| 35–51s | Room | 侧栏 + 打开 New Room sheet，建好工作用的房间并进去；暴雨和字幕留在原来的房间，新房间同样是点阵地板。 |
| 43–65s | Soundtrack | Text 问 How about some music?；UIDriver 点开右上角 Room Settings，搜索/点选，再 Save。 |
| 65–77s | Place | 真实 ⌘-drag 画出 Workspace，在 sheet 中输入 `MusicKit release check`。 |
| 77–101s | Gather | Review、Files、Git、Focused tests、Reviewer、MusicKit docs 逐步到位。 |
| 101–109s | Arrange | 原本略有重叠的工作材料切换为 `grid3x2`。 |
| 109–139s | Work | 真实运行聚焦测试；Agent 同时进行只读复核。 |
| 139–161s | Inspect | 全屏走查证据并上手：滚动 MusicKit docs、点开 README、选中一条提交。 |
| 161–181s | Verdict | 测试与 Agent 的真实状态写回 Review；Sticky 在镜头里从菜单创建、逐字打出，再拖动吸附。 |
| 181–191s | Close | 片尾 Text 打出结论，镜头拉远收下整个 Room。 |
| 191–203s | Rest | 「该休息了」打进最后一块 Text，然后 Mosaic Lock。 |

Agent 或编译时间会让实际片长浮动。`Scripts/tour --list` 输出当前脚本中的准确 running order。

---

## 三、Text 文案

所有文案都通过 UIDriver 向真实 responder chain 逐字符输入，不是 MCP 连续改写内容。

```text
Saturday, 6:42 AM ☕️
Rain on the window. Easy morning.

One small thing before breakfast:
check yesterday's MusicKit merge 🎵

How about some music? 🎧
This room can keep a song.

Source, history, tests, context —
all sitting with the work ✨

That's enough for one morning 🌧
The room will keep it. Time to rest.
```

片尾根据结果三选一：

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

打字期间，脚本用 Python 标准库实时合成短 WAV：每个非空格字符是一下短促的打字机敲击（回车稍重）。菜单、Room 按钮、表格行和 Save 另外有一下短促的鼠标点击。`--mute-typewriter` 与 `--mute-clicks` 可分别静音。

---

## 四、任务闭环

### 1. 建立场景

默认 take 先在**当前已经打开的 Room**里打出清晨字幕，紧接着从 Fun 菜单落下 Rain tile，并点它自己的天气控制板：Heavy → 雷暴；然后写下今早的计划。再镜头建房：侧栏 **+** → New Room sheet → 打出房间名和仓库路径 → **Create** → 点开新房间。暴雨和两块字幕留在原来的房间里，所以切换瞬间画布明显一次清空；Settings / Workspace 之后都发生在新 Room。脚本在切换后还会用 `canvas.tiles` 校验画布视图确实清空，避免把旧房间误拍成新房间。`--reuse-room` 和 `--smoke` 跳过建房 UI。

房间 id 和目录记入 `~/Library/Application Support/<Mosaic>/rain-check-tour-rooms.json`；以后只有 id、名称和目录同时匹配才会被当成可清空的 tour Room。一个恰好同名、同目录但未被脚本认领的 Room 仍会被拒绝。

从旧版 tour 迁移已存在的专用 Room 时，只能显式运行一次 `--adopt-room`。这个参数表示“我确认它是可清空的巡演 Room”，不能用于普通工作 Room。

开场 Text 与 Rain 是 free tiles。Soundtrack 默认搜索 **Voyages Thrupence**（可用 `--soundtrack-match` 改）；Voyages 是专辑，脚本按专辑处理，停在默认的 Albums 分区搜索，不再误切到 Songs 后被分区过滤清空结果。然后 **UIDriver 打开 Room Settings**：点右上角房间药丸 → 搜索 → 点选一行（点标题，不点封面）→ 等 status 变成 Selected → Save。点行只是草稿；Save 之前 resolve 没完成就不会写入 Room。MusicKit 解析在 app 内有 10 秒超时：超时会提示、清掉失去意义的选中行，脚本因此可以重点一次同一行重试，而不是停在一张永远等不到 Selected 的表上。

Soundtrack 是 Room 属性，由进程内 `ApplicationMusicPlayer` 播放，不创建 music tile，也不把 Music.app 拉到前台。列表加载失败时脚本会警告并回退到 `mosaic_set_room_soundtrack`，避免整条 take 停在空表上。`--no-music` 仍会打开 Settings 看一眼，然后 Cancel。

### 2. 画出任务边界

Workspace 通过 UIDriver 的真实 Command-drag 创建。脚本随后在 Workspace 内加入六个 layout-slot tiles：

| 位置 | Tile | 用途 |
| --- | --- | --- |
| 左上 | Review Note | 初始清单与最后结论。 |
| 中上 | Files | 浏览当前仓库。 |
| 右上 | Git | 本地 diff 与提交历史。 |
| 左下 | Focused tests | 运行 `MusicAppPlaybackTests`。 |
| 中下 | Codex / Claude / Grok | 只读检查播放边界与风险。 |
| 右下 | MusicKit docs | 一步绑定公开的 Apple 文档。 |

Files 与 Web 使用 UIDriver 打开真实菜单和 sheet；其余 durable state 通过 MCP 建立。完成后一次切换 `grid3x2`，让布局变化本身成为一个清楚的镜头。

### 3. 做真实工作

测试终端运行：

```sh
swift test --package-path MosaicPackage --filter MusicAppPlaybackTests
```

脚本在命令结束时打印私有 marker，并从 Terminal 的可见 screen text 读取退出码；marker 未出现时，结论会写成 `RESULT NOT CAPTURED`，不会猜测测试仍在运行或已经失败。Agent prompt 只允许读取两个文件并明确禁止编辑：

```text
MosaicPackage/Sources/MosaicFeatures/MusicAppPlayback.swift
Documentation/Mosaic · Handoff · Room Soundtrack.md
```

Agent 的完成 token 不会以字面量出现在输入 prompt 中，因此终端回显不会制造假完成。如果 Agent 不存在或未进入输入状态，tour 继续运行，Review 与 Sticky 会写明 Git context fallback；如果 Agent 已接收任务但超时，最终 verdict 会保持 `REVIEW STILL RUNNING`。它不会把“启动了 Agent”误写成“审查完成”。

### 4. 留下结论

测试退出码、Agent marker 和已确定的产品边界共同写回 Review Note。结论 Sticky 在镜头里诞生：右键菜单选 Sticky note，逐字符打出 verdict（首行自动成为标题），Esc 收起编辑，再从 title strip 被真实拖动，在 Review 的水平中心附近触发 alignment guide 与吸附。

最后一块 Text tile 打出真实结论，镜头以所有 tile 的实际 frame 计算边界并拉远，不依赖写死的最终 zoom。

---

## 五、MCP 与 UIDriver 的分工

| 表面 | 在 tour 中负责 |
| --- | --- |
| Semantic MCP | Room / soundtrack、持久化 tile、layout、shortcuts、presentation、camera state、terminal runtime、读回结果。 |
| UIDriver / control socket | 右键菜单、Fun submenu、Rain 天气控制板（Heavy / 雷暴）、Text 与 Sticky 真打字、⌘-drag、Workspace / Web sheet、Room Settings 选歌、tile 内表格行点击（Files / Git）、Web 滚动、⌘数字键、Sticky 真拖拽。 |

这个分工是产品边界，不是实现偶然：MCP 表达 Agent 可以依赖的语义操作；UIDriver 只用于 tour 和 UI 证明，不暴露给 Agent。

完整 take 需要安装的 **Debug app**。Release app 有 MCP，但不会打开 `control.sock`，因此无法完成真打字、菜单和拖拽。`Scripts/run` 只更新 DerivedData；UIDriver 改完后必须把 Debug 产品覆盖到 `/Applications/Mosaic Debug.app`，并退出已经在跑的 Mosaic Debug，否则会在开场报 `Broken pipe`（旧 control server 接受连接后立刻关掉），或在开房段落报 `unknown command: control.click`。脚本默认按顺序查找：

1. `/Applications/Mosaic Debug.app`
2. `/Applications/Mosaic.app`

若同一台机器同时运行两份 Debug app，它们会争用同一 support-folder socket。脚本通过 Unix socket 的 peer PID 校验实际进程；socket 若属于 DerivedData 中的另一份 app，会在改动任何 canvas state 前停止并说明冲突。

一次只允许一个 `Scripts/tour` 进程驱动所选安装版。正式 take 开始后，脚本还会在每个可见变更的检查点核对当前 Room id；若用户从 sidebar 切走，或另一个 MCP 客户端打开了别的 Room，tour 会在下一个检查点停止，而不会跟随“当前 Room”连续写入。这个保护位于脚本侧，不是 app 内的原子锁；录制时不要同时操作 sidebar 或运行其他 Mosaic driver。

---

## 六、运行方式

先做预检。第一次会在录制前完成 Apple Music 授权请求：

```sh
Scripts/tour --preflight
```

查看结构或做快速回归：

```sh
Scripts/tour --list
Scripts/tour --smoke
```

录制正式 take：

```sh
Scripts/tour --countdown 8 --soundtrack-match "Voyages Thrupence"
```

常用变体：

```sh
Scripts/tour --speed 2 --no-music --agent none   # 安静排练
Scripts/tour --keep                              # 片尾留在 tour Room
Scripts/tour --adopt-room                        # 仅迁移旧的、可清空 tour Room
Scripts/tour --web-url https://example.com       # 换 Web 参考页
Scripts/tour --mute-typewriter --mute-clicks     # 只保留画面
Scripts/tour --no-lock                           # 排练：不锁，便于回到原来的 Room
```

`--soundtrack-id` 与 `--soundtrack-kind song|album|playlist` 可固定 catalog 项。未传 `--soundtrack-match` 时默认搜索 **Voyages Thrupence**；这首不必出现在 recently added 里。

默认 take 在最后一块「该休息了」之后进入 Mosaic Lock，并隐含 `--keep`。Lock 没有 MCP unlock，拍完必须用 Touch ID 或密码解锁；音乐与雨声会随 Lock 暂停。`--smoke` 与 `--no-lock` 不锁。

---

## 七、舞台与恢复

正常运行顺序：

1. 明确打开所选 `.app`。
2. 校验 MCP 与 control socket 的 peer PID。
3. 保存当前 Room、active Workspace、camera、background、selection 与 fullscreen presentation。
4. 校验并清空专用 tour Room。
5. 固定 soundtrack 选择、窗口尺寸与开场 camera。
6. 隐藏 Mosaic，开始倒计时。
7. 用 `open` + AppleScript `activate` 唤醒同一个安装版，并等到 control socket 再次回答 `ping`，形成开场镜头。
8. 先打出清晨 Text，再开始操作。
9. 除成功完成的 `--keep` / `--lock-ending` 外，恢复拍摄前状态；失败的 `--keep` 也会恢复。

`--preflight` 不改 canvas。`--smoke` 会完整走 UI，但自动关闭音乐、Agent、打字声和真实测试，改用确定性终端 marker；它仍只清空专用 tour Room。

当前 `mosaic_open_room` 在 Room 有 Workspace、但起始 `active_workspace_id` 为 `nil` 时会默认激活第一个 Workspace；MCP 暂时无法恢复“Room 行被选中、没有 active Workspace”这一种 sidebar 焦点。Room 内容、camera、selection、background 与 fullscreen 状态仍会恢复。

---

## 八、没有塞进主线的功能

“完整”指一个任务从开始到交接的完整闭环，不是把所有 tile kind 都点一次：

- Window Stream 依赖 Screen Recording 权限，会让可重复拍摄变脆；保留在 `Scripts/demo-video` 专项演示。
- White Noise 与 Apple Music 会争夺听觉焦点；主线只保留 Rain 视觉和 Room soundtrack。
- PR Review recipe 是一键建房能力；本片需要观众看见空间逐渐形成，因此有意逐步搭建。
- 自动 findings 尚未实现，不进入镜头。
- Agent 的只读边界目前由 prompt 约束；正式拍摄应使用可信 CLI 配置。`swift test` 会正常写入 `MosaicPackage/.build`，但 tour 编排本身不改源文件。
- Mosaic Lock 是片尾的休息镜头。排练请加 `--no-lock`。

`Scripts/tour-cards`、`Scripts/demo-video` 与 `Scripts/demo-terminal-codex` 仍可用于各自的专项证明；它们不再是主产品 tour。
