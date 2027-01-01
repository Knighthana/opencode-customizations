# Changelog

## msys-shell — 2027-01-01

- Windows 上通过 MSYS2 bash 运行 agent shell、命令插值和 Desktop 2.6.3+ 内置终端：安装脚本把全局 `shell` 指向生成的包装器，不再注册服务端插件，不注入工具说明或额外上下文，也不修改后台服务环境。
- 包装器设置 `MSYSTEM`、`CHERE_INVOKING` 和 POSIX `PATH`；正常命令结束后显式启动的后台任务继续运行；OpenCode 中止命令时由宿主终止整个 wrapper/bash 进程树。
- 安装先检查再修改配置，只改 `shell` 并保留安装前备份和安装日志；卸载整文件恢复配置并清理生成文件。首次安装会刷新无主旧备份；从生成的 shell 内卸载遇到文件占用时保留恢复记录，之后可在普通终端重跑清理；安装失败时保留日志供手动撤销。
- 从旧版升级时自动移除指向 `msys-shell` 的旧插件条目，并清理旧状态文件、旧服务环境变量和旧 wrapper 残留，避免升级后重复加载或残留配置。
- wrapper 在本机编译：按 MSYS2 的 gcc/clang/cc 选择编译器，找不到时可按确认回退 Windows .NET（ARM64 的 MSYS2 编译只使用 CLANGARM64）；已安装且兼容的 wrapper 直接复用，ABI/构建版本不兼容或显式要求重编时重新编译。修复带引号 PATH 条目、`\\?\` 长路径和大小写去重，构建版本升到 2，旧 wrapper 会自动更新。

## Desktop 2.7.0 — 2027-01-01（本机升级复核）

- 2027-01-01 本机自动升级到 OpenCode Desktop / CLI **2.7.0**（Windows）；拉取内层仓库时 `origin/master` 与本地 `632944a` 一致，没有新的远端提交或 merge 冲突。
- 对照 `v2.6.7..v2.7.0` 上游源码：`opencode-plugin-spec/contract.json` 仍为 `1.23` 且与 2.6.7 完全相同；`plugin_host/ui/slots.rs`、`window_slots.rs`、`overlays.rs`、`services/composer`、`shell/view/composer/keys.rs`、`titlebar` 左侧顺序和 `session.header` 槽位均无破坏性改动；`keymap` 只改 `project.none`→`project.home` 与查找下一个/上一个快捷键列表。**没有插件因 2.7.0 出现新的不兼容。**
- 实际复核 7 个本地插件：`Settings > Extensions > Plugins` 中 `composer-tab-lock`、`enter-newline`、`net-proxy` 2.1.0、`session-directory` 为 On，`session-overview` 保持 Off，`plugin_trust` 4 条不变；`enter-newline` 的 `Enter`/`Shift+Enter` 换行（`settings.v3.keybinds` 仍为 `{"prompt.submit":"none"}`）、`composer-tab-lock` 的 Tab 留焦、`net-proxy` 会话/草稿/Home 胶囊与弹出菜单、`session-directory` 原生目录选择器、`opencode-lsp` 的 `tools.lsp.servers`、`msys-shell` agent shell（MSYS2 bash 5.3.20 / UCRT64 / gcc）均实测正常；`opencode-lsp` `lsp/tests/run.ps1` 13 通过 / 1 跳过（TS tsserver 未 bootstrap），`msys-shell/tests/test.ps1` 41 通过。
- `session-overview` 1.0.1 临时启用复核：任务全览对话框仍可打开并管理 35 个会话，但固定 `left: 52` 覆盖原生 Home 并占用 `Alt+Home`，仍按 2.6.3+ 版本分配为可选、推荐不安装；复核后恢复 Off（`plugin` 表 `enabled=0`，trust 仍 4 条）。
- `msys-shell/verify.ps1 -Deep` 唯一失败项 `Service PROMPT_COMMAND sources BASH_ENV`：本机 `service.json` 仍是 2026-12-19 旧安装，早于 2026-12-26 的 `7c1b284`（`PROMPT_COMMAND` 修复），不是 2.7.0 回归；会话空闲后已自动重跑 `install.ps1` 补齐（exit 0），服务自动重启重连，`verify.ps1 -Deep` 全部 PASS。
- 更正 2026-12-16 初始 `msys-shell` 安装器写入的未经验证限制：`install.ps1` 曾检查 `OPENCODE_TERMINAL=1` 并拒绝从 OpenCode 内置终端 / shell 工具运行，理由是会重启后台服务。实际 Desktop 2.7.0 源码 `packages/desktop/apps/desktop/src/workspace/servers/sidecar/mod.rs` / `server_unavailable.rs` 会自动 `ensure` / 重新拉起并重连本地后台服务；该限制不是上游要求，也没有必要。已删除 `OPENCODE_TERMINAL` 检查和文档里的「必须普通终端」条款，安装器现在可从 OpenCode 内置终端 / shell 工具运行（`tests/test.ps1` 在 `OPENCODE_TERMINAL=1` 下覆盖服务环境安装），并补充空闲时自动重跑安装的说明。
- 更新根 `README.md` 的 2.7.0 里程碑复核行与 2.6.5+ 说明、`docs/compatibility.md` 的 2.7.0 验证记录与变化章节、`docs/desktop-internals.md` 的 2.7.0 调查笔记；同时修正根 README 自检段里仍写「2.6.5+ 应卸载 `enter-newline`」的过时句子为推荐混合方案。

## opencode-lsp — 2026-12-28（冷启动假阴性修复）

- 修复 `LspClient.diagnosticsFor()` 把冷启动超时/未就绪折叠成 `[]` 而返回 `No diagnostics.` 的假阴性：区分权威诊断、暂态空发布和未就绪（超时抛 `LspNotReadyError`）。
- 记录服务器 PID / 实例 generation，进程退出按代际移除缓存并让下次请求重新启动冷进程；新增 `isCold` 状态。
- 跟踪 `window/workDoneProgress` / `$/progress`，progress 结束后的发布才作为权威结果；没有 progress 的 push 服务器冷启动空发布时用 `documentSymbol` barrier + 同内容 `didChange` 重新校验。
- 自动诊断 hook 移除 4 秒 race 与 3 秒超时截断，首次编辑在插件内部等待冷启动完成并附加诊断；warm 请求仍使用原 `timeout`（默认 8000），新增独立 `coldTimeout`（默认等于 `startTimeout`），不改全局 timeout；hover/definition/references 等冷启动非诊断请求同样使用冷启动预算。
- 测试补充 PID/冷热、progress 暂态空诊断、空发布重校验、冷启动非诊断请求预算、pull 诊断与超时、冷启动超时拒绝、服务器退出拒绝等待等场景；真实 TS/JSON 集成测试移除空结果重试掩盖，断言首次权威诊断。

## Desktop 2.6.7 — 2026-12-30

- 新增 `desktop/shared/plugins/composer-tab-lock`：在 Desktop 2.6.x 主输入框聚焦且补全/选择器弹层未打开时吞掉 `Tab` / `Shift+Tab`，避免误触后焦点跳到其他控件。插件注册可编辑隐藏命令 `composer-tab-lock.hold-focus`，默认绑定 `tab, shift+tab`，可在 `Settings > Shortcuts > 提示` 搜索「保持输入框焦点」改键或解绑；补全弹层打开时 `Tab` 仍优先用于选择补全项；焦点不在主输入框时返回 `false`，不改变其他界面的 Tab 导航。目前只覆盖主输入框，设置搜索、重命名、引用/评论浮层等独立编辑框不受影响。
- 调查确认 Desktop 2.6.x 原生没有禁用 Tab 焦点遍历的设置；主窗口是 Rune 原生 UI 而非 Chromium/WebView，`composer_on_key_inner` 只处理补全/原生 prompt 快捷键/`dispatch_shortcut`，未打开补全时 `Tab` 落到 Rune `focus_key` 原生焦点遍历；插件命令通过 `plugin_host::key` 在焦点遍历前消费该键。引用/评论等独立字段的 `on_input_key` 对无补全列表的 Tab 返回未处理，Rune 在插件命令之前移动焦点，现有插件 API 无全局按键捕获钩子。
- 调查确认输入框的红波浪线来自 Desktop 自带 Spellcheck（`rune.settings.spellcheck`，默认开启），由 Rune `rune-spell` 调用平台拼写检查（Windows 为 `ISpellChecker`，Linux/Web 为 Hunspell）；它把不含空格的连续中文当作一个可检查的字母 token，而系统只提供西文词典/默认补充 `en-US`，并非中文语法检查。可在 `Settings > General > Spellcheck` 关闭（或输入框右键菜单 `Spellcheck`），Rune 宿主设置工具 `settings_set` 也接受 `{"spellcheck": false}`。
- 更正多个 README、`install.ps1` 与根 README 中未经实测的“按 `Ctrl+R` 重载 Desktop”说法：Desktop 2.6.7 源码 `keymap/mod.rs` 把 `ctrl+r` 绑定到 `Bind::Rename` / `session.rename`（重命名当前会话，不是重载），`shell/menus/app_menu.rs` 的 View/Reload 在 Windows 上无快捷键（macOS 原生菜单才是 Cmd+R 且只 `resync_shared/resync_view` 并重载可见浏览器标签）。已验证的重载方式是 `opencode-cli.exe reload`（实测）或输入框 `/reload`（`config.reload` 斜杠命令）；窗口插件在 `Settings > Extensions > Plugins` 每行有「重新加载」（`rune.plugins.reload` → `plugin_host::reload_plugin`），新装窗口插件未自动出现则重启 Desktop。
- 同步更新根 `README.md`、`desktop/shared/README.md`、`docs/maintenance.md`、`docs/requirements.md` 的插件列表、安装命令、自检清单与需求；`docs/desktop-internals.md` 记录 2.6.7 的 Tab 焦点边界、重载路径与 `Ctrl+R` 复核结论。

## Desktop 2.6.7 — 2026-12-26（合并远端 2.6.7 修正）

- 在 OpenCode Desktop 2.6.7（CLI 2.6.7，Windows）上完成从 2.6.1 的直接升级复核：contract 升到 1.23（只增加 Audio/Video 相关成员，1.21 manifest 无需修改），4 个窗口插件仍显示 On，服务端 6 个插件加载；`opencode-lsp` 的 `lsp.servers` 等工具可用、`lsp` tests 5 通过 / 1 跳过，`msys-shell` tests 29 通过且 agent shell 为 MSYS2 bash 5.3.20 / UCRT64 / gcc，`session-directory` 原生目录选择器可用，`session-overview` 任务全览对话框可用。
- 2.6.7 加固远程/第三方 GUI 插件（远程来源作用域、内置 `Contracts` 与 `Console.Lines/Clear/Eval` 特权限制、`Server.*` 路径校验）以及大量运行时性能拆分；本仓库插件都是本地插件，不使用 `Console` / `Contracts`，不受影响。详见 `docs/compatibility.md`、`docs/desktop-internals.md`。
- **`enter-newline` 与 2.6.7 原生 Prompt 键位（合并两轮复核结论）**：2.6.7 先分发原生 Prompt 动作，再分发插件命令，默认 `prompt.submit`（`Enter`）会抢占插件的 `Enter`。同时，Settings 录制新键会替换该动作的整个绑定（`+` 仅追加多段序列，不能录并列快捷键），把 `prompt.newline` 录成 `Enter` 会让默认 `Shift+Enter` 失效。
  - **推荐（同时保留 `Enter` 与 `Shift+Enter`）**：保持 `enter-newline` 启用负责 `Enter`，在 `Settings > Shortcuts > Prompt` 解除 `prompt.submit` 绑定并保留 `prompt.newline` 默认 `Shift+Enter`、`prompt.submit.alternate` 默认 `Ctrl/Cmd+Enter`。本机（2026-12-26 复核）按此方案重新安装并启用 `enter-newline`，最终 `settings.v3.keybinds = {"prompt.submit":"none"}`，实测 `Enter` 与 `Shift+Enter` 都插入换行、`Ctrl+Enter` 正常发送。
  - **原生-only 备选**：只想要 `Enter` 换行、不需要 `Shift+Enter` 时，可卸载/禁用插件，把 `prompt.newline` 录为 `Enter`，冲突时 Replace（`prompt.submit` 变为 `none`，插件残留的 `enter-newline.newline: none` 可在卸载后重置再重录清除）；本机 2026-12-26 也实测过该方案（`{"prompt.newline":"enter","prompt.submit":"none"}`），`Enter` 换行、`Ctrl+Enter` 发送正常，但 `Shift+Enter` 失效。不要把 `prompt.submit` 改到 `Mod+Enter`（与 `prompt.submit.alternate` 冲突且 `alternate` 先命中）。
  - `Alt+Enter` 的原生 `prompt.submit.first` 是插到队列**最前**（`QueueFirst` / `first_queued`），不是队尾；若要队尾追加，在 `后续消息行为 = Queue` 时解除 `prompt.submit.first` 并把 `prompt.submit` 设为 `Alt+Enter`（随设置生效，不是无条件始终 Queue）。
- `net-proxy` 2.1.0：2.6.7 的新会话页草稿 composer 也会渲染 `AddComposerPill`，与插件原有的 `new-session.composer.after` 槽位叠加出两个重复的代理胶囊；移除 `new-session.composer.after`，保留 `AddComposerPill`（会话页 + 新会话页）与 `home.main`（Home 视图）。`verify.ps1 -Deep` 改为检查 `home.main` 槽位且不再使用 `new-session.composer.after`，README 同步说明。
- `session-overview` 在 2.6.7 上实测仍能打开任务全览面板，但 2.6.3+ 顶部标签栏把原生 Home（`sessions-stack`）插在搜索之前，插件的固定 `left: 52` 覆盖层实际盖住原生 Home 按钮而非搜索按钮，搜索图标仍可见；更新 README 说明该版本分配仍为可选安装、推荐不安装。
- 合并远端 `92f35f2`（`temporary commit`）时解决 6 个文档冲突，采纳其 2026-12-25 的 `Shift+Enter` 单绑定修正与 `prompt.submit.first` 语义补充，并保留本轮 `net-proxy` 2.1.0、`session-overview` 说明、2.6.7 加固调查与原生-only 实测记录；`enter-newline/install.ps1` 合并后的两段 2.6.5+ 提示统一为一套完整方案。
- 更新根 `README.md`、`enter-newline` / `net-proxy` / `session-overview` / `lsp` / `session-directory` / `msys-shell` README、`docs/compatibility.md`、`docs/desktop-internals.md`、`docs/requirements.md`。

## Desktop 2.6.7 — 2026-12-25（换行键修正）

- 复查发现 Desktop Settings 录制 `prompt.newline = Enter` 会替换其默认 `Shift+Enter`（录制保存单个按键序列，`+` 只是追加多段序列，不能录并列快捷键），因此仅用原生 `prompt.newline = Enter` 会使 `Shift+Enter` 换行失效。
- 2.6.7 当前推荐：保持 `enter-newline` 启用负责 `Enter`，`Settings > Shortcuts > Prompt` 里 `prompt.submit` 解除绑定，原生 `prompt.newline` 保留默认 `Shift+Enter`；同时把 `prompt.submit.alternate` 恢复默认 `Ctrl+Enter`。本机已重新安装 `enter-newline` 回到全局配置；用户需在界面修正键位。
- `docs/compatibility.md`、`docs/desktop-internals.md`、`docs/requirements.md` 补充 `prompt.submit.first`（Alt+Enter）源码语义：它是 `SubmitMode::QueueFirst`，始终 Queue 但经 `first_queued` / `enqueue_prompt_first` 插到队列最前，不是队尾；要队尾追加可在 `后续消息行为=Queue` 时解除 `prompt.submit.first` 并把 `prompt.submit` 设为 `Alt+Enter`（随设置生效，不是无条件）。
- 从根 README、`enter-newline/README.md`、`install.ps1` 提示、`docs/compatibility.md`、`docs/desktop-internals.md` 与 `docs/requirements.md` 修正上一版“2.6.5+ 一律卸载插件”的说明，区分同时保留 `Enter`/`Shift+Enter`（插件+原生混合）与原生-only（仅 `Enter`，失去 `Shift+Enter`）两种方案。

## Desktop 2.6.7 — 2026-12-24

- 本机从 Desktop 2.6.3 升级到 2.6.7；复核发现 `enter-newline` 虽能加载，但 `Enter` 绑定会被 2.6.5+ 原生 Prompt 快捷键（默认 `prompt.submit` = `Enter`）先手抢占，实际无法插入换行。已从全局 `opencode.json` 卸载 `enter-newline`，保留 `net-proxy`、`opencode-lsp`、`session-directory`、`msys-shell`，并保持 `session-overview` 禁用。
- `net-proxy` 胶囊、`session-directory` 标题栏按钮及 `opencode-lsp` 的 `lsp_*` 工具在 2.6.7 上正常；`net-proxy`、`opencode-lsp`、`session-directory`、`session-overview`、`msys-shell` 的 `verify.ps1 -Deep` 全部通过；contract 1.23 对既有 1.21 manifest 保持兼容。
- 更新 `enter-newline` / 根 README 的 2.6.5+ 说明：改用原生 `Settings > Shortcuts > Prompt`，先把 `prompt.newline` 设为 `Enter` 并解除 `prompt.submit` 的 `Enter`（不要占用已被 `prompt.submit.alternate` 使用的 `Mod+Enter` / `Mod+Shift+Enter`），再保留 `prompt.submit.alternate` / `prompt.submit.first` / `prompt.submit.inPlace` 作为插话引导、排队等原生绑定。
- 更新 `docs/compatibility.md`、`docs/desktop-internals.md`、`docs/requirements.md`，记录 2.6.7 实测结果、契约 1.23 与原生 Prompt 键位先于插件命令分发的源码依据，以及 2.6.7 相关验证记录。

## 预备 — 2026-12-21（Desktop 2.6.4–2.6.6，本机尚未升级；已由 2.6.7 复核）

- 上游最新 release 已到 `v2.6.6`；补充 2.6.4+ contract 1.22 兼容规则、2.6.5 原生可改键的五个 Prompt 动作（含 `prompt.newline`）以及 2.6.6 按服务器隔离 GUI 插件等预备记录，标注尚未在本机升级实测。
- `enter-newline/README.md` 注明 2.6.5+ 原生快捷键可替代本插件，升级后优先用原生绑定并禁用/卸载插件。
- 修复 `cli-tui/v1`、`cli-tui/v2` 的 `windows-terminal/verify.ps1` 里局部 `$settingsPath` 与参数 `$SettingsPath` 大小写互相覆盖的问题，使 `-SettingsPath` 对隔离测试真正生效。
- 修正可选 CLI/TUI 自检语义：`tui.jsonc` / `cli.json` 未安装、找不到 Windows Terminal 设置或 `Ctrl+Enter` 动作未安装时，`verify.ps1` 输出 `SKIP` 并退出 0；目标已存在但解析失败、内容不符、动作/绑定错误或冲突时仍输出 `FAIL` 并退出 1。隔离测试补充对应断言（V1 48 项、V2 45 项通过）。

## Desktop 2.6.1 — 2026-12-20

- 对照上游 `v2.6.1` 源码复核 Desktop 2.6.1 的原生提交规则（与 2.6.3 一致）：`Ctrl+Enter` = `prompt.submit.alternate`（与 `后续消息行为` 相反），`Alt+Enter` = `prompt.submit.first`（运行中始终优先排队），`Alt+Shift+Enter`（Windows/Linux）与 macOS 的 `Ctrl+Enter` = `prompt.submit.inPlace`（默认投递、不滚动时间线），`prompt.dictate` = `Ctrl+Shift+M`；`Commands.Run` 对非内置插件只允许运行自己的命令。`enter-newline` README、根 README、`docs/requirements.md`、`docs/compatibility.md`、`docs/desktop-internals.md` 补充 2.6.1 适用说明与源码复核依据。
- `enter-newline/install.ps1` 的安装完成提示移除 2.3.0 的 `Ctrl+Enter send`，改为说明 2.4.0 只提供可改键的「插入换行」以及 2.6.1 / 2.6.3 原生提交键；`enter-newline/verify.ps1 -Deep` 增加对安装提示不宣传已移除命令的检查。
- 修正 `msys-shell` 的 2.6.1 文档与根 README：Desktop 2.6.1 的 `persistentPty.create` 尚未读取位置配置的 `shell`（2.6.3 才加入 `configuredShell`），因此 2.6.1 上内置持久终端不跟随配置的 `shell`，插件只保证 agent shell / 命令插值 / 服务环境走 MSYS2；2.6.3+ 的持久终端跟随配置。
- 在 Desktop 2.6.1 上复核：6 个插件 `verify.ps1 -Deep` 全部 PASS、`msys-shell` tests 29 通过、`lsp` tests 5 通过 / 1 跳过、旧 Electron 测试 `Skipped`；`Settings > Shortcuts` 搜索「换行」仅显示「插入换行」默认 `Enter`；已通过界面重置清除残留的 `enter-newline.system: none`，当前 `settings.v3.keybinds = {}`。

## msys-shell — 2026-12-19

- `msys-shell` 安装脚本分两阶段解析 MSYS2 bash：阶段一收集 `-BashPath` 有序候选列表、已有配置/状态、`MSYS2_ROOT`、常见目录猜测和 PATH 等来源；阶段二逐项校验、按真实文件身份（junction/symlink/大小写/斜杠归一）自去重，并与 `opencode-cli.exe api get /api/config/shell` 的发现项做视觉去重。
- 用户显式 `-BashPath` 列表严格按顺序优先；无效项跳过并记录，整张列表都无效时报错且不改配置，不静默改用自动发现结果；自动选择只是安装最后一步，只写入最终选中的 `shell` 值。
- 与 `/api/config/shell` 已有候选项指向同一真实文件时，复用该发现项返回的原始 `path` 字符串，避免 GUI「终端 Shell」菜单出现重复项；无法确定解析基准的相对路径或带环境变量/助记符的路径不误判为重复。
- `msys-shell` 服务端 hook 只在当前选中的 shell 与插件配置的 MSYS2 bash 是同一真实文件时注入 `MSYSTEM` / `PATH` / `BASH_ENV` / `CHERE_INVOKING`，不再覆盖用户在 GUI 改选的其他 shell；shell 工具说明改为说明 MSYS2 bash 的语法及适用条件。
- 新增安装脚本 `-ShellDiscoveryFile` 可选参数用于离线/测试读取 `/api/config/shell` 输出；`tests/test.ps1` 增加有序候选、无效列表不回落、真实文件身份去重与 API 发现项复用测试；`verify.ps1 -Deep` 增加对应结构检查。

## Unreleased — 2026-12-18

### CLI / TUI 键位

- 新增 `cli-tui/v1/keybinds/`：保留原 gist 的 V1 TUI 文件（`tui.jsonc`、`windows-terminal-settings.jsonc`、占位的 `opencode.jsonc`），补上写入全局 `tui.jsonc` 的安装/卸载、自检、隔离测试和可选的 Windows Terminal 动作脚本；仅适用于 OpenCode V1 TUI。
- 新增 `cli-tui/v2/keybinds/`：V2 的 `cli.json`（V2 schema、点分命令 ID）、`windows-terminal.jsonc` 参考片段、安装/卸载、自检、隔离测试和可选的 Windows Terminal 动作脚本；附 V1→V2 键名对照、差异与限制。
- 两个安装脚本只合并各自模板中的受管键位，保留其他设置，首次修改现有配置前备份并记录安装前快照，支持重复安装与 `-Uninstall` 恢复；Windows Terminal 脚本以 `actions` + `keybindings` 合并、备份并支持恢复。
- 文档注明这套 CLI 配置方案只在 OpenCode V1 上实际使用过且未发现已知问题；V2 条目仅按 V2 文档和 CLI schema 整理，尚未在 V2 上实际使用验证，隔离测试只覆盖配置与脚本行为。
- 更新 `cli-tui/README.md`、根 README、`docs/requirements.md`、`docs/maintenance.md` 与 `docs/compatibility.md`。

## Desktop 2.6.3 — 2026-12-18

### enter-newline 2.4.0

- 修复 2.3.0 的不可用命令：Desktop 2.6.1 / 2.6.3 的 `Commands.Run` 只允许非内置插件运行自己的命令，`Composer` 也没有按指定投递方式提交草稿的 API，因此 `steer` / `queue` / `system` 三个命令实际无法调用内置 `prompt.submit*`，按键落回原生处理（后续消息行为=引导时 `Ctrl+Enter` 和 `Alt+Enter` 都会排队）。
- 2.4.0 移除 `steer` / `queue` / `system` 命令及其文案，只保留可改键的「插入换行」（默认 `Enter`，`Composer.InsertText("\n")`）；`Alt+Enter` 运行中优先排队由 Desktop 原生提供。
- 更新 `enter-newline/verify.ps1 -Deep`：检查仅注册插入换行命令、保留守卫，并确认 `init.js` 不调用 `Commands.Run`、不注册无法工作的命令。
- 新增 Desktop 2.6.3 配置说明：`Enter` 换行 + `Ctrl+Enter` 插话引导 + `Alt+Enter` 排队要把 `后续消息行为` 设为**加入队列（Queue）**；设置 `引导（Steer）` 则 `Ctrl+Enter` 排队、默认发送按钮保持引导。`Alt+Enter` 插话引导与插话/排队/系统默认命令的独立改键在 2.6.3 上不可用，等待上游提交 API。
- 记录上游对照：contract 1.22（PR #72499）仍不允许非内置插件调用 `prompt.submit*`，`Composer` 仍无提交方法。

### 里程碑与版本分配

- 仓库里程碑按已验证的 OpenCode Desktop 版本打 tag：`2.5.1-v0.1.0`（Electron 最后一个版本）、`2.6.1-v0.2.0`、`2.6.3-v0.3.0`；每个 tag 只承诺对应 Desktop 版本的兼容性。
- Desktop 2.6.3 原生恢复 Home、`Alt+Home` / `Cmd+B` 与 Home 上的 Settings；`session-overview` 对 2.6.3 改为**可选安装、推荐不安装**。已安装用户请在 `Settings > Extensions > Plugins` 禁用 `Session Overview`（或运行 `install.ps1 -Uninstall` 卸载），避免图标重复 / 覆盖和 `Alt+Home` 快捷键冲突。
- `msys-shell` 的 `install.ps1` / `verify.ps1` 同时识别 Rune 安装布局（根目录 `opencode-cli.exe`、`opencode-desktop.exe`）和 Electron 布局（`resources\opencode-cli.exe`、`OpenCode.exe`），修复 Rune 版本上的旧路径误报（`CLI reachable` / `Server lists msys-shell`）。
- 在 Desktop 2.6.3 上复核：6 个插件服务端 active，`plugin_trust` 保留；全部 6 个 `verify.ps1 -Deep` 通过（含 `msys-shell`），`lsp.servers` 可用。
- 修正兼容性策略表述：`verify.ps1` 不以版本号作为放行条件，仍按文件、配置和结构检查；但每次 Desktop 升级都必须实际复核行为并更新里程碑分配，`verify -Deep` 全绿不等于界面行为无冲突。
- 修复安装脚本首次备份逻辑：`enter-newline`、`lsp`、`msys-shell` 不再在重复安装时覆盖最初的 `opencode.json` 备份。
- 修复 `lsp/tests/run.ps1` 只查找旧 `resources\opencode-cli.exe` 的问题，兼容 Rune 根目录 CLI 与 Electron 布局；Electron 时代的 `enter-newline` / `net-proxy` 无头行为测试在 Rune 树上提示 `Skipped` 并退出 0。
- 修正文档与 `msys-shell` 自检：`desktop-internals.md` 明确区分 Electron 历史记录与 Rune 2.6.x 当前流程；`compatibility.md` 修正 2.6.1 验证记录的迁移描述（只有四个窗口插件迁移到 Psychoscript，本机 2.6.1 未安装 `msys-shell`）；`msys-shell/verify.ps1` 在 Rune 布局下读取 `opencode-cli.version` 显示 Desktop 版本，不再误报启动器版本 1.1.1；根 README 的 `enter-newline` 文案统一为「插话发送」；把 PowerShell 5.1 / 7+ 兼容要求明确限定为 Windows 的 PowerShell 脚本，不适用于 Linux/macOS 的 CLI/TUI 等其他目标。

## Desktop 2.6.1 — 2026-12-18

### OpenCode Desktop 2.6.1（Rune / Psychoscript）

- Desktop 2.6.1 改用原生 Rune 运行时，旧的 Electron `gui-experimental.cjs` GUI bundle 不再加载；服务端 TypeScript 插件仍兼容。
- `enter-newline`、`net-proxy` 迁移到 Psychoscript 插件格式：新增 `plugin.toml`（contract 1.21）和 `init.js`（`require("@opencode/plugin")` / `require("@opencode/ui")`），删除旧 Electron bundle。
- `enter-newline` 2.3.0 把输入框按键拆成四个可改键功能命令：插入换行（默认 `Enter`）、插话发送/引导当前轮次（默认 `Ctrl/Cmd+Enter`）、加入队列发送（默认 `Alt+Enter`）、跟随系统设置发送（默认未绑定）；四个命令出现在 `Settings > Shortcuts > 提示`，用户可直接录制新按键或解除绑定，命令标题不再写死键名。保留 IME、焦点和 picker 守卫，提交命令不可用时返回 `false` 交还按键；移除未发布的 `Settings > General > Ctrl+Enter 发送方式` 下拉。
- `net-proxy` 窗口端改用 `Server.RpcAsync("net-proxy", ...)`，继续使用原服务端 `index.ts` RPC；`AddComposerPill` 和 `new-session.composer.after`/`home.main` 槽位都显示代理开关。
- 新增 `session-overview`：Sidebar 布局在左上角显示 `sessions-stack` 图标（`window.overlay`），顶部标签页布局在会话搜索按钮原位置用同背景色遮住并替换为任务全览图标（居中对齐并使用 16px 图标，任务全览面板自带搜索），避免覆盖更新/自动化图标；「任务全览」对话框支持搜索、打开、改名、归档、删除全部会话；快捷键 `Alt+Home`。
- 修复 `session-overview` 顶部标签页布局下任务全览按钮悬停时出现手型/超链接鼠标指针的问题：移除 `cursor: "pointer"`，沿用客户端控件的默认箭头指针。
- 新增 `session-directory`：会话标题栏「更改目录」按钮和 `Ctrl+Shift+D` 命令，使用原生目录选择器并调用 `/api/session/:id/move`。
- 全局配置里的旧绝对路径已更新；`lsp/install.ps1` 也会清除同名失效路径。
- `verify.ps1` 改为检查 Psychoscript 文件、manifest、配置和关键 API；不再依赖已移除的 `app.asar`。
- 新增 `docs/requirements.md` 需求基线，每段只含一个「应」描述一条需求，并登记到维护文档地图。

## Unreleased — 2026-12-16

### msys-shell

- 新增 `desktop/windows/plugins/msys-shell`：Windows 服务端插件，通过
  `ctx.shell.hook("create.before")` 将 agent 的 shell 工具强制切到 MSYS2 bash，
  注入 `MSYSTEM` / `PATH` / `BASH_ENV` / `CHERE_INVOKING`，并更新 shell 工具说明
  提示模型使用 bash 语法。
- 安装脚本把插件目录和选项合并进 `opencode.json`，设置全局 `shell`（内置终端）
  和后台服务环境；修改前记录原 `shell` 与服务环境快照。卸载时恢复原值、移除插件
  条目、状态文件和安装备份，支持重复安装/卸载。
- 提供 `verify.ps1` 安装/加载/环境自检，以及 `tests/test.ps1` 安装/回滚隔离测试
  （使用临时配置目录和 `-NoServiceEnv`，不触碰真实配置和服务）。
- 文档分工：条目 README 只保留使用说明，shell 解析/插件 hook/回滚状态格式等
  实现细节记在 `docs/desktop-internals.md`，兼容性依赖记在
  `docs/compatibility.md`。

## Unreleased — 2026-12-10

### 兼容性

- 在 OpenCode Desktop 2.5.1（CLI 2.5.1）上复核：`enter-newline` 的
  `verify -Deep` 全绿、22 项行为测试通过；`net-proxy` 的 `verify -Deep` 全绿。
  插件代码不需要修改。
- 2.5.1 的输入框 `keydown` 仍是 `Enter && !shiftKey && !isComposing &&
  keyCode !== 229` 后提交；GUI `Command` API 的 `bind` / `editable` / `scope` /
  `run()` 返回 `false` 语义没有变化。设置里新增的 `questionSubmitKey` 仍只作用于
  Question 答题面板，输入框没有原生提交键设置。
- `verify.ps1` 在配置没有指向当前插件时打印实际配置的本地路径，并新增
  `Configured local plugin paths exist` 检查；仓库或插件目录移动后可以直接看到
  失效的旧绝对路径。

### 文档

- 补充 2.5.1 的复核记录，并说明“升级后插件失效”也可能是配置里的绝对路径过期，
  不一定是 Desktop 改了接口。

### 安装脚本

- 两个 `install.ps1` 在安装和卸载时移除“目录名相同、路径已不存在”的旧条目；
  仓库移动后重新运行安装会替换旧路径，而不是留下重复插件。

## Unreleased — 2026-12-04

### net-proxy

- 新会话页也能切代理：`ComposerPill` 只作用于会话，第一轮消息之前不会渲染，
  所以未建会话时把同一个开关挂到 `[data-slot="new-session-composer"]` 容器里。
- 新增 `tests/test.ps1` 和 `tests/harness.html`：无头 Chromium 覆盖新会话页的
  挂载、模式切换、菜单开合、路由离开后的卸载，以及 cleanup 后不再挂载。
- 新会话页挂载失败时不再留下观察器，也不影响会话胶囊；`verify.ps1 -Deep` 增加
  `data-slot=new-session-composer` 标记检查。
- 服务端日志去掉上游 URL 的账号密码，只打印协议、主机和端口；`HTTPS_PROXY`
  只记 `set` / `unset`，不打印值。
- 新会话页的 DOM 同步合并为 100ms 一次，避免流式输出时反复查询整个文档。
- 在 OpenCode Desktop 2.4.4 上复核：`verify -Deep` 全绿，27 项行为测试通过。

## Unreleased — 2026-12-02

### 文档

- 重写根 README 和各目录 README，按“有什么用、怎么装、怎么用、有什么限制”
  组织，不再把维护约定放在使用者入口。
- 新增 `docs/maintenance.md`，合并原 README 的维护约定和 `docs/targets.md`
  的目录规则；`docs/targets.md` 移除。
- 精简 `enter-newline` 和 `net-proxy` 的 README，实现细节仍留在
  `docs/desktop-internals.md`。

## opencode-lsp 1.0.0 — 2026-12-02

- 新增 V2 LSP 服务端插件：读取 V1/V2 的 `lsp` 配置（或插件 options），启动
  `typescript`、`pyright`、`gopls`、`rust-analyzer`、`clangd` 等内置服务器。
- 注册 `lsp_*` 工具：诊断、工作区诊断、hover、定义、引用、符号、重命名预览、
  code actions、服务器列表/配置/重启。
- 通过 `tool.execute.after` 在 `edit`/`write`/`patch` 成功后注入 error/warning
  诊断，不阻断编辑。
- LSP 默认关闭：语言服务器是任意可执行程序，需要全局 `lsp: true` 或插件
  `options.enabled: true` 才启动。项目级 `lsp` 配置默认不能添加/覆盖命令，
  需要显式 `allowProjectConfig: true`。
- 提供 `install.ps1`、`verify.ps1`、`tests/fake-lsp.ps1` 自检。
- 安装/自检/测试脚本支持 Windows PowerShell 5.1 和 PowerShell 7+，宿主差异放在
  `_compat.ps1`。
- 测试来源：Microsoft LSP 3.17 metaModel、Neovim fake LSP 场景、
  `typescript-language-server` test-data；`tests/run.ps1` 覆盖协议、配置、
  fake server、真实 TS/JSON 服务器共 6 组。
- 在 OpenCode Desktop 2.4.3 / opencode CLI 2.4.3（Windows）上验证；真实
  `typescript-language-server` 走通诊断、hover、定义、引用、符号、rename。

## Unreleased — 2026-11-18

### net-proxy

- 新增 `desktop/shared/plugins/net-proxy`：输入框上方的代理开关，切换服务进程的
  `HTTP(S)_PROXY`，没有守护进程、端口或开机启动项。
- 服务端插件与 GUI 插件通过 RPC 通信；GUI 只负责显示和切换，环境变量、状态文件与
  上游探测都在服务进程内完成。
- 切换为 `proxy` 前探测上游，不可达时按直连运行；运行中不复检。
- 多个 location 共享一份插件实例（引用计数），状态变化通过 RPC 事件推送，无轮询。
- 提供 `install.ps1`、`verify.ps1`（含 `-Deep` 结构检查）和命令行开关
  `net-proxy.ps1`。

- 仓库重定义为 `opencode-customizations`：用于收集可分享、可复用的 OpenCode /
  OpenCode Desktop 自定义，而不是只服务单个插件。
- 按作用对象分目录：`desktop/shared`、`desktop/windows|macos|linux`、
  `cli-tui`、`mobile`、`web`；规则见 `docs/maintenance.md`。
- `enter-newline` 移动到 `desktop/shared/plugins/enter-newline/`，插件 id 保持
  `enter-newline`。
- 安装/自检/测试跟随条目：`install.ps1`、`verify.ps1`、`tests/` 都在条目目录内。
- 新增 `desktop/README.md`、各目标目录的 `README.md`（占位分类说明）。
- 新增 `docs/compatibility.md`（兼容性判定方式、升级流程）和
  `docs/desktop-internals.md`（app.asar、GUI 插件加载、composer DOM、
  设置存储等调查笔记）。

### 文档

- 移除 README 中与仓库范围无关的说明，并把 changelog 里的“可交付”
  统一为“可复用”。
- 新增 `tools/check-public.ps1`：扫描私有语境引用、本机绝对路径和疑似凭据，
  在 `docs/maintenance.md` 增加写作规则和提交前检查项。

### 兼容性

- 安装/自检/测试脚本同时支持 Windows PowerShell 5.1（Windows 自带）和
  PowerShell 7+。新增 `_compat.ps1`，集中处理宿主差异：
  `ConvertFrom-Json -AsHashtable`、`[Text.Encoding]::Latin1`、无 BOM 的
  UTF-8 读写。
- `tests/test.ps1` 显式按 UTF-8 读取插件和 harness，修复 PowerShell 5.1 下
  误报 `pending` 的问题。
- `verify.ps1` 打印 Desktop / CLI 版本，仅用于诊断；兼容性由结构检查
  （GUI 插件端点 + 4 个 `app.asar` 标记）决定，不维护版本白名单。
- 服务端插件列表检查增加重试，避免 Desktop 刚重启时误报。
- 在 OpenCode Desktop 2.3.2（opencode CLI 2.3.2）上复核通过：`verify -Deep`
  全绿、22 项行为测试通过、真实渲染层集成探针确认 `Enter` 只换行、
  `Ctrl+Enter` 只提交一次。
- `docs/desktop-internals.md` 补充 2.3.2 的变化：输入框 `keydown` 改为经过
  `controller.onKeyDown` 状态机，但 DOM 标记与 `insertLineBreak` 处理未变。

## enter-newline 1.0.0 — 2026-11-18

- 首个可用版本。
- `Enter` 插入换行，`Ctrl/Cmd+Enter` 发送，`Shift+Enter` 保持换行。
- 保留补全列表、历史记录、斜杠命令、输入法组词和 `Alt+Enter` 的原有行为。
- 提供 `install.ps1`（合并全局配置、备份、卸载）和 `verify.ps1`
  （安装状态与 `-Deep` 兼容性自检）。
- 提供无头 Chromium 行为测试。
- 在 OpenCode Desktop 2.3.0（opencode CLI 2.3.0）上验证通过。
