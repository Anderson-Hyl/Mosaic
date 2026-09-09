# Handoff · Tour film 2D forms + guitar-drum preview

> **Session 2026-09-09.** 营销片从「模仿 Muse 的 3D 糖豆开场」拆开：先定功能形，
> 再用一首歌当时间骨架。2D 图标成套；开场（吉他）+ 第一段鼓点（Belong）有可看
> 的预览：片名、打字机、agent 芯片、图标展开成画布。本文是设计/成片交接，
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
上的格子就是画布；吸入之后图标展开成那张地。

时间骨架跟音乐对位，而不是原先语法表里的 0–12 / 12–34 秒：

| 音乐 | 时间 | 画面 |
| --- | --- | --- |
| 吉他，没套鼓 | 0.00–17.34 | Shot 1：mark + 大号片名 → 内圈/外圈/agent 芯片 + 打字机 → 吸入 → **图标展开成画布** |
| 第一段 8 小节带鼓 | 17.34–36.14 | Shot 2 Belong：hub 落在那张画布上，三条线接到 agent / git / shell，琥珀弧 |
| 之后每 4 或 8 小节一循环 | 未拍 | Wait / Keep / 其它功能，一循环一主张 |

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
| Shot 1 片名再塞进 note tile | **不要。** 片名是大号字。note 只给 Shot 2 的 Belong 说明 |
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
| 预览 `guitar-drum.mp4` 36.14s、1920×1080、36 fps、有声 | `Design/Redesign/tour-film-muse/guitar-drum/` |
| 重渲：`python3 Design/Redesign/tour-film-muse/guitar-drum/render.py`（Pillow + ffmpeg；读 Downloads 里那条 mp3） | 同目录 `render.py`：`DRUM = 17.34`，`T_UNFOLD = 16.05`，`BAR = 2.35` |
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
| `shot-02-belong.mp4` | 17.34–36.14 Belong |
| `guitar-drum.mp4` | 两段接好、一条音轨 |
| `01a`–`01d` / `02a`–`02d`.png | 静帧（`01a` 片名，`01d` 展开中） |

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
| 14.95–16.05 | 吸入；token 在展开前吸完 |
| 16.05–17.34 | mark 放大，格子铺满画面。鼓点打在空画布上 |

### Shot 2 · 0–18.80 相对鼓点

Hub 在左，线画到右上 agent、右中 git、右下 shell；约 8.4s 换成 `hub-waiting`。
画布格子从第一镜带过来，约 1.8s 内淡到很浅。

说明走 Muse 输入框那一板：处理后的 note（2.5D、厚度、影子、chrome；真字，无按钮）。无配音。

- 0.38–2.98s：hub 右侧 `Work that belongs together`
- 13.35s–镜尾：左下 `It belongs.`

已知画面缺陷（未修，写入以免重踩）：

- PIL 折线转角比 SVG 电路钝，hub 端仍有一点直颈折。
- 展开是把 mark PNG 放大再叠产品格子，中段会软。鼓点那一帧应是干净格子。
- 混音一律 −5 dB，鼓段仍然满。BEL 段以后要按句闪避，不要整轨压。
- Palmier 时间线 `guitar-drum` 上的 clip 还是展开/打字机之前的版本，重渲后要按路径重新导入。

---

## 建议的后续循环（未拍，未定死）

8 小节一主张（约 18.8s），对齐原片三个 cycle：

| 循环 | 时间（约） | 功能 |
| --- | --- | --- |
| 吉他 | 0–17.3 | 身份（已有预览：片名、打字、展开成画布） |
| 1 | 17.3–36 | Belong（已有预览） |
| 2 | 36–55 | Wait：药丸、琥珀弧、提问 |
| 3 | 55–74 | Keep：fold、glance |
| 收 | 74 附近 | 图标小回来 |

若要多拿 MRU / palette / succeeded，改 4 小节（约 9.4s）一镜。加镜头前仍问：它回应哪一次打断。

Plate D 已定：大号片名，内圈之前；吸入之后是图标→画布，不是再叠 `Introducing`。不要往 Timeline 1 上叠字。

---

## Palmier

当 NLE，不当摄像机。

```
打开 Mosaic.palmier → 时间线 guitar-drum（不要选 Timeline 1）
标记「drum in · belong」= 帧 624
本切重渲后：按路径重新导入 guitar-drum.mp4 / shot-01.mp4 / shot-02-belong.mp4
```

免费能用：时间线、MCP、按路径导入、字、几何蒙版、色/FX、导出。  
付费：`generate_*`、upscale、Magic Mask、云转写。本片不走那些。

微调切点：改 `render.py` 的 `DRUM` / `T_INHALE` / `T_UNFOLD` / `TYPE_LINES` 再渲。成片导出用 `export_project`。

---

## 版权（未关闭）

预览用的是本机那条 OST。营销成片需要 Flying Dog / JVC 授权，或换可授权的床垫。在授权落地前，不要把该 mp3 放进 git、官网或 Sparkle 附带物。

Agent 芯片用的是本机 SF Symbols 渲进 PNG，不是 Anthropic / OpenAI / xAI 的商标文件。成片若出 App Store 或网站，不要把这些芯片理解成已获三家品牌授权。

---

## 下一手（按判断，不必全做）

1. 把新的 `guitar-drum.mp4` 重新导入 Palmier 时间线 `guitar-drum`。不要动 Timeline 1。
2. Wait 循环：药丸 + 弧，画面要能让 BEL 先出声。说明继续用处理后的 note，文案 `Who’s waiting`。
3. Keep 循环：fold（圆压在鬼影 tile 上）和 glance 卡。
4. 授权或换曲，再谈 Palmier 导出。

产品代码、MCP、注意力层实现：**不要在本片工作里改。**
