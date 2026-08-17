# 用户绑定的表面（User-bound surfaces）

| 字段 | 值 |
| --- | --- |
| 作者 | Mosaic |
| 日期 | 2026-08-14 |
| 状态 | Draft |
| 相关 | Vision & Scope · Architecture & Data Model · Window Stream Investigation · Workflow Recipes · Decisions & Open Questions |

---

## Overview

Mosaic 无法、也不该枚举每一种外部表面（Music、Calendar、Weather、任意网站、任意 App 窗口）。官方 `CanvasNodeKind` 必须保持**昂贵、短、工作形状**；用户的自由度来自**把一个已有表面绑到已有宿主上**，而不是再写一个 renderer，也不是开一条插件 SDK。

本设计的 MVP 不引入新 kind，不接 MusicKit。它只把已经存在的两个通用宿主 —— `web`（任意 URL）和 `windowStream`（任意 App 的像素）—— 的创建 / 空态 / 重绑，改成「用户在绑定一块表面」。人和 agent 走同一条 `AppFeature` reducer 路径；库里只存可恢复的绑定意图（`content` 里的 URL 或 `WindowStreamBinding` JSON）；运行时会话仍在 `WebSessionStore` / `WindowStreamSessionStore`。

---

## Background & Motivation

### 产品直觉（已定，不是本设计要重开的）

2026-08-14 的讨论已经定下本能，而不是实现：

- 官方 kind 保持短名单。不要长出一排 Apple 框架 tile。
- 用户自由是 **binding a surface**，不是 authoring a renderer。
- Mosaic 已有三个通用宿主：`windowStream`（任意 App 像素）、`web`（任意 URL）、`terminal` / `agent`（任意 CLI）。
- 好的碰撞来自**共享一个房间**，不是官方配对（rain × Music）。已知碰撞以后由 workflow recipe 收编；用户随手绑的保持自由形。
- 声音不是新 kind。白噪声仍是 Fun tile；配乐是应用属性，见
  `Documentation/Mosaic · Handoff · Room Soundtrack.md`。不要为 Music 长 kind。
- 插件 SDK 在 `Documentation/Mosaic · Decisions & Open Questions.md` 仍是未决项（`是否支持插件/自定义 tile`）。`Documentation/Mosaic · Handoff · Alignment Guides & Digital Rain.md` 写明 **do not invent a plugin system**。这里也不发明。
- 用户自写 recipe 在 `Documentation/Mosaic · Workflow Recipes.md` 仍是开放项。这里不扩张。`prReview` 已经通过 `slot.content` + `storedContent` 种带 homepage 的 web tile；那条路保持不动。

`Documentation/Mosaic · Campus Feature Inventory.md` 里「自定义 tile / extension」仍是未勾选项。本设计不把它勾上。

### 当前实现：宿主已在，绑定体验还是「Mosaic 控件」

| 宿主 | 模型 | 人怎么建 | Agent 怎么建 | 持久化 |
| --- | --- | --- | --- | --- |
| `web` | `WebAddress`（`MosaicCore/Web.swift`） | 右键 **Web** → 空 tile → 地址栏回车 | `mosaic_create_tile kind=web` 空着；`content` 文档写「仅 note」 | `content` 里一条规范化 http(s) URL |
| `windowStream` | `WindowStreamBinding`（`MosaicCore/WindowStream.swift`） | 右键 **Window** → 空 tile → **Pick a window** | `mosaic_create_tile` 空着，再 `mosaic_bind_window` | `content` 里 JSON（bundle id + app 名 + 当时标题） |
| `terminal` / `agent` | 目录继承 + 可选 CLI | 右键 **Terminal** / Agent 子菜单 | `mosaic_create_tile` + `agent` | agent 的 CLI 名在 `content`；cwd 不进 tile |

创建路径今天是两段、两种语气：

1. `CanvasWorkspaceViewController.createMenuEntries` 把 Web / Window 和 Note / Files 排在同一级，点下去只发 `CanvasFeature.Action.createTile(kind:at:)`。`CanvasFeature` 用 `defaultTitle` / `defaultSize` 落一块空 tile（`content: ""`，agent 除外）。
2. 绑定是之后的另一次编辑：`AppFeature.windowPickerSubmitted` 或 `webAddressSubmitted`。各自可 ⌘Z。

今天活窗口绑定的两半是固定顺序，人（`MosaicRootViewController` picker `onPicked`）和 agent（`mosaic_bind_window`）一样：

1. 节点已经在 `state.canvas.nodes` 里。
2. `windowStreams.bind(id, to: source)` / `windowRuntime.bind(id, source)` —— 用这次列出的 `CGWindowID` 开流。
3. `windowPickerSubmitted` 只把 `WindowStreamBinding` 写入 `content`。

`WindowStreamSessionStore.bind` 立刻 `reconcile()` 开始采集。`close` / `closeSessions` 只在显式删 tile（`closeNode`、`deleteSelection`、侧栏 `onWillDeleteTile`）时调用。`undoRequested` 只 `restore` memento，不关 session。视图 `deinit` 只 `deactivate`（停帧、留着 `Session`）。

Agent 侧更裂：`AppFeature.storedContent(for:_:)` **已经**接受 web 的 URL（`WebAddress(content)?.contentValue`），但 `mosaic_create_tile` 的描述写「only a note carries content」「A windowStream tile arrives empty」。`storedContent` 对 `windowStream` 走 `default: ""`，所以即使用 `content` 塞 JSON 也会被丢掉——绑定只能经 `mosaic_bind_window`，这是对的（必须对照活窗口，不能由 agent 捏一份假 binding）。缺的是**一次调用就创建并绑定**。

空态文案也不像「你在绑自己的东西」：

- `WindowStreamNodeView.placeholder`：`Stream a macOS window onto the canvas.` / **Pick a window**
- `WebNodeView.placeholder`：`Put a page on the canvas.`
- 地址栏 placeholder：`Search or enter address`（并没有搜索）

这些是 Mosaic 在介绍自己的控件，不是用户在认领一块表面。

### 痛点（MVP 只治这些）

1. 创建是「挑一个 Mosaic widget」，绑定是第二步。取消选窗会留下一块空 Window tile。
2. 人和 agent 的「带着绑定创建」不在同一条 reducer 上。
3. Agent 对 web 的 homepage 没有一等参数；对 window 必须两跳。`mosaic_update_tile` 明确拒绝非 note/sticky 的 `content`，所以 agent 也无法重绑 web。
4. 空态 / 菜单没有绑定语言。用户不容易看出 web 和 window 是「挂任何东西的钩子」。

