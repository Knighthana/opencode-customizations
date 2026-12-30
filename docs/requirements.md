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

- `enter-newline` 应提供可在 `Settings > Shortcuts > 提示` 中改键或解除绑定的「插入换行」命令，默认绑定 `Enter`。
- 插件应在输入框获得焦点、未处于输入法组词且没有打开选择器时插入换行，否则返回 `false` 把按键交还客户端。
- 命令标题不应包含固定键名，以便改键后名称仍然准确。
- `Shift+Enter` 应继续由客户端作为原生换行快捷键处理。
- 插件不应注册依赖内置插件权限才能工作的命令（例如通过 `Commands.Run` 调用 `prompt.submit` 的 steer / queue / system 命令）。
- 在 Desktop 2.6.1 / 2.6.3 上，文档应说明原生 `Ctrl/Cmd+Enter` 使用与 `后续消息行为` 相反的投递、`Alt+Enter` 运行中始终优先排队，并给出“Enter 换行 + Ctrl+Enter 插话引导 + Alt+Enter 排队”等目标的设置组合。
- 文档应说明在 Desktop 2.6.1 / 2.6.3 上无法让 `Alt+Enter` 插话引导，也无法为插话 / 排队 / 跟随系统设置发送注册独立自定义键位，需等待上游提供受支持的提交 API。
- `enter-newline/install.ps1` 的提示文字应反映 2.4.0 只提供可改键的「插入换行」，其余提交键遵循 Desktop 2.6.1 / 2.6.3 原生规则，不宣传已移除的 `Ctrl+Enter` 发送或插话 / 排队命令。
- 空闲时按任何原生提交键都应执行普通发送。
- 文档应说明 Desktop 2.6.5+ 在 `Settings > Shortcuts > Prompt` 原生开放 `prompt.submit`、`prompt.newline`、`prompt.submit.alternate`、`prompt.submit.first`、`prompt.submit.inPlace` 五个可改键动作，并说明原生 Prompt 动作先于插件快捷键分发、默认 `prompt.submit`（`Enter`）会抢占 `enter-newline` 的 `Enter` 绑定。
- 文档应说明 Desktop 2.6.5+（含 2.6.7）推荐同时保留 `Enter` 与 `Shift+Enter` 换行：保持 `enter-newline` 启用负责 `Enter`、保留原生 `prompt.newline` 默认 `Shift+Enter` 并解除 `prompt.submit` 绑定；原生-only 方案（`prompt.newline = Enter` + 卸载/禁用插件）只适合不需要 `Shift+Enter` 的情况。
- 文档应说明 Settings > Shortcuts 录制新键会替换该动作的整个绑定（不能追加并列快捷键；`+` 仅用于追加多段序列），把 `prompt.newline` 录成 `Enter` 会使 `Shift+Enter` 失效，且不要把 `prompt.submit` 改到会与 `prompt.submit.alternate` 冲突的 `Mod+Enter`。
- 文档应说明 `prompt.submit.first`（`Alt+Enter`）是插到队列最前而非队尾，并给出队尾追加的替代键位（`后续消息行为 = Queue` 时解除 `prompt.submit.first` 并把 `prompt.submit` 设为 `Alt+Enter`）。
- `enter-newline/install.ps1` 的提示文字应说明 Desktop 2.6.1 / 2.6.3 的原生提交规则，并注明 2.6.5+ 推荐插件负责 `Enter` + 原生 `Shift+Enter`（解除 `prompt.submit` 绑定）和原生-only 替代方案。

## Tab 焦点保持

- `composer-tab-lock` 应注册可编辑、隐藏的插件命令，默认绑定 `tab, shift+tab`，并可在 `Settings > Shortcuts > 提示` 改键或解除绑定。
- 插件应在主输入框激活且聚焦、且未打开选择器弹层时吞掉 `Tab` / `Shift+Tab`，不插入文字也不移动焦点。
- 插件应在焦点不在主输入框时返回 `false`，让其他界面继续正常使用 `Tab` 导航。
- `composer-tab-lock` 文档应说明该插件只覆盖主输入框，不覆盖设置搜索、重命名、引用/评论浮层和其他独立编辑框。

## 代理开关

- `net-proxy` 应在会话输入框上方与新会话页（草稿 composer）各显示一个当前代理模式胶囊，并在原生 Home 视图会话列表上方显示同一个开关，且不得通过 `new-session.composer.after` 在新会话页渲染第二个重复胶囊。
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
- `session-overview` 应在 Sidebar 布局的标题栏左侧提供独立的任务全览图标，并在顶部标签页布局用任务全览图标覆盖原生入口位置（2.6.1 是搜索图标位置；2.6.3+ 由于原生 Home 按钮插在搜索之前，覆盖的是同一 `sessions-stack` 图标的 Home 按钮位置，搜索图标仍可见）。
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
- 文档应说明 Desktop 2.6.1 的持久终端处理器尚未读取配置的 `shell`（到 2.6.3 才修复）；2.6.1 上插件保证 agent shell 与命令插值使用 MSYS2 bash，2.6.3+ 的持久终端也跟随配置。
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

