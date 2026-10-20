# Task Loop · 本轮手动验收

## 2026-10-19 追加：阅读、局部反馈与人类路径

下述内容是本次 UI 修订的验收路径；下方 10-15 / 10-17 的记录描述旧构建。原生组件截图与模拟 provider 测试可以证明布局和协议边界，不能代替真实模型会话。

### Feature 路径

1. 在独立临时仓库、新房间创建受控 agent，打开 Loop，提出小功能。规划完成后，普通 Doc 第一屏应看到目标、当前判断和验收；聚焦不换版，长计划不能挤走目标。
2. 在 Doc 选择 **Ask** 询问范围。回复应留在 Conversation；计划版本、attempt、执行位置与许可不变。
3. 选择 **Refine** 修正一项要求。新版计划发布后停在审阅边界；不会因发送反馈而开始实施。返回正文后，版本控件仍可使用。
4. 明确开始当前步骤；查看组合产出的 Overview、Change、Verification。同一 attempt 共用判断；切换标签及异步状态刷新不把 Verification 换回概览。
5. 在 Change 选择文件与若干源码，点击 **Discuss selection**，再选择 Ask 或 Refine 并发送。文件与引用必须随反馈送达；选择本身不触发工作。引用后切到另一 attempt 或等待另一张卡生成新 attempt，原草稿应保留且禁止错发；返回引用的 attempt 后可以继续发送。
6. 微调后出现新 attempt，旧 diff 可读，新 attempt 没有借用旧 checks。需要人工观察时，同卡的 **Record observation…** 使用输入区记录观察；Accept 仍是独立决定。
7. 接受当前步骤后，下一步等待明确开始。历史提问仍引用所看的版本；历史修改给出该步骤的 **Report problem…** 入口。

### Bug / repair 路径

1. 接受步骤 1 并推进步骤 2；从步骤 1 的历史产出报告缺陷，明确开始 repair。
2. 第一份 repair 报告仍不完整时，从当前 repair 产出继续 Refine / Rewrite。新 attempt 必须带上最新纠正要求，保留问题、原接受记录和步骤 2 的返回位置。
3. 新报告发布后仍停在 repair 审阅；明确接受后才关闭问题并回到原步骤。repair 期间的 Doc 跨范围重规划应被拒绝并说明可用入口。
4. 忙、断线、关闭 Loop、版本过期与磁盘失败时，不清空发送失败的草稿，不新增执行许可，也不把旧请求的回复写到新线程。

### 视觉与证据

- 检查 560×460、长计划、窄边界、最大化、深浅外观及中文。源码使用真等宽字体，保留空格、tab 和长行；Copy patch 得到完整原文。
- `LoopPresentationTests.exportReadingReview` 由 `MOSAIC_LOOP_REVIEW_IMAGES` 显式导出本机组件和 WebKit 截图；对话示例回复为 fixture，必须保留这一证据说明。
- 定向测试范围：LoopPresentation / LoopPatch / LoopDiffReading / LoopHTMLReading、LoopFeedback / LoopFeedbackPersistence、LoopFlow / ManagedAgentFlow。真实模型走查另行记录，不能从测试通过推导已验收。

### 2026-10-19 本次验证记录

- 137 项定向测试通过：62 项阅读、反馈与受控会话测试，加上 75 项任务状态、存储和检查进程回归测试。包含真实临时 Git 仓库与模拟 ACP provider；不代表真实模型完成了功能实现。
- 导出并检查 10 张实际组件截图（普通 Goal、Change、Conversation 与最大化 HTML 的深浅外观），位置为 `.build/TaskLoopReview-20261019/`。截图中的任务与对话为标明来源的 fixture。
- 独立代码复查发现并修复了人工观察的失败回执及引用草稿的版本错绑；最后复查无剩余具体发现。
- Xcode 应用构建停在既有依赖的宏信任检查：DependenciesMacrosPlugin、PerceptionMacros、StructuredQueriesMacros、StructuredQueriesSQLiteMacros 均提示指纹变化，需要在 Xcode 确认 Trust & Enable。SwiftPM 编译和上述测试通过；新版 Debug 应用尚未替换，真实模型的整轮 GUI 走查仍待该确认。

