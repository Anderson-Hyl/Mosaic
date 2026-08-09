# Window Stream · 调查结论与 Spike 交接

**Session:** Grok `019fe50b-3ecd-7153-9ec9-0c61bce57b72`  
**Title:** Beyond Terminal: Other Apps as Tiles Feasibility  
**Date:** 2026-08-09  
**Demo path:** `Demos/WindowStreamDemo/`（独立目标，**不**进 Mosaic app / package）  
**Status:** 画面流**已接入 Mosaic**（`windowStream` tile，2026-08-09）。点击穿透**没有**接入，仍只在 demo 里。

其他 agent 若要继续「外窗 tile / Native app stream」工作，**先读本文 + 「已接入产品的形态」一节**，不要从零重做 ScreenCaptureKit 探路。

---

## 一句话结论

| 问题 | 答案 |
|------|------|
| 能否在 tile 里 **看到** 其他应用窗口？ | **能。** ScreenCaptureKit 单窗口 `SCStream` → IOSurface → `CALayer` 已在 demo 里跑通。 |
| 能否像 note/terminal 一样 **真正嵌入** 第三方 App？ | **不能**（公开 API）。对方窗口仍属其进程；Mosaic 只拿到像素。 |
| 能否在 tile 里 **点一下操作** 对方？ | **半可行。** 坐标映射 + `CGEvent` 注入已做；需 Accessibility；拖拽/滚轮/键盘更脆。 |
| Mosaic 里现在长什么样？ | `windowStream` tile：中间一个「Pick a window」按钮 → 自建选窗器 → tile 里出现实时画面。点画面（或标题栏第一个按钮）= 把那个 App 拉到前台。 |

与既有产品边界一致：

- Vision：第一阶段 **不承诺** 真正嵌入任意第三方原生窗口  
- Decisions：第三方窗口 **看**用 window stream，**操作**回到那个 App 本身  
- 风险日志：**外部应用无法真正嵌入**

---

## 已接入产品的形态（2026-08-09）

结论先行：**接了画面，没接输入。** tile 是一块会动的画，不是一个能操作的 App。

### 用户看到的流程

1. 右键画布 → **Window**，tile 立刻创建，中间一个 **Pick a window** 按钮  
2. 点它 → 选窗 sheet：搜索框 + 按 App 分组的缩略图网格（`SCScreenshotManager` 取静帧）  
3. 选中 → **Show window**（或双击卡片）→ tile 里出现实时画面  
4. 点画面 = 把真 App 拉到前台；标题栏第一个按钮（`arrow.up.forward.app`，绑定后才出现）
   是同一个动作；齿轮菜单里有 Change window / Bring app to front / Disconnect

空态的图标、文案和胶囊按钮是照 Campus 的 tile 做的。标题栏没有跟着做成浮动药丸——
Mosaic 的 note / terminal tile 用的是现有那套 chrome，只给一种 kind 换样式会更难看。

### 不激活时会不会停

不会。tier 决定帧率而不是「开/关」：unfocused 但看得见 = `.preview` = 15 fps，
聚焦 = 30 fps。只有两种情况画面会冻住，而且都是有意的——缩到看不清了
（`.thumbnail`），或者同时想跑的流超过了 `maxConcurrentStreams`（聚焦的那个永远
保得住名额）。Campus 在这一点上似乎是不更新的。

实测（`Stats.frameCount` 通过 `mosaic_read_canvas` 采样，源是一个 60 Hz 的测试窗口）：
focused 30 → unfocused 15 → refocused 30，来回切五次都稳定。

### 两个已经修掉的坑，别再踩回去

第一次接进来时这条路是坏的：切走再切回来，tile 就永久静止了，而且
`status` 一直显示 `streaming`，delegate 也不报错。原因有两个，都很安静：

1. **不要改 `SCStream` 正在用的那个 `SCStreamConfiguration` 再传回去。**
   改帧率时必须 **新建** 一个完整的 configuration 交给 `updateConfiguration`。
   复用同一个对象会让流「活着但不发帧」。
2. **不要长期持有 `CVPixelBuffer`。** 被持有的 buffer 不回到采集池；池一空，
   流同样安静地停住。冻结用的静帧改成每 1.5s 转一张 `CGImage`
   （`stillRefreshInterval`），`queueDepth` 也从 3 提到 6。

