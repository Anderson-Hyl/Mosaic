# Campus Feature Inventory

记录 Campus 的完整能力；每项都标记观察结果、复刻优先级和实现难度。

## Canvas & Workspace
- [ ] 无限画布：平移、缩放、视口恢复
- [ ] Room：独立画布、切换、持久化
- [ ] Area：目录绑定、布局、吸附槽位
- [ ] 多屏和窗口恢复

## Tile 类型
- [x] Terminal / PTY — 已在主工程（SwiftTerm + `TerminalSessionStore`）
- [ ] Agent terminal — kind 已开槽；实现上应复用 terminal 基础设施
- [x] Note / document — 已在主工程（`NSTextView` 三档 tier）
- [ ] WebView — 模型有 `web` kind；建议下一本进程 tile（`WKWebView` + session store）
- [ ] Taskboard
- [x] Native app / window stream — **已接入主工程**（`windowStream` kind）
  - 真嵌入第三方窗口：**不可行**（公开 API）；tile 里只有像素
  - 画面流：ScreenCaptureKit，`WindowStreamSessionStore` + `WindowStreamNodeView`
  - 选窗：自建 `WindowPickerViewController`（缩略图网格），不用系统 picker——
    系统 picker 拿不到稳定 windowID，重绑和「拉到前台」都做不了
  - 交互：**只看 + Focus source**；点击穿透**未接入**（仍只在 demo 里）
  - tier：thumbnail 停流冻结、preview 低帧、live 满帧；同时在跑的流有上限
- [ ] 自定义 tile / extension

## Agent & Automation
- [ ] CLI 控制
- [ ] 结构化状态查询
- [ ] tile 输入与输出
- [ ] watch / event
- [ ] MCP 接口

## Collaboration & Persistence
- [ ] 本地文件格式
- [ ] 多用户/房间同步
- [ ] 权限和身份
- [ ] 崩溃恢复与终端会话恢复

## 证据与待验证
- 观察：
  - Note / Terminal / Window stream 已在主工程落地；web / agent / placeholder
    仅有 kind 槽位。
  - Window stream 只给画面：真嵌入不可行，详见
    `Documentation/Mosaic · Window Stream Investigation.md`。
- 尚未验证：
  - 多路 live 流的真实成本——代码里已按 `WindowStreamPolicy.maxConcurrentStreams`
    设了上限，但上限值本身还没有实测支撑（填 `Demos/WindowStreamDemo/NOTES.md`）
  - 源窗口在流开着时改变大小 / 进入其他 Space / 被遮挡的表现
  - 点穿在多屏 / 遮挡下的稳定度（仍只在 demo 里）

## 新参考：AIWorkstation

