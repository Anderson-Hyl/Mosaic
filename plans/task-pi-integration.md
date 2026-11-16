# Mosaic Task · Pi 接入

2026-11-12。首个接入是 Pi；不把 Pi 变成 Mosaic 核心的唯一 provider。

## 闭环

Start Task 默认建立专属 Pi owner（与入口分开），使用 installed Pi 1.5.1 / Plannotator CLI 0.28.25。每个进程只显式加载 Mosaic 随包 extension，不改全局设置，不安装扩展、不启动第二个 writer。目标不放在 PTY 命令或 argv；Pi 校验 native UUID、cwd、session file 并取得 Mosaic 私有启动授权后才收到目标。

Pi 写 Markdown 计划，调用 `mosaic_submit_plan`。扩展捕获固定 text + SHA-256，非阻塞启动 Plannotator **plan** 页面。不会打开会另建 Agent 的 annotate terminal。CLI 内联 plan，不传 planFilePath；故该 review 始终展示一份快照。页面 Ask this session 经官方 pull bridge 进入同一 Pi。批注/要求修改与纯批准经 CLI 决定回到该 Pi；修改后是新的审阅快照。仅关闭页面不停止 Agent。

## 身份与恢复

Task 仍只存 sessionTileID，Pi provider/UUID/cwd/sessionFile 在 owner 配置。预设 UUID 是启动意图，只有扩展 runtime 确认和真实 JSONL header 通过校验才算持久会话。Mosaic 不重写/复制 Pi 转录、不按 cwd/latest 猜测。file 不存在/身份不符，不恢复、不新建替代。

Reconnect Task 是显式动作：只在原 shell 已退出后，先检查 exact file/header，再 `--session <absolute file>`，扩展再核对身份。新进程不重发原目标。当前 Pi runtime 内 /new /fork 禁止，reload/exit 会关闭所属 reviews；下一步显式恢复。没有自动重试或冷恢复成功的预先宣称。

## 批准

批准只对捕获文本的 hash 生效。CLI `behavior=allow` 且回显 plan 与捕获文本完全一致才算批准；退出0不是批准。若当前计划文件已修改，则要求重新审阅，不执行新版本。聊天里的“approved”不是审批。未提交的批注不自动投递。

## 范围

其他 provider 继续明确拒绝；不改源终端，不安装依赖、不改全局配置。Mosaic 不编排步骤/模型/自动重试；工具仅提供计划审阅与会话绑定。

## 运行验证

原生构建、186项聚焦测试、真实 Plannotator 无模型 HTTP deny/approve smoke已通过；JS 15项测试覆盖取消与branch gate。仍需专属测试 Pi 做有限目标/问答/修改/批准/恢复验收。模型调用不得借任何已有用户会话试探。用户点击 Start Task 即明确启动该目标；开发验证不读取认证内容或切换模型。
