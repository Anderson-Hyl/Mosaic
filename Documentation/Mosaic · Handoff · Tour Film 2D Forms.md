# Handoff · Tour film 2D forms + guitar-drum preview

> **片尾完成 · Closing v7：** 用户认可 v6，继续完成最终收尾。
> [`closing-v7`](../Design/Redesign/tour-film-muse/closing-v7/README.md) 保留前 45 秒画面，
> 从原笔记连续拉远，三块工作面板收回开场 mark，落在 `Mosaic / A canvas for coding agents.`。
> 完整 49.7 秒，片尾预览 7.7 秒（含上下文）；最终品牌画面完整停留约 2 秒。
> 现有音乐复用一小节并淡出；鼓点进入与 BEL 时间保留。最新整片是 `mosaic-tour-v7.mp4`。

> **操作清晰度 · Clear Actions v6：** 用户指出 v5 中间镜头过短，直接切换无法理解功能。
> [`clear-actions-v6`](../Design/Redesign/tour-film-muse/clear-actions-v6/README.md) 让 Overview、进入/展开与 ⌥Tab
> 在同一画布上连续完成：先可见触发，再看到移动，再停留结果；删除半秒快捷键闪卡及第二次 MRU 往返。
> 后段 21.4 秒，完整 47.0 秒；v4 前 25.6 秒继续保留。

> **后续情节 · Keep / Return v5：** 用户认可 v4 后，将镜头经验用到后续段落。
> [`keep-return-v5`](../Design/Redesign/tour-film-muse/keep-return-v5/README.md) 新增 18.8 秒：折叠 Release →
> 写笔记 → 总览找回 workspace → 显式展开 → 看见 Agent 进展 → ⌥Tab 返回笔记与会话。
> 在 v4 的 25.6 秒接入，完整 44.4 秒；品牌片尾移到新段末尾。已按当前 grouped Overview / MRU 源码校对语义。

> **镜头修订 · Directed v4：** 用户认可 v3 美术方向，但指出景别变化不足。
> [`directed-v4`](../Design/Redesign/tour-film-muse/directed-v4/README.md) 保留 28.2 秒与相同配乐，
> 改为结果近景、Hub 特写拉远、waiting 插入特写、会话近景、问题/依据双面板、回复极近景和全貌收束。
> 有意直切与尺度反差用于表达功能效果；v3 保留作同时间点对照。

> **最新修订 · Compact v3：** 根据「tile 不够美观、场景停留太长」的反馈，新增
> [`compact-v3`](../Design/Redesign/tour-film-muse/compact-v3/README.md)：Agent / Diff 两块主面板，
> 测试终端收为辅助面板；问题与代码并排检查。完整 28.2 秒，后段 18.8 秒 / 60 fps。
> 压缩阅读停顿并去掉横穿画布再返回的镜头；旧 v2 作为对照保留。

> **2026-09-12 · 第一镜新提案：** 用户反馈产品定义不清、转场不连续，新增
> [`shot-01-workspace`](../Design/Redesign/tour-film-muse/shot-01-workspace/README.md)。
> 17⅓ 秒独立预览：`A canvas for coding agents.` → mark 三块矩形连续展开为
> Agent / Terminal / Diff。包含渲染源码、对照播放器和下一镜的几何交接。
> **后续两镜已续作：** [`shots-02-03-context`](../Design/Redesign/tour-film-muse/shots-02-03-context/README.md)
> 沿同一 retry-window 任务，连接 Release → 显式 waiting → 检查 Diff → 回答边界问题。
> 新镜头 37.6 秒；接上第一镜的完整预览 54.93 秒 / 60 fps。AI 视频尝试暂缓。
> 以下是 09-09 旧 cut 的交接；新提案未覆盖旧成片或 Palmier。

> **Session 2026-09-09.** 营销片从「模仿 Muse 的 3D 糖豆开场」拆开：先定功能形，
> 再用一首歌当时间骨架。2D 图标成套；开场（吉他）+ 两段鼓点有可看的预览：
> 片名、打字机、图标扩大成画布、Belong、Wait、Keep、Beside、MRU、收束。本文是设计/成片交接，
> **没有改产品代码。**

**Branch:** `main`

