# Shots 02–03 · Follow the same task

> 此版保留作对照。根据后续外观与节奏反馈，新版见 [`../compact-v3/README.md`](../compact-v3/README.md)：
> 两块主面板与紧凑测试终端，完整 28.2 秒，后续两镜 18.8 秒。

2026-09-12：接着新版第一镜制作的两个镜头，共 37.6 秒，1920 × 1080 / 60 fps。
AI 视频实验按用户决定暂缓，本版仍用可逐帧调整的本地绘制。

- `shots-02-03-context.mp4`：只看新镜头。
- `mosaic-tour-context-v2.mp4`：接上第一镜的 54.93 秒完整预览。
- `index.html`：播放器，支持完整预览、只看新镜头、原片对照和章节定位。
- `storyboard.jpg`：八个关键帧；`handoff.png` / `handoff.json`：后续接入状态。

## 叙事

同一个 retry-window 任务贯穿三镜。开场交代产品与工作内容；第二镜解释组织与等待；
第三镜回答等待提出的问题。具体问题是「恰好 24 小时这一刻，要包含在重试窗口内吗？」。
Diff 里的 `elapsed < retryWindow` 给出当前实现，用户决定保持 exclusive cutoff，Agent 继续。

| 新镜头局部时间 | 整片时间（约） | 画面与作用 |
| --- | --- | --- |
| 0–4.7s | 17.33–22.04s | Release 向原有 Agent / Terminal / Diff 接线；当前焦点在测试终端。解释一件工作的上下文可以归到一起。 |
| 4.7–8.5s | 22.04–25.83s | Agent 明确提出边界问题，BEL 对齐琥珀 waiting 和 `1 waiting` 药丸；指针从终端去药丸。 |
| 8.5–10.8s | 25.83–28.13s | 点击后的相机沿同一画布移到 Agent；进入时清除 waiting。 |
| 10.8–18.8s | 28.13–36.13s | 留出问题阅读时间。等待已清除，输入内容仍在，Agent 没有被标成完成。 |
| 18.8–21.6s | 36.13–38.93s | 相机经过同一个 Terminal 到达同一个 Diff；没有重新摆卡或换任务。 |
| 21.6–26.6s | 38.93–43.93s | 落稳后强调 `<` 这一行，给判断留下时间。 |
| 26.6–33.0s | 43.93–50.33s | 回到 Agent 与测试旁，输入 `Keep the cutoff exclusive.`，按 Return。 |
| 33.0–37.6s | 50.33–54.93s | Agent 继续处理；相机拉回原有三个位置及 Release，收在 `One task. All the context.`。 |

这版没有把旧稿中的 Keep / Glance / MRU 都塞进相同时间：先完成一个可理解的因果链。
多任务、折叠保持会话与 MRU 仍可在后续用真实的离开与返回来演示；本版不声称已经展示它们。

## 动画与真实性

第一镜末帧与第二镜第 0 帧、下一帧逐像素一致。所有卡片保持原始世界坐标；
相机移动、缩放及线路生长用同一套五次缓动。第二、三镜在 18.8s 处共用同一场景函数，
没有片段重置。文字在相机落稳前后交接，重点代码等落稳后才强调。

面板和内容是宣传片示意，不是真实运行录屏，也不是新的产品 UI 设计。
问题、测试与代码为影片编写；不是自动识别等待的能力展示。这里的 waiting 代表
Agent 显式 BEL / MCP 信号，进入焦点后清除。测试命令返回不代表 Agent 会话退出，
Terminal 的状态点回到 quiet；Git 没有进程 attention。镜头速度为观看而放慢。

原 `guitar-drum` 文件及 Palmier 时间线均未替换。完整预览保留原来一条连续音轨，
在新旧画面接点不使用独立第一镜的尾部淡出，也不再次降低原混音电平。
原混音的 BEL 位于 22.04s，新画面按这个时刻对齐；没有新增、下载或提交 mp3。

## 渲染与检查

依赖 Python + Pillow、ffmpeg 和 macOS SF 字体；复用相邻第一镜的 `render.py` 与 mp4。

```sh
python3 Design/Redesign/tour-film-muse/shots-02-03-context/render.py --stills
python3 Design/Redesign/tour-film-muse/shots-02-03-context/render.py
```

`--silent` 可输出无声版本。渲染会断言开场接缝像素相等，并生成全部关键帧。
成片还需用 ffprobe 检查分辨率、帧率、时长；用 ffmpeg 全段解码检查视频与音频；
查看相机移动抽帧确认没有文字碰撞、对象跳位和错误的等待状态。
