# Mosaic Walkthrough · 自动演示，手动录制

双击同目录的 `Start Walkthrough.command`，或在终端运行：

```sh
python3 /Users/anderson/Developer/Mosaic/Scripts/walkthrough --countdown 30
```

脚本会打开 **Mosaic Debug**，准备新的演示房间，在画面与终端中显示 30 秒倒计时，并用中文语音播报准备提示、20 秒、10 秒和最后 5 秒。这时可以按 `⌘⇧5`，选择 Mosaic 窗口所在区域并开始录制。倒计时结束后自动操作；录制过程中让脚本控制 Mosaic。完成后画面停留，你自行停止录屏。可加 `--silent-countdown` 关闭语音。

所有工作 Tile 都连接到同一个 Workspace，每次加入材料后调用应用的 **Arrange Radially**，形成围绕中心 Hub 的章鱼布局。镜头在整体与单项细节之间切换，网页和图片也加入这组布局。

默认主线约 4–5 分钟。想多留准备时间用 `--countdown 40`；想放慢动作与阅读停留用 `--speed 0.8`。倒计时保持真实秒数，不受速度参数影响。终端 `Ctrl-C` 可中止驱动，演示房间会保留。

| 章节 | 画面 |
| --- | --- |
| Room & canvas | 创建 Workspace，连接 Note、Sticky，切换章鱼布局；Text 标签 |
| Source & tests | 四项真实测试，Files 预览和 Code 文件拖入 |
| Diff & context | Git 中 `<` / `<=` 的边界差异、Agent 创建入口 |
| One workspace | 材料逐项连接、自动排列、Inspector 改色 |
| Keep it running | 终端运行期间折叠，展开后查看持续输出 |
| Needs your attention | 真实进程发出 BEL 并等待输入，Waiting 跳转、回应 |
| Find your way | MRU、总览、搜索、放大查看、Workspace 快捷跳转 |
| Bring your references | 浏览本地网页，拖入 Mosaic 图标 |
| Leave a handoff | 根据当次测试与差异检查写入结论，保留结束画面 |

Agent 这一段展示创建入口；不启动付费或需要登录的 Agent 会话，不生成虚构的 Agent 回复。完整的 Window、Worktree、音乐等人工补充步骤仍在 `2026-09-28/人工录制脚本.md`。

每次使用新 Room 和独立 `sample-project`，同名房间存在时加时间戳。不会清空旧房间，也不会修改 Mosaic 源码仓库或之前的示例项目。示例 Git 仓库先提交有边界错误的版本，再留下修正后的工作区差异；片中的四项测试实际执行，结尾只有验证成功才写入通过结论。

运行结果和可选截图保存在：

```text
~/Library/Application Support/Mosaic Debug/walkthrough-takes/<本次编号>/
```

`take.json` 保存章节时间、Room / Tile ID 与验证结果。网页只在本次演示运行期间由本地服务提供，结束后服务关闭；原始网页保存在该目录的 `web/`，便于补录。脚本只播报开场倒计时，不录制视频或锁定应用。

辅助命令：

```sh
# 只看章节表，不连接应用
python3 /Users/anderson/Developer/Mosaic/Scripts/walkthrough --list

# 检查已经打开的 Debug 版本、控制接口与素材，不创建演示房间
python3 /Users/anderson/Developer/Mosaic/Scripts/walkthrough --preflight

# 加速彩排、保存章节截图，结束后恢复原房间和视角
python3 /Users/anderson/Developer/Mosaic/Scripts/walkthrough \
  --countdown 3 --speed 3 --room-name 'Mosaic Walkthrough · Rehearsal' --stills --restore
```

需要已安装的 `/Applications/Mosaic Debug.app`、Python 3 与 Git。若 Debug 中存在未完成的对话框，先处理完再运行。Waiting 是全局入口；其他房间已有等待事项时，建议先回应后录制，否则脚本遇到房间变化会停止，避免向别的会话输入。

实现参考 `Scripts/tour` 的接口与进程身份校验，以及 `2026-09-28/` 中此前的分段驱动和人工脚本。正式驱动入口是 `Scripts/walkthrough`。
