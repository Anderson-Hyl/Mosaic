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