日期：2026-10-15，更新于 2026-10-17。范围：Grok 与受控 ACP 会话的准备/规划链路、多步推进、旧步骤问题传播、独立修复/复验和原生 Markdown 阅读。本轮不使用 computer use。

## 启动准备

使用本次构建的 Debug 应用。已有应用和终端不会由自动测试退出或重启，请保存工作后自行重新打开。

本轮稳定测试副本：`/Users/anderson/Developer/Mosaic/.build/TaskLoopUnified-20261015/Mosaic.app`。当前正在运行的旧副本没有被重启或覆盖。请结束需要保留的工作、退出旧 Mosaic Debug 后打开这个副本；不要同时运行两个 Debug 实例。

新建 Grok Agent tile，选一个允许试验的真实 Git 项目。应用生成的 Grok 启动命令使用 `--no-leader`，避免继承其他进程的接入环境。先等 Loop 从“未接入”变为可开启；若一直未接入，查看开关提示，不要发送开发请求来试探是否已经接通。已有 Grok 进程不作为本轮验收入口。

## 核心路径

1. **打开开关，先不输入。** 保持开启，等待至少两个心跳周期（约 5 秒），不应自动回到关闭；没有 Doc、Code、Verification 占位。显示开启只是第一项，后续输入必须真正进入规划才算成功。
2. **直接输入正常需求。** 可以使用“新建 room 后画布是空白的，请增加一些内容告知用户正在发生什么”，无需描述 Loop 工序。真实原话应创建 Doc；Agent 阅读项目并发布理解、验收、步骤。此时项目文件不应修改，也不应出现 Code/Verification。
3. **等待完整计划。** Doc 更新为完整版本并停在计划就绪。不能自行进入实现。第一版使用完整计划发布时更新，不把半段流式文字当作已采用计划。
4. **点击“开始这一步”。** 只实施首步。完成实际 diff 记录后出现 Code，记录真实检查或未执行原因后出现 Verification；看清检查证明了什么，示例仓库检查不能声称证明 Mosaic UI。
5. **查看或重做。** 旧版本在原 Tile 内保留，重做不铺出新的一组 Tile。“结束本轮”只结束本轮原型，不代表计划里其余步骤已完成。

## 状态变化

6. **在规划或实施中关闭。** 应先显示正在停止，等待原回合停止回执；已有修改保留。10 秒没有回执应显示执行未知。不要把停止当成代码回滚。
7. **迅速关闭再打开。** 不恢复旧实施、不发送下一步。确认停止后，需要新的明确请求/开始动作。
8. **已停止后保持关闭，发送普通问题。** 正常对话可用；普通回合中途打开开关不会劫持当前回合，下一条请求才进入 Loop。
9. **连接丢失或源会话退出。** 不能继续显示有效接入；进行中的任务显示未知或由真实终止回执确认暂停。新连接不自动恢复执行。同一终端换另一个会话，本轮要求新建 Tile。

如果出现差异，提供 Agent session ID、发生在哪一步、开关/Doc 的状态即可。无需截图或逐条复制终端内容。

## 新受控会话入口

在创建菜单选择 **Managed Agent…**，先选择 Claude 或 Codex 和允许试验的项目目录。准备过程中不应有 Doc，也不应运行开发任务。适配器缺失时会自动安装到 Mosaic 自有目录；若缺 Node.js 或认证，按具体提示处理再准备。

连接确认后打开 Loop，重复核心路径的第 1–3 步。对话流显示在 Agent Tile 中，完整计划仍发布到 Doc。开始首步后，Agent 的额外权限问题在同一 Tile 中确认；关闭 Loop 后即使旧权限按钮或结果晚到，也不能恢复执行。旧权限请求有独立 ID，旧 Doc 的开始／重做点击也要匹配原计划和回合版本；更新后的内容必须重新查看。

断网/退出 Agent 后检查“接入中断”和任务状态；准备失败可重试，新准备不能继续旧许可。关闭 Tile 应结束它拥有的连接，移出视口或切换 Room 不应结束会话。

Grok ACP 与自定义 ACP 目前可能只完成连接检查，缺少阶段控制时不开放 Loop；Grok 正常开发试验请继续使用原 Grok Tile。agy 当前显示已发现 CLI 与缺少已验证适配器的提示。这些均不是已经完成通用适配的成功结果。

