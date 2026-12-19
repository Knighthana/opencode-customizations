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

- `session-overview` 应在 OpenCode Desktop 2.6.1 上作为默认推荐插件安装并启用。
- 在 OpenCode Desktop 2.6.3 及以后，文档应将 `session-overview` 标注为可选安装、推荐不安装，并说明已安装用户可通过 `Settings > Extensions > Plugins` 禁用或卸载。
- `session-overview` 应在 Sidebar 布局的标题栏左侧提供独立的任务全览图标，并在顶部标签页布局替换搜索图标位置。
- 任务全览图标应使用 `sessions-stack` 图标、匹配标题栏背景色并与其他顶栏图标保持水平与垂直居中对齐。
- 任务全览图标按钮应沿用客户端控件默认的箭头鼠标指针，不设置自定义指针样式。
- 在顶部标签页布局下，点击任务全览图标应打开任务全览面板，且面板顶部提供会话搜索以保留搜索能力。
- 任务全览面板应列出全部已加载会话，支持按全部、运行中、需关注筛选及按标题、目录、ID 搜索。
- 任务全览面板应支持打开、改名、归档、删除会话，并在失败时显示错误提示。
- 在 OpenCode Desktop 2.6.1 上，`session-overview` 应注册 `Alt+Home` 命令用于打开任务全览。

## 会话目录

- `session-directory` 应在会话标题栏提供「更改目录」按钮并注册 `Ctrl+Shift+D` 命令。
- 更改目录操作应调用原生目录选择器选择新路径后，通过 `POST /api/session/:id/move` 移动会话。
- 原项目目录不存在时，原生「会话位置不可用/选择目录」流程应继续可用，同时插件按钮保持可用。
- 移动成功或失败时，插件应通过 Toast 告知用户结果。

## MSYS2 Shell（msys-shell）

- `msys-shell` 应在当前选中的 shell 指向插件配置的 MSYS2 bash 时，通过 `ctx.shell.hook("create.before")` 注入 `MSYSTEM`、`PATH`、`BASH_ENV`、`CHERE_INVOKING`，不得覆盖用户改选的其他 shell。
- 插件应在 shell 工具说明中说明 MSYS2 bash 的语法及适用条件，不把未选中的 shell 描述为当前 shell。
- `install.ps1` 应把插件目录及 `bash` / `msystem` / `envScript` 选项合并进全局 `opencode.json`，设置全局 `shell` 与后台服务环境，并在修改前记录回滚状态。
- `install.ps1` 应接受有序的 `-BashPath` 候选列表，并在发现阶段收集显式列表、已有配置与状态、`MSYS2_ROOT`、常见目录和 PATH 等来源，不在发现阶段提前裁剪。
- 候选选择应逐项校验并跳过无效项，优先按用户给定顺序选取第一个有效项。
- 用户显式候选列表全部无效时，安装应报错且不改配置，不静默改用自动发现结果。
- 候选应规范化并按真实文件身份自相去重，再与 `/api/config/shell` 候选项按同一文件身份比较，同一可执行文件已被 Desktop 发现时不产生新的视觉重复项。
- 与 `/api/config/shell` 已有项指向同一文件时，应写入该发现项返回的原始 `path` 字符串；无法确定解析基准的相对路径或带环境变量/助记符的路径不得误判为重复。
- 自动选择应作为安装最后一步，只写入最终选中的 shell 值，不修改或删减 Desktop 的候选列表。
- `install.ps1 -Uninstall` 应恢复安装前的 `shell` 配置和后台服务环境，并移除插件条目、状态文件与安装备份。
- `install.ps1` 与 `verify.ps1` 应同时识别 Rune（根目录 `opencode-cli.exe` / `opencode-desktop.exe`）和 Electron（`resources\opencode-cli.exe` / `OpenCode.exe`）两种 Desktop 安装目录布局。
- `verify.ps1` 应检查插件文件、全局配置、回滚状态、服务端插件列表、服务环境变量，以及有序候选去重与 hook 手动选择保护的关键结构。
- `verify.ps1` 在 Rune 安装布局下应优先读取安装目录的 `opencode-cli.version` 显示 Desktop 版本，避免把启动器 exe 的版本号当成 Desktop 版本。
- `tests/test.ps1` 应使用临时配置目录与 `-NoServiceEnv` 覆盖安装、重复安装、回滚、有序候选列表、无效列表失败、真实文件身份去重及 API 发现项复用，不修改真实配置与后台服务。

## 文档与维护

- 根 README 应只承担功能索引和快速安装，详细用法与限制放在各条目 README。
- 实现细节和调查过程应记录在 `docs/desktop-internals.md`。
- 兼容性判定和历史验证样本应记录在 `docs/compatibility.md`。
- 每个插件目录应包含 `README.md`、`install.ps1`、`verify.ps1` 和插件本体。
- 变更应记录在 `CHANGELOG.md` 并同步更新 `docs/maintenance.md` 的文档地图。
- 每个里程碑 tag 应只覆盖一个已验证的 OpenCode Desktop 版本，并明确列出该版本的插件安装建议（推荐 / 默认启用 / 可选 / 推荐不安装）。
- 里程碑 tag 内的自检与测试应全部通过。
- 里程碑 tag 内不应保留已知兼容失败或未处理的界面冲突。
- 对已安装但与当前 Desktop 版本冲突的插件，文档应给出通过 `Settings > Extensions > Plugins` 禁用（需要时卸载）的处理步骤。
- 面向 Windows 的 PowerShell 安装/自检/测试脚本应同时兼容 Windows PowerShell 5.1 和 PowerShell 7+，宿主差异集中在 `_compat.ps1`；Linux/macOS 的 CLI/TUI 等其他目标不要求提供 PowerShell 脚本。
- 变更提交前应运行 `tools/check-public.ps1` 与相关 `verify.ps1 -Deep`。
- 插件自检应依据文件、配置和关键结构/API 检查判断可加载性，而不是仅凭 OpenCode Desktop 版本号不在列表中就判定失败。
- 每次 OpenCode Desktop 升级应在实际版本上复核插件行为，并按结果更新里程碑 tag、插件安装建议与兼容性文档。
- `verify.ps1 -Deep` 全部通过只表示结构与配置检查通过，不应作为界面行为无冲突的证明。
- 功能变更应同步更新本需求文档中的单条需求。
