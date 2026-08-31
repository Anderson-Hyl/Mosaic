# Companion（iPhone + iPad）

| 字段 | 值 |
| --- | --- |
| 作者 | Mosaic |
| 日期 | 2026-08-20 |
| 状态 | Parked（2026-08-20） |
| 相关 | Attention Layer & Lobby · Vision & Scope · User-bound Surfaces · Decisions & Open Questions · Open Issues |

**暂缓，不要开工。** 2026-08-20：厂商已有 agent remote control（Claude Remote Control、Codex / ChatGPT 手机端）。本文把「离开 Mac 继续会话」和「注意力层的第二块屏」焊在一起——前者会做成更差的厂商客户端。要做须先重想形态（候选：只做跨瓦片 waiting pager + Show on Mac，线程交给各家 remote）。下文是当时的设计快照，不是当前的实现计划。Phase A–E 未排期。

---

## Overview

注意力层（P0–L2，已落地）回答「谁在等我、怎么最快过去」——但答案只在 Mac 前有效。人离开 Mac（沙发上、外出），agent 还在跑：谁在等我、它刚说了什么、回一句 y 还是补一句 prompt，今天都无从知晓。

Companion 是**注意力层的第二块屏**：原生 SwiftUI 的 universal app（iPhone + iPad 同一 target，同仓库新 XcodeGen target），把 House → Room → Tile 降级成列表，把 agent tile 呈现为**消息线程**（类 Claude remote control），配一条轻输入。分工：iPhone 瞟一眼 + 批准 + 回一行，iPad 盯着看，Mac 真正工作。共享以房间为单位（类 per-session `/remote-control`）：只有打开了 Remote Control 开关的房间对 companion 存在；锁屏门铃走 APNs、Mac 直发（见 F）。它不是第二个画布编辑器。

三条铁律（继承既有边界）：

1. **注意力状态是活订阅，永不持久化。** wire 上只有实时推送；Mac app 退出，companion 显示离线并清空。「等你」超过一次连接就是谎言（同 Attention Layer 铁律 1）。
2. **镜头用户所有。** companion 以用户身份行事；唯一的镜头动作是用户点「Show on Mac」（走既有 `.tileSelected(roomID:tileID:)`）。agent 工具面不变。
3. **不集成终端。** 无字节流 tee、无 ANSI 序列化、客户端不链接 SwiftTerm。语义内容来自 Claude Code 会话转录（JSONL）的实时 tail，由 Mac 端解析成中立 wire 形状——客户端永不解析 Claude Code 内部格式。

---

## Background & Motivation

### 产品决策（2026-08-20 讨论，逐条确认）

1. **形态**：原生 SwiftUI，universal（iPhone + iPad 一个 target）。
2. **空间降级为列表**：House（房间行 + waiting 徽标 + 跨房 waiting 收件箱）→ Room（瓦片状态行，waiting 优先）→ Tile。不做画布渲染。
3. **Tile 视图 = 消息线程**，不集成终端；数据源 = 转录 tail。
4. **输入**：文本走现成 `TerminalSessionStore.sendInput` 打进 PTY——等于在 Mac 上打字，转录自然回显，两端线程一致；快捷键盲发（y / n / 数字 / ⏎ / Esc / 方向键）批准 TUI 提示，上下文 = waiting 状态 + 最近一条 tool_use。
5. **状态实时订阅，不落盘**；不做 CloudKit。
6. **网络方案暂缓（用户明示）**：协议传输无关；v1 局域网（Bonjour + TCP，Network.framework）+ 6 位配对码 → 长期令牌；加密留缝后补（个人 LAN / Tailscale 前提）。Mac 端服务默认关，菜单开关。
7. **v1 只有 claude agent tile 有线程视图**（解析器藏在 `AgentTranscriptSource` 协议后，codex 后加，`~/.codex/sessions/` 已确认存在）；非 agent 瓦片仅状态 + 跳转。

追加决策（2026-08-20 第二轮，逐条确认）：

8. **共享以 Room 为单位**：每个房间有独立 Remote Control 开关（默认关），开了才对 companion 存在——列表、状态、通知、方法一律不含未共享房间。File 菜单总开关保留为 kill switch；打开任一房间开关时若总开关是关的，顺带打开（一个手势完成共享）。
9. **锁屏门铃走 APNs、Mac 直发**：Mac app 自身作 APNs provider（.p8 + JWT 直连 Apple），不自建服务器；push 只当门铃不当数据面，内容极简，点开 app 重连拉真状态（见 F）。