**Read when resuming:** `Agents.md` → this file →
[`Design/Redesign/Tour Film · Muse Grammar.md`](../Design/Redesign/Tour%20Film%20·%20Muse%20Grammar.md)
（板的语言：A–S，Belong / Wait / Keep）→
[`Design/Icons/forms-2d/README.md`](../Design/Icons/forms-2d/README.md)
（形的语言）→
[`Design/Redesign/tour-film-muse/guitar-drum/README.md`](../Design/Redesign/tour-film-muse/guitar-drum/README.md)
（当前预览）。

板的构图原则仍有效：每个 Muse 构图是一块板，把 Mosaic 贴进去。不要发明新结构，
不要抄 Muse 的故事、吉祥物或消费级 agent 主张。Hub 圆是贯穿主体，不是吉祥物。

脚本 tour（`Documentation/Mosaic · Product Tour.md`、三条线的下午）仍是
**证明片**：真 BEL、真 waiting、真 fold。本片可以裁那些像素，不必一条连续录屏。

---

## Thesis

等距 Blender 糖豆把每种功能压成同一颗方块，Hub 读成四格圆盘，开场铺成 5×9
贴纸墙。Mosaic 的画布和 App Icon 都是正对镜头的 2.5D。新的形跟产品走：tile
是圆角矩形，Hub 是空的身份色圆，waiting 是胶囊，接线是电路直颈。App Icon
上的格子就是画布；应用图标扩大铺满画面，格子是那块板上的地，不是另一次铺开。
场景过渡落在已有屏幕元素上：图标变成地，tile 收进同一个 hub，glance 卡从那个 hub 长出，再落到 diff 旁边的那问，然后收成 MRU 条。不要切到空场再摆新东西。

时间骨架跟音乐对位，而不是原先语法表里的 0–12 / 12–34 秒：

| 音乐 | 时间 | 画面 |
| --- | --- | --- |
| 吉他，没套鼓 | 0.00–17.34 | Shot 1：mark + 大号片名 → 内圈/外圈/agent 芯片 + 打字机 → **图标扩大铺满，格子就是板上的地** |
| 第一段 8 小节带鼓 | 17.34–36.14 | Shot 2：2 小节 Belong，2 小节 Wait，2 小节 Keep，末 2 小节已经起 Beside。同一张画布 |
| 第二段 8 小节带鼓 | 36.14–54.94 | Shot 3：Beside 收完，MRU（⌥Tab），盖章后立刻收束 |

鼓点落下是这首里最硬的一下：它打在**已经展开的空画布**上，不要浪费在继续播 logo。

---

## 摄像机 vs NLE

这片的摄像机是 `render.py`（Pillow 出帧 + ffmpeg）。形来自 `forms-2d/generate.py`。
切点、打字机、展开都是脚本参数。Palmier 当 NLE：接片、混音、成片导出。不要用
Palmier `generate_*` 当摄像机，也不要为了改一个切点去重做形。

证明片（真 BEL）仍然录产品。

---

## Do not re-do

| 项 | 状态 |
| --- | --- |
| 新镜头用 Blender 等距糖豆 | **不要。** `Design/Icons/blender/` 是实验，现役是 `forms-2d/` |
| Hub 画成圆内 2×2 格或圆心数字 | **不要。** 身份是空圆 + 填色；名称在产品里进圆，图标尺度不写字 |
| 开场 5×9 贴纸墙 | **不要。** 内圈八个日常形，外圈坐在缝里，第三圈三枚 agent 芯片 |
| 把 mp3 提交进仓库 | **不要。** 预览从本机 Downloads 混音，`-5 dB` |
| 动 Palmier **Timeline 1** | **不要。** 那是先前 74s 工作。现役预览在时间线 `guitar-drum` |
| Palmier `generate_*` / upscale / Magic Mask / 云转写 | **不要。** NLE 与 MCP 导入即可。即使 `canGenerate` 为 true |
| 把 rain / soundtrack picker / New Room 加回本片 | **不要。** 语法表已裁。`rain` 图标留在套里，本 cut 不用 |
| 给英雄切加 VO | **不要。** 声音是 BEL、snap、whoosh、床垫、戳。床垫要给 BEL 让位 |
| 把 drops / noise 加回图标套 | **不要。** 已删。注意力层用 quiet / running / succeeded / failed / mru / palette |
| Shot 1 片名再塞进 note tile | **不要。** 片名是大号字。note 只给 Shot 2 的说明（Belong / Wait / Keep） |
| 三家 App 标进开场圈 | **不要。** 用同一块 agent 板 + `AgentTool.systemImage` + 厂商色 |
| 把 SF Symbol PNG 当可再分发的图标套 | **不要。** `stamp_symbols.swift` 本机渲进片子 |

