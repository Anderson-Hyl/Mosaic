# Mosaic · Release Pipeline & Xcode Cloud

2026-09-08。发布源码、测试、包体与主页必须对应同一提交。
Sparkle 前置流程、D2 与房间保存顺序修复已提交并推送 main。正式归档与签名通过；
Apple 公证返回团队配置错误 7000，公开分发尚未执行。

## 本地入口

```sh
Scripts/release --plan
Scripts/release                       # 获取 origin/main，测试并产出公证过的 DMG
Scripts/release --publish --notes /absolute/path/release-notes.md
Scripts/release --validate            # 当前工作区的全量测试、archive/export 验证；不生成 DMG
```

默认入口 fetch 远端 `main`，把 SHA 固定到新的 detached checkout，位置为
`.build/Releases/<时间>-<SHA>-<唯一标识>/source`。不会切换、stash、reset 当前工作区，
不会把未提交的脚本拷进发布 checkout。若远端 main 尚未包含这条流水线，直接拒绝。
成功后由 `Scripts/build-cleanup` 把已发布产物（DMG、release.json、说明、appcast、日志、dSYMs）归档到 `.release-archive/`，然后删除快照：默认一份都不留，需要重新发布时从对应 commit 重新构建（`--keep-snapshots N` 可保留几份），用 `git worktree remove`（不加 `--force`）移除。最后一次成功发布之后的失败 checkout 会保留，便于重试；之后一旦有更新的发布成功，它也会被删掉。

顺序固定为：生成工程 → 全量测试 → archive → Developer ID export → 签名验证 →
app 公证/staple → `Mosaic-<marketing>-<build>.dmg` → DMG 公证/staple → 严格检查。
`Scripts/release-build` 是内部阶段实现，不能替代公开入口；每个构建/分发阶段也检查测试记录。
原 `Scripts/release archive` / `--from` 不再是公开入口，防止绕过源码和测试门槛。

`--publish` 额外执行：最终 DMG 的 Sparkle 签名 → 上传 `mosaic-web` GitHub Release →
无登录下载并校验 SHA-256 → 更新同仓库的 `updates/appcast.xml`、发行说明、
`releases/latest.json` 和主页下载按钮 → 等待 Pages 并检查实际线上响应。
包体不会进入网站 git 树。重复运行只允许复用相同字节，不覆盖 Release 资产。
上传成功但网站部署失败时会报错，旧网站保持可用；可修复后用同一产物重试发布步骤。

发布 metadata 包含源 SHA、版本、build、架构、哈希、大小和测试记录。
build 必须是递增正整数。即使文件名不同，也不能复用同一 build 发布不同字节。
首个公开版本仍计划为 `1.0.1 (1)`；Sparkle D2 已接入正式 feed 与检查入口，验证记录见
`Mosaic · Sparkle Integration.md` §12。缺少正式 feed 的 app 仍会在发布前被拒绝，
D2 本地检查不能替代公证与 A→B 安装验收。

## 测试门槛

`Mosaic` shared scheme 包含全部 7 个 SwiftPM test target。`Scripts/release-tests` 先运行发布脚本
的 Python 回归，再执行 Swift 全量测试，并从
`Package.swift` 检查 scheme 是否完整，不接受 scheme 级 selected/skipped test 列表，
不提供 `--filter` 或失败后重试变绿的参数。

只有 `xcodebuild test` 成功且 `.xcresult` summary 为 Passed、通过数大于 0、失败数为 0，
才写 `.build/ReleaseTests/passed.json`。每次运行先删除旧通过记录；测试失败即停止，
不能把旧绿色结果用于新提交。正式发布还要求测试记录与源 SHA 相同且工作区干净。

现有 `@Test(.enabled(if: ...))` 的营销截图/素材生成入口继续保持显式启用；它们不是
发布时偷偷新增的过滤条件。本流水线不把生成营销素材等同于回归测试。
测试报告保留实际 skipped 数，不能把报告中的 skipped 宣称为 executed/passed。

```sh
xcodegen generate
Scripts/release-tests
python3 -m unittest discover -s Scripts/tests -v
```

## Xcode Cloud 首次接入

仓库现在保留 XcodeGen 生成的 `.pbxproj`、shared scheme 和 workspace 引用，供 Cloud
发现产品。`project.yml` 仍是配置源，不能手工修改生成工程；每次改 spec 后 regenerate，
把生成工程与 spec 一起提交。`ci_post_clone.sh` 安装缺失的 XcodeGen 并 regenerate。
本地验证的 XcodeGen 为 2.43.0，Xcode 为 26.5 (17F42)；Cloud 首次运行需核对所选工具链。

