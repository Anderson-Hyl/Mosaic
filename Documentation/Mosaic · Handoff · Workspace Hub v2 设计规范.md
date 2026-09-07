# Mosaic · Workspace Hub v2 设计规范

> **历史版本：2026-09-06 已由 [Workspace Hub v3 会话交接](<Mosaic · Handoff · Workspace Hub v3 会话交接.md>) 更新显示方向。**
> 本文保留研究记录；方形内核、固定正交路由、连接后归位与旧 LOD 数值不再是最新实现要求。圆形星座方案及仓库内概念图见 v3。

> **状态：候选冻结，待边界状态确认**
> **更新时间：2026-09-04**
> **范围：Workspace Hub 的视觉、拓扑、交互和验收契约**

这份文档把 2026-09-04 会话中的新概念图整理成可交接的设计规范。它是
Hub 显示层的最新基线；旧的形态比较和交互发散仍保留在
`Design/Redesign/Workspace Hub 形态.html`，但其中“单侧梳为默认”的显示结论不再
作为本轮 Hub renderer 的默认外形。

本规范不改变 Mosaic 已经决定的产品边界：Hub 不是新的 tile kind，第三方窗口仍然
只能通过 `windowStream` 观察，注意力状态仍然只属于 runtime；也不把配乐、用户绑定
表面或 Companion 重新引入本设计。

## 1. 一句话结论

Hub 是一个紧凑的方形身份内核，加上一圈很薄的连接层。Tile 可以由用户自由摆放，
关系线随位置形成**受控的放射形**；Hub 只表达归属，不负责自动排版。

这不是无限制的“章鱼”：

- 一个 Workspace 只有一个 Hub；关系严格是一层星形：`Hub → member Tile`。
- Hub 之间不连线，Workspace 之间也不建立隐式关系线。
- Hub 不推开相邻 Hub，不移动 Tile，不因为选中而重排画布。
- Workspace 色只用于 Hub 的身份图标和端点内芯；连线保持中性。
- 激活一个 Workspace 时，只提高它的关系墨水；其他 Workspace 的内容保持正常可用。

“受控”来自有限的路由、明确的状态层级和缩放退化，而不是来自自动布局。

## 2. 设计语言与层次

Hub 的阅读顺序固定为：

```text
Workspace 身份
    ↓
Hub 方形内核
    ↓
连接环 / 端口
    ↓
中性关系线
    ↓
Tile 端点与标题栏
```

### 2.1 身份层

- Workspace 的用户颜色只出现在身份图标、成员端点内芯和必要的微型角标。
- 颜色不能成为唯一信息：Hub 同时显示名称；端点和状态点要有形状、明暗或文字配合。
- 选中边界使用系统 `accent`，不是 Workspace 自己的颜色。
- waiting 使用注意力层的琥珀色；不要用 Workspace 色模拟 waiting。
- 所有颜色、透明度、字体和圆角沿用 `MosaicTheme` / `MosaicPalette`，不建立第二套
  “Hub palette”。

### 2.2 关系层

- 连线是关系的墨水，不是数据流动画，也不是方向箭头。
- 连接环和端口在需要时出现；静默或远景状态优先保证身份和注意力可读。
- 线下方允许有暗色底描边以保持对比，但线本身仍使用中性 slate，不跟随 Workspace 色。
- 不画常驻呼吸、循环电流或声音反馈。waiting 事件可以沿线做一次性的提示脉冲，
  但不能让关系线看起来像持续传输数据。

## 3. 几何规格（候选冻结）

以下数值是 100% 相机下的画布逻辑尺寸。实现中的 Retina 绘制可以换算成屏幕像素，
但不能改变逻辑命中关系。文档使用 `px` 时，指逻辑画布点。

| 项目 | 规格 | 说明 |
| --- | --- | --- |
| Hub 外框 | `128 × 128` | 所有 Hub 使用同一外框，不按成员数量长大 |
| Hub 外框圆角 | `14` | 对齐 Mosaic 的 large radius |
| 身份内核 | 外框内缩 `4`，圆角 `10` | 内核沿用中性 surface；Workspace 色只用于其中的身份图标 / 标记 |
| 内容边距 | `12` | 名称、数量、状态点、操作入口共用 |
| 空闲端点 | `6` | 作为静默关系的轻量标记 |
| 激活端口 | `10` 圆环 | 可见部分；命中区为 `18–20` |
| 动态 `+` | `18` 可见 | 命中区为 `24`；只在 connecting / 可添加位置出现 |
| 连线主线 | `1.5` | 中性主线 |
| 连线底描边 | `4` | 暗色 under-stroke，只用于可读性 |
| 接口直颈 | `16` | 端口离开连接环后的直线段 |
| 圆角转角 | `14` | 不使用尖角 |
| 每条线最大转角数 | `2` | 不做全局 obstacle routing |

