# Mosaic · Sparkle Integration

日期：2026-09-08 · 状态：D0–D4 已完成；公证仍被 Apple 团队配置错误 7000 阻塞。D5 A→B 与六个 feed 变体已通过（未公证）。公开预览 **1.0.0 (1)** 已发布。官网 DMG 的 quarantine 首次打开：Apple 会警告，点仍要打开后可安装并进入主窗口，见 §14。
对照：`Documentation/Mosaic · 官网与 Tour 素材更新及 Sparkle 分发设计.md` §7，`Documentation/Mosaic · Release & Notarization.md`。

结论：**用 Sparkle 2.9.6 的标准 AppKit UI，经 SPM 二进制 XCFramework 接到 app target。** Mosaic 不沙盒、已有 Developer ID / 公证 / DMG，这条路是匹配的。不要上 2.10 beta，不要为更新开沙盒或 XPC，不要重做安装器 UI。

调研阶段只读：官方文档（2.9.6 API）、Sparkle GitHub releases、XcodeGen Packages spec、当前 `project.yml` / 菜单 / 退出路径 / `Scripts/release` / 公开 `mosaic-web`。没有跑 Release 包，没有生成 EdDSA 密钥，没有改工程。

---

## 1. 为什么是这条路

| 选项 | 判定 |
| --- | --- |
| Mac App Store | 否。Release entitlements 为空、无 App Sandbox；PTY / 任意目录 / git / agent CLI 不能进 MAS。 |
| Sparkle 1 / `SUUpdater` | 否。2.x 里它只是过渡 stub。 |
| Sparkle 2.10.0-beta.1（2026-09-07） | 否。默认分支 `Package.swift` 已指向 beta；发版钉稳定版。 |
| 自建下载器 | 否。要自己做 EdDSA、替换、公证校验、重开。 |
| Sparkle 2.9.6 + 标准 UI | 是。运行时要求 ≤ macOS 12（2.9.6 声明 10.13）；Mosaic 是 15。MIT。 |

Sparkle 是 Developer ID 直发 macOS 应用的默认更新器。Mosaic 已经具备它需要的三件事：HTTPS 可托管 feed、Developer ID 签名、公证过的可替换 bundle。

非沙盒应用**不要**开 `SUEnableInstallerLauncherService` 等 sandbox 键，也**不要**加 mach-lookup 临时例外。官方说明：未沙盒就跳过 Sandboxing 指南；XPC 只在沙盒里才启用。v1 不必剥掉框架里的 XPC，闲置即可。

---

## 2. 现状（对接入的约束）

已具备：

- `Scripts/release`：archive → export（Developer ID）→ verify → notarize/staple → DMG（含 `/Applications` 符号链接）→ staple。
- Release：`com.stareraadaspace.mosaic`，Hardened Runtime，空 entitlements。
- Debug：`com.stareraadaspace.mosaic.debug`，另一套 Application Support，不该碰用户的正式安装。
- 菜单在 `MosaicApplication.buildMainMenu` 里手写，无 MainMenu.xib。About 之后直接 Hide / Lock / Quit，没有 Check for Updates，没有 Settings 窗口。
- 公开官网 `https://anderson-hyl.github.io/mosaic-web/`（`mosaic-web` 公开，`has_pages: built`，根目录有 `.nojekyll`）。仓库 Releases 仍为空。
- 首次启动 Tour：`presentWhatsNewOnLaunch`；Tour 关完才出主窗口。

缺口：

- D0/D1 已在 app target 钉住 Sparkle 2.9.6，Release 配置已加入 `SUPublicEDKey`。`SUFeedURL` 与 updater 生命周期留给 D2。
- 关主窗口进菜单栏、⌘Q 等待落盘并警告 live session：已落地。Sparkle 安装仍需接到同一套 `TerminationPrompt`。
- `Scripts/release` 的 DMG 名是 `Mosaic-<marketing>.dmg`，不含 build；`check` 段对 stapler/spctl 失败没有 `die`。
- 从只读 DMG / App Translocation 跑时会提示拷到 Applications（Release）。Sparkle 尚未接入，所以此时仍不能从镜像里更新。

---

## 3. 推荐形态

### 3.1 依赖

`project.yml` 只把 Sparkle 加在 **Mosaic app target**，不要进 MosaicPackage：

```yaml
packages:
  MosaicPackage:
    path: MosaicPackage
  Sparkle:
    url: https://github.com/sparkle-project/Sparkle
    exactVersion: 2.9.6
```

target `dependencies` 增加 `{ package: Sparkle, product: Sparkle }`。

必须 `exactVersion`。Sparkle 的 SPM 包是 **binary target**，`Package.swift` 按 tag 指向 `Sparkle-for-Swift-Package-Manager.zip`。2.9.6 的 checksum 是 `8d5fb41d960b43f4a68aa14126bf62b098544ec8d191cdcc73eb14e63a8e7606`。`from: 2.9.6` 在 2.10 稳定发布前碰巧也安全（SPM 不会自动爬 pre-release），但默认分支现在已经是 beta，钉死更稳。

Xcode archive / `-exportArchive` 会重签 Sparkle.framework、`Autoupdate`、`Updater.app` 和内部 XPC。不要给 `OTHER_CODE_SIGN_FLAGS` 加 `--deep`。不要在 Debug 为了加载 Sparkle 去关 library validation：Debug 本来就没开 Hardened Runtime；Release 用 Developer ID，官方认为足够。

发版用的 CLI（`generate_keys` / `generate_appcast` / `sign_update`）不要从 DerivedData 里掏。`Scripts/release` 下载同版本的 `Sparkle-2.9.6.tar.xz` 发行包，使用其中的 `bin/`。

### 3.2 代码入口