Claude/Codex 的原生 shell 检查证据尚未全面接好：没有可核验 evidence_id 的结果必须显示“结果未知”，不能凭模型文字显示“通过”。后续构建加入下面的公共检查路径；真实模型开发回合仍需手动反馈。

## 后续适配构建：公共检查

此部分对应 `.build/TaskLoopAdapters-20261015/Mosaic.app`，不要求中断正在进行的 Grok 手测；结束当前测试后再切换应用。上一节的 `TaskLoopUnified-20261015` 副本保持原样。

1. 新建受控 Claude/Codex 会话，完成规划并明确开始首步。记录 Code 后，Agent 应调用 `mosaic_loop_run_check`。
2. 同一 Agent Tile 出现具体命令、固定目录、检查用途、代码版本和 10 分钟期限。确认前命令不能执行；拒绝后应保持未执行。同一检查重复传输不能重复启动。
3. 允许一个简单的前台检查。Verification 应保存真实命令、输出和退出码；只在代码版本未变化、正常退出且没有后台残留时显示通过/失败。输出超限会明确标注截断。
4. 在确认期间改文件：必须拒绝启动并要求重新记录 Code；在执行期间改文件：结果必须为未知。
5. 运行较长检查时关闭 Loop：检查进程组应终止，原尝试保留未知结果，重新开启不会继续。断线、关 Tile 同样撤回检查；不能因收到晚到输出进入下一步。

这是具体命令的执行证据，不代表 Mosaic 已证明测试覆盖了全部验收条件。直接脱离进程组的 daemon 和 Agent 自行启动的后台工作仍不在这条检查路径的控制范围内。

## 自动验证的边界

首轮 137 项定向 Swift 测试、Debug 构建与真实 Grok 传输检查已通过。后续适配构建的 141 项定向 Swift 测试通过（公共检查流程另覆盖 6 种参数化场景），Debug 构建成功。真实 Claude/Codex/Grok 的 ACP 初始化、MCP 发现/心跳复测通过；agy 的无模型控制缺口探测与 MCP 长等待测试均完成。GUI 和真实模型完成整个开发回合仍待手动验收。

Swift 测试覆盖状态转换、旧事件拒绝、普通回合切换、停止超时、真实临时 Git 仓库中的 diff 与命令证据绑定。

后续测试还覆盖公共检查成功且重试不重跑、确认前拒绝、确认期间改代码、运行中改代码、关闭 Loop、连接丢失，以及超时、输出截断和后台子进程清理。`Scripts/tests/test_loop_check_transport.py` 使用构建后的真实 MCP helper，确认等待超过旧 8 秒期限仍返回结果且心跳不断；它不执行开发命令、不调用模型。

`Scripts/tests/test_loop_grok_transport.py` 使用临时 GROK_HOME 和真实 Grok CLI，验证正式插件注册、ACP 创建会话、实际 hooks、MCP 工具发现/心跳与普通 prompt 在模型调用前被拦截。它不启动 GUI、不让模型实施任务，也不证明整个人机交互已经验收。

Grok 1.0.52 的 hooks 在超时/崩溃时可能放行，用户的 `!` bash 命令也绕过 hooks。因此这个 TUI 原型是正常接入下的流程控制，不是文件系统隔离保证；遇到连接异常不要继续依赖旧授权。正式协议接入需要补齐权限/隔离验证。

## 问题记录与传播（2026-10-17 构建）

在已有多个步骤记录的任务上：

1. 打开 Doc，右键一个有产出的步骤行，选择 **Report a problem…**，填写可复现的行为问题。报告后不应启动 Agent 回合，也不应改写该步骤原有检查或接受记录。
2. 若当前正在执行或刚完成更后的步骤，任务应显示暂停原因；Doc 的 Problems 段应列出原话、所属步骤和受影响的后续步骤。后续行应显示“dependency needs review”，而不是把历史通过改成失败。
3. 被报告的步骤自身应显示“problem reported · needs review”，其旧 Code/Verification 仍可读。受影响步骤不能接受，也不能打开下一步。
4. Doc 底部出现 **Continue with problem**。选择后问题标为已知限制，任务可继续，但 Problems 段必须保留“It is not resolved.”；不能把这条记录显示成“Resolved”。
5. 用脚本重复同一决定：`loop.issue` 需要 task、step、text；`loop.defer` 需要 task、issue。`loop.list` 的 `issues` 字段应能读回状态和影响范围。脚本与界面使用同一校验，不能借脚本跳过问题记录。

