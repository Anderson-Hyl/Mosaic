# Keep / Return v5 · use the directed grammar on the next scenes

> 后续操作可读性修订见 [`../clear-actions-v6/README.md`](../clear-actions-v6/README.md)：
> 快捷键在当前界面上触发，镜头连续完成操作并停在结果；本版保留作对照。

2026-09-12。用户认可 v4 的镜头方向后，将同样的美术与剪辑经验用到后续情节。

- **新段 18.8 秒**：`keep-return-v5.mp4`。
- **完整预览 44.4 秒**：`mosaic-tour-v5.mp4`。
- `index.html`：新段 / 完整版本 / v4 对照，带章节定位。
- `storyboard.jpg`：十格分镜；`handoff.json`：状态与拼接点。

## 这次讲什么

同一个 Release 工作区里的 retry-window Agent 收到「保持 exclusive cutoff」的决定。
用户折叠整个任务去写 Launch notes，通过总览找到 Release，再显式展开它。
回到 Agent 看到它已经补上恰好 24 小时的边界测试；用 ⌥Tab 回到刚才的笔记，文字还在；
再次切回同一个会话，决定与进展也还在。最后才出现 `Many threads. Nothing lost.`。

这样给 Keep / Return 一个实际的离开、经过和返回，而非在原构图上宣称没有丢失。

## 镜头

| 新段时间 | 整片时间 | 镜头与效果 |
| --- | --- | --- |
| 0–2.6s | 25.6–28.2s | 接住 v4 原有全景；执行 Fold Workspace，三个成员收进同一个圆形 Release，镜头靠近折叠后的主体 |
| 2.6–5.0s | 28.2–30.6s | **切笔记近景**，键入 `Document the 24-hour cutoff.`，证明注意力已经离开 |
| 5.0–7.4s | 30.6–33.0s | **切总览**：折叠的 Release workspace 与自由 Note；点击 Release |
| 7.4–9.6s | 33.0–35.2s | **切 Release 近景**；执行 Unfold Workspace，拉远揭示原来的成员，随后聚焦 Agent |
| 9.6–11.7s | 35.2–37.3s | **切 Agent 进展特写**，`Exact boundary covered.`；会话仍在继续 |
| 11.7–12.2s | 37.3–37.8s | ⌥Tab 动作插入镜头，明确切换目标为 Launch notes |
| 12.2–14.1s | 37.8–39.7s | **切回笔记**，与离开时相同的文字保留 |
| 14.1–14.6s | 39.7–40.2s | 第二次 ⌥Tab，目标为 Agent · retry-window |
| 14.6–16.2s | 40.2–41.8s | **切回同一会话近景**，原决定与新进展同时在场 |
| 16.2–18.8s | 41.8–44.4s | **拉远收束**，原任务与笔记一起留在画布上，品牌结尾移到这里 |

画面连续接入 v4 的 **25.6 秒**，替换其原最后 2.6 秒的独立片尾。因此不是在一段已经
结束的品牌画面后再开启新章节。第一帧与该接点的原渲染逐像素相同。

## 当前产品语义核对

本轮除既有注意力层文档，还核对了当前源码，避免沿用过期的总览示意：

- `MosaicCore/WorkspaceHubProjection.swift`：`overviewLayout` 每个 anchored workspace
  产生一个 hub card，折叠成员没有独立 footprint；自由 tile 走独立 glance 路径。
- `MosaicFeatures/AppFeature.swift`：`applyOverview(.pickWorkspace)` 进入 canonical workspace
  focus；不把这个动作画成成员自动全部展开。本片另有明确的 Unfold Workspace 动作。
- 同文件 `mruEligibleNodeIDs` 排除 hidden members。所以 ⌥Tab 在展开并实际聚焦 Agent
  之后发生；前一条实际焦点是刚才键入的 Note。
- `MosaicCanvas/WorkspaceCirclePreviewView.swift`：折叠圆背后保留两层 backplate，身份仍为
  Release。没有添加虚构的 running 环、进度计数或把 hub 变成另一种工具。

Fold / Unfold 使用操作名称的编辑性按钮特写，未把普通点击 hub 画成折叠开关。
⌥O 演示点按锁定总览；⌥Tab 演示切换前两个焦点。快捷键与目标的大卡片是宣传片插入镜头，
不是声称点按 Tab 会打开实际的按住 Option 多卡 HUD。

## 内容与交付边界

沿用 v3 tile 美术与 v4 的景别反差。新增 Note 仍使用同一 slate / accent 体系。
所有会话、代码、笔记、测试进展是影片示意；本轮没有修改应用，也不是一次真实运行录屏。
Agent 的继续状态使用蓝色，未将 REPL 画成已退出。原 Terminal 保留此前的三项测试输出；
新增测试的说明出现在 Agent 进展里。

配乐从旧 `guitar-drum.mp4` 的同一音轨连续截取，完整版本从 7.9333 秒起取 44.4 秒，
只在新片尾淡出。旧 BEL 仍留在原来对应的 waiting 场景。没有拼接独立 v4 的尾部淡出，
没有增加独立 mp3、云生成任务或修改 Palmier 时间线。

## 渲染与检查

```sh
python3 Design/Redesign/tour-film-muse/keep-return-v5/render.py --stills
python3 Design/Redesign/tour-film-muse/keep-return-v5/render.py
```

依赖相邻 v4 / v3 脚本、v4 完整视频、原混音，以及 Python + Pillow / ffmpeg / macOS SF 字体。
新段只渲染 1128 帧；完整版本拼接前 1536 帧与新段，合计 2664 帧。输出 1080p60。
检查包含接点像素比较、24 张展开/折叠/收束运动抽帧、笔记文字和决定的保留，及全段解码。
