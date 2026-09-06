# Workspace Hub v3 · H2 圆形几何

## H2a · 独立端点计算（2026-09-06）

用户手动查看 D2c3 最新构建后反馈“看起来不错”，继续下一步。该反馈记录为整体观感接受，
不替代逐项无障碍、极端选区与重叠场景验收。

范围：新增 MosaicCore 纯函数，与 S3 旧几何并存；没有 renderer 调用，不改变现有画布。

- 圆周起点：从中心朝 tile 标题栏锚点的射线，按调用者提供的半径求交。
- tile 锚点试验规则：标题栏 top / left / right 三条可用边中选距离最近者，避开给定 corner inset；
  等距按 top、left、right 固定顺序决定。不使用 tile 底边或正文区。
- chrome 高度、corner inset、半径由调用者传入；测试采用 40pt 半径，不将 80pt 固化为产品尺寸。
- 无方向的零距离射线、无效尺寸、非有限输入返回 nil，不制造随机方向或 NaN 坐标。
- circle 与 tile 接触/重叠作为独立输出，供后续 routing 决定短颈、遮挡或 proxy；不移动任何对象。

限制：端点不等于安全连线。尤其 Hub 在 tile 下方时，不能简单连接两点穿过正文。
H2b 仍需解决 direct cubic、正文避让、path bounds、稳定 identity 和增量失效；H3 才接 gated renderer。
密集角度聚合与命中、视觉短颈、遮挡 proxy 不在本切片提前定案。

D2 明确保留：空选区轻提示、就地改名、辅助点击入口精简；当前 Rename 入口继续可用。
没有把 D2/H0/H1 全部标记为完成，也没有移除旧 wire hit testing/reflow。

验证日志：`/tmp/mosaic-h2a-tests.log`。不重启、不提交、不录屏。
验证结果：14 项测试 / 3 个 suite 完整通过（射线测试包含 16 个方向），涵盖新端点与旧
WorkspaceBirth、WorkspaceHarnessGeometry 回归；Swift package 编译通过，diff check 通过。
本步未另跑 Xcode app build，也未运行全量 package tests。

## H2b · 独立曲线路由

- 复用 CubicBezier、ConnectionID，不引入第二套关系 identity。Route 的值比较包含控制点与 bounds，
  同一关系移动后 ID 不变、几何结果变化，可供后续 renderer 增量失效使用；本步不接缓存。
- 普通关系一段 cubic，控制点全部限制在接收边外侧半平面；由凸包性质保证不进入目标 tile。
- Hub 在 tile 正下方时，覆盖 H2a 的最近锚点选择，改取最近侧边标题栏端点（等距取左），
  从下方绕到侧面。两段 cubic 在连接处位置与一阶切向连续；第一段控制点均在 tile 下方，
  第二段均在侧面。出线初始切向沿圆周外向射线，不反向扎入 Hub。
- circle/tile 重叠返回 occluded；无效参数返回 invalid，两者都不制造路径。仍待短颈/proxy 设计。
- bounds 使用控制点凸包的保守轴对齐包围盒，不依赖采样 extrema；不包含屏幕 stroke/hit halo。
  当前保证针对目标 tile，不是全画布障碍物路由，也不声称已完成 Hub 自遮挡或相邻连线排布。
- 这仍是并行纯几何实验：旧 renderer、hit testing、tile frame、membership 和持久化不变。

测试包括 32 个环绕方向、目标 tile 内部避让、bounds 包含、确定性、下方双段连续性、移动 identity、
重叠/非法输入与圆周出线初始方向。日志 `/tmp/mosaic-h2b-tests.log`。
未重启、未提交，视觉上的柔和程度与密集关系可读性必须在 H3 gated renderer 中再确认。
验证结果：17 项测试 / 4 个 suite 完整通过（路由参数化覆盖 32 个方向），Swift package 编译通过，
diff check 通过。没有另跑 Xcode app build 或全量 package tests。
