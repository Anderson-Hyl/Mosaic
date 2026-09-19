# Shot 01 · A canvas for coding agents

2026-09-12 的独立第一镜提案。1920 × 1080，60 fps，17⅓ 秒；沿用旧片的吉他段，
与旧版第 624 帧 / 36 fps 的切点一致。查看 `index.html` 或 `shot-01-workspace.mp4`。
旧的 `guitar-drum` 成片保持原样，本提案尚未替换 Palmier 时间线。

## 看过参考后的判断

录屏中的 Muse 很早就说清「personal AI agent」，然后用具体请求、具体材料和具体结果
解释这句话。可借鉴的是定义 → 例子 → 结果的顺序，以及被观看的主体一直在场。
不用借它的消费级主张、吉祥物或代购/旅行情节。

现版 Mosaic 有三个理解门槛：

1. **定义太晚、名词不具体。** 十九个工具/状态图标加三句 slogan，仍不回答它是什么。
   `Your tools. One surface.` 可以用于很多产品；`Claude. Codex. Grok.` 只说明兼容对象。
2. **功能有形状，但缺少内容。** Agent 是灰线、Diff 是色条，观众需要预先懂 Mosaic，
   才能读出 Belong / Wait / Keep 的价值。多个图标同时出现不等于多个任务同时推进。
3. **对象连续性弱于图形连续性。** 旧开场 `token_state` 只向中心走 16%，就在展开早期
   淡没；`mark_state` 在展开进度 0.10 时消失。Keep → Beside 的 done/fail 卡也先淡出，
   新 agent/git 从其他位置显现。它们在概念上连续，眼睛却得重新找对象。

这些是本次改稿的判断，不把旧交接文档的节拍表当成不能调整的用户要求。

## 这一镜讲什么

**Mosaic 是一张给 coding agents 使用的工作画布；Agent、测试终端、代码变化可以放在一起看。**

| 时间 | 内容 | 运动目的 |
| --- | --- | --- |
| 0–2.1s | Mark / Introducing / Mosaic | 简短建立身份 |
| 2.1–5.85s | `A canvas for / coding agents.`，原 mark 在左 | 第四秒前可读出产品类别 |
| 5.85–10.15s | Mark 中三个矩形长成 Agent、Terminal、Diff；底板扩大为画布 | 用产品自己的形解释 surface；不是清场后再摆图标 |
| 10.15–14.5s | retry-window 同一件事：修改意图、diff、边界测试依次显现 | 用可读内容说明工作面板的用途 |
| 14.5–17⅓s | 说明句收起，Release hub 在现有三块面板下出现 | 留出下一镜 Belong 的主体与接线位置 |

`Run agents. See changes. Keep context.` 是对已出现内容的归纳。
整个开场无旁白、不逐字打印 slogan。正文的次级动作发生在镜头落稳后。
使用原 forms-2d 的 mark 几何与调色值；这是影片示意面板，不是新的产品 UI 方案。

**内容真实性边界：** retry-window、Diff 与测试输出是为这一镜编写的说明性内容，
不是一次实际运行的录屏或产品验证。Agent 保持 Working；没有用测试成功冒充 Agent 退出。
第一镜只解释“是什么”；多个 agent 争夺注意力的价值要由后续镜头建立。

## 连续接入第二镜

`handoff.png` 是确定的入镜基准；`handoff.json` 保存三块面板和 hub 的位置。
后续渲染也可调用 `render(DURATION + localTime)` 获取这一镜末态（时间会被夹住）。

在 17.34s 的第一下鼓点，从 Release 开始向现有面板接线，保留相同内容和几何。
不要把新第一镜直接拼旧 Shot 2：旧第二镜仍以空画布开场，构图与对象尺寸不匹配。
后半程已沿此交接续作，见 [`../shots-02-03-context/README.md`](../shots-02-03-context/README.md)。
该目录包含两个新镜头与接上本镜的完整预览。

最初的后续叙事建议（实际续作范围与节拍见上方链接）：

- Belong：把已出现的 session、diff、terminal 归到同一个 Release，说明是同一条工作的上下文。
- Wait：另一个工作上下文发出明确 waiting，用户才需要转移注意力；BEL 先、画面后。
- Beside：停在一条可回答的问题和旁边可读的证据上，避免泛泛“apply”悬浮在无内容的图标间。
- Keep / Return：从用户离开过的对象出发，再回到同一个对象，让 `Nothing lost` 有画面依据。

## 渲染

需要 Python 3、Pillow、ffmpeg，以及 macOS 的 SF 字体。

```sh
python3 Design/Redesign/tour-film-muse/shot-01-workspace/render.py
python3 Design/Redesign/tour-film-muse/shot-01-workspace/render.py --stills
python3 Design/Redesign/tour-film-muse/shot-01-workspace/render.py --fps 36
python3 Design/Redesign/tour-film-muse/shot-01-workspace/render.py --silent
```

默认音轨读取同仓库 `guitar-drum/guitar-drum.mp4` 的起始段，它已经混过 −5 dB，
不再次降低电平。可用 `--audio /absolute/path/to/media` 指定替代来源。
独立预览末尾只有 100ms 音频淡出防截断；未来整片要沿用一条连续床垫。
本预览继承旧片配乐的使用范围，不包含独立 mp3。

五张关键帧、四格 `storyboard.jpg`、`handoff.png` 和 `handoff.json` 随渲染更新。
运动使用 C2 连续五次缓动；三个对象以 130ms 的微小错峰展开；没有全场交叉淡化。
