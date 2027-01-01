# Compatibility

## 兼容性怎么判定

`verify.ps1` 不以 OpenCode Desktop 版本号作为放行条件，也不维护硬编码的“支持版本白名单”：它检查插件实际依赖的文件、配置和结构。但版本号并非无关紧要——上游运行时、界面或行为的改变仍需要在新版本上实际复核，并据此更新里程碑 tag 与插件安装建议。Desktop 2.6.1 起，窗口端插件使用 Psychoscript，服务端插件继续使用 TypeScript 插件 API：

| 依赖 | 类型 | 风险 | 检查方式 |
| --- | --- | --- | --- |
| `plugin.toml` + `init.js`（Psychoscript contract 1.21） | 插件 API | 中 | 各 Psychoscript 插件 `verify.ps1 -Deep` |
| `AddCommand` / `AddComposerPill` / `AddSlot` / `AddDialog` / `Sessions` / `Composer` / `Workspace.PickDirectoryAsync` / `Server.RpcAsync` / `Server.RequestAsync` | Psychoscript API | 中 | `verify.ps1 -Deep` 检查关键 API 调用 + 实际界面验证 |
| `@opencode/plugin` `Plugin.define` / `ctx.tool.transform` / `ctx.tool.hook("execute.after")` | 服务端插件 API | 中 | `opencode-lsp` 的 `verify.ps1` 和 `tests/run.ps1` |
| `ctx.shell.hook("create.before")` / `ctx.tool.transform` | 服务端插件 API | 中 | `msys-shell` 的 `verify.ps1` 和 `tests/test.ps1` |
| `ctx.tool.namespace` / `options.codemode` | 插件 API | 中 | `opencode-lsp` 的测试与真实会话 |
| `Commands.Run`（非内置插件只能运行自己的命令；`Composer` 无提交草稿方法） | Psychoscript 插件 API 权限 | 高 | `enter-newline/verify.ps1 -Deep` 检查不调用 `Commands.Run` + 实际按键验证 |
| 顶层 `lsp` 配置字段 | V2 接受但官方不执行 | 中 | `opencode-lsp` 的 config 测试 |
| `BUN_BE_BUN=1` / `opencode-cli.exe x` | OpenCode 内置 Bun 行为 | 中 | `opencode-lsp` 的真实 TS/JSON integration 测试 |
| 全局 `tui.jsonc` 的 V1 `keybinds`（下划线 ID） | CLI/TUI V1 配置 | 中 | `cli-tui/v1/keybinds/verify.ps1 -Deep` + 实际 TUI 验证 |
| 全局 `cli.json` 的 V2 `keybinds`（点分 ID） | CLI/TUI V2 配置 schema | 中 | `cli-tui/v2/keybinds/verify.ps1 -Deep` + 实际 TUI 验证 |
| Windows Terminal `sendInput` 动作与 CSI-u 序列 | Windows Terminal 行为 | 中 | 各版本 `windows-terminal/verify.ps1` + 实际按键 |

`verify.ps1 -Deep` 全绿表示当前 Desktop 上的结构检查通过，**不等于所有功能和界面行为都没有冲突**。版本号不作为 `verify` 的放行条件，但仓库按已验证的 OpenCode Desktop 版本打里程碑 tag，并在 README「版本与里程碑」中明确各 tag 的插件安装分配（推荐安装 / 默认启用 / 可选 / 推荐不安装），规则见 [`maintenance.md`](maintenance.md)。

`msys-shell` 的 `verify.ps1` 会打印 `Desktop <版本> / CLI <版本>`，仅用于诊断和回溯；其他插件的 `verify.ps1` 只输出结构与配置检查结果。Rune 2.6.1+ 的 Desktop 版本优先读取安装目录的 `opencode-cli.version`，避免把启动器 exe 的版本号（1.1.1）当成 Desktop 版本。
Psychoscript 插件的 `-Deep` 检查 `plugin.toml` / `init.js`、manifest、配置路径和关键 API；`opencode-lsp` 的 `-Deep` 检查服务端插件加载、测试入口和协议 fixture 是否齐全；`msys-shell` 的 `-Deep` 检查安装状态、插件加载、服务环境以及有序候选列表、文件身份去重和 hook 手动选择保护结构。

### Electron 阶段（Desktop 2.5.1 及以前）

旧版 Electron GUI 插件依赖 `@opencode/plugin/gui` 的 `./gui-experimental`、`Command.bind` / `editable` / `scope` / `run()` 返回 `false`，以及 `data-component="composer"`、`data-component="composer-editor"`、`data-suggestion-id`、`document.execCommand("insertLineBreak")`、表单 `requestSubmit()` 等 DOM/浏览器行为。Desktop 2.6.1 起旧的 `gui-experimental.cjs` 不再加载；这些依赖只保留作历史兼容记录，当前迁移说明见文末 2.6.1 节。

## net-proxy 的依赖

| 依赖 | 类型 | 风险 | 检查方式 |
| --- | --- | --- | --- |
| `AddComposerPill` / `AddSlot`（`home.main`；2.6.7 起不再使用 `new-session.composer.after`）/ `Command` | Psychoscript API | 中 | `verify.ps1 -Deep` + 实际界面验证 |
| `Server.RpcAsync("net-proxy", ...)` + 服务端 `index.ts` RPC | Psychoscript / 服务端插件 API | 中 | 服务端 `plugin list` / 日志 + 实际切换 |
| 服务进程的 `fetch` 读取 `HTTP(S)_PROXY` | OpenCode 服务端行为 | 中 | 手动切换后观察出口；没有自动化测试 |

Desktop 2.6.1 起 `net-proxy` 的窗口端迁移到 Psychoscript；旧版（2.5.1 及以前）使用的 `ComposerPill` / `Style` / `Command` 和 `data-slot="new-session-composer"` DOM 挂载不再使用，只保留作历史记录。

## msys-shell 的依赖