---

## Goals & Non-Goals

### Goals（MVP）

1. **不新增 `CanvasNodeKind`。** `web` 和 `windowStream` 就是可绑定宿主。
2. 创建 / 空态 / 重绑的语气改成**绑定一块表面**，不是挑选 Mosaic 控件。
3. **一次创建即带绑定**：人从菜单走 sheet / picker，agent 用现有语义 MCP。两边落到同一条 `AppFeature.createBoundSurface`。确认后画布上出现已绑定的 tile；取消 = 画布无变化。
4. 只持久化**可恢复的绑定意图**。沿用 window-stream 已定模式：JSON 或裸 URL 进 `Tile.content`；`CGWindowID`、`SCStream`、`WKWebView` 留在 session store。
5. 空 tile 仍是合法状态（解绑、源窗口消失、agent 不带绑定参数创建）。人的菜单默认不再先丢一块空宿主。

### Non-Goals（明确推迟）

| 推迟项 | 原因 |
| --- | --- |
| MusicKit / Now Playing tile | 配乐已是应用属性，不是 tile；不要为 Music 长 kind |
| 插件 SDK / 自定义 tile / 用户写 renderer | Decisions 仍开放；rain handoff 禁止在这里发明 |
| App Intents / Shortcuts 卡片 | 另一条系统集成，不是画布绑定 |
| Tile-to-tile findings | Workflow Recipes 的后续阶段 |
| 用户自写 recipe | 仍开放；不要在这里扩张 recipe 引擎。已有 `prReview` 种 web 的路不动 |
| 新 kind（`bound` / `card`） | 见 Alternatives；web + windowStream 扛得住 UX |
| 点击穿透、真窗口 reparent | Window Stream Investigation 已结案 |
| 把 `windowStream` 从第一性原理重设计 | 已结算：单窗口画面流，Focus source 回原 App |
| 让 terminal 变成「可绑定宿主」 | cwd 继承自容器，不是用户挑的表面。不是本 MVP 的门闩；以后若做，要单独决定是否把 cwd 钉进 `content` |
| 齿轮 **Change page…** / **Unbind page** | 地址栏已经能重绑 homepage；PR1 不加这两项 |
| 把创建菜单收到 **Bind** 子菜单 | 见 Key Decisions：Web… / Window… 留在顶级 |
| 改 `WindowStreamPolicy` 帧率 / 并发 | 仍缺实测（Open Issues W1） |

---

## Proposed Design

### 名称与词汇

功能名：**用户绑定的表面**（User-bound surfaces）。

| 词 | 含义 | 不是 |
| --- | --- | --- |
| **Host（宿主）** | Mosaic 拥有的 renderer：`web`、`windowStream` | 一种新的无限 tile 类型 |
| **Surface（表面）** | 用户的东西：一个 http(s) URL，或另一个 App 的窗口 | Mosaic 官方目录里的一项 |
| **Binding（绑定）** | 可恢复的意图，存在 `CanvasNode.content` | 运行时句柄（`CGWindowID`、`WKWebView`） |

`terminal` / `agent` 仍是「任意 CLI」宿主，但 **不**收进绑定创建流。terminal 的工作目录来自 workspace / room（`TileDirectory`），agent 已经用 `agent` 参数绑 CLI。那是另一类绑定，打开会和 Git 的 bind-container、agent 子菜单搅在一起。

### 架构：意图进库，会话在 Runtime

与 `Documentation/Mosaic · Architecture & Data Model.md` 的持久化边界一致。不改 schema。

```mermaid
flowchart LR
  subgraph Durable["SQLite · Tile.content"]
    W["web: https://…"]
    S["windowStream: WindowStreamBinding JSON"]
  end

  subgraph Feature["AppFeature · 可撤销编辑"]
    C["createBoundSurface"]
    R["windowPickerSubmitted / webAddressSubmitted"]
    U["windowStreamUnbound"]
  end

  subgraph Runtime["Session stores · 不进库"]
    WS["WindowStreamSessionStore\nSCStream / CGWindowID / 帧"]
    WEB["WebSessionStore\nWKWebView / 滚动位置"]
  end

  C --> W
  C --> S
  R --> W
  R --> S
  U --> S
  S -.->|"重启后 resolve"| WS
  W -.->|"打开 homepage"| WEB
```

绑定解析规则**不动**：

- Window：`WindowStreamCatalog.resolve` —— 先同 App 同标题，再退到「该 App 只有一扇窗」，**绝不**随便挑一扇同 App 窗口。一枪创建的**当场**开流不走 resolve：必须绑用户刚选的那扇窗的 `CGWindowID`（与 `mosaic_bind_window` 相同）。resolve 只用于重启、克隆、以及撤销后再 redo（content 还在，句柄没了）。
- Web：`WebAddress` 只接受 `http` / `https`（或无 scheme 时补 `https://`）。`javascript:` 等外源 scheme 被拒。存的是 homepage，不是当前导航位置。

### 创建：先问表面，再 create，再 bind

今天：先空 tile，再绑。MVP：sheet / picker 先问要绑什么；确认后 **先**让 reducer 落下已写好 `content` 的节点，**成功之后**再把活窗口交给 session store。取消 = 画布无变化，也不开流。

顺序与今天的 `mosaic_bind_window` / picker `onPicked` 两半相同，只是节点是这一步才诞生的。禁止 bind-then-create：`WindowStreamSessionStore.bind` 立刻 `reconcile()`，若随后 `createBoundSurface` no-op（无 `roomID`、id 已占用），会留下一路没有 tile 的采集。

```mermaid
sequenceDiagram
  actor User
  participant Menu as CanvasWorkspaceViewController
  participant App as AppFeature
  participant Sheet as WindowPicker / WebAddress sheet
  participant Store as Session store
  participant DB as RoomStore

  User->>Menu: 右键 Web… / Window…
  Menu->>App: bindSurfaceRequested(kind, point)
  App->>Sheet: 呈现（尚无 nodeID）
  alt 确认
    Sheet->>App: createBoundSurface(id, surface, at)
    App->>App: 写入 node.content + 标题；清 sheet
    App->>DB: persistCanvasEffect（一次 memento）
    opt 节点已在 canvas.nodes 且 surface 是 window
      Sheet->>Store: windowStreams.bind(id, source)
    end
  else 取消
    Sheet->>App: windowPickerCancelled / webAddressSheetCancelled
    Note over App,DB: 不创建 tile，不开流，无撤销步
  end
```

