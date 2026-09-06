# Workspace Hub v3 · H1 契约护栏第一切片

日期：2026-09-06。基线：`9277d30`（用户已验收并提交 I1b / 原生窗口与音乐工具栏）。

## 本步边界

唯一目标：在替换 Hub 几何与选择手势前，增强现有 S1–S7 的语义护栏。
不改变 renderer、创建、⌘G、wire 命中策略或 attention；不修改产品代码、数据库 schema、
undo 实现、runtime 或 MCP。此步是 H1 的第一切片，不宣称 H0/H1 全部完成。

## 现有测试盘点

| 契约 | 已有覆盖 | 本步处理 |
| --- | --- | --- |
| 单 tile 连接/断开/replug、一个 undo | WorkspaceMembershipFeatureTests | 保留；补多 tile 混合批次 |
| tile move 不改 membership | movingASelectedTileDoesNotChangeItsExplicitMembership | 保留 |
| invalid batch 整体拒绝 | batchConnectRejectsWholeBatchWhenAnyMemberIsInvalid | 增加数据库回读节点与 Workspace 不变 |
| create + membership 原子性 / birth | WorkspaceBirthTests 等 | 定向回归，不重写 |
| selection 与 Fit 分离 | WorkspaceHubNavigationTests / WorkspaceHubSelectionViewTests | 定向回归 |
| fold/reveal 与 session 存活 | foldedMembersLoseHostsAndHitsButKeepTheirLiveSession | 已有覆盖，不重复启动终端或前置测试窗口 |
| hidden wire 不可命中 | 旧测试侧重 tile host/hit | 增加先确认 wire 可命中，再 fold，原位置不可命中且 membership 保留 |

## 新增验证

- `batchMembershipPreservesAllGeometryOrderAndCameraThroughUndoRedo`：混合 free/member 批量连接 →
  replug 到另一 Workspace → 断开。每一步检查所有 tile frame（位置、尺寸）、数组顺序
  （z-order）、viewport、Workspace domain 不变；一次 history；数据库回读；undo/redo 完整节点还原。
  Disconnect 的目录 pin 是既有语义，测试不误要求 content 一律不变。
- 非法批次在 `finish()` 后回读数据库，防止仅 UI state 没变、存储却发生部分写入。
- `foldingRemovesPreviouslyHittableWireWithoutChangingMembership`：使用真实 controller 投影，
  不固定旧曲线坐标，通过正向命中寻找 probe，再验证 folded 后该命中消失。

测试按 pfw-testing / dependencies / custom-dump 采用确定性依赖及差异断言。
日志：`/tmp/mosaic-workspace-h1-tests.log`。63 项测试 / 9 个 suite 完整通过；`git diff --check`
通过。未运行全部 package tests。无产品代码改动，不需要重启验证。

## 迁移候选，不在本步删除

- `hubCardDockIsOneMembershipWithFrameUpdates`：保护当前显式 frameUpdates 的原子性；v3
  退出自动归位时应移除入口，不应顺手破坏底层批次原子性。
- `collapsedWiresConvergeAtFacingCapsuleEdge`、`expandedCombProjectsPortsIntoFacingGutterWithChromeChecklist`、
  `expandedBottomCombKeepsQuickAddAboveFacingGutter`：固定旧 capsule/comb 外形，D3/H2/H3 时重审。
- wire segment drag / double-click reflow：目前仍存在；未来 H11 退出，不把此处的正向 wire
  命中断言视为 v3 永久需求。

## 后续与停止点

- H0 的 0/1/2/8/16 统一 fixture 与真实 renderer 对照尚未完成；既有 harness seeds 可继续使用。
- 下一项设计仍是 D2：空白起手选择、additive marquee、⌘G empty/free/same/mixed 状态表。
  目前 harness 的 ⌘drag 在 mouseDown 时无条件优先于 tile/Hub 命中；8×8 screen-point 阈值，
  mouseUp 选取相交且 presented 的 tile；legacy 仍创建 workspace draft。这是现状记录，不是新契约。
- 不在此步批准 ⌘G 即时创建、不切默认 renderer、不实现圆形视觉，也不插入画布设置 sheet。
- 回退：只撤销本步两个测试文件和本文，不影响已提交的窗口整合。
