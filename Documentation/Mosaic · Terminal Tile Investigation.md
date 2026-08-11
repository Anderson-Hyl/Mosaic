# Terminal Tile · Otty 调查与渲染器选型交接

**Date:** 2026-08-11
**起点问题:** 「Otty 比系统 Terminal 好用很多，能不能为它写一个 tile？」
**Status:** **调研中，未开工。** 结论 A（Otty 无法嵌入）已在本机实测坐实；结论 B（libghostty 是可行替代路线）只做了文档级核实，**尚未上手验证**。

下一个 session 从「§6 下一步要验的东西」开始，不要重做 §2 的 bundle 勘察。

---

## 1 · 一句话结论

| 问题 | 答案 |
| --- | --- |
| 能不能把 Otty **嵌进** Mosaic 的 tile？ | **不能。** 它的 bundle 里没有任何可链接产物，且闭源。 |
| 那能做出「Otty tile」吗？ | 只能做到 `windowStream`（看得见、点不了），而那个 tile **已经存在**，不需要为 Otty 单写。 |
| 真正想要的大概是什么？ | **一个比 SwiftTerm 更好的终端 tile。** 那是另一条路：libghostty。 |
| 这条路和仓库的哪个开放决策对上？ | 决策日志里的「自研 terminal renderer 的投入是否值得」——它仍然是开的。 |

---

## 2 · Otty 是什么（本机实测）

`/Applications/Otty.app`，bundle id 前缀 `io.appmakes.otty`，出品方 appmakes.io（otty.sh）。原生 macOS、Metal 渲染、闭源、macOS 上免费。

注意别和 GitHub 上的 `otty-shell/otty` 搞混——那是同名的另一个项目（EGUI 的终端 workspace），搜索结果会把两者混在一起。装在本机的是前者。

**Bundle 勘察结果：**

```
Contents/MacOS/Otty          主程序
Contents/MacOS/otty-cli      控制 CLI
Contents/Frameworks/         空
Contents/Resources/          Grid.metallib · Otty.sdef · agent-integration/ ·
                             shell-integration/ · terminfo · syntaxes.bin ·
                             settings-ui.html · fonts · en.json / zh.json
```

- `find` 全 bundle：**没有** `.dylib` / `.framework` / `.a` / `.xpc`
- `otool -L Contents/MacOS/Otty`：除系统库外只有一条 `@rpath/libswiftCompatibilitySpan.dylib`（weak）

即：**没有留出任何嵌入面**。这不是「难做」，是「没有东西可链接」。

---

## 3 · Otty 确实暴露的三个自动化面（都不是嵌入）

**① `otty-cli`** —— 相当完整的控制面，且支持 `--json`：

```
open · config · font · theme · keybind
window · tab · pane          管理窗口/标签/分栏（需要 App 在跑）
view · edit                  在 pane 里打开文件或 URL（只读 / 编辑）
watch                        跑命令并带进度徽章
state                        agent 生命周期上报，如 `otty state:claude session-id=abc state=processing`
jump · learn · ignore        frecency 目录跳转（会往聚焦 pane 发 `cd <path>\n`）
import · export              与 ghostty / kitty / alacritty **配置互转**
```

**② AppleScript**（`Otty.sdef`，108 行）—— Terminal.app 式的经典字典：
`tab` 类带 `tty` / `contents` / `history` / `number of rows` / `number of columns` /
`working directory` / `processes` / `busy` / `custom title`，命令 `do script`。

**③ URL scheme 与 Services** —— `otty:` / `ssh:` / `x-man-page:`；Services 菜单里对文件夹提供「Open in Otty」。

这三个都能**驱动** Otty，没有一个能把它的画面搬进 Mosaic 的 tile。

---

## 4 · 为什么嵌入这条路是死的

Mosaic 的 terminal tile 之所以成立，是因为它**在进程内**：PTY + SwiftTerm + `TerminalSessionStore`。
`Documentation/Mosaic · Window Stream Investigation.md` 已经settled：公开 API 无法真正嵌入第三方 `NSWindow`，只能拿像素。

所以「Otty tile」的全部可能形态只有：

| 形态 | 可行性 | 备注 |
| --- | --- | --- |
| 进程内嵌入 Otty | **不可能** | 无可链接产物 + 闭源 |
| `windowStream` tile 指向 Otty 窗口 | 已经能做 | 只有画面，不能打字；且 Otty 全屏时会命中 `noFrames`（独占 Space 不合成） |
| 「启动器」tile：用 `otty-cli` / URL scheme 把活儿甩给 Otty | 能做 | 但那不是 tile，是一个按钮 |