`128 × 128` 是 Hub 的 identity frame，而不是 tile 或 Workspace 的布局约束。成员可以
在 Hub 的任意方向和距离存在；Hub 本身也可以由用户拖到成员中间，形成中心式退化形态。

## 4. 拓扑与路由

### 4.1 数据关系

```text
Room
├── Workspace / Hub A ── Tile A1
│                    ├─ Tile A2
│                    └─ Tile A3
├── Workspace / Hub B ── Tile B1
└── free Tile
```

- Hub 是 Workspace 的画布投影，不是额外的持久化 Tile。
- 每条关系都能通过 `workspaceID` 和 member tile 的稳定 ID 解释。
- Hub A 与 Hub B 不连线；Tile A1 与 Tile B1 也不会因空间接近而自动连线。
- 同一 Workspace 的成员线可以交错或退化为短线，但不能因为交错而改变成员关系。

### 4.2 路由规则

1. 从 Hub 连接环选择最接近目标方向的端口位置。
2. 离开端口先走 `16px` 直颈。
3. 根据 Hub 与 Tile 的相对位置生成无箭头的圆角正交路径，最多两个弯，转角半径
   `14px`。
4. 末端落在 Tile 标题栏靠近 Hub 的端点；不要求用户精确命中一个 6px 圆点。
5. 不为了避开其他 Tile 而自动推开节点，也不引入全局路径规划。
6. Hub 被拖动时只重算路径；Tile 被拖动时只重算该 Tile 的路径和端口位置。

当成员很近时，线可以只剩一小段连接环到端点的关系墨水；这不是丢失关系，而是
静默状态下的压缩表达。Hub hover、端点 hover、waiting 或键盘焦点必须重新把关系
提出来。

## 5. 端口、命中与密度退化

### 5.1 端口状态

| 状态 | 可见形态 | 命中 / 语义 |
| --- | --- | --- |
| 静默成员 | `6px` 标记 | 只表达存在关系 |
| Hub hover / selected | `10px` 圆环 | `18–20px` 命中区；显示名称和状态 |
| waiting 成员 | 注意力琥珀内芯或外圈 | 端点在远景也不能被普通缩放吞掉 |
| 目录未跟上 | 空心端点 | 只表达目录语义，不借用 waiting 琥珀 |
| Connecting | 指针附近动态 `+` | `18px` 可见、`24px` 命中；不画箭头 |
| 已退出 | 灰色环 | 与注意力层 `exited` 语义一致 |

`waiting` 必须来自显式信号（BEL、MCP 自报或已经决定的状态入口）。常驻 shell 提示符
不能因为“看起来安静”就变成 waiting。状态仍遵循注意力层的 runtime 边界，不写入
SQLite，也不进入 undo。

### 5.2 端口密度

端口数量超过舒适阅读范围时，只退化呈现，不改变数据关系和命中顺序：

| 成员数 | 端口呈现 | 恢复完整圆环的条件 |
| --- | --- | --- |
| `≤ 8` | 完整圆环 | 默认 |
| `9–16` | 压缩为刻度 | Hub hover、单线 hover、waiting、键盘焦点 |
| `> 16` | 普通锚点融入连接环 | 同上；优先恢复目标端口 |

端口密度退化不能导致小于可访问命中区的控件。视觉上可以压缩，交互上仍按稳定的
screen-space 命中区处理。

## 6. 状态矩阵

透明度是相对于当前中性关系线的呈现强度，不是新颜色 token。具体绘制要经由
`MosaicTheme`，并在深色 / 浅色外观中保持同一层级关系。

