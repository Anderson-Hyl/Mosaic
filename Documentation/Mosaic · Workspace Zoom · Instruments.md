# Workspace Zoom · Instruments 调查（2026-09-06）

## 采样依据

用户反馈缩放仍明显卡顿，授权使用 Instruments 定位并修复。对运行中的 Debug 圆形预览进程
48620 使用 xctrace / Time Profiler attach，限时 40 秒，用户手动反复缩放；没有录屏。
trace：`/tmp/mosaic-zoom-before-48620.trace`；导出的采样表：`/tmp/mosaic-zoom-before-samples.xml`。
原始 trace/TOC 含进程环境信息，只保留本机，不提交仓库或上传；本文件仅保留聚合性能数据。

40.86s 时间窗，主线程 Running 样本权重合计 2856ms。按调用栈聚合的 inclusive 权重：

| 路径 | 采样权重 |
| --- | ---: |
| applyInteractiveViewport | 1565ms |
| syncHostsForCamera | 1532ms |
| CanvasNodeHostView.update | 1064ms |
| CanvasNodeHostView.init | 930ms |
| GitNodeView.init | 622ms |
| GitNodeView.reload | 580ms |
| viewport settle closure | 604ms |
| projectCirclePreview | 34ms |

这些路径互相嵌套，不可相加；它们不是单帧耗时。样本包含 magnify 调用，足以确认缩放期间确有
大量 host/content 创建与同步 Git 探测，而非以未操作的空闲采样猜测热点。

## 本次修复

1. Camera 新入场 host 延迟完整内容构造：先用既有 GlanceNodeView，停稳/激活再创建内容。
   新 thumbnail/Overview host 不先构造重视图；已有内容不因层级变化替换，不改变 session 所有权。
2. Git snapshot 与 diff preview 改由独立 actor 串行执行阻塞只读探测，不占 MainActor。
   UI 有 pending 去重、取消与 revision 校验；切换目录、刷新或移除时旧结果不能覆盖新状态。
   已运行的 git 命令允许完成，取消的排队任务在进入 worker 时跳过；不声称可中断正在运行的 Process。
3. 保留 selection、focused live 内容、zoom aggregation 与原有 viewport settle 顺序；不更改持久模型。
   纯平移停稳也会物化未完成的 preview host；手势进行中的 model echo 不提前物化它们。

## 验证与限制

测试：camera 期间 factory 创建次数为 0，settle 创建 1 次，后续 live 复用实例；Git 用可控 async
loader 检查延迟结果、旧目录回包与 detach 后回包。另运行 viewport/session 与聚合回归。
日志：`/tmp/mosaic-instruments-fix-tests.log`、`/tmp/mosaic-instruments-fix-build.log`。
验证结果：13 项测试 / 5 个 suite 完整通过，Debug build succeeded，diff check 通过。
修复版已重启并完成第二轮采样，结果见下节；代码尚未提交。
不能把代码检查/单元测试当作端到端流畅度已验证。
Files 目录读取、剩余 Auto Layout/图标更新等热点可在下一次 trace 中继续判断，不一并猜测性重写。

## 修复后采样

用户确认方便重启并采样，正常退出 48620，启动同参数修复版 51179，再 attach Time Profiler 40s。
trace：`/tmp/mosaic-zoom-after-51179.trace`；采样表：`/tmp/mosaic-zoom-after-samples.xml`。
分析脚本：`/tmp/mosaic_trace_summary.py`（本地解析 export 的 id/ref，不读取环境表）。

| 热点 | 修复前：缩放调用栈内 | 修复后：缩放调用栈内 |
| --- | ---: | ---: |
| makeContentView | 702ms | 0ms |
| GitNodeView.init | 622ms | 0ms |
| FilesNodeView.init | 94ms | 0ms |
| CanvasNodeHostView.update | 1018ms | 170ms |
| GitInspect.snapshot | 579ms | 0ms |

修复后 GitInspect.snapshot 主线程权重 0ms，后台 20ms；完整内容构造仍在 settle 等非相机路径发生
（makeContentView 主线程总权重 371ms），符合延迟物化目标，而不是取消功能。

重要限制：第二轮主线程样本权重 13560ms，高于第一轮 2856ms，不能以表中原始权重推算加速倍数。
两轮手动缩放强度、内容可见范围、冷启动状态未严格控制。修复后仍存在明显剩余热点：
CA::Transaction::commit 8389ms、NSViewBackingLayer display 3809ms、layoutSubtreeIfNeeded 2120ms；
WorkspaceCirclePreviewView.draw 作为首个应用帧累计 760ms、GlanceNodeView.layout 248ms。
因此只确认同步 Git 与 gesture 内完整内容创建已移出热点，不宣称卡顿全部修复或帧率达标。
下一轮应结合用户体感定位持续缩放 vs settle 跳动，再用 Animation Hitches/更受控动作区分
占位卡布局、圆形绘制与事务提交成本。当前应用仍运行修复版，未提交本轮代码。