### 地基已在（代码事实）

- **数据面**：`MosaicAgentServer` 的语义工具面（34 个 `mosaic_*` 工具）已把画布、瓦片、每瓦片状态渲染成 JSON——companion 的读端形状有现成参照。
- **状态面**：`TileAttentionStore.observeAll` 是多订阅 token fan-out，chrome 药丸与 ⌘K 已在用；跨房状态天然齐全。
- **输入面**：`TerminalSessionStore` 独占 PTY 会话（tile 删除或 app 退出才结束），`sendInput` 带 16KiB 上限，输入清 waiting 的语义现成。
- **跳转**：`.tileSelected(roomID:tileID:)`（`AppFeature.swift:3101`）跨房聚焦现成——**AppFeature 零改动**。
- **连接样板**：`MCPSocketServer.Connection`（`:129-243`）是分帧连接的并发样板（server queue 读、每连接写队列、`@unchecked Sendable`）；`MCPSession` 传输无关但严格请求→响应、无推送——companion 需要自己的 session 与推送通道，编解码可复用。
- **缺口**：跨设备传输、配对认证、语义会话内容源、客户端本身——全部 greenfield。

### 转录格式（本机实测，2026-08-20）

- 路径：`~/.claude/projects/<cwd 以 - 替换 />/<session-uuid>.jsonl`，逐行 JSON，实时追加。
- 内容行 `type ∈ {user, assistant, system}`，带 `uuid / timestamp / sessionId / isSidechain / cwd / message{role, content}`；content = 字符串（user）或块数组 `{text | thinking | tool_use{id, name, input} | tool_result{tool_use_id, content, is_error}}`。
- 元数据行 `type ∈ {attachment, file-history-snapshot, queue-operation, last-prompt, custom-title, frame-link, mode}` 需跳过；`isSidechain == true` 的行（子 agent）跳过。
- `claude --session-id <uuid>`（--help 验证存在）→ 瓦片↔会话可精确绑定。
- startupCommand 的两个来源（`TerminalNodeView.swift:208` 用户路径、`MosaicAgentServer.swift:1656` agent 路径）都汇入 `TerminalSessionStore` 的 fresh-start 处 → **注入点唯一**。

---

## Goals & Non-Goals

### Goals

1. House / Room 列表实时反映**已共享房间**的五态状态与 waiting 队列，BEL 一秒内手机出徽标；未共享房间对 companion 完全不存在。
2. claude tile 的消息线程实时增长；手机发 prompt、Mac 端回复回到手机。
3. 轻输入：文本 + 快捷键盲批（对着状态头里的最近工具提示）。
4. 「Show on Mac」跨房跳转。
5. 配对认证 + Mac 端默认关；**每个阶段结束时，开关关闭的 Mac app 完全如常**。
6. 锁屏门铃：已共享房间瓦片进入 waiting 且设备无活跃连接时，APNs 通知数秒内到锁屏，点开直达线程（Phase E）。

### Non-Goals

- 终端集成：字节流 tee、ANSI 序列化 / 重放、客户端 SwiftTerm、终端网格渲染。
- 画布渲染、空间编辑、镜头遥控（agent 面与 companion 面都不做）。
- 状态持久化、CloudKit、离线缓存线程。
- 公网 / 中继 / TLS（v1；缝已留，见 Open Questions）——APNs 门铃除外：走 Apple 管道，只送标题级提醒，不承载数据面。
- MCP 工具面暴露给 companion（工具契约是给 LLM 的）。
- v1 的 codex / 其他 agent 线程源；非 agent 瓦片的内容镜像（web / note / git 只有状态 + 跳转）。
- 客户端 TCA（薄投影不配重架构）。

---

## Proposed Design

### 分层

```
iOS  MosaicCompanion（SwiftUI @Observable）
        └── MosaicCompanionKit（wire 类型，纯、双平台）
                 └── MosaicMCP（JSON-RPC 编解码）── MosaicCore
macOS Mosaic app
        └── MosaicFeatures/Remote/（服务端：传输、配对、方法、推送、APNs 门铃）
                 ├── MosaicCompanionKit（同上）
                 └── MosaicAgentTranscript（解析 / tail / 路径 / 启发式，Mac-only，客户端永不链接）
```

数据流（线程镜像 + 输入回路）：

```
PTY(claude) ──追加──▶ 转录 JSONL ──DispatchSource──▶ TranscriptTailer ──▶ TranscriptWatcher
                                                                              │ ThreadEntry
     ▲                                                                        ▼
sendInput（16KiB 上限，清 waiting）◀── companion_send_input ◀── NWConnection ◀── CompanionEventHub
```