| 状态 | Hub / 端口 | 本 Workspace 连线 | 其他 Workspace 连线 | 其他内容 |
| --- | --- | --- | --- | --- |
| 静默 | 端口弱化或不显示 | 普通线 `10–18%` | 保持各自静默 | 正常 |
| waiting | waiting 端点和状态点可见 | waiting 线约 `90%` | 不受影响 | 正常 |
| Hub hover | 端口露出 | 提升至约 `42%` | 不受影响 | 正常 |
| Hub selected | 系统蓝 `2px` 描边 + 轻 halo | 提升至约 `70%` | 约 `8%` | **不变暗** |
| 单线 hover | 目标端口增强 | 目标线 `95%`；同组其他线 `10%` | 不受影响 | 目标标题栏仅加 `12%` hover wash |
| Connecting | 指针附近只有动态 `+` | 拖动中的关系保持中性 | 不受影响 | 不自动排版 |
| Folded | 同一尺寸，增加轻背板、隐藏数量和状态 | 成员消失后不画外部线 | 不受影响 | 成员会话继续运行 |

关键原则是“激活关系，不禁用内容”：选中 `mosaic` 只能让 `mosaic` 的关系线浮现，
不能把 `client`、`docs` 的 Hub 或 Tile 画成 disabled。用户同时观察多个上下文是
Mosaic 的价值之一。

## 7. 缩放 LOD

LOD 只影响呈现，不改变 Workspace、Tile、Edge 或注意力状态。

| 相机缩放 | 保留 | 隐藏 |
| --- | --- | --- |
| `100%` 附近 | Hub 内核、名称、数量、状态点、端口、关系线、操作入口 | — |
| `50%` 附近 | 名称、数量、状态点和 Hub 身份 | 普通关系线、非必要小字、完整端口环 |
| `25%` 附近 | Workspace 图标与 waiting 角标 | 小字、普通端口、普通关系线 |

waiting 角标必须穿透缩放层级；不能像标题栏按钮一样在 thumbnail 中被完全隐藏。
相机换挡应是渲染层的 LOD，不应销毁 PTY、Agent 或其他 runtime session。

## 8. Hub 卡片内容与折叠

### 8.1 常态卡片

`128 × 128` 外框内按 `12px` 边距排布：

- 身份图标 / 身份内核：内核使用 Mosaic surface，Workspace 色只用于图标或身份标记。
- Workspace 名称：使用普通文本层级，不能依赖颜色单独识别。
- 成员数量：使用 quiet / tertiary text；空 Workspace 仍保留稳定的身份位置。
- 状态点：只显示实际带进程或注意力语义的成员状态。
- 动态 `+`：仅在可连接或 connecting 时出现，不作为常驻大按钮。
- 右键菜单和键盘入口与 Workspace / Tile 的既有命令保持一致。

Hub 不再使用会随内容变化的大标题色带。卡片的尺寸、圆角和内核关系固定，内容
通过层级和状态变化表达信息密度。

### 8.2 Folded

折叠是 Workspace 级的持久状态；露出单个成员是运行时状态。

- Hub 保持 `128 × 128`，只增加轻微背板、隐藏数量和状态摘要。
- 成员 Tile 从画面消失，成员线也随之消失；不会留下指向空白的外部线。
- 成员会话继续运行，waiting 状态仍进入注意力层；点芯片或跳转后可只露出一张。
- 隐藏成员仍占用原空间，展开时不与其他 Tile 重叠。
- `⌥O` 的全 Room 俯瞰是临时收起，不改变 Workspace 的 `isFolded`。

持久化继续遵循既有方向：`workspaces.isFolded`（schema v10）是唯一新增的组织状态；
每个 Tile 不添加 `isHidden`。可见性由“成员 ∧ Workspace 已折叠 ∧ 未被露出”推导。

## 9. 多 Workspace 同屏

标准验证场景是三个 Hub、九张 Tile、九条成员线，例如 `mosaic`、`client`、`docs`：

1. 三个 Hub 彼此不连线，位置保持用户放置的结果。
2. 每个 Hub 的身份图标 / 标记和端点内芯使用各自 Workspace 色。
3. 所有关系线都保持中性，不把整组线染成 Workspace 色。
4. 激活 `mosaic` 时，只提高 `mosaic` 的三条关系线；`client`、`docs` 的内容继续保持
   正常对比度，它们的关系线退到约 `8%`。
5. 不因 Hub 靠近而自动推开、不自动合并、不建立 Hub-Hub 关系。
6. Hub hover、单线 hover、waiting 可以在同一画面内局部恢复关系墨水。

这套场景的通过标准是：用户可以同时看到其他上下文仍然可用，同时清楚知道当前
激活 Workspace 的成员范围。

## 10. 交互契约