诊断办法记在这里，因为没有它就只能靠猜：`mosaic_read_canvas` 里每个 window tile
带 `frame_count`，是单调递增的。**隔一秒读两次**就能区分「流死了」和「窗口没变化」
——`fps` 是平均值，静止窗口本来就只有个位数，看不出区别。

### 最大化 / 其他 Space 的窗口

能选。`SCShareableContent` 必须用 `onScreenWindowsOnly: false`——全屏窗口在自己的
Space 上，从别处看就是 off-screen，用 on-screen 列表会**恰好**把最值得看的窗口滤掉
（Campus 似乎就有这个限制）。代价是列表里混进一堆 AutoFill / service agent 的隐形
窗口，所以 `isPickable` 的规则是：**有标题，或者在屏幕上**。

### 代码地图

| 层 | 文件 | 负责 |
|----|------|------|
| 模型 | `MosaicCore/WindowStream.swift` | `WindowStreamBinding` / `WindowStreamSource` / `WindowStreamCatalog` / `WindowStreamPolicy` |
| 运行时 | `MosaicCanvas/WindowStreamSessionStore.swift` | `SCStream` 生命周期、帧、重绑、并发上限、缩略图 |
| 视图 | `MosaicCanvas/WindowStreamNodeView.swift` | tile chrome、占位状态、Focus source |
| 选窗 | `MosaicFeatures/WindowPickerViewController.swift` | 搜索、分组、缩略图网格 |
| Agent | `MosaicFeatures/Agent/WindowRuntimeClient.swift` | `mosaic_list_windows` / `bind` / `unbind` |

### 三个决定，和它们的理由

**1. 存 bundle id + 标题，不存 `CGWindowID`。** 窗口 id 是本次登录会话的句柄，重启后
指向不了任何东西。绑定放在 tile 现成的 `content` 列里（JSON），不新增 schema。
重绑规则在 `WindowStreamCatalog.resolve`：先精确匹配标题，再退到「这个 App 只有一个
窗口」，**绝不**随便挑一个同 App 的窗口——让用户看到自己没选过的窗口比说「找不到」更糟。

**2. 自建选窗器，不用 `SCContentSharingPicker`。** 系统 picker 只给回一个
`SCContentFilter`，拿不到稳定 windowID：tile 就说不出自己绑了什么、重启后重绑不了、
也没法把源 App 拉到前台。这些恰好是 tile 的全部价值。

**3. 离开视口就停流。** terminal session 必须活过 culling（状态只有 Mosaic 有），
window stream 相反——状态在对方 App 里，停掉不丢任何东西。所以
`WindowStreamPolicy`：thumbnail 停流冻结在最后一帧、preview 15 fps、live 30 fps，
并且同时最多 4 路（`maxConcurrentStreams`，聚焦的 tile 永远保得住名额）。
**这几个数字仍然是拍的**——真要定，先填 demo 的 `NOTES.md`。preview 一开始定的是
6 fps，实机看像幻灯片，才提到 15；顺带注意帧率上限对**不变化**的窗口是零成本，
ScreenCaptureKit 只在内容变化时发帧，所以低帧率省下来的没有直觉上那么多。

### 明确没做

- 点击穿透 / 键盘注入：`InputForwarder.swift` 还在 demo 里，产品里没有引用，
  Mosaic 也没有申请 Accessibility
- 源窗口改变大小时重开流（现在靠 `.resizeAspect` letterbox 兜着）
- 多屏回归

---

## 背景：terminal tile 成功了什么

Terminal 能做成真 tile，是因为：

```text
本进程 PTY + SwiftTerm 渲染 + TerminalSessionStore
  ≠ 嵌入 Terminal.app
```

| 事实 | 含义 |
|------|------|
| `LocalProcessTerminalView` | 本进程内容，可 first responder |
| `TerminalSessionStore` | 会话在 canvas 之上，culling 不杀进程 |
| 三档 tier | live / preview / thumbnail |
| `hitTest` 分流 | title bar / resize 归画布，内容归 tile |

**可推广的是这条模式**（本进程实现 + session 与视图分离），不是「把任意已安装 App 塞进 tile」。

---

## 四条路径（调研）

### A. 本进程内容 tile — **可行，应优先**