| 依赖 | 类型 | 风险 | 检查方式 |
| --- | --- | --- | --- |
| `ctx.shell.hook("create.before")` | 插件 API | 中 | `verify.ps1` 检查服务端是否加载 `msys-shell` |
| `ctx.tool.transform` 更新 `shell` 工具说明 | 插件 API | 低（尽力而为） | 插件内 try/catch，失败不影响 shell hook |
| `/api/config/shell`（经 `opencode-cli.exe api get`） | OpenCode 服务端 HTTP API | 中 | 安装脚本读取发现结果做真实文件身份去重；接口不可用时跳过视觉去重 |
| 全局 `shell` 配置 + 后台服务环境 | OpenCode 配置/服务行为 | 低 | `verify.ps1` 检查配置、状态文件和服务环境（含 `PROMPT_COMMAND`） |
| `persistentPty.create` + `opencode-pty` 环境重建 | OpenCode Desktop / MSYS2 行为 | 中 | 2.6.7 实测 `/api/pty` 会给登录 shell 追加 `-l`，但内置终端走的 `persistentPty.create` 不追加；`opencode-pty` 从系统/用户注册表重建环境，注册表 `Path` 覆盖服务 `PATH`。交互式非登录 bash 不读 `/etc/profile` 且忽略 `BASH_ENV`，安装器用服务环境 `PROMPT_COMMAND` 在首个提示符前 source `bash-env.sh`，`verify.ps1` 检查 `PROMPT_COMMAND` |

即使插件因为接口变化加载失败，安装脚本写入的全局 `shell` 和后台服务
`BASH_ENV` / `MSYSTEM` / `CHERE_INVOKING` / `PROMPT_COMMAND` 仍然让 bash 可运行；`verify.ps1`
的 `Server lists msys-shell` 会失败并提示需要更新插件。

## 验证记录

每个里程碑 tag 对应的 Desktop 版本应有验证记录；没有行为或接口变化的补丁版本可以只记录实际复核过的版本。

| 日期 | Desktop | CLI | 平台 | 验证内容 | 结果 |
| --- | --- | --- | --- | --- | --- |
| 2026-11-18 | 2.3.0 | 2.3.0 | Windows | install + `verify -Deep` + 行为测试 | 通过 |
| 2026-11-18 | 2.3.2 | 2.3.2 | Windows | install + `verify -Deep` + 22 项行为测试 + 渲染层集成探针 | 通过 |
| 2026-12-02 | 2.4.3 | 2.4.3 | Windows | `opencode-lsp` install + `verify -Deep` + 6 组测试 + 真实 TS/JSON 服务器 | 通过 |
| 2026-12-04 | 2.4.4 | 2.4.4 | Windows | net-proxy：`verify -Deep` + 27 项新会话页行为测试 | 通过 |
| 2026-12-10 | 2.5.1 | 2.5.1 | Windows | enter-newline：`verify -Deep` + 22 项行为测试；net-proxy：`verify -Deep` | 通过 |
| 2026-12-16 | 2.5.1 | 2.5.1 | Windows | msys-shell：install + `verify.ps1` + `tests/test.ps1` + 真实 agent shell（bash 5.3 / UCRT64 / gcc） | 通过 |
| 2026-12-18 | 2.6.1 | 2.6.1 | Windows | 四个窗口插件迁移 Rune / Psychoscript；全局配置登记的 5 个桌面插件 install + `verify -Deep` + lsp 工具调用；`session-overview` 默认启用；`lsp` tests 5 通过 / 1 跳过（TS tsserver 未 bootstrap）；旧 Electron 无头测试 `Skipped` 并退出 0；`msys-shell` 未在本机安装，仅通过隔离安装/回滚测试（20 通过） | 通过（`msys-shell` 未在本机 2.6.1 安装复核） |
| 2026-12-18 | 2.6.3 | 2.6.3 | Windows | 升级复核：6 个插件服务端 active、`plugin_trust` 保留；全部 6 个 `verify -Deep` 通过（含 msys-shell 的 Rune 路径修复）；`lsp.servers` 可用；msys-shell tests 20 通过；lsp tests 5 通过 / 1 跳过（TS tsserver 未 bootstrap）；`session-overview` 按版本分配为可选 / 推荐不安装；追加复核发现 `enter-newline` 2.3.0 的 steer/queue/system 因 `Commands.Run` 权限失败，已改为 2.4.0 仅保留插入换行并给出配置表 | 通过（含 `enter-newline` 功能收缩） |
| 2026-12-19 | 2.6.1 | 2.6.1 | Windows | `msys-shell`：显式 `-BashPath` 安装并启用 + `verify -Deep`；tests 29 通过（有序候选/无效列表不改配置/真实文件身份/API 发现项复用）；agent shell 为 MSYS2 bash 5.3.20 / UCRT64 / gcc；GUI 手动改选 PowerShell 后 agent shell 实际走 PowerShell，恢复 bash 后正常 | 通过 |
| 2026-12-20 | 2.6.1 | 2.6.1 | Windows | 按上游 `v2.6.1` 源码复核原生提交键位与 `Commands.Run` 拒绝；6 个插件 `verify -Deep` 全部 PASS、`msys-shell` tests 29 通过、`lsp` tests 5 通过 / 1 跳过；`Settings > Shortcuts` 搜索「换行」仅显示 `enter-newline` 的「插入换行」默认 `Enter`；界面重置残留 keybind 后 `settings.v3.keybinds = {}`；确认 2.6.1 持久终端不读取配置 `shell` | 通过 |
| 2026-12-25 | 2.6.7 | 2.6.7 | Windows | 远端复核快捷键与原生 `prompt.newline` 单绑定行为：Settings 录制 `Enter` 会替换默认 `Shift+Enter`（`+` 仅追加多段序列，不能录并列键），已重新启用 `enter-newline` 承接 `Enter`、原生 `prompt.newline` 保留 `Shift+Enter`；记录当时 keybinds 的 `prompt.submit = mod+enter` / `prompt.submit.alternate = mod+shift+enter` 需恢复为解除 `prompt.submit` 与默认 `mod+enter` 反向投递 | 复查通过（该机键位待修正，后于 2026-12-26 合并修正） |
| 2026-12-26 | 2.6.7 | 2.6.7 | Windows | 本地从 2.6.1 直接升级复核：4 个 Psychoscript 窗口插件（contract 1.21）显示 On；服务端 `opencode-lsp` / `msys-shell` / `net-proxy` 加载；`lsp` tools 可用（`lsp.servers` 列出内置服务器）；`msys-shell` agent shell 为 MSYS2 bash 5.3.20 / UCRT64 / gcc；`msys-shell` tests 29 通过、`lsp` tests 5 通过 / 1 跳过；实测发现并修复 `net-proxy` 新会话页重复胶囊（2.1.0）；实测 `enter-newline` 的 `Enter` 被原生 `prompt.submit` 抢占，验证 native-only 方案（`prompt.newline=enter` + `prompt.submit=none`，`Enter` 换行/`Ctrl+Enter` 发送正常但失去 `Shift+Enter`），合并远端 2026-12-25 修正后改为推荐混合方案（保持插件负责 `Enter`、解除 `prompt.submit`、原生 `prompt.newline` 保留 `Shift+Enter`，本机已重装插件并实测 `Enter`/`Shift+Enter` 均换行）；`session-overview` 任务全览面板、`session-directory` 目录选择器、net-proxy 直连/auto 切换均实测可用；6 个插件 `verify -Deep` + `check-public.ps1` 通过 | 通过（合并远端后 2.6.7 兼容修正完成） |
| 2027-01-01 | 2.7.0 | 2.7.0 | Windows | 本机自动升级到 2.7.0 后复核：contract 仍为 1.23（与 2.6.7 的 `contract.json` 完全相同），7 个插件加载、窗口插件 4 个 On、`session-overview` 保持 Off；实测 `enter-newline` 的 `Enter`/`Shift+Enter` 换行、`composer-tab-lock` 的 Tab 留焦、`net-proxy` 会话/新会话/Home 胶囊与弹出菜单、`session-directory` 标题栏按钮与原生目录选择器、`opencode-lsp` 的 `tools.lsp.servers`、`msys-shell` agent shell（MSYS2 bash 5.3.20 / UCRT64 / gcc）都正常；临时启用 `session-overview` 可打开「任务全览」对话框（35 个会话），但仍覆盖原生 Home 并占用 `Alt+Home`，已恢复禁用；`lsp/tests/run.ps1` 13 通过 / 1 跳过、`msys-shell/tests/test.ps1` 41 通过；`msys-shell/verify.ps1 -Deep` 曾因本机 `service.json` 停留在 2026-12-19 旧安装（早于 2026-12-26 的 `PROMPT_COMMAND` 修复）而失败，非 2.7.0 兼容性问题；会话空闲后已自动重跑 `install.ps1` 补齐并重跑 `verify -Deep` 全 PASS | 通过（未发现 2.7.0 新不兼容；`msys-shell` 服务环境已更新） |