### A · 协议：JSON-RPC 2.0，`companion_*` 命名空间

复用 MosaicMCP 的 JSON-RPC 编解码 + 换行分帧，但**独立方法命名空间**，不暴露 MCP 工具面：agent 工具契约是给 LLM 的，耦合手机客户端会让每次工具演进变成兼容事件；且 `MCPSession` 无法推送，而 companion 的命脉是推送。新增 `JSONRPCNotification` 承载服务端推送。版本 = pair / hello 交换整数 `protocol_version`，v1 之后只加字段不改字段。

方法 handler 内部走 agent 工具同一条路（`store.send`、`TerminalRuntimeClient`、`TileAttentionStore`）→ 单写者语义保持，wire 不耦合内部类型。

### B · 服务端：`MosaicFeatures/Remote/`

位置镜像 `Agent/` 先例（需要 `StoreOf<AppFeature>`，独立 package target 会循环依赖）。并发边界：

- `CompanionTransport`：NWListener / NWConnection + 单队列 + `@unchecked Sendable`（仿 `MCPSocketServer`），主线程外分帧；NWListener 白送 Bonjour 广播。**TLS 缝隔离在 `CompanionTransport.parameters()` 单一工厂**。
- `CompanionSession`（actor）：每连接一个，认证门（pair / hello 之外的方法先验 token）。
- 方法 handler：`@Sendable` 闭包内 `{ @MainActor in }` 跳跃（agent 工具样板）。
- `CompanionEventHub`（`@MainActor`）：仿 `observeAll` 的 fan-out，只把编好帧的 String 行交给各连接写队列——跨界不传对象。

### 房间共享开关（可见性门）

- 手势与 Claude Code 对齐：房间设置（`RoomSettingsViewController`，MosaicSheet）+ sidebar / 门厅房间行上下文菜单各放一个 **Remote Control** 勾选，默认关。打开任一房间时若 File 菜单总开关是关的，顺带打开；总开关关闭只停服务器，不清房间标志。
- 可见性判定单点：server 以 `RoomStore` 观察维护 `sharedRoomIDs`，`CompanionMethods` 与 `CompanionEventHub` 共用——house 只列已共享房间，waiting 队列与 attention / thread 通知按房间过滤，`loaded_room_id` 在所在房间未共享时置 null。
- 房间 / 瓦片方法（room、thread_subscribe、send_input、send_key、focus）先验目标房间已共享，违例 `-32003 room_not_shared`。
- 开关翻转即发 `companion_house_changed`；关掉房间时服务端撤销其全部 thread 订阅——客户端发现当前房间从 house 消失即回退到根。

### Wire 协议

换行分隔 JSON-RPC 2.0 over TCP。Bonjour `_mosaic-remote._tcp`，服务名 "Mosaic on \<Host\>"（Debug 构建 "Mosaic Debug on \<Host\>"，两套 Mac 构建互不串）。默认端口 42783，被占则临时端口；实际 host:port 始终显示在配对面板。除 pair / hello 外全部方法要求已认证（违例 `-32001`；版本不符 `-32002`，附 `server_protocol_version`；目标房间未共享 `-32003`，附 `room_id`）。

| 方法 | params → result |
| --- | --- |
| `companion_pair` | `{protocol_version, code, device_name}` → `{token, device_id, server_name, server_version, protocol_version}` |
| `companion_hello` | `{protocol_version, token, device_name}` → `{server_name, server_version, protocol_version}` |
| `companion_house` | `{}` → `{rooms: [{room_id, name, tint, is_lobby, last_opened_at, tile_count, waiting_count}], waiting: [{tile_id, room_id, room_name, title, agent, status, note, context, updated_at}], loaded_room_id}`——只含已共享房间；`context` = 最近一条 tool_use 摘要（claude 瓦片、Phase C 起，可空），盲批不必点进线程；loaded room 未共享时 `loaded_room_id` 为 null |
| `companion_room` | `{room_id}` → `{room_id, name, tiles: [TileSummary]}` |
| `companion_subscribe` | `{topics: ["attention", "house"]}` → `{ok}` |
| `companion_thread_subscribe` | `{tile_id, limit ≤ 200}` → `{tile_id, source: "claude" \| "none", entries, has_more, is_running}` |
| `companion_thread_unsubscribe` | `{tile_id}` → `{ok}` |
| `companion_send_input` | `{tile_id, text, submit}` → `{byte_count, submitted}` |
| `companion_send_key` | `{tile_id, key ∈ {return, escape, ctrl_c, tab, shift_enter, up, down, left, right, y, n, 1…9}}` → `{sent}` |
| `companion_focus` | `{tile_id, room_id}` → `{ok}`（发 `.tileSelected(roomID:tileID:)`） |
| `companion_ping` | `{}` → `{}` |
| `companion_register_push` | `{device_token, topic, environment ∈ {sandbox, production}}` → `{ok}`——hello 后调用，token 变更时重发（Phase E） |