| Kind | 技术 | 与现架构 |
|------|------|----------|
| Web | `WKWebView` | 高；可复用 session store |
| Agent | PTY / agent CLI | 极高；terminal 变体 |
| Diff / 预览 / 大纲 | 自研 / `QLPreview` / `PDFView` | 高 |

与 terminal 同一约束：昂贵状态放在 canvas **之上** 的 store；仅策略允许时 `.live`；`hitTest` 与画布分流。

### B. 真正 reparent 第三方 `NSWindow` — **不可行**

- 无合法公开 API 把别的 App 的 window 嵌进自己的 `NSView`
- 旧跨进程嵌套技巧不能作为现代 macOS + SIP 产品基础

### C. 窗口流 ScreenCaptureKit — **半可行（demo 已证）**

| 能做 | 不能指望 |
|------|----------|
| Tile 内实时画面 | 像素 = 嵌入 |
| 与 pan/zoom 共存（缩略/预览） | 缩放后坐标与真窗一一对应很脆 |
| 可选 `CGEvent` 点击穿透 | 录屏 + 辅助功能双权限；焦点/快捷键易碎 |
| 低频帧作 thumbnail | 多路 live 的 CPU/GPU 与权限负担 |

### D. Launch 外部 App — **可行，但不是 live tile**

`NSWorkspace` 打开 Xcode / Simulator / Fork 等：可绑目录与元数据，窗口在 Mosaic **外**。适合「从工作台跳到工具」。

---

## Demo：已验证什么

路径：`Demos/WindowStreamDemo/`

```bash
cd Demos/WindowStreamDemo
./run   # xcodegen → xcodebuild Automatic 签名 → open
```

### 已实现能力

| 能力 | 实现要点 |
|------|----------|
| 单窗口实时流 | `SCStream` + `SCContentFilter(desktopIndependentWindow:)` |
| 零拷贝预览 | 帧 `IOSurface` / `CVPixelBuffer` → `CALayer.contents`（`StreamPreviewView`） |
| 列表选窗 | `SCShareableContent`，排除本进程 |
| 系统选窗 | `SCContentSharingPicker`（**注意：** 系统 picker 路径可能没有稳定 `windowID`，点穿需要列表选窗） |
| 状态 | FPS、分辨率、app/标题 |
| Focus Source | 把真实 App 拉到前台（不注入点击） |
| Click through | letterbox 映射 → 实时 `CGWindowList` bounds → `CGEvent` 左键 down/up（`InputForwarder`） |
| 签名 | 与主工程同 Team `J24ZKG6Q2X`，Xcode Automatic + hardened runtime；bundle `com.stareraadaspace.mosaic.wsdemo` |

### 源码地图

```text
Demos/WindowStreamDemo/
  project.yml / run / Info.plist / entitlements
  Sources/
    WindowCaptureSession.swift   # SCStream 生命周期、列表、stats
    StreamPreviewView.swift      # IOSurface 预览 + letterbox 命中映射
    InputForwarder.swift         # Accessibility + CGEvent + CGWindow 几何
    DemoViewController.swift     # 工具栏、权限条、假 tile chrome
    AppDelegate.swift / main.swift
  README.md                      # 如何跑、权限、限制
  NOTES.md                       # 本地实测表（FPS / 遮挡 / CPU）— 请边试边填
```

**主工程未改：** 不碰 `MosaicPackage`、不新增 `CanvasNodeKind`、不写 Screen Recording 进 Mosaic 的 Info.plist（接入时再做）。

---

## 踩过的坑（接入时必读）

### 1. TCC / 屏幕录制

- 必须是 **真实 `.app` bundle**，不能只跑裸 Mach-O 并指望设置里稳定出现条目  
- ad-hoc 每次 rebuild **CDHash 变** → TCC 对不上 → API 仍 Denied  
- 手搓 `codesign` + Development 证书、**无** Automatic provisioning → 本机曾出现 **SIGKILL / “malware”**  
- **正确做法：** XcodeGen + `CODE_SIGN_STYLE=Automatic` + `DEVELOPMENT_TEAM`（与 Mosaic 相同）  
- 授权后常需 **⌘Q 再启动** 才生效  
- 用 `SCShareableContent` 实际 list 结果做权限条，不要只信 `CGPreflightScreenCaptureAccess`  
- 重置：`tccutil reset ScreenCapture com.stareraadaspace.mosaic.wsdemo`

