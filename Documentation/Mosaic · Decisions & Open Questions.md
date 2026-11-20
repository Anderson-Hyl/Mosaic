# Decisions & Open Questions

## 已决定
- 产品工作名：Mosaic
- UI：AppKit + SwiftUI
- 原生第三方窗口：**看**用 `windowStream` tile（ScreenCaptureKit 画面流，2026-08-09 接入），
  **操作**回到那个 App 本身（Focus source）；点击穿透不进产品
- Agent 集成：语义化 CLI/MCP 优先
- 持久化：SQLiteData + StructuredQueries
- 同步方向：SQLiteData 的 CloudKit/SyncEngine；不把 SQLite 数据库文件放进 iCloud Drive 同步
- 应用架构：TCA 用于业务特性和副作用；AppKit 画布热路径保持独立控制器
- 画布策略：AppKit `NSView`/layer 负责热路径，SwiftUI 负责节点卡片和工具界面
- 组件风格参考：TelegramSwift 的原生 macOS 组件，优先提炼其层次、间距、状态和动效，而不是复制业务代码
- 组件实现：自建 `MosaicComponents`，不直接依赖 GPL-2.0 的 TGUIKit
- Git tile 是容器（workspace，否则 room）的镜头，不是自带仓库的浏览器。目录
  不匹配时改放置位置或改容器绑定；`rootPath` 只用于跨 Room 搬迁后保身份，不
  做 tile 级文件夹选择器
- 配乐是应用属性（Apple Music / MusicKit），不是 Room 字段，也不是新
  `CanvasNodeKind`。库里只存绑定意图；播放器和封面像素不进 SQLite。平台配置见
  `project.yml` 的 `NSAppleMusicUsageDescription` 与开发者门户 App ID 的
  MusicKit App Service（Debug / Release 两个 bundle id 都要勾）
- 红灯关闭主窗口：窗口收到菜单栏，PTY / agent 继续跑；⌘Q 与 Sparkle 安装才真正退出，并警告还在跑的 session。Release 为 arm64-only。第一个公开 Sparkle 包的版本是 `1.0.1 (1)`。DMG 放 `mosaic-web` 的 GitHub Releases，官网和 appcast 放同一仓库的 GitHub Pages。细节见 `Documentation/Mosaic · Sparkle Integration.md`
- Tile 独立窗口（2026-11-20）：第一版只做 terminal / agent tile；画布原位留占位，关窗口回到画布而不关 tile；只在运行时有效（不进 SQLite、不进撤销）；总在最前默认关；窗口跨 Room 保留；Task owner 不能弹出。细节见 `Documentation/Mosaic · Tile Pop-out Windows.md`
- **WriteField（写作画布）是独立 app**，不是 Mosaic 的 room，也不是 `Mosaic.app` 的第二个 target，也不是 Companion。平台是 iPadOS + macOS；Mosaic 仍只 macOS。共享靠将来的根 Xcode workspace + 可移植 SPM（circuit 路由、几何、attention、MusicKit 绑定），不靠给 Mosaic 加 iOS destination。日常一个 checkout、一个 workspace、两个 scheme；不要默认两个 git worktree。交接：`Documentation/Mosaic · WriteField.md`。产品文档目前在 `/Users/anderson/Developer/write-field`。

## 已验证（Room soundtrack, 2026-08-15）

- 目录搜索与 `MusicAuthorization` 可用（App ID 需勾 MusicKit App Service）。
- 出声：`ApplicationMusicPlayer` 设 queue 后 `play()`。第一次常返回
  `paused` / `rate == 0`；设 `playbackRate = 1` 再 `play()` 一次即可。
  不要把 Music.app 拉到前台，不要对商店页发空格或点 Play。
- `SystemMusicPlayer` 在 macOS 上仍不可用。
- 绑定是应用属性（`appSettings.soundtrackRaw` v7），不是 tile，也不是 Room
  字段。v6 的 `rooms.soundtrackRaw` 在迁移时丢弃。产品路径是 chrome 配乐药丸。