`TileSummary = {tile_id, title, kind, agent, workspace_id, workspace_name, status, status_note, exit_code, updated_at, has_thread, is_running}`。loaded room 取 `store.state.canvas` + outline；其他房间走新增只读 `RoomStore.roomTiles(roomID:)`（`RoomOutline` 只到 workspace 层，不列瓦片）；状态一律从跨房的 `TileAttentionStore` 叠加。状态 / kind 走 CompanionKit 闭集字符串枚举（镜像 rawValue），wire 不耦合 MosaicCore 类型。

通知（服务端 → 客户端）：

| 通知 | payload |
| --- | --- |
| `companion_attention_changed` | `{tile_id, room_id?, status, note, context, exit_code, updated_at, waiting: [tile_id…]}`——含完整 waiting 队列（仅已共享房间），客户端不自行推导序 |
| `companion_house_changed` | `{}`——客户端重拉 house |
| `companion_thread_appended` | `{tile_id, entries}` |
| `companion_thread_reset` | `{tile_id, reason}`——重绑 / 截断后客户端重拉快照 |
| `companion_going_down` | `{}` |

`ThreadEntry`（服务端渲染完毕，客户端零解析）：`{id, role: user | assistant | system | other, timestamp, blocks: [{kind: text | thinking | toolUse | toolResult | raw, text?, tool_name?, tool_input_summary?, tool_use_id?, is_error?}]}`。文本块 16KiB、tool_result 预览 2KiB，服务端截断。

### 配对与认证

菜单「Pair New Device…」→ Mac 显示 6 位码（2 分钟有效、3 次尝试）+ host:port → 客户端 `companion_pair` → 常数时间校验，发 32 字节随机 token → SHA-256 + 设备名存 `companion-devices.json`（0600，`MosaicSupport.directory()` 下，与 `mcp.sock` 同信任模型；Phase E 起设备记录附 push 凭证 `{push_token, push_topic, push_env}`）→ 客户端 token 入 Keychain → 之后每次连接 `companion_hello`。

### C · 线程源：三层，由纯到脏

1. **`ClaudeTranscript` 解析器（纯）**：一行进 `ThreadEntry?` 出，**永不 throw**——未知的带 message 类型降级为通用行，元数据类型与 `isSidechain == true` 跳过；`tool_result` 独立成行，经 id → name 映射带上工具名（不做 wire 上的回溯改行）。
2. **`TranscriptTailer`**：DispatchSource 文件监视 + size-delta 增量读（own queue），断行缓冲；size < offset 视为截断重置；冷接读全文件保最后 200 条。
3. **`TranscriptWatcher`（`@MainActor`）**：每瓦片生命周期 + 200 条环形缓冲 + 订阅快照 / 追加推送。

### 绑定：瓦片 ↔ 转录文件

- **主通道**：`TerminalSessionStore` 在 fresh-start 处经纯函数 `AgentSessionLaunch.rewrite(startupCommand:sessionID:)` 把 `claude …` 改写为 `claude --session-id <uuid> …`（非 claude 命令返回 nil → 零行为变化）。会话 id 由 Mosaic 生成，转录路径 = `ClaudeProjectPath.encode(cwd:)` + uuid，**确定性可知**。
- store 新增 `agentSessionIDs: [CanvasNodeID: UUID]` 表、`agentSessionID(for:)`、`onAgentSessionStart` 单订阅闭包（onBell 风格）；close / reap 清理。无 tee、无新 I/O。
- **兜底（Phase D）**：手动敲 claude 的启发式——cwd → 项目目录 + PTY 活跃期 mtime 在涨的最新 jsonl。

### D · 输入

- `companion_send_input` → `TerminalRuntimeClient.send`：16KiB 上限、输入清 waiting，全是现成语义。转录回显 = 免费的输入确认。
- `companion_send_key`：闭集按键；方向键 CSI / SS3 由服务端读活会话 `getTerminal().applicationCursor` 决定——**服务端拥有仿真器，客户端无需懂终端模式**。