### 2. Gatekeeper / 启动方式

| 方式 | 本机结果（调查时） |
|------|-------------------|
| 手动 Development 签名 + `open` | 标 malware / 被删 |
| Automatic 签名 + `open` | 正常 |
| ad-hoc 直接 exec | 能跑但 TCC 不稳 |

始终用 demo 的 `./run`。

### 3. Swift 6 + ScreenCaptureKit

- sample buffer 回调在 capture 队列：handler 需 `nonisolated`，再 hop 到 MainActor  
- 跨 actor 传递 `CVPixelBuffer` 时注意 retain / sending（demo 用 `Unmanaged.passRetained`）  
- `SCContentSharingPicker` API 签名随 SDK 变；以当前 SDK 的 `setConfiguration(_:for:)` / `present` 为准

### 4. 点穿

- **Screen Recording** 只管画面；**Accessibility** 才管注入  
- 优先用 **窗口列表** 选窗（有 `CGWindowID`）；System Picker  alone 不够点穿  
- 用 **实时** `CGWindowListCopyWindowInfo` 算 bounds，不要信 stream 启动时的 `SCWindow.frame`  
- 多屏、源窗标题栏、letterbox 都会引入偏移；demo 已做 letterbox 映射，未做全面多屏回归  

---

## 对 Mosaic 产品的含义

### 应该做的（真 tile）

1. **Web** — `WKWebView` + session store（下一类高价值 kind）  
2. **Agent** — 复用 terminal 基础设施  
3. 文档 / diff / 预览 — 本进程控件  

### 可以做的（外链 / 元数据）

4. **Launch tile 或 workspace 动作** — 记录 bundle id / URL / 目录，`NSWorkspace` 打开  

### 已做（window stream）

5. 监视 tile 已落地，形态见上面的「已接入产品的形态」。当初列的接入建议全部照做了：
   `windowStream` kind、`WindowStreamSessionStore`、三档 tier、
   `NSScreenCaptureUsageDescription`、culling 停流、click-through 不作为主交互。

### 明确不要做的

- 宣称「任意 App 嵌进 Mosaic」  
- 把 window stream 当 terminal 同类「可深度操作」tile 主路径  
- 在没有证据的情况下同时开很多 live 流  

---

## 建议的后续工作（给下一任 agent）

按优先级：

1. **填 `Demos/WindowStreamDemo/NOTES.md`，然后回来调 `WindowStreamPolicy`**  
   Notes / Safari / Terminal / Xcode 各一路：FPS、延迟、最小化 / 其他 Space / 遮挡、
   1 路和 4 路的 CPU。现在产品里的 6 / 30 fps 和上限 4 **没有实测支撑**。

2. **源窗口改变大小**：流的 `width`/`height` 是开流时定的，源窗口变大后画面会被
   letterbox 兜住而不是重开流。要不要跟随，跟随的成本多大。

3. **多屏 / 其他 Space 回归**：捕获在这些情况下是否稳定，缩略图是否还能取到。

4. **Web tile** 仍比继续加深 window stream 更值得优先（真交互、无录屏权限）。

---

## 相关文档

| 文档 | 关系 |
|------|------|
| `Documentation/Mosaic · Vision & Scope.md` | 不承诺真嵌入 |
| `Documentation/Mosaic · Decisions & Open Questions.md` | 看用 window stream，操作回 App |
| `Documentation/Mosaic · AppKit SwiftUI Tech Map.md` | ScreenCaptureKit / Accessibility 条目 |
| `Documentation/Mosaic · Architecture & Data Model.md` | window stream 对象不进库 |
| `Documentation/Mosaic · Campus Feature Inventory.md` | Native app / window stream 清单项 |
| `Demos/WindowStreamDemo/README.md` | 如何跑 demo |
| `HANDOFF.md` | 会话级交接摘要（含本节指针） |

---

## 恢复说明

`Demos/WindowStreamDemo/` 曾只存在于 Grok session 工作区；2026-08-09 从 session  
`019fe50b-…` 的 rewind snapshots **恢复到仓库**。若目录再次丢失，可从  
`~/.grok/sessions/.../019fe50b-3ecd-7153-9ec9-0c61bce57b72/rewind_points.jsonl`  
按 path 前缀 `Demos/WindowStreamDemo` 重建，或本文件 + git 历史。
