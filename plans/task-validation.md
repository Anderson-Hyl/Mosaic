# Mosaic Task · 本轮验证

2026-11-12，feature/task。本轮是Mosaic Task关联/Review runtime基础，不是完整Agent闭环。

## 已完成

- 原生 `swift test --package-path MosaicPackage --filter 'MosaicTask|TaskPersistence|TaskReview|MCPSocketServerTests|AgentTileTests|WebAddressTests|WebPolicyTests|WebNodePlaceholderTests|UndoTests|AgentToolTests|RoomStoreTests'`：审查前相关160项通过（18 persistence、20 MCP、94 features、4 core、24 canvas）。日志 `/tmp/mosaic-task-test-fixed.log`。
- 独立只读审查两项身份问题均修复并复核关闭，报告 `/tmp/mosaic-task-implementation-review.md`。
- `xcodegen generate`成功；helper用macOS原生命令行target+Copy/CodeSign phase嵌入，不降低script sandbox设置。不变更依赖版本。

## App 构建已完成

- `xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/TaskValidation build`：exit 0 / BUILD SUCCEEDED。日志 `/tmp/mosaic-task-app-build.log`。只编译打包，未启动app。
- 实际产物 `.build/TaskValidation/Build/Products/Debug/Mosaic.app/Contents/MacOS/mosaic-plannotator-browser` 存在；build日志确认Copy与CodeSign，另 `codesign --verify --strict` exit 0。
- 保留原 `Package.resolved` pins；package-only解析移除app-only Sparkle的副作用已用原文恢复，不升级依赖。

## 最终测试已通过

同一filter的最终冻结源码测试 exit 0，共 **163项通过**，包含创建竞态、DB expected configuration、旧terminal undo及过期表单身份覆盖。日志 `/tmp/mosaic-task-test-final.log`。分target结果：

- Test run with 19 tests in 2 suites passed after 0.422 seconds.
- Test run with 20 tests in 2 suites passed after 0.102 seconds.
- Test run with 96 tests in 4 suites passed after 3.903 seconds.
- Test run with 4 tests in 1 suite passed after 0.013 seconds.
- Test run with 24 tests in 5 suites passed after 7.238 seconds.

## 未验证

- 首次创建Task专属新conversation、页面同会话Ask/批注、第二review、冷恢复；生产prepare对不支持provider明确拒绝。
- Release archive/notarization及真人视觉验收。
- WKWebView可加载/隔离/导航状态已有直接delegate单测；没有发起真实Plannotator/Agent闭环。

## 操作边界与偏离

不安装新Agent/runtime、不改全局配置、没有向现有PTY注入命令。接口调查worker误调用一次模型的经过与已退出状态已向用户披露，见 `task-implementation-slice.md`；不能把整轮说成无模型调用。

## 暂用常量

Review 880×620逻辑点、28间距沿已批准讨论值，尚未视觉验收；browser helper socket I/O等待5秒用于避免失联app挂死browser回调。普通Web默认尺寸和渲染页数不变。
