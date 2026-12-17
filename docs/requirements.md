# 需求文档

## 安装与安全

- 安装脚本应只把本地插件目录合并到全局 `opencode.json`，保留其他配置并在首次修改前备份。
- 安装脚本应移除目录名相同且路径已经失效的旧插件条目。
- 插件目录移动后，维护者应重新运行安装脚本或改写配置路径，使自检报告配置指向本目录。
- Psychoscript 插件首次加载或文件内容变化后，客户端应在 `Settings > Extensions > Plugins` 中要求用户确认并启用。
- 声明 `server-write` 的插件应在信任提示中明确列出该能力。
- 公开仓库的文档和配置样例不应包含本机绝对路径、日志原文或凭据。
- 面向公开仓库的变更应通过 `tools/check-public.ps1` 扫描。

## Enter 与发送按键

- `enter-newline` 应把输入框按键拆成四个独立功能命令：「插入换行」「插话发送（引导当前轮次）」「加入队列发送」「跟随系统设置发送」。
- 插件应为「插入换行」默认绑定 `Enter`，并在输入框获得焦点、未处于输入法组词且没有打开选择器时插入换行。
- 插件应为「插话发送（引导当前轮次）」默认绑定 `Ctrl/Cmd+Enter`，为「加入队列发送」默认绑定 `Alt+Enter`，为「跟随系统设置发送」默认不绑定按键。
- 用户应能在 `Settings > Shortcuts > 提示` 中为四个功能命令自由分配按键或解除绑定，无需修改插件代码或配置。
- 命令标题不应包含固定键名，以便改键后名称仍然准确。
- `Shift+Enter` 应继续由客户端作为原生换行快捷键处理。
- 会话运行中触发「插话发送」应以 steer 方式把后续消息引导到当前轮次。
- 会话运行中触发「加入队列发送」应把后续消息加入队列，等当前轮次结束后发送。
- 会话运行中触发「跟随系统设置发送」应按 `Settings > General > 后续消息行为` 的设置投递。
- 空闲时所有发送功能都应执行普通发送。
- 插件拦截按键前应检查 `Composer.Active`、`Composer.Focused`、`Composer.Composing` 与 `Composer.Picker` 守卫。
- 提交命令不可用时，插件应返回 `false` 把按键交还客户端。

## 代理开关

- `net-proxy` 应在会话输入框上方与新会话页显示当前代理模式胶囊。
- 代理胶囊应提供走代理、直连、不干预（auto）三个选项并显示上游地址。
- 服务端插件应管理 `HTTP_PROXY`、`HTTPS_PROXY`、`ALL_PROXY` 及小写变量，并保留原始环境用于卸载恢复。
- 切换为 proxy 前应探测上游 TCP 可达性，不可达时按直连运行并显示中断状态。
- 代理状态应持久化到 `~/.config/opencode/net-proxy.json`，并支持 `/proxy on|off|auto` 与 `Ctrl/Cmd+Shift+P`。

## LSP

- `opencode-lsp` 应默认关闭，只有全局 `lsp: true` 或插件 `options.enabled: true` 时才启动语言服务器。
- 插件应向 agent 暴露 `lsp_diagnostics`、`lsp_workspace_diagnostics`、`lsp_hover`、`lsp_definition`、`lsp_references`、`lsp_symbols`、`lsp_rename`、`lsp_code_actions`、`lsp_servers`、`lsp_config`、`lsp_restart` 工具。
- 插件应在 `edit`、`write`、`patch` 成功后附加 error/warning 诊断且不阻断编辑。
- 项目级 `lsp` 配置应默认只能禁用服务器，不能新增或覆盖命令行；需要 `options.allowProjectConfig: true` 才允许。

## 任务全览

- `session-overview` 应在 Sidebar 布局的标题栏左侧提供独立的任务全览图标，并在顶部标签页布局替换搜索图标位置。
- 任务全览图标应使用 `sessions-stack` 图标、匹配标题栏背景色并与其他顶栏图标保持水平与垂直居中对齐。
- 任务全览图标按钮应沿用客户端控件默认的箭头鼠标指针，不设置自定义指针样式。
- 在顶部标签页布局下，点击任务全览图标应打开任务全览面板，且面板顶部提供会话搜索以保留搜索能力。
- 任务全览面板应列出全部已加载会话，支持按全部、运行中、需关注筛选及按标题、目录、ID 搜索。
- 任务全览面板应支持打开、改名、归档、删除会话，并在失败时显示错误提示。
- 插件应注册 `Alt+Home` 命令用于打开任务全览。

## 会话目录

- `session-directory` 应在会话标题栏提供「更改目录」按钮并注册 `Ctrl+Shift+D` 命令。
- 更改目录操作应调用原生目录选择器选择新路径后，通过 `POST /api/session/:id/move` 移动会话。
- 原项目目录不存在时，原生「会话位置不可用/选择目录」流程应继续可用，同时插件按钮保持可用。
- 移动成功或失败时，插件应通过 Toast 告知用户结果。

## 文档与维护

- 根 README 应只承担功能索引和快速安装，详细用法与限制放在各条目 README。
- 实现细节和调查过程应记录在 `docs/desktop-internals.md`。
- 兼容性判定和历史验证样本应记录在 `docs/compatibility.md`。
- 每个插件目录应包含 `README.md`、`install.ps1`、`verify.ps1` 和插件本体。
- 变更应记录在 `CHANGELOG.md` 并同步更新 `docs/maintenance.md` 的文档地图。
- 脚本应同时兼容 Windows PowerShell 5.1 和 PowerShell 7+，宿主差异集中在 `_compat.ps1`。
- 变更提交前应运行 `tools/check-public.ps1` 与相关 `verify.ps1 -Deep`。
- 功能变更应同步更新本需求文档中的单条需求。