2.3.0 → 2.3.2 的变化（插件无需修改的原因）：

- composer 的 `keydown` 入口改成先走 `controller.onKeyDown` 状态机，纯 Enter
  的发送分支在 `app.asar` 里的偏移和函数形状都变了；
- 但插件依赖的四个标记没变，`onBeforeInput` 把 `insertParagraph` 换成
  `insertLineBreak` 的处理也没变；
- 所以插件保持原样，只需重新跑一次自检。

2.4.6 → 2.5.1 的变化（同样无需修改插件）：

- 输入框 `keydown` 仍是 `Enter` 且未按 Shift、未在组词、`keyCode !== 229` 时
  `preventDefault()` 后提交；`insertParagraph` → `insertLineBreak` 的处理未变。
- GUI `Command` API 字段和 `run()` 返回 `false` 的语义未变。
- 新增的设置项（`interfaceMode`、`navigation`、`tabGrouping`、`tabPosition` 等）
  与输入框提交键无关；`questionSubmitKey` 仍只属于 Question 答题面板。
- 这次“升级后插件失效”的实际原因是全局配置里的插件绝对路径仍指向已移动的旧
  目录（服务端日志为 `failed to load plugin ... ENOENT`），改写路径后即恢复。
  `verify.ps1` 现在会直接列出失效路径。

## V2 的 LSP

OpenCode V2 的迁移文档明确说明：V2 接受并保留 `lsp` 配置，但不会运行语言服务器、
不暴露 LSP 工具、也不产生 LSP 诊断。`opencode-lsp` 是补丁：它读取同一份 `lsp`
配置（或插件 options），在服务端插件运行时启动服务器，并注册 `lsp_*` 工具和
`tool.execute.after` 诊断注入。

它不等于 V1 的完整 LSP：不内置服务器，也没有 Desktop 编辑器 UI 的红波浪线/补全；
但会优先使用项目/系统里的服务器，npm 上的服务器则通过 OpenCode 自带的 Bun
（`BUN_BE_BUN=1` + `bun x`）按需下载，不需要系统安装 Node.js。TypeScript 还会
在找不到 TypeScript 5.x 时用自带 Bun 安装一次 `typescript@5`。

因为语言服务器可以执行任意代码，插件默认关闭，只有全局 `lsp: true` 或插件
`options.enabled: true` 才启动。项目级 `lsp` 配置默认只能禁用服务器，不能添加或
覆盖命令；需要显式 `options.allowProjectConfig: true`。

## Desktop 升级后的流程

1. 先确认当前 Desktop 版本对应的里程碑 tag 和插件安装建议（README「版本与里程碑」）；还没有对应里程碑时，按新版本重新评估，不沿用旧 tag 的兼容承诺。
2. 正常使用一次，并跑自检、测试和必要的实际界面确认（5.1 和 7+ 都可以）：

   ```powershell
   powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
   powershell -File .\desktop\shared\plugins\net-proxy\verify.ps1 -Deep
   powershell -File .\desktop\shared\plugins\lsp\verify.ps1 -Deep
   powershell -File .\desktop\shared\plugins\session-overview\verify.ps1 -Deep
   powershell -File .\desktop\shared\plugins\session-directory\verify.ps1 -Deep
   powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1 -Deep
   powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1
   powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
   ```

   旧版 Electron 插件（2.5.1 及以前）的无头浏览器行为测试 `tests/test.ps1` 仅作为历史测试保留，在 Rune 版本会提示 `Skipped` 并跳过；当前流程改用 `verify.ps1 -Deep` 和实际界面验证。未安装的插件（例如本机未安装的 `msys-shell`）运行 `verify.ps1 -Deep` 会报告配置缺失或未加载；先运行对应 `install.ps1`，或按版本分配跳过。