仓库：[sbaruwal/AIWorkstation](https://github.com/sbaruwal/AIWorkstation)

它比单纯的画布库更接近完整产品，值得重点研究：

- SwiftUI + AppKit 原生 macOS 应用
- SwiftTerm 驱动真实 PTY Agent 卡片
- 同一 repo 的 Agent 自动使用隔离 git worktree
- Agent 状态、通知和命令栏
- Focus Mode：Agent terminal + live diff + repo 状态
- Browser nodes
- 多 canvas workspace
- 单 JSON 文件持久化，local-first、无 backend

### 对 Mosaic 的启发

- `AIWorkstation` 作为产品架构参考
- `swift-flow` 作为画布/节点交互组件候选
- `SwiftTerm` 作为 Terminal tile 的候选依赖
- `cmux` 作为 AppKit + CLI/socket + Agent 通知的参考

### 需要独立验证

- PTY 会话恢复策略
- worktree 自动创建和清理
- Focus Mode 的数据边界
- 命令解析器是否应由 MCP/CLI 取代

## 更多无限画布参考与性能结论

### 值得优先研究

- **Infinity Terminal**：原生 Swift + SwiftTerm 的无限终端网格，支持布局、工作目录、名称和颜色恢复。范围较窄，但非常适合作为 Terminal tile 和会话恢复的参考。
- **Collaborator（collabs-inc/collab-public）**：概念上最接近“画布 + 文件 tile + 持久 PTY tile”，可重点观察它如何把绝对路径和终端会话绑定到节点。
- **swift-flow**：MIT 许可的 SwiftUI 节点/连线画布；提供平移、缩放、fit-to-content、UndoManager 和 Codable 导入导出。适合作为交互原型，但要对大量 live view 做压力测试。
- **AIWorkstation**：完整产品架构参考，优先级高于单纯画布库。

### 仅作性能/数据模型参考

- **Excalidraw / tldraw**：成熟的无限白板交互、选择框、缩放和撤销模型；它们是 Web 技术栈，不应直接作为 Mosaic 的原生渲染层。
- **infinite-kanvas**：明确采用 viewport culling、图片流式加载、懒加载和防抖持久化，可借鉴其性能策略。
- **Audulus/rui**：大型节点图在 SwiftUI 中可能遇到性能瓶颈，说明交互节点不能简单地全部堆成 SwiftUI 子视图。

### Mosaic 的性能原则

1. 画布模型、几何/空间索引和渲染层分离；不要让每个节点的状态变化触发全画布重绘。
2. 使用视口裁剪（viewport culling）和空间索引（网格分桶、四叉树或 R-tree），只更新可见节点。
3. 缩小或拖动画布时显示缓存缩略图/占位图；只有可见且正在交互的节点升级为 live view。
4. 终端进程可以继续运行，但不可见终端不应持续承担完整的视图渲染；聚焦节点才显示实时 SwiftTerm/AppKit 视图。
5. 画布背景、连接线、微缩图等批量内容使用 Canvas/Core Animation/Metal 风格的轻量绘制；交互控件保留在 AppKit/SwiftUI overlay。
6. 持久化采用增量更新和防抖，稳定 ID 与瞬态 UI 状态分离。
7. 用 100、500、1000 个节点，以及 0、5、10 个 live terminal 做基准；使用 Instruments 检查拖拽、缩放、内存、Core Animation 和卡顿。

### 许可提醒

研究或复用前逐一核对 LICENSE。swift-flow、AIWorkstation、SwiftTerm 和 infinite-kanvas 适合先看实现；cmux 为 GPL 项目，更适合作为架构观察对象，不能默认复制代码。

## PencilKit 文章评估

文章：[SwiftUI/PencilKit: Infinite Canvas](https://levelup.gitconnected.com/swiftui-pencilkit-infinite-canvas-1b5360438a5c)

- 文章的具体实现是 `UIViewRepresentable + PKCanvasView + UIScrollView`，通过不断扩大 `contentSize`，并在需要时调整 `contentOffset`、平移 `PKDrawing` 来模拟无限空间。
- 它主要解决的是手写/涂鸦画布，不是“节点 + live view”的工作区画布。
- 文章作者也记录了拖动过程中必须更新、会影响性能，以及缩放时出现绘图振荡且没有完全解决的问题。
- 对 Mosaic 的价值：可作为未来的手写批注、白板草图或 iPad companion layer；不建议作为 macOS 主画布和大量 tile 的渲染基础。

## 新参考：StudioX for macOS

仓库：[jdbd25414-ops/studiox-macos](https://github.com/jdbd25414-ops/studiox-macos)

这是目前与 Mosaic 技术边界最接近的参考之一：原生 macOS、SwiftUI + AppKit + SwiftData，不使用 Electron、WebView 或 Node.js。它的无限画布支持 Prompt、Task、Asset、Output、Note、Group 节点，以及平移、缩放、框选、多选、复制粘贴、分组、文件拖入和语义连线。

### 值得借鉴

- `NSViewRepresentable` 将 SwiftUI 工作区接入自定义 `NSView`。
- `InfiniteCanvasNSView` 自己处理坐标变换、滚轮缩放、触控板缩放、平移、框选、命中和拖放。
- 节点使用 `NSHostingView` 承载 SwiftUI 卡片，保留 AppKit 的事件和坐标控制。
- 画布、节点、连线、视口编码为可迁移 JSON，并由 SwiftData 持久化。
- Group 作为背景框体和成员关系保存，这比简单的视觉分组更接近真正的工作流模型。

### 性能观察

- 当前实现会为所有节点维护 `CanvasNodeHostView`，并在 `render()` 中遍历所有节点、更新 frame 和 SwiftUI rootView；边也会逐条查找源/目标节点。因此它是很好的 AppKit + SwiftUI 结构参考，但还不是大规模画布的最终性能方案。
- Mosaic 应在这个结构上补充视口裁剪、空间索引、live/preview/thumbnail 分级和批量边渲染。

### 版本与许可提醒

- 当前目标是 Apple Silicon + macOS 26 + Swift 6.2；若 Mosaic 兼容 macOS 15，需要降低 API 依赖。
- 仓库主页暂未看到明确的 LICENSE 文件；可以阅读和借鉴设计，但复制代码前必须确认作者许可。