---

## 已核实的事实

| 事实 | 依据 |
| --- | --- |
| 2D 套 **30** 个形，正对、厚度+影子；日常形走 `MosaicTheme` | `Design/Icons/forms-2d/generate.py` → `svg/` `png/`；`board.html` |
| 生成：`python3 Design/Icons/forms-2d/generate.py`（要 `rsvg-convert` + 本机 `swift`，agent 芯片调 SF Symbols） | 同文件；`stamp_symbols.swift` |
| 本机音乐文件 2:28、320 kb/s，时长对得上户田信子 × 阵内一真《攻壳 SAC_2045》OST **Team Ghost**（Flying Dog / JVC），不是法国 shoegaze 那支 Team Ghost | `ffprobe`；文件名来自 mp3.pm |
| 吉他段约 0.25–**17.34s**（高频在 17.34 从约 −28 dB 跳到 −15，套鼓进入） | 本机分段 RMS / HF |
| 鼓后小节约 **2.35s**（~103 BPM）；8 小节 ≈ 18.8s | onset 自相关 1.17s / 2.35s |
| 预览 `guitar-drum.mp4` 54.94s、1920×1080、36 fps、有声 | `Design/Redesign/tour-film-muse/guitar-drum/` |
| 重渲：`python3 Design/Redesign/tour-film-muse/guitar-drum/render.py`（Pillow + ffmpeg；读 Downloads 里那条 mp3） | 同目录 `render.py`：`DRUM = 17.34`，`T_INHALE = 14.95`，`WAIT_AT = 4.70`，`KEEP_AT = 9.40`，`MRU_AT = 9.40`（相对第二段），`BAR = 2.35` |
| Palmier：`/Applications/PalmierPro.app` 0.8.1；MCP `http://127.0.0.1:19789/mcp`；工程 `/Users/anderson/Documents/Palmier Pro/Mosaic.palmier`（1920×1080，36 fps） | 语法文 Palmier 节；2026-09-09 `manage_project` |
| 时间线 `guitar-drum`（id `788B2730`）曾铺过一版预览 clip，标记「drum in · belong」= 帧 **624**（17.33s） | Palmier `get_timeline` / `manage_markers`。**本切重渲后要重新导入**，不要改 Timeline 1 |
| Timeline 1（`BCFA0030`）仍是 74s，未改 | `get_timeline` 切换前 |
| `detect_beats` 对本文件曾超时，鼓点仍以 17.34 的 HF 跳变为准 | 2026-09-09 MCP 调用 |

---

## 图标套（现役）

源：`Design/Icons/forms-2d/`。看 `board.html` 或 `png/contact-sheet.png`。

**Tile：** mark, shell, agent, note, text, sticky, git, files, code, web, window, image, rain。

**Agent 芯片（片用，不是产品家具）：** `agent-claude`（`sparkle`，Anthropic `#D97757`）、`agent-codex`（`chevron.left.forwardslash.chevron.right`，OpenAI `#10A37F`）、`agent-grok`（`bolt`，xAI `#F2F5FA`）。符号名与 `AgentTool.systemImage` 一致。

**Hub：** hub（空圆）, hub-waiting（琥珀弧）, connect（小：圆+三直颈+三碎片）, belong（大：真 tile+电路）, fold, wire。

**注意力：** waiting（药丸）, quiet, running（蓝点+呼吸环、无 tag）, succeeded, failed, glance, mru, palette。

Hub 接线的形：直颈是真的 16pt 电路直颈；碎片能认出琥珀 agent / 绿 shell / 白 note。不要画 USB、粒子、箭头。