| 动作 | 结果 | 禁止的副作用 |
| --- | --- | --- |
| 点击 Hub / Workspace 入口 | 选中并提升本组关系线；按既有 camera focus / fit 规则进入 | 不移动 Tile，不压暗其他内容 |
| Hub hover | 显示端口与本组关系线 | 不改变持久选中状态 |
| 单线或端点 hover | 目标线 `95%`，同组其他线降至 `10%`，目标标题栏加 `12%` wash | 不改变成员关系 |
| 从动态 `+` 或端口开始拖线 | 进入 connecting；落到 Tile 即连接，落到空白可创建 Tile | 不显示箭头，不自动排版 |
| 将 Tile 拖到 Hub 卡片 | 明确接入该 Workspace，并放入下一个可用位置 | 经过 Hub 旁边不能误接 |
| 普通拖动 Tile | 只改变 Tile frame，关系线跟随 | 不因靠近其他 Hub 自动换接 |
| 将端点拖到另一个 Hub | 显式换接，提供一次 undo | 不覆盖运行中进程的 cwd |
| 拖动 Hub | 只移动 Hub，关系线实时跟随 | 不移动成员 Tile |
| `⌥` 拖 Hub | 延续既有整组移动手势，保持成员相对位置 | 不改变 Workspace 成员关系 |
| 折叠 / 展开 | 收起成员但保留会话；再次操作恢复 | 不把 runtime waiting 写入数据库 |
| `⌘K` / `⌥O` / Option+grave | 分别使用既有跳转、俯瞰、waiting 入口 | 不新增 Hub 专属导航体系 |

键盘焦点需要有稳定的成员顺序。放射形本身不提供单一阅读方向，因此实现时应使用
稳定的 Workspace member 顺序，并在端口视觉顺序变化时保持键盘与 `⌘K` 结果可预测；
具体的 clockwise / 创建顺序取值列入开放问题，不在本规范中偷偷改变数据排序。

## 11. 动效与可访问性

- waiting 的注意力动效沿用 Attention Layer 规定；Hub 不增加常驻呼吸或电流流动。
- waiting 事件沿线的提示脉冲为一次性 `600ms`，只说明“状态刚刚到达”；Reduce Motion
  时直接显示最终状态。
- 选中、hover、connecting 的变化优先使用颜色、描边、端点形状和文字组合，不只依赖
  透明度。
- 所有小端点都提供 `18–20px` 的 screen-space 命中区；动态 `+` 提供 `24px` 命中区。
- Workspace 色必须同时由名称、图标或结构表达；高对比度模式下不能把端点压成不可见。
- Light appearance、高对比度、空 Workspace 和单 Tile 是本轮确认前必须完成的边界
  评审，不能用深色多成员图直接推断通过。

## 12. 数据与实现边界

### 持久化

- Workspace、Tile、成员关系、几何位置和可恢复配置仍由 SQLiteData 负责。
- Hub 的 `128 × 128` 是 renderer 的 visual contract，不写成每个 Hub 的可变尺寸字段。
- Folded 只保存 `workspaces.isFolded`；选中、hover、端口密度、LOD、waiting 和 pulse
  都不进入 SQLite。
- Edge 的事实关系仍由稳定 ID 表达，不把一条绘制路径当成数据记录。

### Runtime

- `TileAttentionStore` 继续作为 waiting / running / succeeded / failed 的事实来源。
- AppKit canvas / layer 负责高频路径、坐标转换、命中、LOD 和增量失效；SwiftUI 负责
  Hub 内容卡片和设置等声明式表面。
- 关系线、端口和大批量 Hub 不应各自拥有永久的 SwiftUI 子树；遵循 viewport culling
  和 live / preview / thumbnail 分级。
- 连接线不能触发整个画布的根模型重绘；拖动结束后再发送稳定的领域事件。

### 明确不做

- 不添加 `hub` 或 `workspaceHub` 这种新的 `CanvasNodeKind`。
- 不把 Hub 实现成新的 Room / Area 层级。
- 不加入 Hub-Hub 自动连线、自动布局、全局 obstacle routing 或数据流动画。
- 不把 soundtrack、user-bound surface、window reparenting 或 Companion 合并进 Hub。

## 13. 验收矩阵

### 几何与路由

- [ ] 100% 相机下每个 Hub 都是 `128 × 128`、外圆角 `14`。
- [ ] 身份内核内缩 `4`、圆角 `10`；内容边距 `12`。
- [ ] 主线 `1.5px`、底描边 `4px`、直颈 `16px`、转角 `14px`、最多两个弯。
- [ ] 无箭头、无持续电流动画；Hub / Tile 移动只更新路径，不改成员关系。
- [ ] 三 Hub / 九 Tile 场景中没有 Hub-Hub 线，也没有自动推开或移动。