按 Apple 的首次接入流程，在 Xcode 中打开 Mosaic 工程，Product → Xcode Cloud →
Create Workflow，选择团队 J24ZKG6Q2X、连接 `Anderson-Hyl/Mosaic` 的代码访问权限。
这需要代码先提交/合并，不能把本地脚本存在等同于远端 workflow 已启用。

准备两个 workflow：

| Workflow | 触发 | Action | Scheme / 配置 |
| --- | --- | --- | --- |
| Mosaic CI | PR、main push | Test | Mosaic / Debug，macOS |
| Mosaic Release | main，手动启动 | Archive | Mosaic / Release，macOS |

Cloud 的各 action 使用独立环境，测试 action 的结果不能直接作为 archive 的本地文件门槛。
因此 `ci_pre_xcodebuild.sh` 在 Archive 之前再次运行全部测试；失败直接返回非零，Archive 不继续。
`ci_post_xcodebuild.sh` 也检查原 action exit code，不在失败后上传或把 workflow 改成成功。

Cloud 原生 archive 可从 Xcode / App Store Connect 下载，**自定义脚本创建的 DMG 不会
自动变成 Cloud 可下载 artifact**。本版采用 Cloud 测试/归档、本地签名公证/发布的交接：

```sh
Scripts/release --archive-input /absolute/path/Mosaic.xcarchive \
  --publish --notes /absolute/path/release-notes.md
```

该命令仍获取最新 main，并核对 archive 中的 `MosaicSourceCommit`。如果 main 已前进，
旧 Cloud archive 会被拒绝，应为新 SHA 重跑 Cloud。当前版本会在本地再跑完整测试，
并使用本地 Developer ID export，因此不依赖 Cloud artifact 的开发签名可直接分发，
也不把“下载到了 archive”当成云端测试通过的证明。

本地钥匙串保留 Developer ID、`mosaic-notary` 与 Sparkle EdDSA 密钥，Cloud 不需要这些
发布秘密；不把 `.sparkle-signing/` 副本传到 Cloud。GitHub 发布使用本机已登录的 `gh`。
后续若要全云端无人值守发布，应单独接入秘密管理和 Cloud build 状态校验，不能靠一个
archive action 的存在推断整条 workflow 成功。

## 本轮边界与验证状态

- 已验证旧 D1 本地 archive/export 的 Sparkle 嵌套 Developer ID 签名路径。
- 发现自定义 `INFOPLIST_KEY_SUPublicEDKey` 未进入包，改为 Release plist 显式合并。
- 发布流水线新增测试门槛后，不再继续单独生成未提交工作区的分发包。
- 未运行正式 release、未公证、未上传包体、未修改线上主页、未启用远端 Cloud workflow。
- 全量测试：1460 项登记，1444 passed、0 failed、16 skipped，7 个 target 均纳入。
  结果：`.build/ReleaseTests/Tests-4617782e6fdd43b897eb13eec7a70502.xcresult`。
  首次运行暴露 CoreTests 缺少 CustomDump 链接依赖，已为实际使用它的四个测试 target 补齐。
- 流水线 Python 回归 14 项通过，覆盖源 SHA 隔离、失败停止、测试覆盖完整性、不可变包体、主页替换与 Cloud 回调。
- 已核对最终 Release 构建设置指向生成 plist，生成结果包含正确公钥和源 SHA；
  实际 Debug 构建包不含 Sparkle 公钥/feed。`--validate --publish` 被入口拒绝。
- 最终 Release plist 的实际分发构建留待代码提交后的流水线验证；不将旧的开发验证包标成正式发行包。

官方依据：[Cloud custom scripts](https://developer.apple.com/documentation/xcode/writing-custom-build-scripts)、
[Cloud actions](https://developer.apple.com/documentation/xcode/configuring-your-xcode-cloud-workflow-s-actions)、
[Cloud environment variables](https://developer.apple.com/documentation/xcode/environment-variable-reference)、
[Sparkle 分发接入](https://sparkle-project.org/documentation/)。


## D4 实跑更新（2026-09-08）

build 1 的固定提交 `b0ea991` 全量测试、archive、Developer ID export 与嵌套签名验证通过。
公证提交 `977f15f5-1bfe-48d2-a524-1a0bce4ef98e` 被 Apple 以 `statusCode: 7000`
拒绝，要求联系 Developer Programs Support 配置团队公证。未获 ticket，未产生正式 DMG/manifest。
完整状态与恢复入口见 `Mosaic · Sparkle Integration.md` §13。

archive 现复用测试 checkout 的依赖并锁定解析版本；发布校验已适配 Sparkle 2.9.6 的
`<sparkle:version>` 元素，16 项脚本回归和实际 XML 格式验证通过。main 的 build 2 仅用于
准备 A→B 验收，受同一账户阻塞尚未完成构建与公证。线上资源没有发布。