### E · 客户端

SwiftUI + `@Observable` + swift-dependencies，不用 TCA——客户端是推送状态的薄投影。

- `CompanionApp` → 无 token 时 `PairingView`（NWBrowser 列表 + 6 位码 + 手动 host:port），有 token 时 NavigationStack 根 `HouseView`。
- `CompanionClient`（`@MainActor @Observable`）：NWConnection 包装、请求/响应关联 `[JSONRPCID: CheckedContinuation]`、通知路由；scenePhase 前台连接 + 指数退避重连；`going_down` / 连败 → 安静的「Mac offline」横幅并清空状态。
- `PairingStore`：Keychain（service `com.stareraadaspace.mosaic.companion`，account = server device id）+ 记住最后 endpoint——**手动 host:port 必备**（Bonjour 不穿 Tailscale）。
- `ThreadModel`：entries + pending 乐观行，`ThreadPendingReconciler` 在 user 行回显后消解（快捷键不产生乐观行）。
- `TileThreadView`：ScrollView + LazyVStack；assistant 文本 `Text(AttributedString(markdown:))`；thinking / toolUse / toolResult 折叠 DisclosureGroup；顶部状态头（状态点 + note + 相对时间 + 最近工具 = 盲批上下文）；底部输入条 + 快捷键排；工具栏「Show on Mac」。
- 门铃（Phase E）：启动注册 remote notifications、token 变更重发 `companion_register_push`；UNUserNotificationCenter 深链 `{room_id, tile_id}` → 连接后直达线程；House 空态区分「全安静」与「没有已共享房间」（后者一行指路文案）。

### F · 锁屏门铃：APNs（Mac 直发，Phase E）

iOS app 退后台即挂起，TCP 收不到任何东西——「手机叫你」只能走 APNs；而 APNs 的 provider 只是一次带 JWT 的 HTTPS POST，Mac app 自己就能当，不引入自建服务器。

- **凭证**：开发者后台一次性生成 APNs Auth Key（.p8，团队级、双环境通用；两个 companion App ID 需勾 Push Notifications capability），存 `MosaicSupport.directory()` 下 0600；缺失则门铃整体静默关闭。JWT = ES256（CryptoKit P256）签 `{iss: J24ZKG6Q2X, iat}`，20–55 分钟内复用。
- **注册链路**：客户端 `registerForRemoteNotifications` → device token 经 `companion_register_push` 交给 Mac；`topic` = 该构建 bundle id（Debug 用 `.debug` + sandbox 端点），随设备记录落 `companion-devices.json`——这是设备凭证，不是注意力状态，不违铁律①。
- **发送**：`CompanionPushSender`（off-main）：URLSession HTTP/2 POST `api[.sandbox].push.apple.com/3/device/<token>`；headers：`authorization: bearer <jwt>`、`apns-topic`、`apns-push-type: alert`、`apns-priority: 10`、`apns-collapse-id = tile_id`（同瓦片重复 waiting 折叠成一条）。
- **策略**：仅「已共享房间的瓦片进入 waiting 且该设备无活跃连接」时发；已连接设备不发（屏上已可见）。body = `<tile title> · <status 短句> · <room name>`，**不带 tool / 转录细节**（payload 要过 Apple 的管道）；userInfo `{room_id, tile_id}`。v1 不追撤——通知可能滞后于真相，打开 app 即真相。
- **点开**：UNUserNotificationCenter 路由 → 连接 → 直达该瓦片线程（房间已被关掉共享或连不上时回 House）。

---

## API & Data Changes

### Package 与 target

- `MosaicPackage/Package.swift`：`platforms: [.macOS(.v15), .iOS(.v18)]`；新 target `MosaicCompanionKit`（deps: MosaicMCP——方法/通知名、`protocol_version`、全部 Codable payload、`ThreadEntry`、`JSONRPCNotification`、Codable↔JSONValue 桥、token hash/verify、`ThreadPendingReconciler`，全纯可测）；新 target `MosaicAgentTranscript`（deps: MosaicCompanionKit、MosaicCore——含 `AgentTranscriptSource` 协议）；对应两个 testTarget；`MosaicFeatures.dependencies += [MosaicCompanionKit, MosaicAgentTranscript]`。
- `project.yml`：新 target `MosaicCompanion`（application / iOS / deploymentTarget "18.0" / `TARGETED_DEVICE_FAMILY: "1,2"` / bundle id `com.stareraadaspace.mosaic.companion` 与 `.companion.debug` / team J24ZKG6Q2X / Info 带 `NSLocalNetworkUsageDescription` + `NSBonjourServices: [_mosaic-remote._tcp]` + `UILaunchScreen: {}` / entitlements 带 `aps-environment`（Phase E）/ 依赖唯一 product MosaicCompanionKit）+ 对应 scheme。客户端源码在仓库根 `MosaicCompanion/`。
- 可移植性：`MosaicCore/GitTile.swift` 的 `runGit` 段（`Foundation.Process`，~`:648-682`）及同文件调用方圈 `#if os(macOS)`；纯 diff / status 解析保持跨平台。客户端依赖图 = CompanionKit → MosaicMCP → MosaicCore，不含 MosaicPersistence。

