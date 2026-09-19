# Redesign sources

Original Claude Design export (2026-08-17).

| File | What |
| --- | --- |
| `Mosaic 设计检视.dc.html` | Token audit and landing order |
| `Canvas Redesign v2.html` | Interactive canvas mock |
| `export-src-v2.html` | Editable source of that mock |
| `uploads/` | Screenshots of the app before the redesign |
| `Mosaic Tile 检视（离线版）.html` | 2026-08-18 tile audit (13 NodeViews) |
| `Mosaic Tile 设计图（离线版）.html` | Per-tile target states. Schematic — do not paste content |
| `Soundtrack Picker 提案（离线版）.html` | Picker brand vs accent, maximized single-row toolbar |
| `Companion 设计（离线版）.html` | Parked 2026-08-20. Snapshot of the old target (House / thread / pairing). PNGs in `companion/` |
| `../Icons/forms-2d/` | 2026-09-09 orthographic 2D feature-form icons (generate.py → svg/ png/). Current family: product silhouettes, circuit hub |
| `../Icons/blender/` | 2026-09-09 Blender isometric experiment (render_icons.py → png/). Superseded for new work by forms-2d |
| `Tour Film · Muse Grammar.md` | 2026-09-09 marketing-film spec: Muse plates filled with Mosaic. Timing spine now follows the guitar-drum preview; resume via [`Documentation/Mosaic · Handoff · Tour Film 2D Forms.md`](../../Documentation/Mosaic%20·%20Handoff%20·%20Tour%20Film%202D%20Forms.md) |
| `Tour Plates · Muse Grammar.html` | 2026-09-09 shot-organization board: Muse compositions pasted onto Mosaic (icon + daily tiles opening, plates A–S). Playable A–F; the table is the film grammar |
| `tour-film-muse/` | Shot assets. `guitar-drum/` is the current opening+belong preview (guitar intro → first drum loop). `shot-01-2d/` is the short icon opening; `shot-01/` is the isometric experiment |
| `Tour Shots · Index.html` | 2026-08-20 concept-shot series for the main tour (Product Tour.md part 1). Seven beats, pain first: One Visible at a Time (Act 0 tabs) → Scrolled Away → Mission to Canvas → The Strands → Two Asks → The Glance → Nothing Lost. VO + shared generative score in `tour-shot-audio/` |
| `Tour Film · Three Strands.html` | 2026-08-21 full cut: the seven shots stitched into one 87s film — one continuous score with a finale, chapter bar, crossfade cuts. Self-contained (VO embedded as AAC data URIs); the per-shot files stay the editing masters |
| `Workspace Wire 路由.html` | 2026-09-07 D3 连接线：Stitch circuit 对照、路由算法参考实现（可拖动画布、场景矩阵、自检、waypoint 导出）。方案见 `Documentation/Mosaic · Workspace Hub v3 · D3 连接线.md` |
| `Hub 计数语义（离线版）.html` | 2026-09-07 讨论稿一：圆心光数字读成序号；提出把个数改为名称下的 `N tiles` caption。结论被后两稿覆盖，保留为放弃项记录 |
| `Hub 圆内身份（离线版）.html` | 2026-09-07 讨论稿二：格子与数字都不是身份，圆空掉、名称留在圆外。被名称入圆覆盖 |
| `Hub 名称入圆（离线版）.html` | 2026-09-07 讨论稿三（采纳，契约 R4）：名称进圆心，最多两行，圆外不重复。稿内 60pt 文本框放不下默认名，最终数值与断行规则见 D4 |
| `Hub D4 圆内名称（离线版）.html` | 2026-09-07 D4 检查页：按弦长取框、按词断行的 1:1 圆。稿面省略号示例与 AppKit 词宽差一个字母，页内对照 |
| `agent-identity-picker.html` | 2026-09-15 profile picker 提案：同一颗种子下六个家族并排、身份做成 header pills、seed 与 shuffle 合成一条控件、name/color/主按钮收进 commit bar。已落地见 [`Documentation/Mosaic · Agent Identity MVP.md`](../../Documentation/Mosaic%20%C2%B7%20Agent%20Identity%20MVP.md) |

Implementation status and the remaining steps:

- [`Documentation/Mosaic · Handoff · UI Redesign.md`](../../Documentation/Mosaic%20%C2%B7%20Handoff%20%C2%B7%20UI%20Redesign.md)
- [`Design/Mosaic Design Audit.dc.html`](../Mosaic%20Design%20Audit.dc.html) (living board)

Do not treat this folder as the tracker. Tick steps on the audit page after they land.