### 状态与密度

- [ ] 静默关系线 `10–18%`，waiting 关系线约 `90%`。
- [ ] Hub hover 约 `42%`；selected 本组约 `70%`、其他 Workspace 约 `8%`。
- [ ] 单线 hover 目标 `95%`、同组其他 `10%`、目标标题栏 `12%` wash。
- [ ] selected 使用系统蓝 `2px` + 轻 halo，其他内容保持正常对比度。
- [ ] 端口密度按 `≤8 / 9–16 / >16` 三级退化，且命中区不小于可用尺寸。
- [ ] `50%` 隐藏普通线，`25%` 只保留身份图标和 waiting 角标。

### 交互与边界

- [ ] 动态 `+` 的可见尺寸 `18px`、命中区 `24px`；拖线无箭头、无自动排版。
- [ ] 普通 Tile 拖动只改 frame；只有明确 drop 才改变 Workspace 成员关系。
- [ ] Folded 成员不画外部线，但会话和注意力状态继续存在。
- [ ] Light appearance、高对比度、空 Workspace、单 Tile 各有截图和命中测试。
- [ ] Reduce Motion 时没有循环 pulse，waiting / selected 仍然可辨识。

建议的测试分组（命名可按现有测试组织调整）：

- `WorkspaceHubGeometryTests`
- `WorkspaceHubWireRoutingTests`
- `WorkspaceHubStateChromeTests`
- `WorkspaceHubPortDensityTests`
- `WorkspaceHubMultiWorkspaceTests`
- `WorkspaceHubFoldedTests`
- `WorkspaceHubAccessibilityTests`

## 14. 概念图对应关系

会话中的八张新概念图不再是唯一规范来源；它们由本文件的数值、状态矩阵和验收项
固定下来。对应关系如下：

| 概念图主题 | 本文对应章节 |
| --- | --- |
| 方形 Hub、waiting、quick add | §2、§3、§8 |
| 方形 Hub 的多端口关系 | §4、§5 |
| Folded 方形 Hub | §8 |
| Hub 位于成员中间的退化形态 | §1、§4 |
| 多 Workspace 总览 | §9、§12 |
| 多 Workspace 未选中 | §6、§9 |
| 单 Workspace selected、其他线退到背景 | §6、§9 |
| 完整关系图和状态色 | §2、§6、§13 |

原始图像来自 Codex session `01a06bd8-1cdf-7df2-a6cd-8d7da9d35671`。图像文件位于会话
生成物目录，未作为仓库中的视觉事实来源；远端实现和评审应以本规范中的逻辑尺寸、
层级和行为为准。

## 15. 开放问题与下一次确认

以下事项是边界验证，不是重新打开已经收敛的拓扑：

1. 浅色模式下中性连线、暗色底描边和 `10–18%` 透明度是否仍有足够对比度。
2. 高对比度模式如何提升端点、连接环和 waiting 角标，而不引入第二套颜色。
3. 空 Workspace 的最小卡片是否显示 `0 tiles`、quick add 和哪些状态位置。
4. 单 Tile 时端口、连接环和线是否需要进一步简化，且不能丢失连接可供性。
5. 放射端口的键盘顺序采用稳定 member order、顺时针顺序，还是两者的映射层。
6. 端口密度退化与 `50% / 25%` LOD 同时发生时，哪个层级优先恢复目标端口。

完成这六项边界确认后，才把“候选冻结”改为“视觉确认”，再进入 renderer 的实现验收。

## 16. 相关文档

- `Design/Redesign/Workspace Hub 形态.html`：旧形态比较、Hub 交互发散和折叠/俯瞰
  讨论；保留作为决策依据，不作为本轮方形 Hub 的最终尺寸规范。
- `Documentation/Mosaic · Handoff · Workspace S7.md`：S7 注意力与 Hub chrome 的实现
  交接。
- `Documentation/Mosaic · Handoff · Attention Layer.md`：waiting、运行状态、MRU、总览
  和 runtime 边界。
- `Documentation/Mosaic · Handoff · UI Redesign.md`：MosaicTheme、选择语法、画布 chrome、
  tile chrome 和 sidebar 的统一视觉基线。
- `Documentation/Mosaic · Architecture & Data Model.md`：Room / Workspace / Tile、
  持久化与 runtime 的边界。