3. 按结果处理：

| 失败项 | 含义 | 处理 |
| --- | --- | --- |
| `Config points at this plugin` | 全局配置没指向当前路径（常见于仓库移动后） | 重新运行 `install.ps1`，或改写配置里的路径 |
| `Configured local plugin paths exist` | 配置里有本地插件路径不存在 | 重新运行对应 `install.ps1`（会替换同名旧路径），或手动改写路径 |
| `Server lists enter-newline` / `Server lists opencode-lsp` / `Server lists net-proxy` / `Server lists msys-shell` | 后台服务没加载插件 | 等待/重启 Desktop；检查插件目录和全局配置 |
| `opencode-lsp` 测试里的 `protocol` / `config` 失败 | LSP 插件 API 或配置语义变了 | 对照官方插件文档和 LSP 3.17 metaModel 更新测试 |
| 插件完全不在 `Settings > Extensions > Plugins` | Psychoscript 插件加载方式或 manifest/API 变化 | 对照最新 Psychoscript 文档检查 `plugin.toml` / `init.js` |
| 对话框/菜单空白 | `ui.row` / `ui.col` / `ui.box` 的 children 传成了可变参数 | 改为传入 children 数组 |

4. 改完插件后重新跑相关测试和自检。行为测试和更多排查步骤见各插件 README。

## 兼容性策略

- `verify.ps1` 不按版本号拦截，而是检查插件实际依赖的少量内部结构，并对缺失的 API/槽位做防御性判断：条件不满足就放弃处理，把按键或操作交还给 App；
- `verify.ps1 -Deep` 全绿只证明结构与配置检查通过，不能替代实际界面行为验证；
- 每次 OpenCode Desktop 升级都应在实际版本上复核插件行为，并按结果更新里程碑 tag、插件安装建议和兼容性文档；
- 加载失败时 App 只失去这个插件的贡献，不会启动失败；
- LSP 服务器启动失败、超时或没有安装时，只跳过诊断，不影响编辑和其他工具；
- 如果插件 API 发生破坏性变化，优先按官方文档迁移，而不是继续依赖旧接口。

## OpenCode Desktop 2.6.1 的变化（Rune / Psychoscript）

- Desktop 2.6.1 用原生 Rune 运行时替换了 Electron 渲染层；服务端仍是 OpenCode CLI 2.6.1，旧的 TypeScript 服务端插件（`opencode-lsp`、`net-proxy` 的 `index.ts`）继续加载。
- 旧 GUI bundle `gui-experimental.cjs` 会报 `legacy Electron .cjs GUI bundle is no longer supported; migrate to Psychoscript plugin.toml`，必须迁移为插件目录中的 `plugin.toml` + `init.js`（`module.exports = plugin.defineWindow(...)`）。
- Psychoscript 插件 API（contract 1.21）类型声明、插件 manifest schema 和内置插件源码都嵌入在 `opencode-desktop.dll` 中，可以用 `strings`/自定义脚本检索。
- `@opencode/ui` 的 `ui.row`/`ui.col`/`ui.box` 的 children 参数是**数组**：`ui.row(props, [child1, child2])`。传成可变参数会得到空白对话框/菜单且不一定抛错。
- 本地 Psychoscript 插件首次启用或文件内容变化后，需要在 `Settings > Extensions > Plugins` 确认信任并启用；`capabilities = ["server-write"]` 的插件会列为需要批准的能力。
- 新 GUI 插件没有 `app.asar` 或 DOM 标记可查；`verify.ps1` 检查 `plugin.toml`/`init.js`、配置路径、关键 API 调用和服务端日志。
- 原生 2.6.1 仍保留「会话位置不可用 → 选择目录」恢复提示和 `/api/session/:id/move`；`session-directory` 额外提供常驻的会话标题栏按钮与命令入口。
- 原生 2.6.1 设置里 `navigation.mode = "sessions"` 可在左侧栏列出最近会话；`session-overview` 恢复旧版左上角「任务全览 / 首页」图标与完整会话管理面板。
- 2.6.1 没有原生 Home：`opencode-desktop.dll` 中不存在 2.6.3 加入的 `home_button` / `Bind::Home`，因此 2.6.3 文档记录的 `session-overview` 图标重复 / 覆盖和 `Alt+Home` 冲突在 2.6.1 上不存在。
- Desktop 2.6.1 的 `Settings > Shortcuts > 提示` 会列出 `enter-newline` 的插件命令，并支持原生录制改键和「解除绑定」；`enter-newline` 2.3.0 因此移除自建的「Ctrl+Enter 发送方式」下拉，把按键拆成四个功能命令（默认 `Enter` / `Ctrl/Cmd+Enter` / `Alt+Enter` / 未绑定）。其中 `steer` / `queue` / `system` 因 `Commands.Run` 权限限制在 2.6.1 上同样不可用，实际可用的是插入换行；2.4.0 的修正见 2.6.3 节。
- Desktop 2.6.1 的原生提交键位已按上游 `v2.6.1` 源码（`opencode-ui/src/keymap/mod.rs`、`shell/view/composer.rs`、`session/inbox/send.rs`）复核，与 2.6.3 一致：`Ctrl+Enter` = `prompt.submit.alternate`（与 `后续消息行为` 相反）；`Alt+Enter` = `prompt.submit.first`（运行中始终优先排队）；`Alt+Shift+Enter`（Windows/Linux）= `prompt.submit.inPlace`（默认投递、不滚动时间线）；`prompt.dictate` = `Ctrl+Shift+M`。2.6.3 节的 `enter-newline` 推荐配置同样适用于 2.6.1。
- Desktop 2.6.1 的持久终端处理器 `persistentPty.create` 尚未读取位置配置的 `shell`（2.6.3 才加入 `configuredShell`）；因此 `msys-shell` 在 2.6.1 上保证 agent shell / 命令插值 / 服务环境走 MSYS2，但内置持久终端不跟随全局 `shell`。