`shot-01-2d/` 是 4.6s 的短开场实验（两小节吉他，切在乐句半中间）。`shot-01/` 是等距实验。**现役时长在 `guitar-drum/`。**

---

## 预览切（现役）

`Design/Redesign/tour-film-muse/guitar-drum/guitar-drum.mp4`

| 文件 | 内容 |
| --- | --- |
| `shot-01.mp4` | 0–17.34 身份 |
| `shot-02-belong.mp4` | 17.34–36.14 Belong + Wait + Keep（文件名是历史） |
| `shot-03-keep.mp4` | 9.40–13.60 相对鼓点的 Keep 切片（盖章即切，不含后面的停） |
| `shot-04-beside.mp4` | 第二段前半：Beside 收完 + MRU |
| `shot-05-close.mp4` | 第二段后半：收束。`Back where you were.` 盖章后立刻接，不另停一段鼓 |
| `guitar-drum.mp4` | shot 1 + shot 2 + shot 4 + shot 5 接好、一条音轨 |
| `01a`–`01d` / `02a`–`02d` / `03a`–`03d` / `04a`–`04d` / `05a`–`05d`.png | 静帧（`01d` 格子铺开、三块矩形已收，`05c` 主张，`05d` 小图标） |

重渲：

```sh
python3 Design/Icons/forms-2d/generate.py
python3 Design/Redesign/tour-film-muse/guitar-drum/render.py
python3 Design/Redesign/tour-film-muse/guitar-drum/render.py --stills
```

### Shot 1 · 0.00–17.34（`render.py` 常数）

| t | 画面 |
| --- | --- |
| 0.25 | mark 落下 |
| 0.70 / 0.94 | `Introducing` 淡入；`Mosaic` 大号渐变强调色、光晕、逐字升起。不在 note 里 |
| 2.16–2.70 | 片名退场，mark 回到画面中心 |
| 2.80 | 内圈：hub, agent, waiting, git, files, note, shell, text |
| 3.50–7.15 | 底边打字 `Your tools. One surface.` |
| 8.05 | 外圈：glance, running, window, code, mru, sticky, web, image |
| 8.20–10.90 | 打字 `Mosaic holds your work.` |
| 11.35 | 第三圈三枚 agent 芯片（0° Claude、120° Codex、240° Grok） |
| 11.45–14.30 | 打字 `Claude. Codex. Grok.` |
| 14.95–17.34 | 应用图标扩大铺满画面。上面三块矩形随放大收掉，只留板上的格子当地。鼓点打在空画布上 |

### Shot 2 · 0–18.80 相对鼓点

8 小节里三个主张，2 小节一切。画布格子从第一镜带过来，约 1.8s 内淡到很浅。说明仍是处理后的 note。无配音。BEL 是一声短 beep，画面晚约 0.3s 再动。过渡落在已有元素上，不切空场。

**Belong · 0–4.70**

Hub 在左，线接到右上 agent、右中 git、右下 shell（约 2.8s 内三连）。左下 note：

- 0.16–2.95s：`Work that belongs together`
- 3.40–4.52s：`It belongs.`

**Wait · 4.70–9.40**

4.70 BEL；5.02 换成 `hub-waiting`；5.28 药丸 `1 waiting`；5.80 左下 `Who's waiting`。

**Keep · 9.40–13.60**

9.40 药丸退、tile 收进同一个 hub（琥珀弧还在），鬼影底板垫在圆下，左下 `Still running`。11.75 两张身份卡从 hub 长出：绿 `done`、红 `exit 65`，药丸位置换成 `⌥O`。12.75 左下 `Nothing lost.` 盖章约 0.8s，13.60 就开始 Beside——不要再停 6 秒。

### Shot 3 · Beside 从 13.60 起（第一段鼓点末 2 小节接进第二段）

`Nothing lost.` 一收，glance 卡立刻变成左 git / 右 agent。提问、决定钮、MRU 接着拍。无配音。

**Beside · 13.60–23.00 相对鼓点（约 4 小节）**

`done` 卡走到右边变成 agent，git 从 hub 长到左边（板 O）。提问打在 agent 下：`Use a 24-hour retry window?`（板 H）。中间两枚决定钮 `[y] apply` / `[d] inspect the diff`（板 K）。左下：`The answer was already beside the question.`

