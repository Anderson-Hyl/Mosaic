# Task Loop · 现状截图与阅读主题

- [打开离线对照页](index.html)
- [完整阅读设计](../../../Documentation/Mosaic-Task-Loop-Reading-Design.md)
- [42 张现状截图清单](Snapshots/manifest.json)

`Snapshots/` 是当前生产组件的真实渲染，使用固定测试数据；`ThemePreviews/` 是独立 HTML 主题的 WebKit 渲染，两者不可混同。没有替换产品 UI，没有读取个人会话。终端截图只覆盖开关/提示，未启动 shell；树的布局由样例手动安排，不是自动布局验收。无检查数据的 Verification 只用于观察组件，不表示流程应提前创建占位 Tile。

环境：macOS 27.0 (26A428)，arm64，本机 2× backing scale；SnapshotTesting 1.19.4。窗口保持隐藏，控件可能呈现非活动窗口样式。跨系统、字体设置或缩放环境的像素差异需要重新核对。

在仓库根目录运行（不要与其他改变 NSApp 外观的快照套件并行）：

```sh
MOSAIC_LOOP_SNAPSHOTS="$PWD/Design/TaskLoop/2026-10-15/Snapshots" swift test --package-path MosaicPackage --filter TaskLoopSnapshotTests
python3 Scripts/render_task_loop_gallery.py
MOSAIC_LOOP_THEME_PREVIEW="$PWD/Design/TaskLoop/2026-10-15" swift test --package-path MosaicPackage --filter TaskLoopThemePreviewTests
```

默认 `swift test` 不会录制这些图片。测试采用真实 SnapshotTesting image strategy 导出 PNG；设计基线尚未用作自动像素一致性断言。测试会核对验证状态已经刷新、终端未启动，以及图片尺寸。主题测试检查 Markdown 块渲染、外观/密度切换和筛选数量。

主题阅读与紧凑档共用 Mosaic 现有色阶与字号。只调整密度、阅读宽度与块样式。预览里的状态与动作是明确的模拟值，不会连接 Mosaic；勾选框是只读文档内容。HTML 禁止原文 HTML 执行和自动图片加载，仅为固定样例提供基础链接处理，不能当作产品安全边界。

离线渲染器：Marked 15.0.12，来源 `https://cdn.jsdelivr.net/npm/marked@15.0.12/lib/marked.umd.js`；[MIT License](vendor/marked-LICENSE.md)。SHA-256：`d7931d1cd7bf727dd756c871637edcc9e0f8538003b927368400ec1ee47a9dd9`。仅供设计页面，不是新加的 Swift/App 依赖。
