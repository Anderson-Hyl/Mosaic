# Closing v7 · the canvas returns to the mark

2026-09-12。用户认可 v6 的操作清晰度，继续完成片尾。保留前 45 秒画面，从返回原笔记
的同一帧接入 4.7 秒收尾；完整影片 **49.7 秒**。

- `mosaic-tour-v7.mp4`：完整影片，1920 × 1080 / 60 fps。
- `closing-v7.mp4`：最后 7.7 秒，包含返回笔记的上下文。
- `index.html`：完整影片、片尾与 v6 对照。
- `storyboard.jpg`、`05-end-card.png`：分镜与最终品牌画面。

## 收尾

| 全片时间 | 画面 |
| --- | --- |
| 45.0–45.95s | 从原笔记连续拉远，工作区与笔记同时出现 |
| 45.8–47.15s | Agent / Diff / Terminal 持续缩移为开场 mark 的三个矩形；文字、接线与附属元素退场 |
| 46.9–47.65s | mark 落稳，Mosaic、A canvas for coding agents.、NATIVE ON macOS 依次进入 |
| 47.65–49.7s | 完整品牌画面停留约 2 秒，音乐淡出后留短暂静音 |

使用开场的同一套 mark 几何、面板材质与字体。收束是影片编辑动作，不是 Mosaic 新的折叠操作。
最终定位与开场一致；没有添加未经确认的网址、下载按钮或发布时间。

## 音乐

继续使用现有 `guitar-drum.mp4` 内的预览音轨，无独立 mp3。保留原鼓点进入和 BEL 的位置。
为延长结尾，在源音频 51.44 秒处复用前一个 2.35 秒小节（49.09–51.44），两处接缝各做
12ms 等功率交叉淡化，再接源音频 51.44–54.9333。全片 48.6267 秒起做 700ms 淡出，
最后约 0.37 秒静音。此前版本保留；本版没有覆盖 v6 或改动 Palmier。

## 渲染与检查

```sh
python3 Design/Redesign/tour-film-muse/closing-v7/render.py --stills
python3 Design/Redesign/tour-film-muse/closing-v7/render.py
```

Python + Pillow、ffmpeg 与 macOS 字体，复用 v6 → v5 → v4 → v3 → opening 的素材。
片尾 282 帧；全片 2982 帧；带上下文预览 462 帧。检查记录在 `validation.json`。
内容继续为影片示意；本次不修改产品源代码。