## OpenCode Desktop 2.6.3 的变化

- 2.6.3 仍是 Rune / Psychoscript（contract 1.21）；窗口端插件 API、manifest、槽位和服务端插件 API 未变，`net-proxy`、`session-directory`、`opencode-lsp`、`msys-shell` 无需修改。
- 2.6.3 原生恢复 Home（Sidebar / 标题栏图标，`Alt+Home` / `Cmd+B` 打开 Home，Settings 移到 Home）。`session-overview` 在 2.6.3 上按版本分配为**可选安装、推荐不安装**：它的 `window.overlay` 图标和 `Alt+Home` 命令会与原生 Home 重复或冲突。已安装时无需卸载，在 `Settings > Extensions > Plugins` 关闭 `Session Overview` 并重载 Desktop 即可；只有确实需要插件的全部会话搜索 / 状态筛选面板时才考虑启用。
- `msys-shell` 的 `install.ps1` / `verify.ps1` 同时识别 Rune 安装布局（根目录 `opencode-cli.exe`、`opencode-desktop.exe`）和 Electron 布局（`resources\opencode-cli.exe`、`OpenCode.exe`），在 2.6.x 上不再因旧路径误报失败。
- 2.6.3 在 `packages/server/src/handlers/persistent-pty.ts` 为 `persistentPty.create` 加入 `configuredShell`（`ShellSelect.resolve({ priority: "config" })`），修复 Desktop 打开的持久终端跟随配置 `shell` 的行为，对 `msys-shell` 有利；2.6.1 上该处理器没有这段逻辑，持久终端不跟随配置的 `shell`。
- **`enter-newline` 2.3.0 的缺陷与 2.4.0 的收缩**：2.3.0 的 `steer` / `queue` / `system` 命令用 `Commands.Run("prompt.submit")` / `"prompt.submit.alternate"` 调用内置命令，但 Desktop 2.6.1 / 2.6.3 的 `Commands.Run` 只允许非内置插件运行自己的命令；`Composer` 也没有按指定投递方式提交草稿的方法。命令运行时失败后按键落回原生处理：当前系统“后续消息行为=引导（Steer）”下，原生 `Ctrl+Enter`（相反投递）变成排队，原生 `Alt+Enter`（始终优先排队）也是排队。`enter-newline` 2.4.0 删除这三个无法工作的命令，只保留可改键的「插入换行」。
- **Desktop 2.6.1 / 2.6.3 的推荐配置**：`Enter` 换行 + `Ctrl+Enter` 运行中插话引导 + `Alt+Enter` 加入队列，需要把 `Settings > General > 后续消息行为` 设为**加入队列（Queue）**（代价是发送按钮等默认提交也会排队）；如果希望 `Ctrl+Enter` 排队、发送按钮保持引导，则设为**引导（Steer）**。`Alt+Enter` 插话引导和插话/排队/跟随系统命令的独立改键在 2.6.1 / 2.6.3 上无法实现，详见 [`enter-newline/README.md`](../desktop/shared/plugins/enter-newline/README.md)，等待上游提供受支持的提交 API。

## Desktop 2.6.4–2.6.7 记录（2026-12-24 远端复核；2026-12-26 本地合并）

- 2026-12-21 曾按上游 release notes 与 tag 源码预备 2.6.4–2.6.6 变化（当时本机仍是 2.6.1）；2026-12-24 远端复核记录从 2.6.3 升级到 **2.6.7**，2026-12-26 本地复核从 2.6.1 直接升级到 **2.6.7**，两轮实测合并如下。
- 2.6.4 起 Psychoscript contract 升到 1.22，2.6.7 为 1.23（`opencode-plugin-spec/contract.json`）；contract 规则保证同 major 的旧 minor 插件无需修改即可运行，现有窗口插件 manifest 的 `contract = "1.21"` 在 2.6.7 上可继续加载。该版本同时扩展 GUI 插件 SDK（零构建 TS/JSX、新槽位/菜单、`ui.canvas`/`ui.chart` 等），`Commands.Run` 的允许列表扩大但未包含 `prompt.submit*`。
- 2.6.5 在 `Settings > Shortcuts > Prompt` 原生开放 5 个可改键动作：`prompt.submit`（默认 `Enter`）、`prompt.newline`（默认 `Shift+Enter`；macOS 还含 `Option+Shift+Return`）、`prompt.submit.alternate`（默认 `Mod+Enter` / `Mod+Shift+Enter`，与 `后续消息行为` 相反）、`prompt.submit.first`（默认 `Alt+Enter`，`SubmitMode::QueueFirst`）、`prompt.submit.inPlace`（默认 macOS `Ctrl+Enter`、Windows/Linux `Alt+Shift+Enter`）；源码分发顺序为 `SubmitFirst`、`SubmitInPlace`、`SubmitAlternate`、`Submit`、`Newline`。2.6.5+ 想同时保留 `Enter` 与 `Shift+Enter` 换行时，保留 `enter-newline` 负责 `Enter`，只解除 `prompt.submit` 绑定并保留 `prompt.newline` 默认 `Shift+Enter`；Settings 录制新键会替换该动作的整个绑定（`+` 仅追加多段按键序列，不是并列绑定），把 `prompt.newline` 录成 `Enter` 会使 `Shift+Enter` 失效。原生-only 方案（`prompt.newline = Enter` + 卸载/禁用插件）只适合不需要 `Shift+Enter` 的情况。
- 2.6.7 的 composer 先调用 `dispatch_prompt_key` 匹配 `Bind::PROMPT`，再调用 `shortcuts::dispatch_shortcut` 分发插件命令；默认 `prompt.submit` 占用 `Enter`，所以只有解除 `prompt.submit` 绑定后，`enter-newline` 2.4.0 的 `Enter` 命令才能在 2.6.7 上触发。`prompt.submit.first`（Alt+Enter）虽然运行中始终走 Queue，但 `session/inbox/send.rs` 的 `first_queued` / `enqueue_prompt_first` 会把它插到队列**最前**，不是队尾；要队尾追加可在 `后续消息行为=Queue` 时解除 `prompt.submit.first` 绑定并把 `prompt.submit` 设为 `Alt+Enter`（随设置生效，不是无条件）。
- 2026-12-24 远端复核时本机重新启用 `enter-newline`、保留 `net-proxy`、`opencode-lsp`、`session-directory`、`msys-shell`、`session-overview` 禁用，`verify.ps1 -Deep` 全部通过，但当时界面键位仍有 `prompt.submit=Mod+Enter` / `prompt.submit.alternate=Mod+Shift+Enter` 误设。2026-12-26 本地复核已将界面修正为混合方案：`settings.v3.keybinds = {"prompt.submit":"none"}`，`enter-newline` 负责 `Enter`、原生 `prompt.newline` 保留 `Shift+Enter`，实测两种换行都生效、`Ctrl+Enter` 正常发送；`session-overview` 在本机保持启用并验证任务全览面板可用（仍按 2.6.3+ 版本分配为可选、推荐不安装）。
- 2.6.4 起 `persistentPty.create` 持续传入 `configuredShell`（2.6.3 已加入），`msys-shell` 的内置持久终端跟随配置 `shell` 在 2.6.4+ 预期继续成立，升级后复核。
- 2.6.6 为 OpenCode Web / 远程服务器增加实验性 GUI 插件支持，按服务器隔离发现、密钥、刷新与重连，并在 `Settings > Extensions > Plugins` 只显示所选服务器的插件；本机桌面插件仍作为 host server 插件保留，2.6.7 升级后已确认本地窗口插件加载与信任状态。
- 2.6.4–2.6.7 的 sidebar / 会话列表和快捷键覆盖也有较多改动；`session-overview` 继续按 2.6.3+ 的建议（可选、推荐不安装），升级后检查其余插件入口仍在预期位置。

