# Clear Actions v6 · show the operation, not just the destination

2026-09-12。用户反馈 v5 后半段的几次切镜短促，而且直接换画面后仍无法理解功能。
本版保持 v3 美术、v4 的景别反差，重做后段操作的因果关系。

- `clear-actions-v6.mp4`：新版后段 **21.4 秒**（v5 为 18.8 秒）。
- `mosaic-tour-v6.mp4`：完整 **47.0 秒**，前 25.6 秒仍为 v4。
- `index.html`：新版后段、完整视频与 v5 后段对照。
- `storyboard.jpg`：关键帧。

## 问题与修订

v5 的快捷键卡片仅停留 0.5 秒，输入、界面变化与结果分散在多个硬切镜头里。
观众可以读到目标，却容易把跳转理解为剪辑行为。单纯延长目标画面无法补回操作关系。

本版将输入提示放在当前界面上，先显示名称与快捷键，再显示按下反馈，之后沿同一画布
移动到结果；提示在移动与结果出现后仍保留。使用明确功能名与效果说明：

- **Overview / See the whole canvas.** 从正在编辑的 Note 连续拉远。原 Note 收成自己的
  glance 身份，原来在视野外的折叠 Release 进入画面。
- **Unfold Workspace.** 在总览点击 Release 后，相机连续移到它；再显示明确的展开动作，
  原成员从同一个 hub 展开。选择 workspace 与展开成员仍是两个操作。
- **Switch Tile / Return to your previous tile.** 在 Agent 的进展仍可见时显示 ⌥Tab，
  按下后沿画布移动到刚才写过的 Note；笔记的原文保留。

取消独立的快捷键目标卡和第二次切回 Agent。后段只增加 2.6 秒，新增的阅读与操作时间
主要来自合并重复镜头。段落转换可用剪辑，功能的输入到结果不在中间硬切。

## 新段时间

| 时间 | 内容 |
| --- | --- |
| 0–3.3s | Fold Workspace 先可读，点击反馈，再折叠；给结果留出停留 |
| 3.3–6.0s | 编辑 Launch notes，键入原来的 cutoff 说明 |
| 6.0–6.75s | 当前笔记还在，出现 `Overview · ⌥O` 并显示按下反馈 |
| 6.75–8.1s | 连续拉远，Note 转为自己的 glance 身份，Release 进入视野 |
| 8.1–9.6s | 总览结果可读；指针移到 Release 并点击 |
| 9.6–10.65s | 相机连续进入 Release，不直接换到另一张画面 |
| 10.5–11.4s | `Unfold Workspace` 可读，点击反馈 |
| 11.4–12.8s | 成员展开，原画布结构返回 |
| 12.8–14.65s | 实际聚焦 Agent，再靠近阅读新进展 |
| 14.65–15.45s | Agent 仍在，出现 `Switch Tile · ⌥Tab` 并显示按下反馈 |
| 15.45–17.1s | 连续经过画布，到达此前编辑的 Note |
| 17.1–19.4s | 停在结果；原文可读，功能名称与提示仍关联这次返回 |
| 19.4–21.4s | 拉远，最终品牌收束 |

标题有独立的编辑性安全区，避免移动中的面板从标题下方经过时造成文字重叠。
Note 与 Release 的世界坐标不变；glance 只是总览状态的表示变化。

## 产品语义与边界

继承 v5 已核对的 current grouped Overview / hidden-member MRU 语义。总览里折叠的
Release 仍是 workspace 身份，不伪造隐藏成员的独立卡片；先展开并聚焦 Agent，再切回
前一个 Note。操作提示是影片注解，不是新设计的产品控件。

内容仍为宣传片示意，不是实际应用录屏。Agent 保持运行，原决定、笔记文本与进展保持。
没有修改产品源文件，没有提交音频源文件，没有操作 Palmier 或重启 AI 视频实验。

完整混音仍从旧 `guitar-drum.mp4` 的 7.9333 秒开始连续取 47.0 秒，保留已有 BEL 位置，
不倍速或循环音乐；片首 80ms、片尾 180ms 淡化。该范围落在已有音频长度内。

## 渲染

```sh
python3 Design/Redesign/tour-film-muse/clear-actions-v6/render.py --stills
python3 Design/Redesign/tour-film-muse/clear-actions-v6/render.py
```

Python + Pillow、ffmpeg 与 macOS 字体；复用相邻 v5/v4/v3 脚本的表面素材。新段 1284 帧，
完整 2820 帧，均为 1920 × 1080 / 60 fps。检查包含接点像素比对、24 张操作过程抽帧、
功能名称与面板的文字避让、导出帧数与整段解码。
