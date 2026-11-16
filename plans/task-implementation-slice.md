# Mosaic Task · 第一段实现边界

2026-11-12。v2 已批准；补充用户之后明确的归属：这是 Mosaic 的能力，Agent 是可替换接入端。Prime本地扩展只作为会话与页面客户端分离的参考，不是 Mosaic 发布依赖。

本段先落 Mosaic 自己的稳定 Task/精确会话绑定和 Review 承载接缝，以原生单元测试验证，不安装运行时、不调用模型、不接管用户正在工作的会话。完整真实provider生命周期验证尚未完成，不把接缝通过当作端到端完成。

- Task 是独立的稳定ID/目标/入口Tile/会话owner引用。owner配置仍是唯一provider/session描述，Task不复制session ID。删除入口/owner不替换会话，缺失明确可读。
- 首个可用编辑允许把一个明确绑定的现有Agent会话关联为Task；未经确认的隐式Tile UUID和cwd发现不能成为Task身份。新Task专属会话创建和冷恢复待provider明确契约，不用猜测占位。
- Review 用现有web Tile。只保存Task/owner来源；URL只在Web runtime。app重启不访问旧localhost，过期Review显示不可用，不表示Task完成。
- 放置暂沿已批准的880×620逻辑点、间距28；不移旧Tile，不改选区/焦点/视口。全部候选必须最终检查不重叠。普通Web homepage语义不变。
- Task metadata不随clone复制，也不被入口Tile删除级联删除。会话owner引用不随布局/目录变动重绑定。Review clone不复制活连接。
- 只有结构化且准确来源的登记进入Mosaic；不读DOM或聊天猜审批。接入能力不够时失败并明确显示，不静默换provider或session。

真实新会话→提问/批注→修订→再次审查→关闭/明确恢复同conversation仍需独立实测和授权；本段不能宣称该闭环已完成。

## 当前落地

- `MosaicTask` / `TaskReviewBinding`、v14持久化、TaskStore事务；一个owner只绑定一个Task，不复制provider会话ID。
- Terminal/Agent齿轮的Start Task表单可关联显式会话（不发prompt）。旧隐式Tile UUID不算会话确认。
- `requiresExplicitResume`是owner的恢复策略，不是第二份Task归属；已绑定会话失联时不按cwd发现或自动新开。clone清除此策略/原会话与Review绑定。
- Review runtime采用每页独立nonPersistent store，URL不入content/SQLite/undo。viewport、选区和焦点不变；原Web主页API拒绝Review。
- Browser helper是原生macOS tool target，通过Xcode copy/sign嵌入Contents/MacOS，保留script sandbox设置，不需运行时编译/安装。
- Router与transport是已实现的接缝；**生产 `mosaic_prepare_task_review` 对尚未接通的provider明确失败**。普通Plannotator Agent Start会新建另一个Agent，不能把它冒充绑定聊天。因此当前没有“页面Agent已绑定”的宣称，不在HTML里靠隐藏按钮绕过。

## 独立审查与验证

独立审查发现并已修：创建Task异步期间owner被发现回调替换的竞态；undo旧terminal快照丢失owner `.agent`类型。另补Web主页写入口与helper产物名。审查复核后无剩余可操作发现。单元测试与实际app打包验证由本会话执行，最终结果见验证记录。

## 明确剩余

没有完成默认新会话、页面提问/批注→原conversation、第二次审查、cold recovery、后台房间Review落地或人用Task列表。当前只有现有owner的关联和Review承载基础，不能验收为完整Task体验。不能用MCP prepare环境输出绕过provider支持限制。

## 操作失误记录

接口调查worker误以为 `prime-agent help create` 是纯帮助，实际触发一次模型响应；`help rpc`也尝试过连接并返回错误。已向用户披露并停止；全部已持有命令handle均已退出，stdout未给新会话ID，未进一步连接daemon或擅自清理。报告：`/tmp/mosaic-task-prime-create-contract.md`。不把该轮表述成全程无模型调用。

## 后续 Pi 接入（本轮已实测）

以上是第一段基础的历史边界，不再代表当前所有provider均不可用。首个Pi接入已实现：新会话→计划页面→Ask→要求修改→第二审查→准确版本批准→同会话输出。实际canary证据与仍有限制见 `task-pi-integration.md` / `task-pi-validation.md`。其他provider仍明确拒绝，不把Pi专属路径写成Mosaic核心依赖。

恢复已用同一准确Pi UUID+file做真实新进程握手，转录字节不变、没有重发goal或模型turn。真人UI视觉验收/广泛错误路径不是该canary的证明范围。初次canary因native路径写法失败后明确停止，未替旧Task绑定新会话。