- 资料库列表用 `MusicDataRequest`，每页 10 条；**不要** `MusicLibraryRequest.sort(by:)`（本机 abort）。
- Albums 走 `/v1/me/library/albums`。`/v1/me/library/recently-added` 官方分页是 10，`limit=100` 会 400。
- 配乐药丸打开独立 picker。点封面或标题即绑定并开播；Done 只关 sheet。换房间不换歌。
- 没有 `include=catalog` 时，库 id（`i.…` / `l.…` / `p.…`）仍可绑定：
  打开 `music.apple.com/library/…`。封面模板替换 `{w}` `{h}` `{c}` `{f}`。
- Mix 先走个人推荐；空则回落到资料库播放列表里的 Mix / Replay。
- DEBUG `Try Room Soundtrack…` / `MusicKitSpike.swift` 已删；产品路径是
  chrome 配乐药丸。

## 已验证（Window Stream spike, 2026-08-09）

证据与交接：`Documentation/Mosaic · Window Stream Investigation.md`，demo 在
`Demos/WindowStreamDemo/`。

- **本进程 tile**（PTY / `NSTextView` / 未来 `WKWebView`）是「真 tile」的正路；terminal
  的成功模式可推广到 web / agent / 预览，**不能**推广到任意已安装 GUI App。
- **ScreenCaptureKit 单窗口流** 可把其他 App 的画面显示进类似 tile 的预览（已跑通）。
- **公开 API 无法真正嵌入** 第三方 `NSWindow`；产品文案不得承诺「任意 App 嵌进画布」。
- **点击穿透**（坐标映射 + `CGEvent`）技术可行，需 Accessibility，且不是 note/terminal
  同类交互；默认产品仍是监视/预览，不是深度操作。
- 本地签名必须以 **Xcode Automatic + Development Team** 打包真实 `.app`，否则 TCC /
  Gatekeeper 会反复踩坑（见调查文档）。

## 重要取舍
- [ ] 复刻 Campus 到什么深度
- [ ] local-first 与同步的优先级
- [ ] 自研 terminal renderer 的投入是否值得
- [ ] 是否支持插件/自定义 tile
- [ ] 画布节点是否需要按房间/区域拆分查询
- [ ] 运行时终端会话的恢复策略
- [ ] CloudKit 冲突处理是否接受默认的字段级 last-write-wins
- [ ] MosaicComponents 的第一批基础组件和 token
- [x] Window stream 进入产品：作为**监视 tile**（只看 + Focus source）。点击穿透留在
      demo 里，理由见 Window Stream Investigation。
- [x] 注意力层键位：⌥Tab MRU、⌥O 总览（点按锁定 / 按住 peek）、⌘K 跳转、⌥H 门厅、⌥` 下一个 waiting。⌘0 仍是 Fit。
- [x] Companion 暂缓（2026-08-20）。厂商已有 agent remote；当前稿把「继续会话」和
      「注意力 pager」焊在一起。重想形态之前不要开工。快照见
      `Mosaic · Companion.md`。
- [x] 主 tour 重定向（2026-08-20）：从「一个任务的闭环」（rain-check）改为
      「多上下文交错」——痛点先行（Act 0 tabs）+ 注意力层作剧情引擎。裁剪原则：
      **每个入镜的功能，必须能写出它所回应的那一次打断；写不出，就不拍。**
      rain-check 降级为 `--story rain-check`。设计：`Mosaic · Product Tour.md`
      第一部分；实现交接：`Mosaic · Handoff · Tour Rethink.md`。
- [ ] `WindowStreamPolicy` 的帧率档位和并发上限该定在多少（现在是 6 / 30 fps、上限 4，
      凭直觉不是实测）

## 当前风险
- macOS 权限：Screen Recording（window stream 必需，首次授权后通常要重启 App 才生效）；
  Accessibility 只有点穿才需要，产品里没有用到
- PTY 和终端会话恢复
- 多屏、Retina 缩放、窗口坐标（点穿与捕获几何）
- 外部应用无法真正嵌入（已确认，非仅猜测）
- 多路 live `SCStream` 的 CPU/GPU 成本（未充分压测）

## 下一次讨论
- 先完成 Campus Feature Inventory 的第一轮验证
- 设计第一版 SQLiteData schema 和 TCA feature 边界
- Web tile vs window-stream 监视 tile 的优先级