当前限制：影响范围来自“后续步骤默认依赖前一步”的串行假设，不代表真实依赖已经证明；尚无确认修复、当前代码补修和修复后的恢复动作。报告后若要真正修复，本轮仍需在原会话中说明并重新安排工作。若报告发生在执行中，本轮只停止新的工具派发，不会向 Agent 发送额外的取消请求；在途调用可能完成，结果仍按原尝试记录。


## 补修与复验（2026-10-17 构建）

建议在已有“步骤 1 已接受、步骤 2 已有 Code/Verification”的任务上：

1. 在步骤 1 上报告问题，确认 Doc 暂停并显示 **Start repair**。点击后：
   - 执行指针应临时回到步骤 1；
   - 步骤 2 的 Code/Verification 和接受记录仍在画布上，不重建 Tile；
   - Doc 显示 **Repair context** 和原问题原话。
2. Agent 只修这个问题。修复回合应记录实际 diff 和检查；不应重做步骤 1 的旧内容，也不应开始步骤 3。
3. 接受修复报告后：
   - 问题显示为 **Resolved**；
   - 执行指针回到原步骤 2；
   - 步骤 2 显示 **Recheck pending**，因为它的旧证据是在修复前记录的；
   - 旧的 Code/Verification 仍可读。
4. 点击 **Recheck affected step**。该回合不应编辑文件，只运行真实检查。接受后 Recheck pending 消失，才能继续下一步。
5. 脚本路径：`loop.repair` 需要 task、issue；`loop.recheck` 需要 task、step；`loop.cancelRepair` 需要 task。`loop.list` 应返回 `repair`、`recheck` 和 `issues`。
6. 关闭 Loop、断线或 Agent 失败时，修复上下文不应自动继续；恢复后仍需用户明确 Accept 或重新开始。在非执行阶段可点 **Cancel repair**：文件不回滚，问题回到 Reported，可重新开始修复。

当前限制：修复只针对当前代码上的一个问题；若修复与其他后续改动冲突，尚未提供合并预览。受影响步骤逐个复验；尚未提供批量复验。依赖范围仍来自串行假设。


## 显式依赖（2026-10-17 构建）

1. 在规划回合让 Agent 调用 `mosaic_loop_plan` 时提供与 `steps` 对齐的 `depends_on`，例如步骤 2 依赖步骤 1、步骤 4 依赖步骤 2：
   `[[], [1], [], [2]]`。
2. Doc 的 Plan steps 下应显示 “Dependencies were recorded.” 和逐条 “A depends on B”。未提供依赖时应显示串行假设，不应假装已经证明独立。
3. 在步骤 1 上报告问题：只有真正依赖它的步骤进入 “dependency needs review”；显式独立的步骤保持原状态。当前步骤若不受影响，不应仅仅因为“步骤 1 有问题”而被停下。
4. 无效或指向后续步骤的编号应被丢弃，界面不能显示一条不存在的依赖。
5. 旧存档没有 `dependencyPolicy` 时应按串行假设读取，不能把旧计划显示成“已证明独立”。

当前限制：依赖修正只在 Doc 的步骤菜单中，尚未提供画布依赖图或拖线；修正只对当前计划版本生效，采用新计划后需要重新确认。


## Markdown 阅读（2026-10-17 构建）

1. 让 Doc 的 Understanding / Acceptance 或计划正文包含 Markdown 标题、列表、行内代码、链接、代码块和表格。它们应显示为排版，而不是 `#`、`-`、反引号等原始标记。
2. 状态带、步骤行、按钮、diff 和检查结果不应因为 Markdown 渲染而改变含义或层级；diff 仍保留 `+/-`、空格和缩进。
3. Goal、问题报告和放弃原因中的 `*`、`#`、反引号应按用户原话显示，不转成强调或标题。
4. 链接显示为 accent 色与下划线，悬停可看到 URL；当前不应从正文直接打开外部页面。
5. 表格以等宽文本网格显示。宽表可能换行；这不是已经完成的原生横向滚动。
6. 长中文、嵌套列表、未闭合代码围栏和空正文不应崩溃或丢字。