## OpenCode Desktop 2.6.7 的变化（2026-12-26 本机实测）

- 本机从 2.6.1 直接升级到 2.6.7（CLI 2.6.7），没有经过 2.6.4–2.6.6；升级后 `Settings > Extensions > Plugins` 中 `enter-newline`、`net-proxy`、`session-overview`、`session-directory` 仍显示 On，`plugin_trust` 四条信任记录保留，服务端 `opencode-cli.exe plugin list` 列出 6 个本地插件，服务日志全部加载成功。`enter-newline` 在 native-only 测试阶段曾从全局配置卸载，合并远端修正后重新安装并启用（混合方案）。
- **contract 与 manifest**：`opencode-plugin-spec/contract.json` 从 1.22 升到 1.23，只增加 `AudioPosition` 类型与 `Video` / `Audio` 服务成员，没有修改或删除已有 API；现有 1.21 manifest 继续按同 major 兼容规则加载，无需修改 `plugin.toml`。
- **2.6.7 的运行时重构和加固**：内置插件改为预编译/延迟加载，`plugin_host` 多个大文件拆分；升级覆盖了大量性能与会话列表改动。安全加固（PR #73809 / #73856 / #73886 / #73901）把远程 GUI 插件严格限制在来源服务器，把 `Contracts.Use/Provide` 的内置命名空间和 `Console.Lines/Clear/Eval` 限制为特权插件，并校验 `Server.*` 请求路径必须以单个 `/` 开头、不含反斜杠或控制字符。我们的 6 个插件都只声明为本地/本机服务端插件，不调用 `Console` 或 `Contracts`，`Server.RequestAsync` / `RpcAsync` 路径都是单个 `/api/...` 或 RPC 名，因此不受这批收紧影响。2.6.7 移除的 `env_secrets` / `idle_compaction` / `wait` 实验和 composer media pill 也与这些插件无关。
- **`enter-newline` 在 2.6.7 上的按键抢占与两种方案**：实测在新建会话输入 `abc` 后按 `Enter`，消息被直接发送而不是插入换行。对照上游 `v2.6.7` 源码：`shell/view/composer/keys.rs` 的 `composer_on_key_inner` 先调用 `dispatch_prompt_key`（按 `PROMPT` 顺序匹配原生 `prompt.*` 快捷键），之后才走插件命令的 `shortcuts::dispatch_shortcut`；因此原生 `prompt.submit`（默认 `Enter`）抢先提交，插件绑定 `Enter` 的「插入换行」没有机会运行。`Settings > Shortcuts` 里仍同时列出「插入换行」（插件，Enter）和原生 `Insert newline`（`Shift+Enter`）、`Send prompt`（`Enter`）。Settings 录制新键会替换该动作的整个绑定（`+` 只追加多段序列，不能录并列快捷键），把 `prompt.newline` 录成 `Enter` 会让默认 `Shift+Enter` 失效。
  - **原生-only 备选（2026-12-26 本机先验证）**：在 `Settings > Shortcuts > 提示` 把原生 **Insert newline** 录制为 `Enter`，冲突提示列出 `Send prompt` 与插件「插入换行」，点 **Replace** 后 `settings.v3.keybinds` 写入 `prompt.newline = "enter"`、`prompt.submit = "none"`、`enter-newline.newline = "none"`；随后卸载 `enter-newline` 插件，并重置快捷键后重新录制清掉残留，最终 `{"prompt.newline":"enter","prompt.submit":"none"}`。实测新会话中输入 `abc` + `Enter` 得到两行草稿且不发送，再按 `Ctrl+Enter` 正常发送并保留换行；但 `Shift+Enter` 换行失效。只想要 `Enter` 换行、不需要 `Shift+Enter` 时可用此方案。
  - **合并远端修正后的推荐（混合，同时保留 `Enter` 与 `Shift+Enter`）**：保持 `enter-newline` 启用负责 `Enter`，只在快捷键页解除 `prompt.submit`（`Send prompt`）绑定，保留 `prompt.newline` 默认 `Shift+Enter` 与 `prompt.submit.alternate` 默认 `Ctrl+Enter`；干净状态为 `settings.v3.keybinds = {"prompt.submit":"none"}`。2026-12-26 合并后本机按此方案重新安装并启用 `enter-newline`，实测 `Enter` 与 `Shift+Enter` 都插入换行、`Ctrl+Enter` 正常发送。
  - 不要把 `prompt.submit` 改到 `Mod+Enter`：它和默认 `prompt.submit.alternate`（`Mod+Enter` / `Mod+Shift+Enter`）冲突，且 `PROMPT` 顺序 `SubmitFirst`、`SubmitInPlace`、`SubmitAlternate`、`Submit`、`Newline` 中 `SubmitAlternate` 排在 `Submit` 之前，`Mod+Enter` 仍会命中 `alternate`。`Alt+Enter`（`prompt.submit.first`）是插到队列**最前**而非队尾（`QueueFirst` / `first_queued`），要队尾追加可在 `后续消息行为 = Queue` 时解除 `prompt.submit.first` 并把 `prompt.submit` 设为 `Alt+Enter`。2.6.1 / 2.6.3 没有原生 `prompt.newline` 抢占，仍可安装 `enter-newline` 2.4.0。
