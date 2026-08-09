# AppKit + SwiftUI · Technology Map

## UI 基础
- `NSWindow` / `NSWindowController`：主窗口、恢复和生命周期
- 自定义 `NSView`：无限画布、平移、缩放、命中测试
- `NSScrollView` / Core Animation：滚动和高性能渲染
- SwiftUI：设置页、Inspector、表单和可复用控件

## Tile 能力
- PTY / `Process`：Terminal session（已落地）
- `WKWebView`：Web tile（待做；本进程真 tile 优先路径）
- `NSTextView`：Markdown/文本编辑（Note 已落地）
- `NSWorkspace` / `NSRunningApplication`：把源 App 拉到前台（window tile 的 Focus source）
- ScreenCaptureKit：`windowStream` tile（**已落地**）——`SCStream` → `IOSurface` →
  `CALayer`，选窗器的静帧用 `SCScreenshotManager`。设计与理由见
  `Documentation/Mosaic · Window Stream Investigation.md`
- Accessibility API + `CGEvent`：输入转发，**只在 `Demos/WindowStreamDemo/` 里**；
  产品不引用，也不申请该权限

## 数据与进程
- `Codable` 或 SQLite：工作区状态
- Swift Concurrency / actors：状态和会话隔离
- Unix domain socket：CLI/MCP 本地控制
- 文件协调与崩溃恢复

## 待决策
- [ ] 纯 AppKit 画布还是 AppKit + SwiftUI 混合
- [ ] 自研终端渲染还是引入终端组件
- [ ] JSON、SQLite 还是两者结合

## 参考实现

- `AIWorkstation`：完整的 Agent 工作台架构参考，采用 SwiftUI + AppKit、SwiftTerm、PTY、worktree 隔离和 JSON 持久化。
- `swift-flow`：节点/边、缩放平移、Undo/Redo、Codable 文档和 LiveNode 的 SwiftUI 画布候选。
- `cmux`：AppKit、CLI/socket、终端通知、浏览器节点和会话恢复的参考。

## 大规模画布的渲染策略

- 画布宿主优先考虑自定义 AppKit `NSView` 或 `CALayer`，负责坐标变换、命中测试、视口裁剪和增量失效。
- SwiftUI `Canvas` 适合背景、连线、网格和缩略图等批量绘制；不要把每一个 live tile 都实现成永久存在的 SwiftUI 子树。
- 节点采用三态或多态渲染：`thumbnail`（缩放/离屏）、`preview`（可见但未聚焦）、`live`（聚焦/输入）。状态转换由视口和交互驱动。
- SwiftUI/AppKit tile 通过 overlay 挂载到画布上；离开视口时卸载视图但保留数据与进程会话。
- 为节点维护稳定 ID、边界矩形和空间索引，避免 `@Published` 根模型导致全局重绘。
- 第一轮 spike 应比较纯 AppKit layer、SwiftUI Canvas + overlay、swift-flow 三种方案在 100/500/1000 节点和多终端场景下的帧率与内存。

## PencilKit 的边界

- `PKCanvasView` 是 UIKit 的 `UIScrollView` 子类；文章的 `UIViewRepresentable` 方案主要面向 iOS 手写输入，而不是 AppKit 原生工作区。
- PencilKit 的 `PKDrawing` 可以作为手写批注数据或导出图像的格式，但不应让它负责 Mosaic 的节点几何、命中测试、终端生命周期和 tile 虚拟化。
- 如果未来加入 iPad/Apple Pencil companion，PencilKit 很适合单独的 annotation layer；macOS 主画布仍采用 AppKit 坐标系统和视口裁剪。

## StudioX 画布实现参考

- 采用 `NSViewRepresentable` 包装自定义 `InfiniteCanvasNSView`，由 AppKit 处理输入事件和视口坐标，SwiftUI 只负责节点卡片内容。
- `CanvasNodeHostView` 内嵌 `NSHostingView<CanvasNodeCard>`；这是 Mosaic 可以采用的 hybrid 边界。
- 画布渲染目前是“每个节点一个 host view”，没有 viewport culling；应作为第一版可读性优先的 baseline，再用 Instruments 和合成数据补性能层。
- 其模型把节点、连线和视口编码成 JSON，再交给 SwiftData 保存；Mosaic 可沿用这种“结构化文档 + 本地数据库”的组合。

## SQLiteData + TCA 组合

- SQLiteData：`@Table` 建模，StructuredQueries 查询，`@FetchAll`/`@FetchOne`/`@Fetch` 驱动面板和列表，`SyncEngine` 负责 CloudKit 同步。
- 数据库依赖在应用入口通过 `prepareDependencies` 和固定名称的 `bootstrapDatabase` 注入。
- TCA：使用现代 `@Reducer`、`@ObservableState`、`StoreOf`、`TestStore` 和 `@Dependency`；不要使用旧的 `ViewStore`、`WithViewStore`、`TaskResult` 或旧绑定 API。
- TCA feature 负责业务状态和副作用，SQLiteData 作为 repository/database dependency；不要把数据库行直接等同于每一个运行时 View 状态。
- AppKit canvas controller 负责高频事件和渲染，TCA 只接收稳定的领域事件。

推荐的依赖流：

```text
SQLiteData / CloudKit
          ↓
  DatabaseClient dependency
          ↓
  TCA feature reducers
          ↓
SwiftUI inspector / AppKit canvas events
```

## 组件系统方向

- 建立 `MosaicComponents` 内部模块，统一 Button、IconButton、Panel、Toolbar、InspectorRow、StatusBadge、Tag、ContextMenu 和 EmptyState。
- 组件优先使用 AppKit 的键盘、焦点、菜单和可访问性语义；SwiftUI 负责声明式布局、状态外观和预览。
- 将组件状态显式建模为 `normal / hover / pressed / selected / disabled / loading / error`，避免每个 tile 自己定义颜色和间距。
- 参考 TelegramSwift 的信息密度和层次感，但不复制其业务耦合或未经确认的代码许可证。

## TelegramSwift 组件参考

- 组件库：`packages/TGUIKit`；主题：`ColorPalette` / `Colors`。
- 借鉴 `ControlState` + `ControlEvent` 的显式状态/事件模型，统一处理 hover、selected、pressed、right-click、dragging 和 long-press。
- 借鉴 `ControlStyle` 的语义 token：font、foreground、background、border、grayText、text、highlight。
- 借鉴 `PresentationTheme` 的主题整体替换能力，但 Mosaic 使用自己的 `MosaicTheme`/SwiftUI environment，避免全局单例污染测试。
- 借鉴 layer-backed `NSView`、Core Animation 和字体缓存；对大量画布节点仍结合 viewport culling 和 live view 虚拟化。
- TGUIKit 是 GPL-2.0 仓库内的组件库，Mosaic 只提炼设计和架构，不直接复制实现。

### 结论

Mosaic 不把 TelegramSwift 当作依赖，而是把它当作组件设计规范的参考：

- AppKit 提供高性能、可控的交互基础；
- SwiftUI 提供组合、预览和内容表达；
- `MosaicTheme` 提供语义颜色和字体 token；
- `MosaicControlState` 统一 hover、pressed、selected、disabled、loading 和 error；
- 所有组件保留 macOS 原生的键盘、焦点、菜单、拖放和 VoiceOver 行为。