### Mac 端触碰点（对既有文件只做加法）

1. `MosaicCanvas/TerminalSessionStore.swift`：`agentSessionIDs` 表 + fresh-start 注入 + `agentSessionID(for:)` + `onAgentSessionStart`。
2. `MosaicCore/AgentSessionLaunch.swift`（新，纯）。
3. `MosaicFeatures/Remote/`：CompanionServer（`@MainActor` 生命周期，经 `observeAll` 观察 attention、经 `observe {}` 观察 outline / roomID 发 house_changed）、CompanionMethods（`makeMethods()` internal 供测试）、CompanionSession、CompanionTransport、CompanionEventHub、CompanionPairing、TranscriptWatcher、CompanionPushSender（Phase E）。
4. `MosaicFeatures/MosaicRootViewController.swift`：`companionServer` 属性；现有 `context == .live` 块内按持久化开关启动；`@objc mosaicToggleRemote / mosaicPairDevice` + 菜单校验勾。
5. `Mosaic/MosaicApplication.swift`：File 菜单「iPhone & iPad Remote」开关 +「Pair New Device…」，nil-target 到根 VC。
6. `MosaicPersistence`：Schema v10 加 `appSettings.isCompanionServerEnabled`（抄 v8 形状）与房间字段 `isRemoteEnabled`（默认 false，抄 v5 pin / tint 形状）；Records 字段；AppSettingsStore 读写对（抄 sidebar-pin）；`RoomStore.roomTiles(roomID:)` 只读新增 + `sharedRoomIDs` 读写与观察。
7. `MosaicFeatures/PairingSheetViewController.swift`（新，AppKit，MosaicComponents 风格）。
8. 房间开关面：`RoomSettingsViewController` 加 Remote Control 勾选；`SidebarViewController.contextMenuEntries`（`:494`）与门厅房间行菜单加同名勾选；开时顺带打开总开关。

`AppFeature.swift` 零改动；`RoomOutline.swift` 不动。

---

## Phasing & Acceptance

| 阶段 | 交付 | 验收要点 |
| --- | --- | --- |
| **0** | 本设计文档入库 | 单文件独立提交并 push（用户要求先行） |
| **A** | 协议地基 + Mac 服务端（无客户端）：CompanionKit、GitTile 修补、platforms 提升；Remote/ 传输 / session / 配对 / 方法（pair / hello / house / room / subscribe / send_input / send_key / focus / ping）+ attention 通知；Schema v10 + 菜单开关 + 房间 Remote Control 开关（持久化 + 过滤 + `-32003` + 总开关联动）+ 配对面板 + 根 VC 启动 | `Scripts/companion-probe.sh` 用 nc 贴 JSON 行：按屏上码配对、`companion_house` 列出房间、让某瓦片 shell 退出观察通知到达；开关关 → 拒连；未共享房间的方法拒绝、翻房间开关收到 `house_changed`；`swift test` 绿 |
| **B** | 客户端壳 + 列表 + 状态实时：XcodeGen target、配对流（浏览 + 手动地址）、Keychain、House / Room 推送驱动列表、focus 跳转、输入条 + 快捷键（对着 status-only 详情页） | 模拟器（Bonjour 走环回）+ 真机 LAN：BEL 一秒内手机出徽标；跨房「Show on Mac」→ Mac 开房取景；对真实权限提示发 y；「没有已共享房间」空态正确 |
| **C** | 线程镜像：MosaicAgentTranscript（fixture 驱动）+ `AgentSessionLaunch` + store 注入 + TranscriptWatcher + `thread_*` + TileThreadView | fixtures 绿；Mac 开 claude tile 对话，手机线程实时增长；手机发 prompt 收到回复；断言 `--session-id` 确实被敲入（readScreen + 自动化 PTY 测试兜底） |
| **D** | 打磨：重连硬化、House waiting 收件箱、`thread_history {before_id}` 分页、手动会话绑定启发式、设备管理（列出 / 吊销）、退出发 going_down、节流合并（attention ~100ms 防抖、thread 按 tailer drain 批量） | — |
| **E** | 锁屏门铃：aps-environment、`companion_register_push`、CompanionPushSender（JWT / sandbox + production 双端点）、通知深链路由 | 锁屏 + Mac 上 BEL → 数秒内锁屏横幅、点开直达线程；移除 .p8 → 全链路静默关；Debug（sandbox）与 Release（production）各验一次 |