Agent 跳过 sheet，但 **同一顺序**：校验 `window_id` → `createBoundSurface` → 仅当 `nodes[id]` 存在时 `windowRuntime.bind(id, source)`。`window_id` 用来定位那一扇活窗并开流，不只是铸造 JSON。

#### 人：菜单

`CanvasWorkspaceViewController` 今天对 Web / Window 发 `store.send(.createTile(kind:at:))`（`CanvasFeature`）。改为回调到 App 层：

```swift
public var onBindSurfaceRequested: ((CanvasNodeKind, CanvasPoint) -> Void)?
```

`createMenuEntries` 仍用 `CanvasNodeKind.web.rawValue` / `windowStream.rawValue` 作 item id（`RainTileTests` 等按 id 断言，不要改 id）。

已定的菜单形状：

- 仍是顶级 **Web…** / **Window…**，与 Files / Git 并列。不收进 **Bind** 子菜单。
- 省略号表示接下来会问绑什么。
- 点选 **不**再走 `CanvasFeature.createTile`。

`CanvasFeature.createTile` 留给 note / sticky / terminal / agent / files / git / fun。不要给它加 binding 参数——绑定创建是 App 级编辑，和 `windowPickerSubmitted` 同层。

#### 人：Window —— picker 先于 tile

复用 `WindowPickerViewController`。把 `WindowPickerTarget.nodeID` 改成可选：

```swift
public struct WindowPickerTarget: Equatable, Sendable {
  public var nodeID: CanvasNodeID?
  public var placement: CanvasPoint?
  public var binding: WindowStreamBinding?
}
```

- `nodeID != nil`：现有重绑（齿轮 **Change window…** / 空态按钮）。`onPicked` 保持今天的顺序：`windowStreams.bind` 然后 `windowPickerSubmitted`。
- `nodeID == nil`：创建流。`placement` 是右键点。`MosaicRootViewController` 在 `onPicked` 里：

  1. 分配新 `CanvasNodeID`。
  2. `send(.createBoundSurface(id:surface:at:workspaceID:title:))`，`surface: .window(source.binding)`，`at: target.placement`，`workspaceID: nil`，`title: ""`。
  3. **仅当** `store.canvas.nodes[id:]` 非 nil 时，`windowStreams.bind(id, to: source)`。
  4. 不要在 create 之前 bind。

Window id 是运行时句柄，**永不进 store**。

Sheet 文案已锁定（owner 2026-08-14 选定 bind 词汇；不挡创建顺序）：

- 标题保持 **Choose a window**。
- 无当前绑定的副标题：*Pick a window to place on the canvas. Mosaic shows the window's picture. Clicking the tile brings the real app forward.*
- 确认按钮保持 **Show window**。
- 已有绑定时副标题保持今天的 *Currently showing …*。

不要换 `SCContentSharingPicker`。调查结论仍成立：系统 picker 不给稳定 window id，tile 就说不出绑了谁、重启无法重绑、也无法 Focus source。

#### 人：Web —— 小 sheet，地址栏只负责重绑

`WebNodeView` 里的地址栏留下，作**已有 tile 的重绑**和页内导航。创建不用 `beginEditing()` 去 focus 一块刚落下的空 tile：那会变成两步撤销。

仿 `TileRenameViewController` 做约一个字段的 `WebAddressSheetViewController : MosaicSheetViewController`：

- 标题：**Open a page**
- 一个 `MosaicTextField`，校验用现成 `WebAddress.init(_:)`
- 字段预填 `target.address?.contentValue`（创建时为 nil）
- 确认：**Place page**；无效输入不关 sheet
- PR1 只用于创建（`nodeID == nil`）。齿轮不加 **Change page…**。

```swift
public struct WebAddressTarget: Equatable, Sendable {
  public var nodeID: CanvasNodeID?
  public var placement: CanvasPoint?
  public var address: WebAddress?
}
```

`AppFeature.State.webAddressSheet: WebAddressTarget?`。创建：`nodeID == nil`，`placement` 为右键点，`address == nil`。`nodeID` / `address` 预留重绑；MVP 不接齿轮。最大化或 thumbnail 把地址栏藏掉时若需要齿轮入口，另开后续，不要塞进 PR1。

确认时 Root：

1. 分配新 id。
2. `createBoundSurface(..., surface: .web(address), at: target.placement, title: "")`。
3. 不预先 `WebSessionStore.open`——视图读到 `content` 后自己开 homepage，与今天已绑定 web tile 的加载相同。

不要做搜索。今天地址栏写着 “Search or enter address” 是假的，一起改成 **Enter a URL**。

#### 共享 reducer

```swift
enum BoundSurface: Equatable, Sendable {
  case web(WebAddress)
  case window(WindowStreamBinding)

  var kind: CanvasNodeKind {
    switch self {
    case .web: .web
    case .window: .windowStream
    }
  }
}

// AppFeature.Action
case bindSurfaceRequested(kind: CanvasNodeKind, at: CanvasPoint?)
case createBoundSurface(
  id: CanvasNodeID,
  surface: BoundSurface,
  at: CanvasPoint?,
  workspaceID: UUID?,
  title: String
)
```

`bindSurfaceRequested`：`.web` 则 `webAddressSheet = WebAddressTarget(nodeID: nil, placement: at, address: nil)`；`.windowStream` 则 `windowPicker = WindowPickerTarget(nodeID: nil, placement: at, binding: nil)`。其它 kind 是 no-op。

取消：picker 复用已有 `windowPickerCancelled`（`windowPicker = nil`）。URL sheet 用新的 `webAddressSheetCancelled`（`webAddressSheet = nil`）。不要再加第三条 `bindSurfaceCancelled`。这两条都不是编辑。

`createBoundSurface` 规则（写进测试）：