- **`net-proxy` 新会话页重复胶囊（2.1.0 修复）**：2.6.7 的新会话页（草稿 composer）会像会话页一样渲染 `AddComposerPill`，而插件同时注册了 `new-session.composer.after` 槽位，导致新会话页出现两个「代理: 自动」胶囊（一个在输入框上方，一个在项目选择器下方）。2.1.0 删除了 `new-session.composer.after` 槽位，只保留 `AddComposerPill`（会话页 + 新会话页）和 `home.main`（原生 Home 视图会话列表上方）。实测会话页一个胶囊、新会话页一个胶囊、Home 视图一个胶囊；打开胶囊菜单切到「直连」后 `net-proxy.json` 从 `auto` 变为 `direct`，再切回「不干预（auto）」恢复 `auto`，RPC 与状态文件正常。
- **`session-overview` 在 2.6.7 上仍可用但继续不推荐**：2.6.7 的顶部标签栏顺序为菜单、原生 Home（`sessions-stack`）、会话搜索、自动化；插件 `window.overlay` 固定 `pin: { left: 52, top: 8 }` 实际盖住的是原生 Home 图标（同一 `sessions-stack` 图标），而不是 2.6.1 时的会话搜索图标，所以搜索和自动化图标仍可见。实测点击该位置的图标打开的是插件的「任务全览」对话框（显示 24 个会话、搜索框、全部/运行中/需关注筛选，以及每行的打开/改名/归档/删除按钮），原生 Home 按钮和 `Alt+Home` 被插件入口占用。该插件在 2.6.3+ 仍按版本分配为可选安装、推荐不安装；已安装用户可在 `Settings > Extensions > Plugins` 关闭 `Session Overview`。
- **`opencode-lsp` / `msys-shell` / `session-directory` 在 2.6.7 上无需修改**：`opencode-cli.exe plugin list` 仍列出 `opencode-lsp` 与 `msys-shell`；agent 工具列表出现 `lsp.servers` / `lsp.diagnostics` 等工具，`lsp.servers` 正常返回内置服务器状态；`msys-shell` 的 `verify.ps1 -Deep` 通过且 agent shell 实测为 `BASH_VERSION=5.3.20(3)-release`、`MSYSTEM=UCRT64`、`CHERE_INVOKING=1`、`gcc` 指向 `/ucrt64/bin/gcc`；`session-directory` 的「更改目录」按钮能打开原生目录选择器（标题「选择另一个目录以继续此会话」）并取消，`/api/session/:id/move` 接口未变。
- **本机 2.6.7 复核结果**：`msys-shell/tests/test.ps1` 29 通过；`lsp/tests/run.ps1` 5 通过 / 1 跳过（TS tsserver 未 bootstrap）；两个旧 Electron 无头测试 `Skipped` 并退出 0；`check-public.ps1` 扫描 115 个文件无发现；6 个桌面插件（`enter-newline`、`net-proxy` 2.1.0、`opencode-lsp`、`session-overview`、`session-directory`、`msys-shell`）的 `verify.ps1 -Deep` 全部通过。

## OpenCode Desktop 2.7.0 的变化（2027-01-01 本机实测）

- 本机自动升级到 **2.7.0**（CLI 2.7.0）；升级后 7 个本地插件仍被服务端加载，`Settings > Extensions > Plugins` 中 `composer-tab-lock`、`enter-newline`、`net-proxy`（2.1.0）、`session-directory` 显示 On，`session-overview` 保持 Off，`plugin_trust` 仍是原来的 4 条记录；**没有插件因 2.7.0 出现新的不兼容或加载失败**。
- contract：`packages/desktop/crates/opencode-plugin-spec/contract.json` 与 2.6.7 完全相同（仍为 `1.23`）；2.6.7→2.7.0 的 Desktop 源码 diff 中 `plugin_host/ui/slots.rs`、`window_slots.rs`、`ui/overlays.rs`、`services/composer`、`shell/view/composer/keys.rs`、`opencode-ui/src/keymap` 的 Prompt 键位与 `session.header` 槽位均无破坏性改动。`AddCommand` / `AddComposerPill` / `AddSlot` / `AddPopover` / `AddDialog` / `Sessions` / `Server.RpcAsync` / `Server.RequestAsync` 继续工作。2.7.0 的 Desktop 改动主要是长提示折叠、大段粘贴附件、Markdown 表格与渲染性能、CPU 渲染回退、无障碍和 `F10`/左 `Alt` 菜单键等（release notes）；`keymap` 仅把 `project.none` 改名为 `project.home` 并把查找下一个/上一个加入快捷键列表。
- 实际界面复核（Windows，顶部标签页布局）：
  - `enter-newline` 2.4.0：在新会话草稿输入 `abc` 后 `Enter` 换行、`Shift+Enter` 换行均正常且不发送；`settings.v3.keybinds` 仍为 `{"prompt.submit":"none"}`，继续使用「插件负责 `Enter` + 原生 `prompt.newline` 保留 `Shift+Enter`」的混合方案。
  - `composer-tab-lock` 1.0.0：主输入框聚焦时按 `Tab` 后继续键入，字符仍插入原光标位置，焦点没有离开输入框。
  - `net-proxy` 2.1.0：会话页与新会话草稿的输入框上方各显示一个「代理: 自动」胶囊，点击可打开「走代理 / 直连 / 不干预（auto）」菜单（显示上游 `http://127.0.0.1:7897`）；Home 视图 `home.main` 槽位的胶囊也正常显示。状态仍为 `auto`，未改动 `net-proxy.json`。
  - `session-directory` 1.0.0：会话标题栏「更改目录」按钮可见，点击打开标题为「选择另一个目录以继续此会话」的原生目录选择器，取消正常。
  - `session-overview` 1.0.1：临时启用后点击左上角图标可打开「任务全览」对话框（列出 35 个会话、搜索、全部/运行中/需关注筛选与每行操作），功能本身可用；但顶部标签栏顺序仍是菜单、原生 Home、搜索、自动化，插件 `window.overlay` 的 `pin: { left: 52, top: 8 }` 仍覆盖原生 Home 图标并占用 `Alt+Home`，因此仍为**可选安装、推荐不安装**；复核后已恢复 Off（`plugin` 表 `session-overview enabled=0`，`plugin_trust` 仍为 4 条）。
