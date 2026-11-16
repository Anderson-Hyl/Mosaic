# Pi Task 接入验证

2026-11-12。当前原生实现+Mosaic Pi extension，不改全局配置/不安装依赖。

## 已实际完成

- 第一轮原生聚焦测试 exit 0，共184项（20 persistence、20 MCP、121 features、10 core、13 canvas）；日志 `/tmp/mosaic-task-pi-native-final.log`。随后独立审查发现3项边界问题，已修，最后构建/回归在跑。
- `node --test Scripts/tests/pi-task-bridge.test.mjs`：exit0，11/11。`/tmp/mosaic-task-pi-js-tests.log`。fake Pi/child/Unix MCP/HTTP，不能当真实模型闭环。
- 实际 installed Plannotator 0.28.25 默认 stdin plan server：精确内联计划 `/api/plan` HTTP200且文本相等，pull poll HTTP200、Agent terminal config HTTP404。要求修改 HTTP200，CLI exit0并返回 deny+反馈。证据目录 `/var/folders/qz/g3c0vshs2k56g4y9mbtwqy2w0000gn/T/mosaic-pi-plan-http-7d3voft5`。
- 第二个真实 plan server：approve HTTP200，CLI exit0，allow.updatedInput.plan 精确等于输入。证据 `/var/folders/qz/g3c0vshs2k56g4y9mbtwqy2w0000gn/T/mosaic-pi-plan-approve-tno_7t9e`。两个服务都已结束，无模型连接。
- 实际 Pi 1.5.1 --mode rpc --offline、仅显式本地 Mosaic extension：get_state 成功，messageCount=0，无模型。文件 `/var/folders/qz/g3c0vshs2k56g4y9mbtwqy2w0000gn/T/mosaic-pi-load-qwbgh4sw`。不能把这个算作模型或完整Task测试。
- Debug app 第一次 Pi 接入构建 exit0，Resources/PiTask 随原生 SPM resource bundle 进入app；最新审查修复后的构建仍在跑。

## 审查修复

- 原子插入新Pi owner+Task，不把可被save token跳过的整画布save当作owner已持久化；失败移除未绑定新owner。
- 显式Reconnect直接刷新指定terminal content，不依赖值相同的snapshot穿过host缓存；已有新runtime才清旧退出标记。
- MCP新Task先校验显式source及无其他Task表单，拒绝错误source，不能消费另一个已打开表单。

## 未完成实证

真实模型目标→首次plan→页面Ask→纠正→再次review→批准→exit/精确恢复还未跑。专属隔离目录 `/var/folders/qz/g3c0vshs2k56g4y9mbtwqy2w0000gn/T/mosaic-task-live-9ttk1inj` 已建立，但未发模型prompt。

## 常量/限制

Review仍880×620，间距28。计划上限2MiB；header首行最多64KiB；MCP/helper5秒、review启动15秒、Ask启动15秒、HTTP长轮询25秒、状态500ms、delta合并40ms来自当前实现与官方协议。无新Tile kind/工作流引擎/模型路由。

Plannotator默认plan hook的批准stdout不回传“批准附言”；纯批准与要求修改已证实，不能声称批准附言会到Pi。讨论/修正请走Ask或要求修改。后续如要附言也回传应做明确小适配，不在本轮隐式丢弃该限制。

## 原生握手修复与不中断原则

首个真实app canary Task 2D0DEEC3（session 39d8e941）在目标投递前失败：native目录URL的directory marker导致同路径被判不等。已改比较standardizedFileURL.path；新增PiTaskRuntimeTests实际/bin/cat握手回归通过。该轮没有模型调用/真实转录，不计闭环。只停止了自己的闲置canary进程；保留失败Task身份，不换conversation。

用户在运行中的Debug创建了另一个Pi，故不为加载新binary重启该app。测试改走opt-in隔离native harness，使用不同SQLite/socket/临时项目；不会接用户Pi或向其PTY输入。

最新已过：审查修复后186项native回归；目录握手后25项相关回归；JS16项（含submit取消与/tree gate）。实模型闭环仍待harness运行，不能算通过。

## 审查修复后状态

Native reviewed regression: 186项 exit0 `/tmp/mosaic-task-pi-native-reviewed.log`。新增runtime握手后25项 exit0 `/tmp/mosaic-task-pi-handshake-fixed.log`（已把fixture source预持久化，避免依赖并行save token）。JS最终16项 exit0，涵盖submit期间取消与/tree不切branch；源代码自tree gate冻结后未再改。

Project folder已由用户在另一个会话明确要求加Browse，复用NSOpenPanel，仅TaskStartViewController+单个UI回归；该会话报告过滤测试1项exit0。不得为加载该picker或新runtime重启用户正在跑的Pi。

隔离live harness已开始编译，仅opt-in环境运行，使用temp SQLite/独立Unix socket与project；未访问主app数据或接用户Pi。最终证据另补，不能先记通过。

## 实际模型闭环（已到达完成；测试wrapper有依赖配置错误）

独立native fixture实际运行installed默认Pi模型（未切provider/model），session `A1F840CC-7619-4960-95CC-0007BDFF805D`：

1. native runtime+durable ack → Agent写 `TASK_PLAN.md`；真实Plannotator页面文本完全一致，Ask provider只有session-bridge。
2. 页面Ask询问原goal的token/批准规则，流式回答MAPLE-731、批准前不得写result。
3. 页面deny要求v2 → 同一Pi custom feedback、改同一计划、第二个review，session UUID不变。
4. 批准第二页 → 同一conversation的approved custom message带准确hash/text；结果 `MAPLE-731 v2`。批准前result不存在。
5. fixture的行为断言均到达receipt.completed；Swift命令exit1因为fixture遗漏UUID/date test依赖override（不是产品行为失败）。已修依赖，不冒充该命令全绿。下一步no-model exact recovery与普通回归。

证据目录 `/private/var/folders/qz/g3c0vshs2k56g4y9mbtwqy2w0000gn/T/mosaic-task-live2-_uo7pqct`，`receipt.json`、`acceptance.json`、`ask-response.sse`、准确Pi JSONL locator和 `result.txt`。仅批准该canary计划，不等于业务计划审批。

实际另外修复：Foundation resolvingSymlinks把/private/var规范为/var，但Pi遵循POSIX realpath；创建时用POSIX canonical目录串并在恢复时严格比较，不加隐式fallback。该修复已进入最新app。

## 精确恢复实证

`MOSAIC_PI_RECOVERY_PROJECT=<上述project> ... swift test --filter PiTaskLiveTests/nativePiReconnectsExactSessionWithoutNewTurn` exit0，1项通过（`/tmp/mosaic-task-pi-exact-recovery.log`）。新Pi进程收到已有准确UUID+file，runtime/durable重新确认；JSONL字节完整不变，没有重发初始目标、没有模型新turn、没有第二writer。receipt.recovered=true。只停止该fixture所有的进程/socket；用户app最新picker构建已由明确run请求启动。

## 最后冻结代码回归

- 普通native filter exit0，202项（两个live测试默认跳过，必须显式opt-in）；`/tmp/mosaic-task-pi-complete-regression.log`。
- JS exit0，16/16；`/tmp/mosaic-task-pi-final-js.log`。
- 最新app构建/启动exit0；`/tmp/mosaic-task-folder-picker-app-build.log`，PID32364为当时启动进程。
- `git diff --check` exit0；未提交/发布，无全局依赖升级。