1. **无论成功与否**，立刻 `windowPicker = nil` 且 `webAddressSheet = nil`。坏的确认不能把 sheet 卡在新 tile 上面。`MosaicRootViewController.observe` 只在 target 变 nil 时 dismiss。
2. `state.roomID == nil` 或 `nodes[id]` 已存在 → 清 sheet 后 no-op，不 persist。
3. 几何，两条现有算法，不要混称「同一套」：
   - `at != nil`（人的右键）：只走 `CanvasFeature.placementFrame(size:center:nodes:workspaces:)`，中心为点击（或调用方传入的点），落在 laid-out region 里则 slot-snap，否则**就停在点击处**。此时 **忽略** `workspaceID`。这与菜单 `createTile` 相同。
   - `at == nil`（agent）：逐字复制 `agent.createTile`。有 `workspaceID` 且 region 在画布上：laid-out 则对 region 中心做 slot，freeform 则从 `region.min + 16`、title inset 起 cascade。无 `workspaceID`：`CanvasFeature.freeFrame`，靠近 viewport 中心。
   - `size = defaultSize(for: surface.kind)`。workspace 成员仍是几何包含，**不要**把 `workspaceID` 存进 node。
4. `content`：`.web` → `address.contentValue`；`.window` → `binding.contentValue`。**不**经过 `storedContent` 的 `default: ""` 分支。本 action 的 binding 已经从 picker 或 `mosaic_list_windows` 校验过。
5. 标题：`title` 非空则用。`title` 为空（人的 sheet / picker **必须**传 `""`）则 `.web` → `address.displayName`（host），`.window` → `applicationName`（空则 `displayName`）。`mosaic_create_tile` 若带了 `title`，用它。不要由 Root 传入 `defaultTitle(for:)`——那会让 tile 永远叫 “Web” / “Window”，`windowPickerSubmitted` 的自动改名也帮不上，因为那只在当前标题已是 default 或空时才改。
6. 选中并 focus 新 tile。
7. 成功则 `return persistCanvasEffect(state:)`，与 `agent.createTile` 相同。本 action **不会**落到 `canvas(.createTile)` 那个 persist 臂。
8. `isUndoableEdit` 收纳 `createBoundSurface`。一步 ⌘Z 撤走整块 tile（`content` 一并消失）。不要先 `createTile` 再 `windowPickerSubmitted`。

`agent.createTile` **保持**。无 `url` / `window_id` 的 `mosaic_create_tile` 仍走它，tile 为空。测试「每种 kind 都能建」、以及「稍后 `mosaic_bind_window`」依赖这条。

#### 一枪的撤销与 session

`undoRequested` 今天只 restore 节点，不 `windowStreams.close`。若 create 成功后已经 `bind`，撤销会删掉 node，但 `deinit` 只 `deactivate`，采集会话还在。

合同（**只**在 undo/redo 的 send 点上补 close，禁止对节点集合做 GC）：

- 显式删除继续走今天的 `closeNode` / `deleteSelection` / 侧栏 `onWillDeleteTile`。那些路径已经 `close`，不要改成扫 snapshot。
- **不要**在 `observe` 里对 `canvas.nodes` 做 diff。`deleteSelection` 的注释已经写明原因：`roomLoaded` 会整表替换节点；按「从集合里消失的 id」close，会在切房间时杀掉刚离开那间房的 `WKWebView` / `SCStream`。`moveTilesToRoom` 同样让 id 离开当前画布，tile 却还在目的房间。
- **不要**把这套逻辑挂到 `roomLoaded`、关房间、或搬到另一房间。
- 只包这些 **send 点**（`MosaicRootViewController`）：`undo(_:)`、`redo(_:)`、撤销卡片 `onAction`。抽一个局部 helper，例如 `performCanvasUndoRedo(.undoRequested)`：
  1. 记下当前 kind 为 `windowStream` / `web` 的 id。
  2. `store.send` 该 action。
  3. 对「记过、现在不在 `canvas.nodes`」的 id 调用 `windowStreams.close` / `webSessions.close`。
- Agent 的 `mosaic_undo` / `mosaic_redo` 今天是 `store.send(.agent(.undo))`，reducer 再 `.send(.undoRequested)`，**不会**经过 `undo(_:)`。这两条必须走同一个 helper（Root 把闭包交给 `MosaicAgentServer`，与 `WindowRuntimeClient` 同层），不能让 agent 撤销绕过 close。
- 不要为此发明节点集合订阅，也不要在 reducer 里持有 session store。
- 先 create、成功后再 bind：create no-op 时根本不会开流。
- redo 一枪 window tile：节点带着 binding JSON 回来，没有旧的 `CGWindowID`。不要跨撤销记住句柄。视图按 `WindowStreamCatalog.resolve` 重绑，与重启相同。

### 空态与重绑

空宿主仍然合法。只改语气，不改状态机。下列字符串是 PR1 **锁定**文案（owner 2026-08-14 选定 bind 词汇），实现时按此写入，不要再换成 Campus 短句。

| 状态 | 现文案 | PR1 锁定 |
| --- | --- | --- |
| Window `.unbound` | Stream a macOS window onto the canvas. / Pick a window | *Bind a window to this tile.* / **Bind window** |
| Window `.sourceMissing` | `{app} has no matching window open.` / Retry | 保留。这是解析失败，不是未绑定 |
| Web 无 homepage | Put a page on the canvas. | *Bind a page to this tile.* |
| Web 地址栏 placeholder | Search or enter address | *Enter a URL* |

齿轮菜单（`tileSettingsEntries`）：

- Window：已有 **Choose window…** / **Change window…** / **Disconnect** / **Bring app to front**。把未绑定的 Choose 改成 **Bind window…**。Disconnect 保持——它清除意图，不是关 tile。
- Web：现有 Reload / Back / Forward / Open externally。**PR1 不加 Change page…，也不加 Unbind page。** 点空 web tile 时 `beginEditing()` 已 focus 地址栏；有 homepage 时地址栏 Return 已发 `webAddressSubmitted`。清 homepage = 关 tile。

### Agent：语义、数据向、一跳创建

不新增「绑定平台」工具。扩现有工具。

**`mosaic_create_tile`**

| 参数 | 约束 |
| --- | --- |
| `url` | 仅 `kind=web`。经 `WebAddress` 解析。非法 → `MCPToolFailure` |
| `window_id` | 仅 `kind=windowStream`。与 `mosaic_bind_window` 相同：来自 `mosaic_list_windows`，本登录会话有效 |

两者同时出现、或用在错误 kind 上 → 失败。

有绑定参数时的顺序（写进 `AgentToolTests`）：

