# Mosaic · Architecture & Data Model

## 核心实体

```text
App
 └─ Soundtrack (optional catalog binding)

Room
 ├─ Viewport / background style
 └─ Workspace
     └─ Tile
```

- **Room**：画布房间；持有 viewport、背景风格。可包含多个 Workspace。
- **Soundtrack**：应用级配乐绑定（`appSettings.soundtrackRaw`：目录 kind / id /
  url / 封面模板，不是播放器）。换房间不换歌。
- **Workspace**：房间内的项目绑定区域（目录、布局槽位等），Tile 归属在此。
- **Tile**：画布节点（note / terminal / web / agent / …）。
- 运行时会话（PTY、窗口引用等）不进数据库，见下方持久化边界。

## 持久化边界

SQLiteData 是持久化事实来源，StructuredQueries 负责类型安全的 schema 和查询，SyncEngine 负责可同步的 CloudKit 记录。

### 建议保存到数据库

- `Workspace`、`Room`、`Area`
- `Tile` 的稳定身份、类型、标题、配置、几何位置和尺寸
- `Edge`、Group 成员关系
- 房间的已保存 `Viewport`
- 应用配乐绑定（`RoomSoundtrack` JSON：`kind` / catalog `id` / title /
  artist / url / optional `artworkURL` 模板）。封面像素与播放头不写库。
- Agent/worktree 的路径、显示名称、最近状态摘要
- 用户设置和可恢复的任务元数据

### 不应保存到数据库

- PTY 文件描述符、`Process`、终端输出流
- `NSWindow`、`NSView`、`NSHostingView` 和 window stream 对象（`SCStream`、
  `CVPixelBuffer`、`CGWindowID` 会话句柄等）
- 高频光标位置、拖动中的每一帧 viewport
- 实时画面帧、临时缓存和瞬态 UI 状态
- Music.app / MusicKit 播放器状态、封面位图

这些属于 Runtime 层，由 actor、SessionRegistry、AppKit controller 或缓存管理。数据库只保存可恢复的描述。

Window-stream tile 就是按这条做的：库里只有可恢复的**意图**——
`WindowStreamBinding`（bundle id + app 名 + 当时的窗口标题），写在 tile 现成的
`content` 列里（JSON，没有新 schema）。`CGWindowID`、`SCStream`、帧全在
`WindowStreamSessionStore` 这个 Runtime 层，重启后按 binding 重新找窗口。
理由见 `Documentation/Mosaic · Window Stream Investigation.md`。

### 同步原则

- CloudKit 同步的是结构化记录，不是 iCloud Drive 中的 SQLite 文件。
- viewport、选区和运行状态默认本地化；只在用户明确保存布局时写入同步数据。
- 主键使用单一 UUID；避免复合主键、唯一索引和 CloudKit 保留字段。
- 为节点类型和 Room 建立可查询字段，必要时按 Room/Area 分批加载；不要在画布拖动热路径中持续触发数据库查询。

## 组件与视觉系统

Mosaic 采用原生 macOS 组件风格：浅层容器、清晰的选中/悬停/禁用状态、低干扰分隔线、紧凑但有呼吸感的间距，以及统一的键盘和右键菜单行为。TelegramSwift 作为视觉和交互参考，具体实现仍使用 Mosaic 自己的 AppKit + SwiftUI 组件边界。

## TCA 边界

### 适合由 TCA 管理

- App shell、Workspace/Room 导航
- Inspector、设置、权限和命令栏
- Agent 创建、停止、重试、通知和任务状态
- worktree 生命周期和外部工具调用
- 持久化写入、CloudKit 同步事件和错误呈现
- 可测试的用户流程和跨模块副作用

### 不适合由 TCA 管理

- 每个 `mouseDragged`、`scrollWheel` 或 `magnify` 事件
- 画布每一帧的坐标变换、命中测试和空间索引
- 每个 tile 的 `NSView` 生命周期
- PTY 字节流和实时终端绘制

CanvasFeature 可以向 AppKit `CanvasSceneController` 发送粗粒度事件，例如 `viewportSettled`、`selectionChanged`、`nodeDragEnded`；而不是把每个指针事件都发送到 Store。

## Tile 共同字段
- 稳定 ID
- 类型
- 几何信息与所属 Area
- 标题、状态、配置
- 生命周期和恢复策略

## 命令/查询
- `room.list`, `room.switch`
- `area.create`, `area.snapshot`, `area.layout`
- `tile.create`, `tile.move`, `tile.close`
- `terminal.read`, `terminal.input`
- `watch`

## 原则
- 数据模型是唯一事实来源
- UI 是模型的投影
- MCP/CLI 操作语义化数据，不模拟鼠标
- 每个命令可查询结果，必要时支持幂等

## 待讨论
- [ ] Room 与 Workspace 的边界
- [ ] Tile 状态和运行时状态如何分离
- [ ] 事件日志与快照策略