每阶段结束时，开关关闭的 Mac app 完全如常，可独立验收、可暂停。规模预估：CompanionKit ~0.8k、Remote/ ~1.8k（含 PushSender ~0.3k）、AgentTranscript ~0.8k、客户端 ~2.5k LOC，外加测试。

### 测试策略

- **CompanionKitTests**：payload ↔ JSONValue 往返；通知编码；版本门；token mint / hash / verify（常数时间路径）；`ThreadPendingReconciler`（回显匹配、超时、Mac 端插话交错）。
- **MosaicAgentTranscriptTests**：从真实转录采样脱敏的 fixture JSONL（user 字符串、assistant text / thinking / tool_use、tool_result、system、isSidechain、全部元数据类型、一个未知未来类型、一条损坏行）→ 精确 `ThreadEntry` 序列；tailer 对抗性喂块（断行、多行突发、截断重置）；`ClaudeProjectPath.encode` 对照实测例；绑定启发式过合成目录 / mtime。
- **CompanionMethodTests**（AgentToolTests 模式）：test store 建 server，`makeMethods()` 逐行驱动 `CompanionSession`；断言未认证拒绝、house / room payload 含状态叠加、send_key 字节映射（application-cursor 方向键对真 headless 会话）、focus 发出 `.tileSelected`；hub 对两个假 sink 扇出；断连清订阅；未共享房间的五类方法全部 `-32003`；翻转房间开关 → `house_changed` 且该房 thread 订阅撤销。
- **集成（真 PTY headless）**：启动 startupCommand 为 `claude` 的会话，PATH 里放假 shim 脚本打印 argv——断言敲入行带 `--session-id` 且 `agentSessionID(for:)` 一致；shim 随后向预期转录路径追加 fixture 行，端到端打通 watcher → hub → 通知，全程不依赖真 CLI。
- **CompanionPushSenderTests**：JWT 头 / claims 形状与 20–55 分钟换新；请求构造（environment 选端点、`apns-topic`、`apns-collapse-id`）；策略单测——设备在线不发、未共享房间不发、非 waiting 不发。

---

## Alternatives Considered

- **终端镜像（字节 tee + iOS SwiftTerm / ANSI 序列化重放）**：拒（用户定案）。成本在序列化器与 resize 协商，收益是像素级还原——但 companion 要的是语义（谁说了什么、在等什么），转录才是语义源；且客户端免掉整个终端栈。
- **复用 MCP 工具面作为 companion 协议**：拒。工具契约是给 LLM 的，演进节奏不同，耦合会让每次工具改动变成客户端兼容事件；`MCPSession` 也无法推送。复用的是编解码，不是契约。
- **客户端用 TCA**：拒。客户端是服务端推送的薄投影，无 reducer 级复杂度；`@Observable` 匹配文化。
- **CloudKit / 推送持久化状态**：拒。违背「状态不落盘」铁律；离线时的正确显示就是「offline」。
- **Web 客户端 / Mac Catalyst**：拒。已定原生 SwiftUI；Mosaic 无任何 web 栈可共享，Catalyst 与纯 AppKit 主 app 也无共享面。

---

## Risks