1. `kind=windowStream`：`listSources()`，找不到 `window_id` 则失败（文案与 `mosaic_bind_window` 相同，提示 id 会变）。
2. `kind=web`：`WebAddress` 失败则失败。
3. 分配 `id`，`send(.createBoundSurface(id:surface:at:workspaceID:title:))`。`at: nil`，`workspaceID` 来自参数，`title` 来自参数（省略则 `""`，让 reducer 用 host / app 名）。
4. 若 `nodes[id]` 仍不存在 → `MCPToolFailure`（无房间或 id 碰撞），**不要** bind。
5. window：`windowRuntime.bind(id, source)`，用刚才那条 `WindowStreamSource`，不是事后 `resolve`。
6. 返回现有 `tile_id` / `kind` / `title` / `frame`，加上：
   - web：`homepage`（规范化绝对 URL）、`host`
   - window：`app` / `bundle_id` / `window_title` / `status`（`windowRuntime.status(id)`，此时应已不是 `.unbound`）

无绑定参数时行为不变：走 `agent.createTile`，window / web 为空。`content` 参数**继续**只表示 note/sticky 正文（以及 recipe 内部已经在用的 web URL，见下）。不要教 MCP 调用方用 `content` 传 URL。

**`prReview` / `storedContent`（第三条创建路，不要「修」）**

`PRReviewRecipe` 经 `installPRReview` → `AppFeature.storedContent(for: .web, url)` 种带 homepage 的 web tile。它不是 `createBoundSurface`，也没有 sheet。

- 不要改道到 `createBoundSurface`。
- 不要从 `storedContent` 拿掉 web URL 接受。`mosaic_create_tile` 的 `content` 对 web 仍会被 `storedContent` 规范化——这是 recipe 和任何已有内部调用的后盾，不是 MCP 正路。

**`mosaic_set_web_address`**（新，小，PR2）

对称于 `mosaic_bind_window`。发 `webAddressSubmitted`。输入：`tile_id` + `url`。拒绝非 web tile。这补上今天的洞：agent 不能重绑已有 web tile（`mosaic_update_tile` 会拒）。

**不改**

- `mosaic_bind_window` / `mosaic_unbind_window` / `mosaic_list_windows` / `mosaic_focus_window_source`
- 不发明 `mosaic_bind_surface`
- 不发明坐标、点击、选窗 UI 自动化（M5 仍是 non-goal）

**`mosaic_read_canvas`**

window tile 已有结构化 `window` 块。给 web 加一块，字段名避免被读成「用户正在看的页」：

```json
"web": {
  "bound": true,
  "homepage": "https://example.com/path",
  "host": "example.com"
}
```

`homepage` 是 `Tile.content` 里存的地址，不是 session 当前 URL。跟链、后退只活在 `WebSessionStore`，有意不出现在这里——与今天 agent 只能读 `content` 的语义相同。未绑定：`bound: false`，`homepage` / `host` 为 null。

### 画布热路径与 TCA

本功能是创建 / 表单 / 持久化，**不是**指针热路径。

- 禁止在 `mouseDragged` / 选窗缩略图刷新里 `store.send`。
- Sheet 生命周期跟现有 `windowPicker` 一样：`AppFeature.State` 里一个 optional target，`MosaicRootViewController.observe` 里 present / dismiss。
- `WindowStreamSessionStore.bind` / `WebSessionStore.open` 仍在 view 层（以及 MCP 工具里的 `windowRuntime.bind`）。Reducer 只写 `content`。
- 撤销：`createBoundSurface`、已有的 bind / unbind / homepage 提交，都是结构编辑。session 的关闭只发生在 undo/redo 的 send 点 helper 上，见上文「一枪的撤销与 session」。

### 终端：为什么不收

`TerminalNodeView` 的 cwd 来自包含它的 region（再退到 room），不是用户挑的「表面」。把 Terminal 收进绑定菜单会暗示存在一种 Mosaic 并不持久化的「绑到某目录的 shell」（目录在容器上，不在 tile 上）。Agent tile 已经通过 `agent` 参数绑了 CLI。空 terminal 开壳即用，和空 window 不同。

这不是未决的 MVP 选择题。以后若要做，单独决定是否把 cwd 钉进 `content`。

---

## API / Interface Changes

### 创建：现在 vs MVP

**现在（人）**

```text
右键 → Web / Window
  → CanvasFeature.createTile(kind:at:)
  → 空 tile，标题 "Web" / "Window"
  → 用户再在地址栏回车，或点 Pick a window
  → webAddressSubmitted / windowPickerSubmitted
```

**MVP（人）**

```text
右键 → Web… / Window…
  → AppFeature.bindSurfaceRequested
  → sheet / picker
  → createBoundSurface          // 一条撤销；清 sheet
  → window 且节点存在则 bind    // 活 CGWindowID，reducer 之外
```

**现在（agent）**

```text
mosaic_create_tile { kind: "windowStream" }
mosaic_list_windows
mosaic_bind_window { tile_id, window_id }

mosaic_create_tile { kind: "web" }
# 没有一等的设 URL 方式；文档还禁止用 content
```

**MVP（agent）**

```text
mosaic_create_tile { kind: "web", url: "https://example.com" }
mosaic_create_tile { kind: "windowStream", window_id: 501 }

# 重绑（已有）
mosaic_bind_window { tile_id, window_id }
# 重绑（新，对称）
mosaic_set_web_address { tile_id, url: "https://example.com" }
```

### `AppFeature` 新增 / 收窄

```swift
case bindSurfaceRequested(kind: CanvasNodeKind, at: CanvasPoint?)
case createBoundSurface(
  id: CanvasNodeID,
  surface: BoundSurface,
  at: CanvasPoint?,
  workspaceID: UUID?,
  title: String
)
case webAddressSheetCancelled
```

Picker 取消继续 `windowPickerCancelled`。`isUndoableEdit` 只加入 `createBoundSurface`。呈现 / 取消不是编辑。

`storedContent` **不要**为了让 `agent.createTile` 吞下 window JSON 而放宽。也不要从 web 分支拿掉 URL 规范化——recipe 靠它。

### MCP schema 增量

`mosaic_create_tile` 增加可选属性（伪 schema，风格与现有 `objectSchema` 一致）：

```swift
"url": stringProperty("Homepage for a web tile. https is assumed when the scheme is omitted."),
"window_id": integerProperty(
  "Window to show, from mosaic_list_windows. windowStream only.",
  minimum: 1,
  maximum: Int(UInt32.max)
)
```