当前限制：只有一档阅读密度；没有字号调节。表格横向滚动、安全链接路由和代码复制已接入；快照对照和 VoiceOver/跨块选择仍需人工验收。


## 依赖修正（2026-10-17 构建）

1. 在四步计划上右键任一步骤（第一步除外），选择 **Dependencies…**。菜单只列出更早步骤；第一步没有可修正的上游。
2. 勾选或取消上游，留空表示该步骤独立。理由不能为空，默认值为 “Corrected by user.”。
3. 保存后，Doc 的 Dependencies 段应显示当前有效边，并在被修正的边上显示 “You corrected this.”；Plan steps 中受影响的行应显示 **dependency needs review**。
4. 在串行假设下把第 4 步改为独立，再报告第 1 步的问题：第 2、3 步仍受影响，第 4 步不受影响。Problems 段应同时显示串行假设提示和 “Impact recalculated after your correction.”。
5. 在显式依赖下把第 3 步改为依赖第 1 步：第 3 步进入 dependency needs review，问题影响应增加第 3 步。
6. 有 active repair 或 pending recheck 时，Dependencies… 应不可用，并说明原因。正在实施、停止中或执行未知时同样不可用。
7. 采用新计划后，旧修正应显示为历史，不自动应用到新计划。重启后修正仍在。
8. **Reset to plan** 应回到计划记录边或串行前一步，并重算问题影响，不改写问题的原话、状态和计划版本。
9. 依赖修正不得写文件、启动 Agent 或恢复旧实施许可。调试控制 socket 的 `loop.dependencies` 需要 task、step、rationale 和可选的 depends_on（UUID 数组）；`loop.resetDependencies` 需要 task、step。两者与界面使用同一领域规则。


## 阅读面演示（2026-10-17 调试）

1. 调试控制 socket 的 `loop.demo` 会移除当前房间的全部 loop task 和 Doc/Code/Verification tile，然后创建一条四步的模拟 task，并把目标 tile 最大化；`arguments.role` 默认 `doc`，也可取 `code` 或 `verification`。它不调用模型，也不写业务代码。
2. 模拟 task 的目录是 `/tmp/mosaic-loop-demo`，包含一条真实的临时 git diff；检查结果是构造的证据，不应被当成真实模型验收。
3. 按 Esc 退出最大化可看到左侧的 Demo request、中间的 Doc、右侧的 Code 与下方 Verification。
4. 再执行一次 `loop.demo` 会替换上一次的模拟 task，不会叠加 Doc。
5. 当前房间里的非 loop 测试 tile 不会被这个命令删除；需要干净房间时应另建房间或手动清理。


## HTML 阅读面（2026-10-17）

1. 在 Task loop 房间执行 `loop.demo`，Doc 会最大化。等待正文出现后，确认显示 Goal、Understanding、Acceptance、Plan、Source；Fold/Pin 和原生 step spine 在最大化时不显示。`loop.demo` 的 `arguments.role` 可取 `doc`（默认）、`code`、`verification`，用于检查三张 tile 的 HTML。
2. 点击 Plan 里的步骤，应和 native step spine 一样进入该步骤的阅读状态；右键步骤应出现 `Report a problem…` 与 `Dependencies…`。
3. 按 Esc 应退出最大化。退出后普通 `.preview` tile 仍为 native 渲染，step spine、连线和右键菜单保持不变。
4. 选中/最大化 Code 或 Verification 时，正文应使用同一 HTML 模板；diff 保留 `+/-` 和等宽换行，checks 保留名称、命令、退出结果和 verdict。
5. HTML 不应加载网络资源；Goal 中的 `<script>` 等文本应显示为文字，不执行。
6. `loop.demo` 的 `role=verification` 示例会把 verification tile 变为可见，便于检查 checks；这是调试 fixture 的行为，不代表普通 Code+Verification 折叠规则改变。
7. 只在 focused/maximized 时创建 WebView。普通 preview 不应为每个 loop tile 常驻一个 WebKit 进程。