## CLI / TUI 键位

- V1 与 V2 键位条目应分别放在 `cli-tui/v1/keybinds/` 与 `cli-tui/v2/keybinds/`，两套配置、命令 ID 与安装路径独立，不互相替代。
- V1 条目应保留原 gist 的 `tui.jsonc`、`windows-terminal-settings.jsonc` 和 `opencode.jsonc`，并标注仅适用于 OpenCode V1 TUI。
- V1 `install.ps1` 应只把 `tui.jsonc` 模板中的受管键位合并进全局 `~/.config/opencode/tui.jsonc`，保留其他设置，首次修改现有配置前备份并记录安装前快照。
- V2 条目应提供 `cli.json`（V2 schema 与点分命令 ID）和 `windows-terminal.jsonc`，并说明与 V1 的差异。
- V2 `install.ps1` 应只把 `cli.json` 模板中的受管键位合并进全局 `~/.config/opencode/cli.json`，保留其他设置，首次修改现有配置前备份并记录安装前快照。
- 两个 `install.ps1` 应支持 `-ConfigDir`、重复安装幂等以及 `-Uninstall` 恢复安装前受管键位并清理状态文件和备份。
- 两个 `install.ps1` 新建配置文件且卸载后没有其他有效配置时，卸载应删除该文件。
- V2 键位模板应把 `input.submit` 设为 `ctrl+return`、`input.newline` 设为 `return,shift+return,alt+return,ctrl+j`，并从 `input.newline` 去掉与 `input.submit` 冲突的 `ctrl+return`。
- V2 键位模板应把 `Home`/`End`、`Ctrl+A`/`Ctrl+E` 和选择键映射到行/缓冲区边界，并把 `session.first`/`session.last` 限定为 `ctrl+g`/`ctrl+alt+g` 以不占用 `Home`/`End`。
- 两个条目的 Windows Terminal 脚本应把 `ctrl+enter` 的 `sendInput` 动作（CSI-u 序列 `\u001b[13;5u`）合并进 `settings.json` 并保留其他设置，同时支持备份、`-Uninstall` 恢复和 `-SettingsPath`。
- 两个 `verify.ps1` 应检查各自版本的 schema、受管键位值和版本混用残留，并支持 `-Deep` 与 `-ConfigDir`。
- CLI/TUI 键位与 Windows Terminal 的可选 `verify.ps1` 应在目标未安装或找不到 Windows Terminal 设置时输出 `SKIP` 并退出 0；目标已存在但解析失败、内容不符合模板、动作/绑定错误或冲突时输出 `FAIL` 并退出 1。
- 两个测试脚本应使用临时配置目录和临时 Windows Terminal 设置文件覆盖安装、重复安装、卸载、配置保留和模板校验，不触碰真实配置。
- CLI / TUI 键位条目应只修改各自版本的 CLI/TUI 全局配置：不修改 Desktop 的 `opencode.json(c)`，也不以 Desktop 插件方式安装。
- V1 条目文档应记录该 CLI 配置方案已在 OpenCode V1 上实际使用且未发现已知问题。
- V2 条目文档应明确标注尚未在 V2 上实际使用验证，内容仅按 V2 文档与 CLI schema 整理，隔离测试不能替代 V2 实际确认。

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
- 插件自检应检查非特权插件只能使用其权限允许的 API（例如不得依赖 `Commands.Run` 调用内置命令）。
- 每次 OpenCode Desktop 升级应在实际版本上复核插件行为，并按结果更新里程碑 tag、插件安装建议与兼容性文档。
- `verify.ps1 -Deep` 全部通过只表示结构与配置检查通过，不应作为界面行为无冲突的证明。
- 功能变更应同步更新本需求文档中的单条需求。
- 兼容性文档应记录 Desktop 2.6.4 起 Psychoscript contract 1.22 / 2.6.7 contract 1.23 对同 major 旧 minor 插件的兼容规则、2.6.4+ 持久终端 `configuredShell`、2.6.6 按服务器隔离 GUI 插件的影响，以及 2.6.7 实测的兼容结果（`net-proxy` 2.1.0 去除重复新会话胶囊、`session-overview` 顶部图标覆盖位置、`enter-newline` 被原生 `prompt.submit` 抢占与混合/原生-only 两种方案、录制 `prompt.newline` 会替换默认 `Shift+Enter`、`prompt.submit.first` 插队首而非队尾、其余插件无需修改）。
- 文档应说明 Desktop 2.6.x 的 `Ctrl+R` 绑定为 `session.rename`（重命名会话）而非重载，并给出 `opencode-cli.exe reload`、`/reload`、`Settings > Extensions > Plugins` 的「重新加载」或重启 Desktop 等重载方式。