描述里删掉「only a note carries content」和「windowStream arrives empty」的绝对说法。改成：note/sticky 用 `content`；web 用 `url`；windowStream 用 `window_id`（省略则仍为空，再 `mosaic_bind_window`）。

### 视图层接线

| 位置 | 变化 |
| --- | --- |
| `CanvasWorkspaceViewController` | Web / Window 菜单走 `onBindSurfaceRequested`；齿轮未绑定项改 **Bind window…** |
| `MosaicRootViewController` | present web sheet；picker 支持 `nodeID == nil`；create **成功后再** bind；`undo` / `redo` / toast / agent undo 走 `performCanvasUndoRedo`（send 前快照，send 后 close）。**禁止**观察 `canvas.nodes` |
| `WindowPickerViewController` | 无 API 变化；创建流副标题按 `currentBinding == nil` |
| `WebAddressSheetViewController` | 新，仿 `TileRenameViewController` |
| `WebNodeView` / `WindowStreamNodeView` | 空态 / 地址栏 placeholder 字符串 |
| `CanvasFeature.createTile` | 不改签名 |

---

## Data Model Changes

**无 schema 迁移。** `MosaicPersistence/Records.swift` 的 `Tile.content` 仍是 `TEXT`。

| Kind | `content` 格式 | 编解码 | 运行时（不进库） |
| --- | --- | --- | --- |
| `web` | 规范化绝对 URL，裸文本 | `WebAddress.contentValue` | `WKWebView`、滚动、当前 URL |
| `windowStream` | 排序键 JSON：`applicationName` / `bundleIdentifier` / `windowTitle` | `WindowStreamBinding.contentValue` | `CGWindowID`、`SCStream`、帧 |

重启行为不变：web 打开 homepage（不是上次跟到的链接）；window 经 `WindowStreamCatalog.resolve` 重绑，失败则 `.sourceMissing`。

克隆（`CanvasFeature.cloneTile`）已复制 `content`，因此绑定一起走。新 id 没有运行时会话——window 按 binding 再 resolve，web 再开 homepage。不要特殊处理。

`installPRReview` 继续用 `storedContent(for: .web, slot.content)` 写 homepage。不是本功能的迁移对象。

CloudKit：`content` 已在 tile 记录上。绑定是结构化文本，不是帧。无新同步字段。

预计存储：每个绑定 < 500 字节。对本地 SQLite 可忽略。不要把缩略图或 pixel buffer 写入 `content`。

---

## Alternatives Considered

### A. 新 kind：`bound` / `card`（默认不采用）

把「用户表面」收成第三种 kind，内部再分 URL vs 窗口。

| 优点 | 缺点 |
| --- | --- |
| 菜单上「这是用户的东西」更醒目 | `WKWebView` 和 `SCStream` 没有共享运行时；kind 会变成伪装成一个的两个 renderer |
| 官方 kind 名单表面上更短 | 现有 `web` / `windowStream`、recipe 的 `includeWeb`、MCP enum、sidebar 图标全要迁 |
| | Inventory 和 Vision 把它们当独立宿主；合并是产品重写，不是 MVP |

**否决，除非** web + windowStream 被证明确实扛不住绑定 UX。当前空态、picker、地址栏已经是绑定 UX，只是语气和创建顺序不对。

### B. 仍先建空 tile，再自动弹出 picker / focus 地址栏（更小，但不是一枪）

菜单继续 `createTile`，`AppFeature` 观察到 `.web` / `.windowStream` 就 `windowPickerRequested` 或通知 view `beginEditing`。

| 优点 | 缺点 |
| --- | --- |
| 改动面最小；`WindowPickerTarget.nodeID` 保持必填 | 取消会留下空 tile |
| 无新 sheet | 创建 + 绑定 = 两步撤销 |
| | 菜单仍像「种一个 Mosaic widget」 |

作 **回退方案**，仅当 PR1 里「picker 先于 tile」在 focus / sheet 托管上卡住。不是首选。若启用，仍必须 create-then-bind，且取消策略要另写。

### C. 插件 / 扩展 SDK

用户提交自定义 tile 包。Campus Inventory 未勾选；Decisions 未决；rain handoff 明确禁止在相邻工作里发明插件系统。

**否决。** 绑定已有宿主已经给出「意外碰撞」，而不打开加载第三方代码的问题。

### D. 终端也作为绑定宿主

创建时问 cwd 或启动命令。

| 优点 | 缺点 |
| --- | --- |
| 三个通用宿主故事完整 | cwd 今天继承自容器；钉到 tile 上与 Git/Files 的目录模型冲突 |
| | 启动命令与 `agent` 子菜单重叠 |
| | 空 terminal 已经有用（开壳即用）——和空 window 不同 |

**推迟**，不是本设计的开放题。见 Non-Goals。

---

## Security & Privacy Considerations

| 威胁 | 缓解 |
| --- | --- |
| `javascript:` / 非 http(s) URL | 已有 `WebAddress`；创建 sheet 和 `url` 参数都走它。不放宽。 |
| Agent 伪造 `WindowStreamBinding` JSON | `storedContent` 继续丢弃 windowStream 的自由文本。活绑定必须来自 `mosaic_list_windows` 的 `window_id`，并在 create 成功后 `bind` 那条 source。 |
| create 失败仍开着 SCStream | 禁止 bind-then-create；no-op 之后不得 `bind`。 |
| 把 `CGWindowID` 写入库 | 禁止。重启后句柄无效，甚至会指向别人的窗。 |
| 屏幕录制范围 | 不变。仍是单窗口 `SCStream`，不是桌面采集。权限文案保持「another app's window」。 |
| 点击穿透 / 键盘注入 | 仍不进产品。Accessibility 仍不申请。 |
| 绑定了不该给旁观者看的窗 | 与今天相同：tile 显示像素。房间是本机的。无新分享面。 |
| MCP 在本机 socket 上创建绑定 | 与现有 tile 工具同一信任边界。不新增网络面。 |

---

## Observability

本地优先应用，无远程度量后端。MVP 用现有探针：