---

## 5 · 真正值得做的那条：libghostty

如果原始诉求是「终端 tile 要更好用」，对应的技术路线是 **libghostty**——Ghostty 的可嵌入库（Zig 写的 C-ABI），从设计上就是给别的 App 嵌的，Ghostty 自己的 macOS App 就是 Swift + AppKit/SwiftUI 链接它。

**已核实（文档级，未上手）：** `Lakr233/libghostty-spm`

- 产品名 `GhosttyTerminal`，以**预编译 XCFramework** 的 binary target 形式分发
- macOS 13+
- 覆盖面：终端仿真核心、**Metal 渲染**、字体栅格化、输入处理、文本选择、剪贴板、native view + SwiftUI 集成、display link
- **关键差异：host-managed I/O backend，而不是它自己管 PTY**

最后一条对 Mosaic 是重点：`TerminalSessionStore` 现在**自己持有 PTY**，并且靠「session 活得比 view 久、view 可反复 detach/reattach」这套来做 tile 复用和全屏搬家。host-managed I/O 正好和这个架构对得上——PTY 继续归 store，libghostty 只负责解析和渲染。这可能比 SwiftTerm 更贴合，而不是更别扭。

**风险：** 这是第三方非官方 wrapper，版本号与上游 Ghostty tag 分离；上游 Ghostty 1.4 预计 2026-09。API 稳定性没有明确承诺。

另有线索：Otty 自己支持 `import/export ghostty` 配置格式，且同样是 Metal 渲染——两者大概率同源设计谱系。这不构成技术依据，但说明「Otty 好用」的那些点，很可能在 Ghostty 生态里能拿到。

---

## 6 · 下一步要验的东西

按顺序，每条都要**上手**，不要靠文档：

1. 把 `libghostty-spm` 加进 `MosaicPackage`，确认在 Swift 6 / `SWIFT_STRICT_CONCURRENCY: complete` 下能编过（Mosaic 全仓开着 complete）。
2. 起一个最小 demo（参考 `Demos/WindowStreamDemo/` 的做法，**不**进 app target），把一个 shell 跑起来。
3. 验 host-managed I/O 到底长什么样，能否由 `TerminalSessionStore` 喂数据。
4. 验 detach / reattach：Mosaic 的 tile 会被反复重建，session 必须活下来。这是 SwiftTerm 当年最难缠的一处（见 `TerminalSessionStore.swift` 顶部注释）。
5. 验缩放：tile 在画布上是缩放显示的。SwiftTerm 走的是「world 尺寸 + host 缩放」；libghostty 自带 Metal 渲染，缩放要怎么接需要单独看。
6. 量一下：多个 tile 同时跑时的 CPU / GPU / 内存，和 SwiftTerm 对比。没有数字就不要换。
7. 只有以上都过了，才回去动 `Documentation/Mosaic · Decisions & Open Questions.md` 里那条开放决策。

**不要做的事：** 不要为了 Otty 单独写一个 tile kind。它没有嵌入面，写出来的只会是 `windowStream` 的一个别名。

---

## 7 · 与渲染器无关、但值得偷的两样东西

看 bundle 时顺手发现的，和选不选 libghostty 无关：

**`Resources/agent-integration/`** —— Otty 为六个 agent CLI 各自准备了集成：

```
claude/otty-hook.sh      codex/otty-hook.sh      cursor/otty-hook.sh
kimi/otty-hook.sh        opencode/otty-plugin.js  pi/otty-extension.ts
```

配合 `otty state:<kind> key=value` 这个 CLI 子命令，agent 可以把自己的生命周期状态回报给终端，终端据此显示徽章。**Mosaic 已经有 agent tile**（`AgentTool`：Claude / Codex / Grok），但 tile 完全不知道里面那个 agent 在干什么——正在想、在跑工具、还是已经停了。这套 hook 是一个现成的答案形状。

**`Resources/shell-integration/`** —— bash / zsh / fish 的 shell 集成脚本。Mosaic 的 terminal tile 目前也没有 shell 集成（拿不到 cwd 变化、命令起止、退出码）。

这两条都可以独立于终端渲染器的选型推进。