1. **转录格式漂移（首要）**：解析器永不 throw（未知带 message 降级、其余跳过）；fixture 钉死；DEBUG 校验脚本跑遍本地全部转录报告跳过 / 降级比例；`AgentTranscriptSource` 协议边界；映射在服务端 → 升级 Mac app 即修好所有客户端。
2. **`--session-id` 语义变化**：改写隔离在单个纯函数；失效时启发式仍可绑定；最坏退化为 status-only，永不弄坏瓦片本身。
3. **Strict concurrency**：NW 回调 off-main vs `@MainActor` stores——off-main 状态全部收进单队列的 `@unchecked Sendable` 连接对象（MCPSocketServer 先例），handler `{ @MainActor in }` 跳跃，hub 只递 String 过界；注意 Timer / DispatchSource 保留环（仓库有 deinit + `MainActor.assumeIsolated` 先例）。
4. **iOS 本地网络权限 / 模拟器 Bonjour 抽风**：NWBrowser 触发一次性提示；模拟器偶发 Bonjour 全挂——手动 host:port 是普适兜底（Tailscale 反正需要）；macOS 15 广播端也可能提示一次。
5. **安全**：此通道能往 shell 打字 = Mac 上代码执行。默认关；强制配对（3 次 / 2 分钟码）；token 哈希落盘 0600（与 mcp.sock 同信任模型）；方法闭集白名单；v1 明文 TCP 按个人 LAN / Tailscale 前提接受，TLS 缝隔离在 `CompanionTransport.parameters()`。转录含文件内容与 thinking——服务端截断 + 配对门是 v1 姿态；共享以房间为单位后，暴露面进一步缩到显式打开的房间。
6. **大转录**（观测到 2MB 文件、file-history-snapshot 大行）：size-delta 增量读 + 逐行解码 off-main；环形缓冲封顶内存；快照 200 条 + has_more。
7. **APNs 凭证与过期门铃**：.p8 是团队级凭证（可向全团队 app 发推送），只落 Mac 本机 0600、不入仓库；push 尽力送达、不保时序，通知可能滞后于真相（waiting 已清）——门铃非状态，打开即真相。

---

## Open Questions

1. 网络最终形态：TLS 的时机与形式（自签 + pin？）；Tailscale 直连是否已覆盖全部外出场景；是否需要中继。
2. `--session-id` 的长期稳定性；启发式绑定的准确率目标与失败 UI。
3. codex 源的接入时机（`AgentTranscriptSource` 第二实现；`~/.codex/sessions/` 格式待研究）。
4. 转录里的 thinking / 文件内容暴露面：截断 + 配对门之外，是否要按块类型过滤（如默认不发 thinking）。
5. ~~app 不在前台时的唤起~~ 已定案：APNs、Mac 直发（见 F，Phase E）。遗留：waiting 清除要不要用 collapse-id 追发「resolved」；failed 要不要也推；push body 上下文深度（过 Apple 管道的隐私权衡）。
6. 多设备并发输入的礼让：PTY 天然串行，是否需要 UI 层「另一台设备正在输入」提示。
7. 快捷键排的最终集合：y / n / 数字够不够，要不要按最近 tool_use 动态出候选。
8. 未共享房间要不要留痕迹（当前：完全不存在；备选：House 底部一行「N rooms not shared」帮助想起开关）。
9. **范围之辩（2026-08-20，未决）**：线程镜像（Phase C）与 Claude Code 官方 remote control 高度重叠（v1 恰好只镜像 claude 瓦片）；备选 recut =「门铃 + 盲键 + screen peek（服务端读终端网格末 N 行发纯文本，agent 无关、零转录解析）」，Phase C 延后待用后再判。判据：一周内「不在 Mac 前、有东西等我、且它不是已开 remote control 的 claude session」出现几次。

---

## References

- `MosaicFeatures/Agent/MosaicAgentServer.swift`（语义工具面、agent 路径 startupCommand `:1656`）· `MosaicFeatures/AppFeature.swift:3101`（`.tileSelected`）
- `MosaicCanvas/TerminalSessionStore.swift`（会话独占、sendInput、fresh-start）· `MosaicCanvas/TerminalNodeView.swift:208`（用户路径 startupCommand）· `MosaicCanvas/MosaicTerminalView.swift`（onBell 闭包先例）
- `MosaicMCP/MCPSocketServer.swift:129-243`（连接样板）· `MosaicMCP/MCPSession.swift` · `MosaicMCP/MCPEndpoint.swift`（socket 路径与信任模型）
- `MosaicCore/GitTile.swift:648-682`（`runGit`，iOS 编译阻碍）· `MosaicPackage/Package.swift`（platforms）
- Docs：`Mosaic · Attention Layer & Lobby.md`（铁律与状态词汇）· `Mosaic · User-bound Surfaces.md`（runtime / 库边界）· `Mosaic · Decisions & Open Questions.md` · `Mosaic · Open Issues.md`
- 外部事实（2026-08-20 本机实测）：`~/.claude/projects/` 路径编码与行格式；`claude --session-id`；`~/.codex/sessions/` 存在
- 外部事实（公开文档）：APNs provider API——token-based auth（.p8 / JWT ES256 ≤1h）、`api[.sandbox].push.apple.com/3/device/<token>`、`apns-collapse-id` 折叠语义
