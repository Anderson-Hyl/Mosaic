# Decisions & Open Questions

## 已决定
- 产品工作名：Mosaic
- UI：AppKit + SwiftUI
- 原生第三方窗口：优先 Launchpad，捕获/输入作为后续实验
- Agent 集成：语义化 CLI/MCP 优先
- 持久化：SQLiteData + StructuredQueries
- 同步方向：SQLiteData 的 CloudKit/SyncEngine；不把 SQLite 数据库文件放进 iCloud Drive 同步
- 应用架构：TCA 用于业务特性和副作用；AppKit 画布热路径保持独立控制器
- 画布策略：AppKit `NSView`/layer 负责热路径，SwiftUI 负责节点卡片和工具界面
- 组件风格参考：TelegramSwift 的原生 macOS 组件，优先提炼其层次、间距、状态和动效，而不是复制业务代码
- 组件实现：自建 `MosaicComponents`，不直接依赖 GPL-2.0 的 TGUIKit

## 重要取舍
- [ ] 复刻 Campus 到什么深度
- [ ] local-first 与同步的优先级
- [ ] 自研 terminal renderer 的投入是否值得
- [ ] 是否支持插件/自定义 tile
- [ ] 画布节点是否需要按房间/区域拆分查询
- [ ] 运行时终端会话的恢复策略
- [ ] CloudKit 冲突处理是否接受默认的字段级 last-write-wins
- [ ] MosaicComponents 的第一批基础组件和 token

## 当前风险
- macOS 权限：Screen Recording、Accessibility
- PTY 和终端会话恢复
- 多屏、Retina 缩放、窗口坐标
- 外部应用无法真正嵌入

## 下一次讨论
- 先完成 Campus Feature Inventory 的第一轮验证
- 设计第一版 SQLiteData schema 和 TCA feature 边界