打断：agent 在问，证据已经在旁边，不用去另一个 tab 找。

**MRU · Beside 时钟 9.40 起**

agent / git / note 收成 HUD 三卡，卡本身滑到新槽位（不是换身份）。当前加圈，两边退开。走一步：琥珀 agent 滑到左边，note 滑到中间。顶上 `⌥Tab`。左下：`Back where you were.`

打断：跳去 waiting 之后，回「刚才那个」不用想它在哪。

Hub 在 eatable 尺度写圆内名称 `Release`（agent / git / shell 这条线），图标套本身仍不写字。

### Close · 接在 `Back where you were.` 之后（第二段鼓点后半，约 10.5s）

从 MRU 接着，不切空场。板 S：大号字，不是 note。强调色是玻璃字：饱和填充 + 字顶高光，不用灰雾光晕。

- HUD 与 stamp 收向中心、淡出
- `Many threads.` → `One surface.` → `Nothing lost.`
- 字退，图标小回来，空场短停到这段鼓结束（约 54.9s）

⌘K palette 仍不入镜：单房里 ⌥Tab / ⌥O 已经覆盖「我知道名字」之外的打断，跟证明片同一裁法。

已知画面缺陷（未修，写入以免重踩）：

- 扩大时 mark PNG（三块矩形）在 u≈0.10 就收掉，之后只画板上的格子；鼓点那一帧应是干净格子。
- 混音一律 −5 dB，鼓段仍然满。BEL 是合成 beep，床垫未闪避。
- Palmier 时间线 `guitar-drum` 上的 clip 还是展开/打字机之前的版本，重渲后要按路径重新导入。
- 电路用圆点描边 + 转角圆角，hub 端仍略短于 SVG 直颈。

---

## 建议的后续循环（未拍，未定死）

第一段鼓点已把 Belong、Wait、Keep 收进同一 8 小节。后面仍可 8 小节一循环：

| 循环 | 时间（约） | 功能 |
| --- | --- | --- |
| 吉他 | 0–17.3 | 身份（已有预览：片名、打字、展开成画布） |
| 1 | 17.3–36 | Belong + Wait + Keep（已有预览，同一 8 小节） |
| 2 | 36–55 | Beside + MRU + 收束（已有预览，同一 8 小节） |

palette 不入镜。加镜头前仍问：它回应哪一次打断。

Plate D 已定：大号片名，内圈之前；之后是图标扩大成画布，不是再叠 `Introducing`。不要往 Timeline 1 上叠字。

---

## Palmier

当 NLE，不当摄像机。

```
打开 Mosaic.palmier → 时间线 guitar-drum（不要选 Timeline 1）
标记「drum in · belong」= 帧 624
本切重渲后：按路径重新导入 guitar-drum.mp4 / shot-01.mp4 / shot-02-belong.mp4 / shot-03-keep.mp4 / shot-04-beside.mp4 / shot-05-close.mp4
```

免费能用：时间线、MCP、按路径导入、字、几何蒙版、色/FX、导出。  
付费：`generate_*`、upscale、Magic Mask、云转写。本片不走那些。

微调切点：改 `render.py` 的 `DRUM` / `T_INHALE` / `WAIT_AT` / `KEEP_AT` / `TYPE_LINES` 再渲。成片导出用 `export_project`。

---

## 版权（未关闭）

预览用的是本机那条 OST。营销成片需要 Flying Dog / JVC 授权，或换可授权的床垫。在授权落地前，不要把该 mp3 放进 git、官网或 Sparkle 附带物。

Agent 芯片用的是本机 SF Symbols 渲进 PNG，不是 Anthropic / OpenAI / xAI 的商标文件。成片若出 App Store 或网站，不要把这些芯片理解成已获三家品牌授权。

---

## 下一手（按判断，不必全做）

1. 把新的 `guitar-drum.mp4` 重新导入 Palmier 时间线 `guitar-drum`。不要动 Timeline 1。
2. BEL 现在是合成 beep，成片再换成产品铃声并按句闪避床垫。
3. 授权或换曲，再谈 Palmier 导出。

产品代码、MCP、注意力层实现：**不要在本片工作里改。**
