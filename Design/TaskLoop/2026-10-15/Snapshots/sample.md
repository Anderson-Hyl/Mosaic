## 当前理解

新建普通 room 后，画布没有内容。引导应回答两件事：**房间已经建好**，以及**接下来可以做什么**。

现有 `LobbyQuickStart` 只在 `isLobby == true` 时显示。普通空房间需要独立的显示条件，动作继续复用现有入口。

### 实施范围

- 增加普通空房间的屏幕空间引导。
- 支持拖入文件、粘贴和创建 Tile。
- 引导不是 Tile，不写入数据库，也不进入 undo。

### 建议步骤

1. 定义显示条件与文案。
       覆盖普通空房间、已有内容、最大化和总览四种情况。
2. 接入画布空态，复用创建动作。
3. 验证显示条件，并人工检查真实窗口。

```swift
let shouldShow = !isLobby
  && nodeCount == 0 && workspaceCount == 0
  && !isMaximized && !isOverviewing
```

| 场景 | 预期 |
| --- | --- |
| 普通空房间 | 显示房间引导 |
| 第一个 Tile 出现 | 隐藏引导 |
| 门厅 | 保留原来的最近房间 |

> 边界：单元测试只证明显示条件，不能替代实际窗口与创建动作的验收。

- [ ] 人工检查首次创建与粘贴。这个 Markdown 勾选框只是正文，不表示 Mosaic 已完成验证。

更多背景见 [Task Loop 交互提案](../../../Documentation/Mosaic-AI-Development-Loop-Proposal.md)。