- 服务端插件与测试：
  - `opencode-lsp`：`verify.ps1 -Deep` 通过；`lsp/tests/run.ps1` 13 通过 / 1 跳过（TS tsserver 未 bootstrap）；Code Mode 中 `tools.lsp.servers` 实际可用并列出内置语言服务器。第一次 `verify` 的 `Server lists opencode-lsp` 瞬时失败（`opencode-cli.exe plugin list` 同时运行/启动服务时的竞态），单独重跑即通过，`plugin list` 列出全部 7 个插件。
  - `msys-shell`：`tests/test.ps1` 41 通过；agent shell 实测 `BASH_VERSION=5.3.20(3)-release`、`MSYSTEM=UCRT64`、`CHERE_INVOKING=1`、`gcc` 指向 `/ucrt64/bin/gcc`；`verify.ps1 -Deep` 仅 `Service PROMPT_COMMAND sources BASH_ENV` 失败。原因是本机 `%USERPROFILE%\.config\opencode\service.json` 仍是 2026-12-19 的旧安装（只有 `BASH_ENV` / `MSYSTEM` / `CHERE_INVOKING`），早于 2026-12-26 的 `7c1b284`（为内置终端 PATH 增加 `PROMPT_COMMAND`），不是 2.7.0 的接口变化；2027-01-01 13:37 本会话空闲后已自动重跑 `desktop/windows/plugins/msys-shell/install.ps1` 补齐 `PROMPT_COMMAND`（exit 0），后台服务自动重启重连，随后 `verify.ps1 -Deep` 全 PASS（`Service PROMPT_COMMAND sources BASH_ENV` 通过）。修改服务环境会停止后台服务，OpenCode Desktop 的 sidecar 管理器会自动重新拉起并重连（源码见 `docs/desktop-internals.md`）；安装脚本不再检查 `OPENCODE_TERMINAL`，可以从 OpenCode 内置终端或 shell 工具运行。
- 其余常规自检：`composer-tab-lock`、`enter-newline`、`net-proxy`、`lsp`、`session-overview`、`session-directory` 的 `verify.ps1 -Deep` 均 PASS；`check-public.ps1` 通过。

## CLI / TUI 键位的版本差异

- V1 条目在 `cli-tui/v1/keybinds/`：终端客户端使用 `tui.jsonc`（`https://opencode.ai/tui.json`）和下划线命令 ID（如 `input_submit`、`messages_first`）；条目保留原 gist 文件，安装脚本写入全局 `~/.config/opencode/tui.jsonc`，只适用于 OpenCode V1 TUI。
- V2 条目在 `cli-tui/v2/keybinds/`：终端客户端使用全局 `~/.config/opencode/cli.json`（`https://opencode.ai/v2/cli.json`）和点分命令 ID（如 `input.submit`、`session.first`）。V2 只在缺少 `cli.json` 时迁移一次全局 `tui.json`，不读取也不迁移 `tui.jsonc`；安装脚本写入 `cli.json`。
- V2 模板做了几处适配：`input.newline` 去掉与 `input.submit` 冲突的 `ctrl+return` 并补上 `return`；`session.first` / `session.last` 收窄为 `ctrl+g` / `ctrl+alt+g` 以保留 `Home` / `End` 给输入框；`dialog.select.home` / `dialog.select.end` 在 V2 已是默认值，因此省略；原 gist 的空 `opencode.jsonc` 占位不带入 V2 条目。
- Windows Terminal 的 `User.sendInput.CtrlEnter` 动作用 `sendInput` 发送 CSI-u 序列 `\u001b[13;5u`。V1 保留原 gist 的片段写法作为记录，V2 提供 `windows-terminal.jsonc` 参考片段；两个条目的 `windows-terminal/install.ps1` 都按实际 Windows Terminal 的 `actions` + `keybindings` 格式合并，并备份、支持 `-Uninstall` 恢复。
- 验证状态：这套 CLI 配置方案已在 OpenCode V1 上实际使用过，未发现已知问题；**V2 没有实际使用经验**，V2 条目只是按 V2 文档和 CLI schema 整理的迁移版本，V2 上的命令 ID、按键行为和终端交互均需自行确认。
- 两个条目都包含 `install.ps1`、`verify.ps1` 和 `tests/test.ps1`，测试使用临时目录，不修改真实配置。2026-12-21：隔离测试通过（V1 48 项、V2 45 项），覆盖未安装时 `SKIP`、已安装但配置/动作不完整时 `FAIL`；测试只覆盖配置模板、合并、备份、回滚和自检状态，不等同于 TUI 界面验证，也不能证明 V2 行为正确。