- `mosaic_read_canvas`：window 的 `status` / `frame_count` / `fps`；web 的 `homepage` / `host` / `bound`。
- `WindowStreamSessionStore` 已有 status 机（`unbound` / `connecting` / `streaming` / `sourceMissing` / `denied` / `failed`）。不要新枚举。一枪 window 创建的返回 `status` 必须来自 bind 之后的 runtime，不是 `.unbound`。
- 测试即断言：`createBoundSurface` 的 memento、placement 两分支、取消 / 失败清 sheet、create 失败不开流、非法 `url` / 错 kind 失败、经 undo send 点后该 id 的 session 已 close、切房间不 close 前一房间的 session。
- 不要为每次绑增加面包屑日志。Picker / 权限失败已有 sheet。

告警：无。Screen Recording 拒绝仍是 tile 内空态（`.denied`），不是崩溃。

---

## Rollout Plan

无 feature flag。Mosaic 是单用户本机应用；行为挂在创建菜单和两个 MCP 参数上。

| 阶段 | 内容 |
| --- | --- |
| PR1 | 人的一枪创建 + 空态语气。旧的空 web/window tile 继续加载。 |
| PR2 | 叠在 PR1 上：agent 一枪参数 + 活 `bind` + `mosaic_set_web_address` + `read_canvas.web`。 |
| 回滚 | 按栈 revert（先 2 后 1）。无 migration 可逆。`content` 格式未变。 |

会因文案失败、必须和 PR1 一起改的测试：

- `WindowStreamTilePresentationTests`（`WindowStreamTests.swift`）断言 `actionTitle == "Pick a window"`。
- `WindowStreamMenuTests` 断言未绑定项标题 **Choose window…**。
- `WebNodePlaceholderTests` 只要求 `message.contains("page")`，*Bind a page to this tile.* 仍过；不必为它改断言，除非改掉 “page”。

**不会**仅因 **Web…** / **Window…** 失败的测试：`RainTileTests`、`AgentMenuTests`、`FilesTileTests` 断言的是 item id（`CanvasNodeKind.web.rawValue` 等），不是标题。id 保持不变。

现有房间无需迁移：未绑定的 web/window tile 保持合法；已绑定的继续 resolve。

---

## Open Questions

无。文案语气已由 owner 于 2026-08-14 定为 bind 词汇，见 Key Decisions。Terminal 是否在未来成为绑定宿主已放在 Non-Goals。

---

## Key Decisions

| 决策 | 理由 |
| --- | --- |
| 不新增 kind | `web` + `windowStream` 已是通用宿主。新 kind 会把两个运行时假装成一个，并强迫迁移 recipe / MCP / 侧栏。 |
| 菜单保持顶级 **Web…** / **Window…** | 可扫；item id 不变；不暗示以后往 Bind 里塞 Music。 |
| 空态 / 菜单 / sheet 用 bind 词汇 | Owner 2026-08-14 选定。锁定：*Bind a window to this tile.* / **Bind window** / **Bind window…** / **Web…** / **Window…** / **Open a page** / *Enter a URL* / *Bind a page to this tile.* 不改创建顺序或 sheet 是否存在。 |
| 先问表面，取消不落 tile | 「绑定」是动作。取消不应留下空 Mosaic widget。 |
| 先 `createBoundSurface`，成功后再 `bind` 活窗口 | 与今天 picker / `mosaic_bind_window` 两半一致。bind-first 会在 create no-op 时留下无主 `SCStream`。`window_id` 必须开流，不能只铸 JSON。 |
| 人传 `title: ""`，让 reducer 命名 | 传入 `defaultTitle` 会锁死 “Web” / “Window”。Agent 若带了 `title` 则尊重。 |
| Placement 按调用方分支，不混两套算法 | `at != nil` = `createTile` 的 `placementFrame`；`at == nil` = `agent.createTile` 的 workspace / `freeFrame`。 |
| `createBoundSurface` 用 `BoundSurface` 枚举 | kind 由关联值推出，避免 `kind` + 两个 optional 对不上。 |
| 成功或失败都清 `windowPicker` / `webAddressSheet` | observe 只在 nil 时 dismiss；坏确认不能卡 sheet。取消复用 `windowPickerCancelled` + `webAddressSheetCancelled`。 |
| 无房间 / 重复 id → 清 sheet 后 no-op；成功则 `persistCanvasEffect` | 对齐 `agent.createTile`。本 action 不会撞上 `canvas(.createTile)` 的 persist 臂。 |
| undo/redo 只在 send 点 close session | 今天的 undo 不管 session；`deinit` 只 deactivate。一枪 bind 之后必须补上。对节点集合做 diff 会在切房间 / 搬 tile 时误杀活 session（`deleteSelection` 已禁止这种 GC）。 |
| Web 创建用小 sheet；地址栏只重绑 | 真一枪、取消无残留。齿轮不加 Change page… / Unbind page。 |
| 扩 `mosaic_create_tile`，不造 `mosaic_bind_surface` | 语义工具保持小。`agent` / `url` / `window_id` 是按 kind 的一等字段。 |
| 无绑定参数的 `mosaic_create_tile` 仍可建空宿主 | 现有测试和「稍后绑」依赖它。人的菜单默认一枪。 |
| 加小工具 `mosaic_set_web_address` | 对称 `mosaic_bind_window`。否则 agent 无法重绑 web。 |
| Recipe 继续走 `storedContent` | `prReview` 已经种 homepage。不要改道，也不要拿掉 web URL 接受。 |
| `read_canvas.web.homepage` 是库存地址 | 当前导航是 session，有意不暴露。 |
| Terminal 不进绑定流 | 它绑的是容器目录和可选 CLI，不是用户挑的表面。 |
| 无 schema、无插件、无 MusicKit、无 recipe 扩张 | 决策日志里这些仍开放或已推迟。MVP 只改创建顺序和语气。 |
| 画布热路径不进这条 feature | Sheet + persist 走 `AppFeature`，与其它用户编辑相同。 |

---

## PR Plan

两个**叠放**的 PR：PR2 在 PR1 合入之后再合。不是两条互不依赖的线。不要平台重写。

### PR 1 — 一枪创建（人）与绑定语气

**标题：** Bind web and window surfaces at create time

**依赖：** 无

**文件 / 组件：**

