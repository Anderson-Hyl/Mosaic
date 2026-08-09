# Mosaic · Vision & Scope

## 工作名
Mosaic（马赛克）：由多个独立工具 tile 组合成一个完整工作台。

## 产品目标
使用 AppKit + SwiftUI 构建一个原生、local-first、可被 Agent 操作的开发工作台。

## 核心体验
- 空间化组织工具、代码、终端、文档和 Agent
- 工作区与项目目录绑定
- 状态持久化，重启后恢复
- 结构化命令优先，GUI 操作作为 fallback

## 暂定非目标
- 不承诺真正嵌入任意第三方原生窗口。`windowStream` tile 给的是**画面**：能看、能把
  那个 App 拉到前台，不能在 tile 里操作它。（2026-08-09 接入；真嵌入公开 API 做不到，
  见 `Documentation/Mosaic · Window Stream Investigation.md`）
- 不在没有明确需求时复制多人协作和云同步

## 待讨论
- [ ] 产品边界
- [ ] 与 Campus 的差异化
- [ ] 第一版需要达到的复刻程度