无 xib，走[程序化接入](https://sparkle-project.org/documentation/programmatic-setup/)：

- 新增 `Mosaic/AppUpdater.swift`（app target，不进 package）。持有 `SPUStandardUpdaterController(startingUpdater: false, updaterDelegate:, userDriverDelegate:)`。Delegate 必须由 app 自己活着——Sparkle 对它们是弱引用。
- `MosaicApplicationDelegate` 持有 `AppUpdater`。
- **只在 Release 且 bundle id 为 `com.stareraadaspace.mosaic` 时** `start()`。`#if DEBUG` 整段不启动；再加运行时 bundle id 闸门，防止以后有人用 Release 配置跑到 Debug 目录。
- 启动时机：没有自动 Tour 就在 `applicationDidFinishLaunching` 显示主窗口之后；有 Tour 就在 `finishTour` 收到关闭通知后的下一轮主队列启动。首次展示与 Help 重看共用关闭观察，`startIfNeeded` 幂等。Tour 开着时 `updater(_:mayPerform:)` throw，避免和 floating Tour 抢模态。
- 应用菜单 About 与 Hide 之间：`Check for Updates…`，`target = updaterController`，`action = #selector(SPUStandardUpdaterController.checkForUpdates(_:))`。这会按 `canCheckForUpdates` 自动启用/禁用。Debug 不插这一项。

`startUpdater` 在 feed URL 无效时会失败；标准 controller 会弹「应用配置错误」。所以 Debug 的 Info.plist **不要**带 `SUFeedURL`。Release 键写入 `Configuration/Sparkle.Release.plist`，由 XcodeGen 的 `postGenCommand` 调用 `Scripts/generate-release-info`，合并生成 `.build/Generated/Mosaic.Release-Info.plist`。Release 的 `INFOPLIST_FILE` 指向合并文件，Debug 继续用共用 plist。实测自定义 `INFOPLIST_KEY_SUPublicEDKey` 即使开启 `GENERATE_INFOPLIST_FILE` 也未进入最终包，因此不沿用这个调研建议。

### 3.3 Info.plist（仅 Release）

| 键 | 值 | 理由 |
| --- | --- | --- |
| `SUFeedURL` | `https://anderson-hyl.github.io/mosaic-web/updates/appcast.xml` | 拟议；Pages 已有 `.nojekyll`，`updates/` 不会被 Jekyll 吃掉。本轮未创建该文件。 |
| `SUPublicEDKey` | `generate_keys` 打出的 base64 | 一次性；私钥留登录钥匙串并用 `-x` 备份。不要进 git。 |
| `SUAllowsAutomaticUpdates` | `NO` | 禁止静默安装。更新提示上的自动下载勾选也不会出现。 |
| `SUAutomaticallyUpdate` | `NO`（默认） | 与上一项一致。 |
| `SUEnableAutomaticChecks` | **不设** | 第二次启动时 Sparkle 自己问是否自动检查。不必先做 Settings 窗口。 |
| `SUEnableSystemProfiling` | 不设 / `NO` | 不往 feed 查询串塞硬件画像。也不实现 `feedParameters`。 |
| `SUEnableJavaScript` | `NO`（默认） | 发行说明用 Markdown / 静态 HTML。 |
| `SUVerifyUpdateBeforeExtraction` | `YES` | 2.7.3+；解压前校验 EdDSA。密钥丢失时可用已公证的 Developer ID DMG 做[密钥轮换](https://sparkle-project.org/documentation/#rotating-signing-keys)。 |
| `SURequireSignedFeed` | v1 不设 | 2.9 的 feed 签名；运维成本高，作第二阶段。 |
| sandbox 的 `SUEnable*Service` | **不设** | 未沙盒。 |

不要在代码里给 `automaticallyChecksForUpdates` 赋初始值。Info.plist 管默认；运行时 API 只反映用户改过的选择。

### 3.4 用户可见行为

1. 第一次打开：Tour。Updater 未 start。
2. 第二次打开：Sparkle 询问是否自动检查（若用户还没答过）。可以拒绝；之后仍可用菜单手动检查。
3. 有更新：标准 Sparkle 窗口（发行说明、Install and Relaunch / Remind Me Later / Skip）。不要换皮肤。
4. 点安装：走下面的退出协调器。有还在跑的 PTY/agent 就要说清楚重启会结束它们；落盘失败则**不**重启，继续用当前版本。
5. 不发送工作区路径、tile 名、终端内容、自定义用户 id。

v1 **不要**新建 Settings 窗口。以后若要改自动检查，优先在应用菜单加一项勾选，绑到 `updater.automaticallyChecksForUpdates`（BBEdit 那种），不要为这一项先做偏好窗口。

---

## 4. 退出协调器

Sparkle 的「Install and Relaunch」会 `NSApp.terminate`。2026-09-08 已把 Quit 路径改成可等待落盘；Sparkle 只要接同一套 `TerminationPrompt` / `persistForTermination`。原先的路径是：

```
applicationWillTerminate
  → prepareForTermination()
       captureRunningAgentSessions()          // 同步
       store.send(.prepareForTermination)     // 异步 Effect → persistCanvas
       terminalSessions.closeAll()            // 立刻杀掉 PTY
```

`persistCanvasEffect` 是 `await RoomStore.persistCanvas(...)`。`applicationWillTerminate` 不等它。关 tile 时已有「还在跑的 session」确认；⌘Q 没有。

需要一个 **Quit 与 Sparkle 共用**的协调器（删除 tile 的 `confirmEndingLiveShells` 文案可以复用）：

1. 实现 `applicationShouldTerminate` → `.terminateLater`。
2. 用 `terminalSessions.isRunning` 数还活着的 terminal/agent（waiting 不是「空闲可杀」；REPL 仍占 TTY 算 running）。
3. 有活 session：警告，允许稍后。取消则 `reply(toApplicationShouldTerminate: false)`。Sparkle 2.3+ 在终止被取消后可以再次尝试安装。
4. 确认后：**等待** canvas/note 落盘完成，再允许退出。失败则取消退出，保留当前 app。把 persist 从「fire-and-forget Effect」抽成可等待的路径。
5. 然后再 `closeAll` / 停配乐。顺序不能反：先杀 PTY 再异步写库，更新重启后会丢未写入的 note。

2026-09-08 D2 接入时核对了固定版本的 `SPUInstallerDriver`、`SPUCoreBasedUpdateDriver` 和
`InstallerProgressAppController`：安装前会发 `willInstallUpdate`，安装助手使用
`NSRunningApplication.terminate()` 请求正常退出。`AppUpdater` 在安装通知中标记更新原因，
当前 `applicationShouldTerminate` 使用 `.updateInstall` 文案，仍由同一条
`confirmTermination` 路径等待保存。取消显示为 Later，当前会话继续；检查周期结束后清除原因。

因此不另加 `shouldPostponeRelaunchForUpdate` 的保存/确认路径，也不在
`updaterWillRelaunchApplication` 提前清理 session，避免重复确认或在 AppKit 允许退出前结束进程。
延期、取消后再次安装、保存失败和实际重启仍必须用 D5 的 A→B 验证，不能用 D2 检查更新测试替代。
**不要**开 `SUAutomaticallyUpdate`；以后若打开静默下载，必须再设计「退出时才装」的语义。

以上是早期退出方案的历史描述。以 §8 已确认的产品选择和当前实现为准：红灯关闭收到菜单栏，关闭最后一个窗口不退出；不要为 Sparkle 恢复关窗即退出。

Tour 窗口是 `.floating`。`standardUserDriverWillShowModalAlert` 临时隐藏可见 Tour，
`standardUserDriverDidShowModalAlert` 在模态结束后恢复同一窗口；若 Tour 已关闭则不恢复。
这覆盖检查已发出后才打开 Help 的情况，不改已读记录或当前页。

---

## 5. 发布管线

现有 `Scripts/release` 保留。在 **DMG 字节不再变化之后**（公证 + staple 之后）再签 Sparkle。先签再 staple 会改文件，EdDSA 作废。

建议阶段：

1. `preflight` — 现有检查，加上：钥匙串里有 Sparkle EdDSA 私钥；`CFBundleVersion` 相对已发布 feed 单调递增。
2. `archive` / `export` / `verify` — verify 增加嵌套签名：`Sparkle.framework`、`Autoupdate`、`Updater.app` 均为 Developer ID + runtime。`lipo -archs` 记入发布记录。
3. `notarize` app，`dmg`（文件名改为 `Mosaic-<marketing>-<build>.dmg`，不可变），公证并 staple DMG。
4. **新阶段 `appcast`**（仅在未 `--skip-notarize` 时）：把最终 DMG 拷进暂存目录，跑

   ```sh
   generate_appcast \
     --download-url-prefix "https://github.com/Anderson-Hyl/mosaic-web/releases/download/v<marketing>/" \
     --release-notes-url-prefix "https://anderson-hyl.github.io/mosaic-web/updates/" \
     --link "https://anderson-hyl.github.io/mosaic-web/" \
     --maximum-deltas 0 \
     --maximum-versions 0 \
     -o appcast.xml \
     "$staging"
   ```

   v1 不要 delta。enclosure URL 必须等于之后 GitHub Release 上、未登录即可下载的资产 URL。同名 `.md` 会变成 `releaseNotesLink`（Sparkle 2.9 + macOS 12）。
5. 先发 GitHub Release 资产，HEAD/GET 校验无登录、302 之后哈希仍匹配，**再**提交 `mosaic-web/updates/appcast.xml`。feed 不得提前指向下不来的包。
6. 最后改官网 `latest.json` / CTA。

`--skip-notarize` 产物不得进入 appcast。`check` 必须对 stapler/spctl 失败 `die`。

GitHub Release 资产是 302；Sparkle 会跟跳转。`mosaic-web` 公开，未登录可下。Pages 有缓存，验收看实际 `appcast.xml` 响应，不看 git push 是否成功。

`generate_appcast` 默认按钥匙串账户 `ed25519`（service `https://sparkle-project.org`）取私钥。CI 以后用 `--ed-key-file -` 从 stdin 读；v1 仍是本机钥匙串。

---

## 6. 版本与渠道

- Sparkle 比较的是 **`CFBundleVersion`**（`CURRENT_PROJECT_VERSION`），不是营销版本。必须全渠道单调递增的机器可读值（整数即可）。禁止 git hash。
- `CFBundleShortVersionString` 只用于展示；appcast 同时写 `sparkle:version` 与 `sparkle:shortVersionString`。
- 单一 stable 渠道。beta 以后用 `<sparkle:channel>` + `allowedChannels(for:)`，现在不要做。
- `sparkle:minimumSystemVersion` 写成三元组，来自产物的 `LSMinimumSystemVersion`（15.0.0），不要手写官网文案。
- 若实测 Release 只有 arm64：appcast 加 `sparkle:hardwareRequirements` = `arm64`（Sparkle 2.9）。未测 Universal 之前，不要在 feed 里假装通用。
- 第一份公开包就带 Sparkle，省掉「先手装一次 A」的迁移。若有人已经拿过无 Sparkle 的旧包，发行说明写明需手装这一次。

Debug 配置即使链了 Sparkle 也不得 `start()`，不得请求 stable feed，不得替换 `/Applications/Mosaic.app`。

---

## 7. 明确不做

- 自定义 `SPUUserDriver` / Mosaic 风格安装器。
- 沙盒 XPC、Downloader.xpc、mach-lookup 例外。
- 静默安装、系统画像、JavaScript 发行说明、自定义 feed 查询参数。
- v1 delta、分阶段 rollout、签名 feed。
- 把 updater 放进 MosaicCore / Persistence / Canvas。
- Debug 自动更新。
- 为自动检查先做一整页 Settings。
- pkg/mpkg 安装器。
- 把「进程还占着 TTY」当成可安全重启。

---

## 8. 已定的产品选择（2026-09-08）

1. **第一个公开 Sparkle 包的营销版本是 `1.0.1 (1)`。** 现在 `project.yml` 仍是 `0.1.0 (1)`；等 Sparkle 真正打进二进制再 bump，避免出现「名叫 1.0.1 但不能更新」的包。
2. **arm64-only。** Release 已设 `ARCHS: arm64`。appcast 用 `sparkle:hardwareRequirements` = `arm64`。官网写 Apple Silicon。
3. **⌘Q 和 Sparkle 安装都走 live-session 警告。** 关窗口（红灯）不退出、不杀 session，只把窗口收到菜单栏；真正退出才警告。
4. **从只读 DMG / App Translocation 运行时提示拷到 Applications。** Debug 不提示。不自动拷贝，提供「Open Applications」。
5. **继续用 `mosaic-web` 的 GitHub Pages 当主页和 Sparkle feed；安装包放同一个仓库的 GitHub Releases。** 见下一节。这不是「把 DMG 提交进 Pages 仓库的 git 树」。

关窗口进菜单栏与退出协调器已在本轮落地，不依赖 Sparkle 是否已经链上。

---

## 8.1 文件放哪：主页、feed、DMG

三件事、两个存放处，都在公开仓库 `Anderson-Hyl/mosaic-web`：

```text
用户浏览器
  → GitHub Pages 官网
     https://anderson-hyl.github.io/mosaic-web/
     「下载」按钮的 href 指向下面那个 Release 资产

已安装的 Mosaic.app（Sparkle）
  → 同一个 Pages 上的 appcast
     https://anderson-hyl.github.io/mosaic-web/updates/appcast.xml
     enclosure url 也指向同一个 Release 资产
```

| 东西 | 放哪 | URL 形态 |
| --- | --- | --- |
| 官网 HTML / 截图 | `mosaic-web` 的 git 树，Pages 发布 | `https://anderson-hyl.github.io/mosaic-web/` |
| Sparkle `appcast.xml`、发行说明 | `mosaic-web` 的 git 树，`updates/` | `https://anderson-hyl.github.io/mosaic-web/updates/appcast.xml` |
| **DMG 本体** | **GitHub Release 资产**，不要 commit 进 git | `https://github.com/Anderson-Hyl/mosaic-web/releases/download/v1.0.1/Mosaic-1.0.1-1.dmg` |

`Scripts/release` 仍把公证过的 DMG 写到本地 `.build/Distribution/`。发公开包时：

1. `gh release create v1.0.1 --repo Anderson-Hyl/mosaic-web Mosaic-1.0.1-1.dmg`（未登录可下载）。
2. 用最终 DMG 字节跑 `generate_appcast --download-url-prefix https://github.com/Anderson-Hyl/mosaic-web/releases/download/v1.0.1/`。
3. 把生成的 `appcast.xml` commit 到 `mosaic-web/updates/` 并推送，Pages 更新 feed。
4. 官网 CTA 指向那个不可变的 Release URL，并展示版本 / 体积 / sha256。

Pages 适合小的 XML/HTML；DMG 用 Release 资产是因为可统计下载次数、URL 不可变、不把大二进制推进 git。`SUFeedURL` 打进二进制的是 Pages 上的 appcast，以后换自定义域名必须给这个 URL 做永久重定向。

## 9. 建议实施顺序

相对总设计的阶段 D，拆成可单独验收的提交：

| 步 | 内容 | 完成标志 |
| --- | --- | --- |
| D0 | `generate_keys`，公钥进 Release Info.plist 草案；私钥备份。不提交私钥。 | 本机 `generate_keys` 能再次打出同一公钥 |
| D1 | `project.yml` 钉 Sparkle 2.9.6；Release 能 archive，嵌套 helper 为 Developer ID | `codesign --verify --deep` 含 Sparkle |
| D2 | `AppUpdater` + 菜单 + Tour 之后再 start；Debug 无 feed、无 start | 已接入；真实 Sparkle controller 的隔离检查通过，见 §12 |
| D3 | 退出协调器：可等待 persist + live-session 确认，Quit 与 Sparkle 共用 | **已落地（2026-09-08）**：红灯进菜单栏；⌘Q 警告并等待落盘。Sparkle 安装接同一 `TerminationPrompt`。 |
| D4 | `Scripts/release`：不可变 DMG 名、严格 `check`、staple 之后 `appcast` | 归档/导出/签名通过，16 项脚本回归通过；Apple 公证错误 7000 阻塞，见 §13 |
| D5 | 两个公证过的 build 做 A→B；失败用例（坏签名、低 build、404、只读 DMG） | 见总设计 §8 验收矩阵 |

D3 已先于 Sparkle UI 落地。后续安装重启接同一套 `TerminationPrompt` / `persistForTermination`。

---

## 10. 证据

- Sparkle 2.9.6（2026-08-17，最新稳定）；2.10.0-beta.1 存在，不用。
- 文档：[Basic setup](https://sparkle-project.org/documentation/)、[Programmatic setup](https://sparkle-project.org/documentation/programmatic-setup/)、[Customization](https://sparkle-project.org/documentation/customization/)、[Sandboxing](https://sparkle-project.org/documentation/sandboxing/)、[Publishing](https://sparkle-project.org/documentation/publishing/)、[SPUUpdaterDelegate](https://sparkle-project.org/documentation/api-reference/Protocols/SPUUpdaterDelegate.html)（含 `shouldPostponeRelaunchForUpdate`）、[Preferences UI](https://sparkle-project.org/documentation/preferences-ui/)。
- Sparkle 2.9.6 `Package.swift`：binary zip + checksum 如上。
- `generate_appcast` 2.9.6：`--download-url-prefix`、`--maximum-deltas`、钥匙串账户 `ed25519`、`--ed-key-file -`。
- XcodeGen：`exactVersion` 合法。
- 本地：`project.yml` 无 Sparkle、Release `ARCHS: arm64`；Release entitlements 空；菜单无更新项；关窗口进菜单栏；⌘Q 等待落盘；`mosaic-web` 公开 Pages + `.nojekyll`，Releases 为空。

## 11. D0 / D1 实施记录（2026-09-08）

工作目录：`sparkle` worktree。此前的 Tour、素材和退出协调器改动继续保留。

- 官方 `Sparkle-2.9.6.tar.xz` 工具位于 `.build/SparkleTools/2.9.6/`。
  下载 SHA-256：`52bf9e88cdd972fc0c81501377a880e90d47031bd8ca5462488f843e2609e192`。
- `generate_keys` 创建钥匙串密钥，service `https://sparkle-project.org`，account `ed25519`；
  再运行 `generate_keys -p` 得到同一公钥。通过 CryptoKit 从本地副本推导公钥并签名/验签，结果一致。
- 私钥仅在登录钥匙串和 `.sparkle-signing/ed25519-private-key` 本地副本中。
  目录权限 0700，文件 0600，`.gitignore` 排除整个目录。没有输出或提交私钥。
  本地副本不是异地备份；删除 worktree 前应把它转存到自己的安全备份中。
- `project.yml` 只向 Mosaic app target 添加 Sparkle 2.9.6；MosaicPackage 无 updater 依赖。
- Release 专用片段在 `Configuration/Sparkle.Release.plist`；XcodeGen post-generation 合并共用 plist。
  对比验证：生成文件只比共用 plist 多公钥。Debug 继续使用共用 plist，无 Sparkle 键；
  D2 再向专用片段加入 Release feed 与运行时策略。
- 本切片保留 `0.1.0 (1)`，D2 真正支持检查更新后再准备首个公开版本 `1.0.1 (1)`。
- 首次本地 archive/export 成功，Sparkle 嵌套项均为本团队 Developer ID + runtime。
  产物检查发现自定义构建设置未写入公钥，随后改为显式生成 Release plist。
  用户要求转向发布流水线验证后，停止重复 archive；没有公证、发布、安装或重启 app。

### D1 构建命令与缓存

首次解析遇到远端刷新/下载停滞，复用本 worktree 的 `DerivedDataAgent` 依赖 checkout，
并把官方 SPM zip 放到 `.build/PackageCache/artifacts/`。
下载文件的 SHA-256 与 2.9.6 manifest 的
`8d5fb41d960b43f4a68aa14126bf62b098544ec8d191cdcc73eb14e63a8e7606` 完全一致。
没有跳过 package checksum / signature 校验。`-packageCachePath` 必须传绝对路径；
相对路径曾导致 Xcode 无法识别 package product，显式 resolve 后恢复。

```sh
xcodegen generate
xcodebuild -resolvePackageDependencies -project Mosaic.xcodeproj -scheme Mosaic \
  -derivedDataPath .build/DerivedDataAgent \
  -packageCachePath "$PWD/.build/PackageCache" -skipPackageUpdates
xcodebuild archive -project Mosaic.xcodeproj -scheme Mosaic -configuration Release \
  -archivePath .build/Archives/SparkleD1.xcarchive \
  -derivedDataPath .build/DerivedDataAgent \
  -packageCachePath "$PWD/.build/PackageCache" -skipPackageUpdates -skipMacroValidation
xcodebuild -exportArchive -archivePath .build/Archives/SparkleD1.xcarchive \
  -exportPath .build/Distribution/SparkleD1 -exportOptionsPlist Scripts/ExportOptions.plist
```

本次日志保留在 `.build/sparkle-d1-{resolve,archive,export,verify,debug-settings}.log`。
这些是本地验证产物，不提交。D1 起初沿用 generated project 的 gitignore；
配置事实来源是 `project.yml`。后续 Cloud 接入已调整为跟踪 generated project 与 shared scheme，
详见 `Mosaic · Release Pipeline & Xcode Cloud.md`。

### 验证产物不是发布包

本轮只跑通 D0/D1 接入与签名流程。archive/export 来自尚未提交的工作区，
仅为本地验证产物，不能作为正式发行包。没有生成 DMG、提交公证、上传 Release、
发布 feed、修改官网或安装应用。先完成代码提交，再从明确提交重新构建正式版本。

### 发布流水线扩展后的验证

已补齐 CustomDump 的直接测试依赖。实际全量 Xcode 测试：7 个 target、1460 项登记，
1444 passed、0 failed、16 skipped（已有显式关闭的营销素材生成测试）。
测试门槛保留实际 skipped 数，不将其报告为通过。流水线脚本回归 14 项也已通过。
本轮未提交或发布，远端 Cloud 尚未启用；先合并代码，再按
`Mosaic · Release Pipeline & Xcode Cloud.md` 执行正式流水线。

## 12. D2 生命周期与菜单（2026-09-08）

`Mosaic/AppUpdater.swift` 仅在 app target 内依赖 Sparkle；应用 delegate 强持有它，
内部强持有标准 controller。Debug 的工厂直接返回 nil，Release 还检查真实 main bundle id。
应用菜单把 Check for Updates… 的 target/action 直接接标准 controller，沿用
`canCheckForUpdates` 校验。没有新增 Settings，也不覆盖用户的自动检查偏好。

Release 片段新增正式 feed URL、禁用静默安装/系统画像/发行说明 JavaScript、启用解压前验签。
`SUEnableAutomaticChecks` 保持未设置。当前仍为开发验证版本 `0.1.0 (1)`；
首个公开版 `1.0.1 (1)` 的版本变更与公证发布另走正式流水线。

可复现的本地集成检查：

```sh
Scripts/check-app-updater
```

脚本编译生产 `AppUpdater.swift` 与 `Scripts/tests/AppUpdaterChecks.swift`，链接已解析的
Sparkle 2.9.6。测试 app、HTTP feed 均为临时本地产物，使用独立 `SUDefaultsDomain`；
不启动 Mosaic 主应用、不访问用户数据库、不替换 `/Applications/Mosaic.app`。
测试中禁用自动检查，生产 plist 不设置这一默认值。

已通过：

- 首次 Tour 阻止启动、关闭后启动、重复 start 幂等；菜单从不可用变为可用。
- Help Tour 阻止前台/后台/信息检查；模态前隐藏、模态后恢复，已关闭的 Tour 不复活。
- 通过真实菜单 target/action 请求本地 feed，显示标准“已是最新版本”界面。
- 本地 404 显示标准更新错误，结束后菜单可再次检查。
- Release + Debug bundle id 不创建 updater；即使 bundle id 是正式版，Debug 编译也不创建。
  两者 HTTP 请求数均为零；可用 Release 场景各请求一次，URL 未附带画像参数。
- 发布脚本 Python 回归 14 项通过。共享 Debug plist 无 Sparkle 键，生成 Release plist 配置正确。

本轮日志：`.build/sparkle-d2-updater-checks.log`、`.build/sparkle-d2-pipeline-tests.log`、
`.build/sparkle-d2-release.log`。这些是 D2 检查证据，不是公证、线上 feed 或 A→B 的发布证据。
本轮只读检查正式 `updates/appcast.xml` 返回 HTTP 404；尚未发布 feed，当前检查该地址
会得到标准更新错误。后续发布按流水线先上传可下载包，再发布 appcast。

### 完整构建与全量回归结果

Release `xcodebuild build` 成功，实际包为 arm64，bundle id、公钥、feed 与运行时策略均正确。
Debug 在全量测试的 build 阶段编译成功，实际包使用 Debug bundle id 且不含任何 Sparkle plist 键。
这些构建关闭了签名，仅用于工作区验证；没有 archive/export、公证、安装或发布。

```sh
xcodebuild -project Mosaic.xcodeproj -scheme Mosaic -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/DerivedDataAgent \
  -packageCachePath "$PWD/.build/PackageCache" -skipPackageUpdates -skipMacroValidation \
  CODE_SIGNING_ALLOWED=NO build
Scripts/release-tests --derived-data .build/DerivedDataAgent \
  --output .build/D2Tests --package-cache .build/PackageCache
```

首次全量结果：**1450 passed、1 failed、16 skipped**，1467 项登记；没有生成通过收据。
失败是 `MosaicFeaturesTests/AgentToolTests/openRoomWorksWhenTheRoomHasOnlyFreeTiles()`：
重开房间后 `workspace_id` 非空，canvas 中仍有 starter workspace。
此轮 `MosaicPackage` 源码与 HEAD 完全一致，feature 测试包不加载 app target 的 AppUpdater。
当时观察到删除与保存 effect 异步交错，后续定位与修复见下节。
保留此次失败记录；未修改原失败测试，也未把它改为跳过。

结果包：`.build/D2Tests/Tests-083bac2ef41a49ea9f7598c538e37e44.xcresult`；
日志：`.build/sparkle-d2-debug-tests.log`。


### 房间保存顺序回归修复

`persistCanvasEffect` 原先使用 `cancelInFlight: true`。取消注册发生在 effect 开始执行时，
不能保证 reducer 先生成的旧快照先注册：旧任务晚启动时既可能取消新保存，也可能在新保存后
重写 workspace。`RoomStore.persistCanvas` 允许插入 workspace（撤销需要），因此旧快照能恢复
已经删除的 starter workspace。

新增运行时 `CanvasSaveSequence`，在 reducer 生成保存请求时按房间发放 token；
`RoomStore.persistCanvas` 在串行数据库事务内检查 token，跳过过期快照。
普通保存保留退出时的取消分组，移除 `cancelInFlight`；跨房间请求互不失效，
撤销获得新 token，仍可恢复删除的 workspace。`prepareForTermination` 先使已有 token 失效，
防止尚未启动的旧 effect 覆盖随后直接等待完成的最终保存。无需数据库迁移。

新增三项持久化回归与两项 AppFeature 接线回归：旧快照晚写、跨房间 flush、撤销恢复、
退出最终保存，以及编辑/退出动作实际更新 token。
修复前的确定性回归（已补齐日期/UUID 测试依赖）记录于
`.build/D2Tests/SaveOrderingRedClean.xcresult`：三项中两项失败，分别重现 workspace 复活
和最终保存被覆盖。修复后的持久化、MCP、画布保存、workspace 删除与撤销专项共 102 项通过，
记录于 `.build/D2Tests/SaveOrderingGreen.xcresult`。两项新增 AppFeature 接线测试随后加入全量验证。


修复后完整门槛：

```sh
Scripts/release-tests --derived-data .build/DerivedDataAgent \
  --output .build/D2FixedTests --package-cache .build/PackageCache
```

**1456 passed、0 failed、16 skipped**，1472 项登记，覆盖全部 7 个测试 target；
发布脚本 Python 回归 14 项通过。原失败的 free-tile 房间重开测试及五项新增回归全部通过。
通过收据为 `.build/D2FixedTests/passed.json`（`dirty: true`，记录当前未提交工作区验证，
不是正式发布所需的干净提交收据）。结果包：
`.build/D2FixedTests/Tests-0a002449d6914b1aa2498eb1b602586b.xcresult`；
日志：`.build/sparkle-d2-fixed-tests.log`。

修复后 Release 构建同样通过，命令沿用上面的无签名 `xcodebuild build`；
日志为 `.build/sparkle-d2-fixed-release.log`。实际 app 的正式 bundle id、feed 与更新策略检查通过。
此次未提交、合并、安装或发布。


### main 收尾（2026-09-08）

将 Sparkle 前置提交快进合入 main，并迁入 D2 与房间保存顺序修复。
迁入的 15 个改动文件与通过上述全量测试和 Release 构建的工作树逐字节一致；
main 中另行运行发布脚本 14 项回归，全部通过。原验证日志与通过收据副本保存在
`.build/SparkleD2Evidence/`，仍是原未提交工作区的证据，不改写为新提交的发布收据。

下一步先推送 main，再让正式流水线针对固定源 SHA 重新测试、归档、签名与公证，
完成 D4 产物验收；随后用递增 build 的两个公证版本完成 D5 的 A→B 更新、延期/取消、
会话确认和失败恢复验收。线上 appcast 与主页发布在验收之后进行。


## 13. D4 实际流水线与公证阻塞（2026-09-08）

main 已推送。`b0ea991659301eb1f607c503d5f306d04b7c0b6f` 的 `1.0.1 (1)`
通过正式 detached checkout 的全量测试（1456 passed、0 failed、16 skipped；
7 个 target；收据 `dirty: false`），以及 arm64 archive、Developer ID export、
主 app 和全部 Sparkle 嵌套组件的签名校验。Hardened Runtime 已启用，get-task-allow 缺席。

此前两次 archive 在重复下载依赖时遇到 GitHub TLS 错误。`b0ea991` 让 archive 复用
测试阶段的 SourcePackages，并使用 `-skipPackageUpdates` 与
`-onlyUsePackageVersionsFromResolvedFile`；真实归档已通过。

Apple 公证实际结果：

- 提交 ID：`977f15f5-1bfe-48d2-a524-1a0bce4ef98e`
- 提交时间：2026-09-08 09:14:06 UTC
- `status: Rejected`，`statusCode: 7000`
- `Team is not yet configured for notarization.`
- `issues: null`，`ticketContents: null`

按服务端指示，需联系 Developer Programs Support，选择
Development and Technical / Other Development or Technical Questions。
[Apple DTS 对同类问题的说明](https://developer.apple.com/forums/thread/818822)
也明确将处理路径指向 Developer Programs Support。未修改证书、密钥或账户配置。

完整日志及可直接使用的支持请求草稿保存在本机 `.build/SparkleD4Evidence/`：
`notary-977f15f5.json`、`Apple-Support-Request.md`、`passed-build1.json`、
`verify-build1.log`、`notarize-build1.log`。
产物源目录为 `.build/Releases/20260908T090220Z-b0ea99165930-155985/source/`，
保留 `.build/Archives/Mosaic.xcarchive`、`.build/Distribution/Mosaic.app` 和提交用 ZIP。
它们未获公证，不是可发布产物。流程在公证关卡停止，没有生成 DMG 或 release.json。

`f6f978f` 将 main 的 build 递增到 2，准备独立的 A→B 目标；营销版本仍为 1.0.1。
build 2 初次解析 GRDB 子模块也遇到 TLS 错误，已从 build 1 的本地缓存恢复完全相同的
子模块 SHA。恢复构建后发现上述团队级公证阻塞，因此主动停止 build 2，未将中断测试报告为通过。
A→B、失败/延期/保存失败及只读 DMG 验收均未执行，未替换已安装 app，也未更改更新偏好。
当前 build 2 是待验收目标，不是公开发行记录；首个公开包的 build 在解除阻塞后再确认。

`8d24660` 修复发布校验对 Sparkle XML 的读取：2.9.6 将 build 放在 item 的
`<sparkle:version>`，而不是 enclosure 的旧属性。16 项 Python 回归通过，且用实际
`generate_appcast` 对本地签名 ZIP 生成的 XML 验证通过；这只验证格式，不代替公证或安装验收。

解除团队阻塞后，从准备发布的固定 main 提交重新运行 `Scripts/release`，取得公证 app/DMG
及干净测试收据，再完成 D5。未经验收不执行 `--publish`；公开 Release、appcast、主页均未修改。

## 14. D5 本地 A→B 验收脚手架（2026-09-16）

公证仍是团队级 7000：2026-09-16 复查 `notarytool history`，三次提交（08-21 `cdb9cb01`、
08-24 `deb40d42`、09-08 `977f15f5`）全部 Rejected，凭据、上传与读取历史都正常，问题只在
团队配置。公证与更新行为正交，所以 D5 不等 Apple。

`Scripts/check-update-install` 用两个**未公证**的 Developer ID 构建在本地跑完整的
下载 → EdDSA 验签 → 安装 → 重启。

| 命令 | 作用 |
| --- | --- |
| `prepare` | archive + `-exportArchive` 出 A（build 2）与 B（build 3）；只给 A 改 `SUFeedURL` → 环回 feed、加 `NSAllowsLocalNetworking`、用同一张 Developer ID 重签；`generate_appcast` 生成 feed 与各变体 |
| `use <variant>` | 只改 A 的 feed URL 并重签，用于逐个跑失败用例 |
| `serve` | 在 127.0.0.1 上伺服 `variants/`，逐条打印请求，作为「Sparkle 请求了哪个 URL」的证据 |
| `start` / `start --for-install` | 把真实数据目录移到备份，再启动 A；`--for-install` 额外打印更新 runbook |
| `snapshot` / `verify` | 记录更新前的数据库事实；安装后断言 build、数据存活与完整性，然后还原备份 |
| `cleanup` | 还原真实数据目录 |

变体每次都只换 feed、负载字节不变：`good`、`badsignature`（EdDSA 篡改）、`lowbuild`
（`sparkle:version` 不递增）、`nofeed`（feed 404）、`nodownload`（enclosure 404）、
`nonotes`（release notes 404）。

隔离与安全：

- Release 的数据目录由编译期 `#if DEBUG` 决定（`MosaicSupport.folderName`），没有运行时口子。
- **`CFFIXED_USER_HOME` 不能用来隔离这条链路。** 它确实能让 `NSHomeDirectory()` 与
  `FileManager` 重定向（已实测），但 Sparkle 的安装助手经 LaunchServices 重启 app，重启后的
  进程不继承调用方的环境。2026-09-16 的首轮实跑就是反例：宿主 A 在 `CFFIXED_USER_HOME`
  下运行，更新后的 B 仍然打开 `~/Library/Application Support/Mosaic`（`lsof -p <pid>` 实证）。
- 因此 `start` 改为把真实的 `~/Library/Application Support/Mosaic` 移到
  `.build/UpdateAB/real-home-backup`，测试直接跑真实路径——这同时更贴近真实用户升级
  （更新前后同一个 home）。`verify`/`cleanup` 必定还原；测试数据留在
  `.build/UpdateAB/test-home/` 作为证据，不删除用户数据。
- `verify` 对表行数、`integrity_check` 和 schema 版本做前后对比，行数变化即判失败。首轮那个
  「隔离数据存活」的 PASS 正是因为旧断言只比字节而漏掉了这一点；新断言立刻复现了
  `rooms 1 → 6`、`workspaces 0 → 6`、`tiles 1 → 6` 的错位。
- 安装落在 `.build/UpdateAB/A/Mosaic.app`（Sparkle 替换的是「正在运行的 bundle」），不碰
  `/Applications`。`/Applications/Mosaic.app` 是 Debug 构建，不受影响。

已验证（2026-09-16）：

- A/B 均为 Developer ID Application + hardened runtime + arm64；`Sparkle.framework`、
  `Autoupdate`、`Updater.app` 为同一团队 Developer ID；`codesign --verify --deep --strict` 通过。
- appcast 的 `sparkle:version` = 3、`sparkle:minimumSystemVersion` 15.0、
  `sparkle:hardwareRequirements` arm64；enclosure 与 release notes 都指向环回地址。
- 用 CryptoKit 独立验签（公钥取自 `Configuration/Sparkle.Release.plist`）：`good` 的 EdDSA
  对 payload 字节 VALID，篡改后的签名 INVALID，说明签名确实绑定文件字节。
- 环回下载得到的 payload SHA-256 与暂存文件一致（`6edebc4f…769b`）。
- **A→B 正常路径已通过（未公证）**，两轮：
  - 首轮（14:02）证明机制可用，但隔离方案无效，见上。
  - 次轮（14:15，走备份流程）：`start` 移开真实数据目录 → 在真实路径种下 1 个房间 / 1 个 tile →
    `snapshot` → 菜单 Check for Updates… → Install and Relaunch → A 的 bundle 变成 build 3 并由
    Sparkle 重启；更新后 `integrity_check` = ok，行数前后一致（rooms 1、tiles 1、
    appSettings 1），测试数据保留在
    `.build/UpdateAB/test-home/Mosaic-20260916-141527/`，真实目录随后还原。
  - 事后核查：`~/Library/Application Support/Mosaic` mtime 与内容完好，
    `Mosaic.sqlite` 主文件仍是 09-14 的字节，真实数据 rooms/tiles = 6/6。

### 失败变体矩阵（2026-09-16，无人值守）

`Scripts/check-update-install probe all` 自动跑完六个变体，不需要点菜单。

关键点是 Sparkle 的自动检查属于**后台**检查：没有 UI，因此当
`SUAllowsAutomaticUpdates` / `SUAutomaticallyUpdate` 为假时，它连负载都不下载。测试副本把这两项
设为真，让后台检查一直走到下载与验签，「A 的 `CFBundleVersion` 是否变成 B」就成为可脚本断言的
信号。**发布用的 Release plist 保持两者为假**，官网与二进制都不允许静默安装。

两处必须清掉的残留，否则矩阵会自欺：

- `SUScheduledCheckInterval` 默认 24 小时，Sparkle 会用 `SULastCheckTime` 跳过启动检查。probe 每次
  用一个全新的 `SUDefaultsDomain`，否则后台检查根本不发生（第一次实测就是零请求）。
- `~/Library/Caches/com.stareraadaspace.mosaic/org.sparkle-project.Sparkle/PersistentDownloads`
  会复用已经下载并验签过的更新，会掩盖重新下载与验签失败。每个变体前清掉。

变体 feed 里的 URL 带着生成时的端口，而 probe 监听随机端口；handler 把 feed 内的 URL 改写到实际
监听端口，否则负载会被读者自己跑着的 `serve`（8765）取走，probe 什么也看不到。

| 变体 | appcast | payload | 安装 | 判定 |
| --- | --- | --- | --- | --- |
| `good` | 200 | 200 | 是 | PASS |
| `badsignature` | 200 | 200 | **否** | PASS：下载到带错签名的包，验签在解压前拒绝 |
| `lowbuild` | 200 | 未请求 | 否 | PASS：build 不递增时连包都不下载 |
| `nofeed` | 404 | 未请求 | 否 | PASS |
| `nodownload` | 200 | 404 | 否 | PASS：feed 与资产不一致时不产生半个安装 |
| `nonotes` | 200 | 200 | 是 | PASS |

每个变体都从同一份 pristine build-2 副本恢复；`probe` 结束时还原 A 与真实数据目录（已核对
rooms/tiles = 6/6）。逐变体日志在 `.build/UpdateAB/logs/<variant>.log`。

### 未公证 + quarantine 首次安装（2026-09-16）

公开预览 `v1.0.0` 已在 `mosaic-web`：未登录即可下载 DMG，字节与
`releases/latest.json` 的 sha256 `2d8a8305…ce57` 一致，`preview: true`，
`notarized: false`。

本机给下载件打上 Safari 风格 quarantine（`0081;…;Safari;`）后：

| 检查 | 结果 |
| --- | --- |
| `spctl --assess --type open`（DMG、镜像内 app、拷出的 app） | **rejected**，`source=Unnotarized Developer ID`，`origin=Developer ID Application: Yongle Huang (J24ZKG6Q2X)` |
| `codesign --verify --deep --strict` | valid |
| `stapler validate` | 无 ticket（预期） |
| `gktool scan` | failed：不是满足 Gatekeeper 要求的分发签名 |
| syspolicyd | `Prompt shown (6, 0), waiting for response`（`com.stareraadaspace.mosaic`） |
| AppleSystemPolicy | `Security policy would not allow process` |

拷出的 app 会走 App Translocation。本机用 `open` 仍可能拉起进程，但策略随后拒绝——这就是文档里说的「构建这台机器上的 `spctl`/`open` 是弱证据」。真正的「仍要打开」必须在 Finder 里点，或换一台没编过 Mosaic 的 Mac。

打开尝试期间真实 `~/Library/Application Support/Mosaic` 已移开；事后还原，
`integrity_check` = ok，rooms/tiles = 6/6。

同日官网路径已人工走完：Safari 下载官网 DMG，安装时 Apple 警告（未公证 Developer ID，不是「已损坏」），点仍要打开后安装成功并能使用。这条算过。警告会一直存在，直到团队公证（错误 7000）解开。

仍需人工执行、尚无结果的：Remind Me Later、live session 警告下取消后再装、落盘失败、
只读 DMG。这些不能用本脚手架替代，也不能在跑通之前记为通过。