- `MosaicFeatures/AppFeature.swift` — `BoundSurface`、`bindSurfaceRequested`、`createBoundSurface`、`WebAddressTarget`、`webAddressSheetCancelled`；`WindowPickerTarget.nodeID` 改为可选；成功 persist；始终清 sheet
- `MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift` — 菜单走回调；未绑定齿轮 **Bind window…**
- `MosaicFeatures/MosaicRootViewController.swift` — present web sheet；picker `nodeID == nil` 时 create 成功后再 bind；`performCanvasUndoRedo` 包住 `undo(_:)` / `redo(_:)` / toast / agent undo-redo 闭包。不订阅节点集合，不在 `roomLoaded` / 关房间 / `moveTilesToRoom` 上跑
- `MosaicFeatures/Agent/MosaicAgentServer.swift` — `mosaic_undo` / `mosaic_redo` 走上述闭包，不要直接 `store.send` 绕过 close
- `MosaicFeatures/WebAddressSheetViewController.swift` — 新，仿 `TileRenameViewController`
- `MosaicFeatures/WindowPickerViewController.swift` — 创建流副标题（`currentBinding == nil`）
- `MosaicCanvas/WebNodeView.swift`、`WindowStreamNodeView.swift` — 空态 / placeholder / 地址栏字符串
- 测试：
  - 新的 `createBoundSurface`：placement 两分支、标题、撤销、无房间 / 重复 id、失败也清 sheet
  - undo send 点：一枪 + ⌘Z 后该 id 的 session 已 `close`；切房间不 `close` 前一房间仍在跑的 web/window session
  - `WindowStreamTileTests`（现有 pick / rebind / undo 保持）
  - `WindowStreamTilePresentationTests`、`WindowStreamMenuTests`、`WebNodePlaceholderTests` / `WebTileTests`（按实际断言改文案）
  - 菜单仍按 **id** 断言 Web / Window 存在且不再对它们发 `createTile`

**说明：** 人的路径变成绑定。取消不落 tile、不开流。一步撤销并 close session。Agent 行为除空态字符串外不变。`CanvasFeature.createTile` 签名不动。不加 Change page…。

### PR 2 — Agent 一枪与 web 对称

**标题：** One-shot mosaic_create_tile bindings + mosaic_set_web_address

**依赖：** PR 1（必须已有 `createBoundSurface` 与 create-then-bind）

**文件 / 组件：**

- `MosaicFeatures/Agent/MosaicAgentServer.swift` — `url` / `window_id`；create 成功后 `windowRuntime.bind`；`mosaic_set_web_address`；`read_canvas` 的 `web.homepage` 块；改 `mosaic_create_tile` 描述
- `MosaicFeaturesTests/AgentToolTests.swift` — 一枪 web/window；返回的 `status` 不是 unbound；非法 url；错 kind；create 失败不 bind；set address；read_canvas.homepage
- `MosaicMCP` schema 辅助仅在现有 `createTileTool` 需要时

**说明：** 人与 agent 同 reducer。保持 `mosaic_bind_window`。不新增通用 bind 工具。不改 `storedContent` 的 web 接受，以免弄坏 `prReview`。

---

## Risks

| 风险 | 严重度 | 缓解 |
| --- | --- | --- |
| `WindowPickerTarget.nodeID` 变可选，重绑路径回归 | 中 | 现有 `WindowStreamTileTests`（pick / rebind / undo）保持；补 `nodeID == nil` 且 create-then-bind 用例 |
| create 失败仍开着流 | 高 | 禁止 bind-first；`nodes[id]` 不存在则不 bind |
| undo 留下采集 session | 中 | 只在 undo/redo send 点快照再 close；测「一枪 + ⌘Z → 该 id 的 store session 已 close」。另测切房间 **不** close 前一房间仍在跑的 web/window session |
| Placement 抄错算法 | 中 | 测试：带 `at` 对齐 `createTile`；不带 `at` 对齐 `agent.createTile` |
| 文案测试失败 | 低 | 只改真正断言字符串的用例（见 Rollout） |
| 实现者「修正」`storedContent` 弄坏 recipe | 中 | 明确第三条路径保持；PR2 禁止删 web URL 接受 |
| Sheet 盖住 maximize 窗 | 低 | 走现有 `ensureSheetsAreHosted` / `windowPicker` 托管 |
| 范围滑向插件或 MusicKit | 高（产品） | Non-goals 表；实现时拒绝新 kind |

---

## References

- `Documentation/Mosaic · Vision & Scope.md` — 不承诺真嵌入
- `Documentation/Mosaic · Campus Feature Inventory.md` — 自定义 tile / extension 未勾选；window stream 已接入
- `Documentation/Mosaic · Architecture & Data Model.md` — 持久化边界；binding 在 `content`
- `Documentation/Mosaic · Decisions & Open Questions.md` — 插件问题仍开放；window stream 已结算
- `Documentation/Mosaic · Window Stream Investigation.md` — 单窗口流；无 reparent；无点穿
- `Documentation/Mosaic · Workflow Recipes.md` — 用户自写 recipe 仍开放；偏好语义动作
- `Documentation/Mosaic · Handoff · Alignment Guides & Digital Rain.md` — 不要发明插件系统
- `Documentation/Mosaic · Open Issues.md` — W1–W5 window stream；C1 web 已修
- `MosaicPackage/Sources/MosaicCore/CanvasModels.swift` — `CanvasNodeKind`
- `MosaicPackage/Sources/MosaicCore/WindowStream.swift` — `WindowStreamBinding` / `WindowStreamCatalog`
- `MosaicPackage/Sources/MosaicCore/Web.swift` — `WebAddress` / `WebPolicy`
- `MosaicPackage/Sources/MosaicFeatures/AppFeature.swift` — `storedContent`、`windowPickerSubmitted`、`webAddressSubmitted`、`agent.createTile`、`installPRReview`
- `MosaicPackage/Sources/MosaicFeatures/Canvas/CanvasFeature.swift` — `createTile`、`placementFrame`、`defaultTitle`、`defaultSize`
- `MosaicPackage/Sources/MosaicFeatures/Canvas/CanvasWorkspaceViewController.swift` — 创建菜单、齿轮
- `MosaicPackage/Sources/MosaicFeatures/WindowPickerViewController.swift` — 自建选窗器
- `MosaicPackage/Sources/MosaicFeatures/Agent/MosaicAgentServer.swift` — `mosaic_create_tile`、`mosaic_bind_window`
- `MosaicPackage/Sources/MosaicPersistence/Records.swift` — `Tile.content`
- `MosaicPackage/Sources/MosaicCanvas/WindowStreamSessionStore.swift` — `bind` / `close` / `deactivate`
