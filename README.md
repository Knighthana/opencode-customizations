# OpenCode Customizations

给 OpenCode Desktop 补上几个原生没有的功能，并提供 OpenCode CLI / TUI 的键位定制：

- **enter-newline**：让 `Enter` 换行（可改键）；Desktop 2.6.1 / 2.6.3 可直接使用。2.6.5+（含 2.6.7 / 2.7.0）推荐保持本插件负责 `Enter`、解除 `prompt.submit` 绑定并让原生 `prompt.newline` 保留默认 `Shift+Enter`，即可同时保留两种换行键；只想要 `Enter` 时也可改用原生-only（`prompt.newline = Enter` 并卸载插件，但会失去 `Shift+Enter`）。见[下文](#enter-newline)。插话 / 排队由原生 `Ctrl/Cmd+Enter`、`Alt+Enter` 配合“后续消息行为”设置完成。
- **composer-tab-lock**：在主输入框里吞掉 `Tab` / `Shift+Tab`，误触时焦点不会再跳出输入框；补全弹层打开时仍优先由输入框处理 `Tab`。
- **net-proxy**：在输入框上方加一个代理开关，随时切换「走代理 / 直连 / 不干预」。不用改系统环境变量，也不用重启应用。
- **opencode-lsp**：给 OpenCode V2 补回 LSP 工具和编辑后自动诊断。V2 会保留 `lsp` 配置，但默认不运行语言服务器。插件本身也默认关闭，需要显式开启。
- **session-overview**：在窗口左上角恢复「任务全览」图标和界面，在一个列表里搜索、打开、切换、改名、归档或删除全部会话（快捷键 `Alt+Home`）。仅 Desktop 2.6.1 推荐安装；2.6.3 起原生 Home 已回归，改为可选安装、推荐不安装。
- **session-directory**：在会话标题栏加「更改目录」按钮（快捷键 `Ctrl+Shift+D`），通过原生目录选择器和 `/api/session/:id/move` 把当前会话移动到另一个目录；原项目目录消失时也能用。
- **msys-shell**（Windows）：让 agent 的 shell 工具和命令插值使用 MSYS2 bash（Desktop 2.6.3+ 的内置持久终端也跟随配置 `shell`），并可一键安装、回滚。

**CLI / TUI 键位：**

- **[cli-tui/v1/keybinds](cli-tui/v1/keybinds/README.md)**：OpenCode V1 TUI 的个人键位（原 gist 的 `tui.jsonc`、Windows Terminal 动作、安装/自检/测试）；这套方案已在 V1 上实际使用，未发现问题。
- **[cli-tui/v2/keybinds](cli-tui/v2/keybinds/README.md)**：按 V2 文档整理的 `cli.json` 迁移条目、Windows Terminal 动作、安装/自检/测试和 V1→V2 差异对照；**V2 尚未实际使用验证**。

各插件可以单独安装；具体安装建议按 Desktop 版本见下表。OpenCode Desktop 2.6.1 起，窗口端插件（`enter-newline`、`composer-tab-lock`、`net-proxy`、`session-overview`、`session-directory`）使用 Rune / Psychoscript 插件运行时（`plugin.toml` + `init.js`），旧的 Electron `gui-experimental.cjs` 不再加载；`opencode-lsp` 和 `msys-shell` 是服务端 TypeScript 插件，仍继续兼容。`cli-tui/` 下的 V1 / V2 键位分别对应两个版本的 CLI / TUI，不操作 Desktop 配置；如果你不用 OpenCode Desktop，可以使用 [`cli-tui/`](cli-tui/README.md)。

## 版本与里程碑

不同 OpenCode Desktop 版本对应的插件组合不同，先按你的 Desktop 版本选择：

| Tag | OpenCode Desktop | 安装建议 |
| --- | --- | --- |
| `2.5.1-v0.1.0` | 2.5.1（Electron，最后一个 2.5.x） | `enter-newline`、`net-proxy`、`opencode-lsp`、`msys-shell` |
| `2.6.1-v0.2.0` | 2.6.1（Rune / Psychoscript） | 六个插件全部安装并启用；`session-overview` 默认开启（2.6.1 没有原生 Home） |
| `2.6.3-v0.3.0` | 2.6.3（Rune / Psychoscript） | 推荐 `enter-newline`、`net-proxy`、`opencode-lsp`、`session-directory`、`msys-shell`；`session-overview` 为**可选安装、推荐不安装**（原生 Home 与 `Alt+Home` 已回归）；已安装请在 `Settings > Extensions > Plugins` 禁用 `Session Overview` |
| 2.6.7 复核（2026-12-25，尚未打 tag） | 2.6.7（Rune / Psychoscript） | 推荐 `enter-newline`（负责 `Enter`，同时原生 `prompt.newline` 保留默认 `Shift+Enter`）、`composer-tab-lock`（只覆盖主输入框）、`net-proxy`、`opencode-lsp`、`session-directory`、`msys-shell`；`prompt.submit` 需解除绑定；`session-overview` 为**可选安装、推荐不安装** |
| 2.7.0 复核（2027-01-01，尚未打 tag） | 2.7.0（Rune / Psychoscript） | 与 2.6.7 相同：`enter-newline`（插件负责 `Enter`，原生 `prompt.newline` 保留 `Shift+Enter`，解除 `prompt.submit`）、`composer-tab-lock`、`net-proxy` 2.1.0+、`opencode-lsp`、`session-directory`、`msys-shell`；contract 仍为 1.23，未发现新的插件不兼容；`session-overview` 仍为**可选安装、推荐不安装** |

**Desktop 2.6.5+（含 2.6.7 / 2.7.0，已实测）**：推荐 `enter-newline`（负责 `Enter`；解除 `prompt.submit` 绑定，原生 `prompt.newline` 保留默认 `Shift+Enter`）、`composer-tab-lock`（只防止主输入框误触 `Tab` 跳走焦点）、`net-proxy` 2.1.0+、`opencode-lsp`、`session-directory`、`msys-shell`；只想要 `Enter` 换行时可用原生-only（`prompt.newline = Enter` + 卸载/禁用插件，失去 `Shift+Enter`）；`Alt+Enter` 原生的 `prompt.submit.first` 是插到队列最前而非队尾；`session-overview` 仍为**可选安装、推荐不安装**（2.6.7 / 2.7.0 上已安装时能打开任务全览面板，但会覆盖原生 Home 图标并占用 `Alt+Home`）。

`cli-tui/` 下的 V1 / V2 键位按 CLI / TUI 版本分别维护，不参与 Desktop 插件里程碑分配。

## 我该装哪个？

| 你的情况 | 装这个 |
| --- | --- |
| 经常写多行 prompt，受够了 `Enter` 直接发送 | `enter-newline`（2.6.1 / 2.6.3 默认可用；2.6.5+ 需解除 `prompt.submit` 绑定并让原生 `prompt.newline` 保持默认 `Shift+Enter`，见[配置](#enter-newline)） |
| 打字时误触 `Tab` / `Shift+Tab` 导致焦点离开主输入框 | `composer-tab-lock` |
| 想让 `Enter` 和 `Shift+Enter` 都换行、`Ctrl/Cmd+Enter` 插话发送 | `enter-newline` + 原生 `prompt.newline` 保留 `Shift+Enter`（2.6.5+ 需按配置表解除 `prompt.submit`；不要清空或覆盖 `prompt.newline`） |
| 只想要 `Enter` 换行，不需要 `Shift+Enter` | Desktop 2.6.1 / 2.6.3 用 `enter-newline`；2.6.5+ 可原生-only：卸载/禁用插件，在 `Settings > Shortcuts > 提示` 把原生 **Insert newline** 录为 `Enter`，冲突时 Replace（解绑 `prompt.submit`） |
| 有时需要代理访问模型或网页，有时又不需要 | `net-proxy` |
| 不想为了切代理改系统环境变量、重启 Desktop，或装常驻软件 | `net-proxy` |
| 用 V2，希望 agent 能查诊断、hover、定义、引用、符号 | `opencode-lsp` |
| 想要编辑器里的红波浪线、补全和跳转面板 | 这个仓库没有，需要 IDE |
| 想在窗口左上角集中搜索、打开、改名、归档或删除全部会话（仅 Desktop 2.6.1） | `session-overview`（2.6.3 起原生 Home 已回归，不推荐安装） |
| 原项目目录被删除或移动后，想把当前会话换到另一个目录 | `session-directory` |
| Windows 上想让 agent 用 MSYS2 bash 而不是 PowerShell，并且要求可卸载回滚 | `msys-shell` |

CLI / TUI 的键位不在上面的 Desktop 安装表里：旧版 OpenCode 用 `cli-tui/v1/keybinds`，OpenCode V2 用 `cli-tui/v2/keybinds`，详见 [`cli-tui/README.md`](cli-tui/README.md)。

## 安装

要求：

- OpenCode Desktop；
- Windows 自带的 PowerShell 5.1，或 PowerShell 7+（二选一）；
- 不需要 Node/npm，没有构建步骤；
- `net-proxy` 需要一个 HTTP 代理地址，默认是 `http://127.0.0.1:7897`；
- `opencode-lsp` 的 npm 语言服务器会通过 OpenCode 自带的 Bun 按需下载，Go/Rust/C/C++ 等原生服务器需要系统里已有对应工具链；插件默认关闭，需要在全局配置里加 `"lsp": true` 才启用；
- `msys-shell` 仅限 Windows，需要已安装 MSYS2；安装/卸载可以从普通终端或 OpenCode 内置终端 / shell 工具运行（修改服务环境会重启后台服务，Desktop 会自动重新连接；当前命令若随服务一起被终止，改用普通终端重跑即可）；
- `cli-tui/v1/keybinds` 只适用于 OpenCode V1 CLI / TUI，这套方案已在 V1 上实际使用过；`cli-tui/v2/keybinds` 只适用于 OpenCode V2 CLI / TUI，按 V2 文档与 schema 整理但尚未在 V2 上验证，两者不能混用；Windows Terminal 动作是可选脚本，且对 Windows Terminal 全局生效。

在仓库根目录执行：

```powershell
# Enter 换行（2.6.5+ 配合解除 prompt.submit 绑定、原生 prompt.newline 保留 Shift+Enter；只想要 Enter 时也可改用原生-only；插话/排队由原生快捷键和“后续消息行为”设置决定）
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1

# 输入框里吞掉 Tab / Shift+Tab，保持焦点（补全弹层仍优先响应 Tab）
powershell -File .\desktop\shared\plugins\composer-tab-lock\install.ps1

# 输入框上方的代理开关
powershell -File .\desktop\shared\plugins\net-proxy\install.ps1

# V2 的 LSP 工具与编辑后自动诊断
powershell -File .\desktop\shared\plugins\lsp\install.ps1

# 左上角「任务全览」图标和全部会话管理界面（仅 Desktop 2.6.1 推荐；2.6.3 起可选、推荐不装）
powershell -File .\desktop\shared\plugins\session-overview\install.ps1

# 会话标题栏「更改目录」按钮
powershell -File .\desktop\shared\plugins\session-directory\install.ps1

# Windows：agent shell / 命令插值改用 MSYS2 bash（2.6.3+ 内置持久终端也跟随）
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1
```

`msys-shell` 找不到 MSYS2 时用 `-BashPath "<msys2>\usr\bin\bash.exe"` 指定位置。装完运行 `opencode-cli.exe reload` 让服务端重读配置；窗口端插件在 `Settings > Extensions > Plugins` 里确认信任/启用，已列出的插件可点该行的「重新加载」，新装插件若没有自动出现就重启 OpenCode Desktop。用 PowerShell 7+ 的话，把命令里的 `powershell` 换成 `pwsh` 即可。`Ctrl+R` 在 Desktop 2.6.x 是重命名当前会话（`session.rename`），不是重载。

CLI / TUI 键位按版本单独安装（不要混用 V1 与 V2）：

```powershell
# OpenCode V1 TUI：写入全局 tui.jsonc
powershell -File .\cli-tui\v1\keybinds\install.ps1

# OpenCode V2 TUI：写入全局 cli.json
powershell -File .\cli-tui\v2\keybinds\install.ps1

# 可选：Windows Terminal 的 Ctrl+Enter 动作（各自版本目录下）
powershell -File .\cli-tui\v1\keybinds\windows-terminal\install.ps1
powershell -File .\cli-tui\v2\keybinds\windows-terminal\install.ps1
```

CLI / TUI 安装脚本只合并各自模板里的受管键位，保留其他设置，第一次修改前备份，并支持 `-Uninstall`；它们不会改动 Desktop 的 `opencode.json(c)`。

OpenCode Desktop 2.6.1+ 的窗口端 Psychoscript 插件（`enter-newline`、`composer-tab-lock`、`net-proxy`、`session-overview`、`session-directory`）带能力声明，首次加载或插件文件改变后需要在 `Settings > Extensions > Plugins` 里点开开关并确认「启用」。需要 `server-write` 的插件（`net-proxy`、`session-overview`、`session-directory`）会明确列出该能力。

安装脚本会把插件条目合并进 `%USERPROFILE%\.config\opencode\opencode.json`，保留已有配置，并在修改前备份原配置（例如 `opencode.json.bak` 或插件专用的备份文件）。

> 因为记录的是绝对路径，移动或重命名仓库后需要重新运行对应插件的 `install.ps1`，或直接改写 `opencode.json` 里的旧路径。否则插件列表里可能仍有条目，但功能不会生效；`verify.ps1 -Deep` 会指出不存在的路径。

> 安装和自检脚本目前只在 Windows 上验证过。插件代码本身不依赖操作系统，macOS/Linux 可以手动把插件目录加入 `~/.config/opencode/opencode.json`，但尚未验证。

## enter-newline

插件提供一个可改键的「插入换行」命令，默认把 `Enter` 变成换行。

**Desktop 2.6.5+（含 2.6.7 / 2.7.0，已实测）推荐：插件负责 `Enter`，原生负责 `Shift+Enter`。**
2.6.5 在 `Settings > Shortcuts > 提示` 开放了原生 `prompt.newline`（Insert newline）等五个
prompt 动作；2.6.7 在输入框里先分发原生 prompt 快捷键、再分发插件命令，所以默认占用
`Enter` 的 `prompt.submit`（Send prompt）会抢占插件命令。按下面的方式配置即可同时保留
`Enter` 和 `Shift+Enter` 换行：

1. 在 `Settings > Shortcuts > 提示` 找到 **Send prompt**（`prompt.submit`），点右侧的
   「解除绑定」清掉它的 `Enter`；不要把 `prompt.submit` 改到 `Mod+Enter`（默认
   `prompt.submit.alternate` 占用 `Mod+Enter` / `Mod+Shift+Enter` 且分发顺序更靠前，
   `Mod+Enter` 仍会命中 `alternate`）；
2. 保留原生 **Insert newline**（`prompt.newline`）默认的 `Shift+Enter`。不要在 Settings
   里把它录成 `Enter`：录制新键会替换整个绑定（行右侧的 `+` 只是追加下一段形成多段序列，
   不是并列快捷键），`Shift+Enter` 会失效；
3. 保持 `enter-newline` 启用。它的「插入换行」默认绑定 `Enter`，在 `prompt.submit` 不再
   占用 `Enter` 后正常触发；
4. 保留默认 `Ctrl+Enter`（`prompt.submit.alternate`，与“后续消息行为”相反，Queue 时运行中
   即插话引导）和 `Alt+Shift+Enter`（`prompt.submit.inPlace`，Windows/Linux 原地提交）；
5. `Alt+Enter` 的原生默认 `prompt.submit.first`（“排到最前”）会插到队列**最前**，不是
   队尾。若希望 `Alt+Enter` 运行中追加队尾：保持“后续消息行为 = 加入队列（Queue）”，
   解除 `prompt.submit.first` 绑定，再把 `prompt.submit` 录成 `Alt+Enter`（随设置生效；
   改成引导时会随之变成插话引导，2.6.7 没有无条件的始终 Queue 且队尾的原生动作）。

**原生-only 备选：** 只想要 `Enter` 换行、不需要 `Shift+Enter` 时，可以卸载或禁用
`enter-newline`（`install.ps1 -Uninstall` 或插件开关），并在 `Settings > Shortcuts > 提示`
把原生 **Insert newline** 录制为 `Enter`；冲突提示（`Send prompt` 与插件「插入换行」）
选择 **Replace**。结果是 `prompt.newline = "enter"`、`prompt.submit = "none"`，实测
`Enter` 换行、`Ctrl+Enter` 发送正常，但 `Shift+Enter` 不再换行（插件卸载前残留的
`"enter-newline.newline":"none"` 可在卸载后点「重置为默认值」再重新录制清除）。2.6.7
本机还按该方案实测过，最终 keybinds 为 `{"prompt.newline":"enter","prompt.submit":"none"}`。

以下仅适用于 **Desktop 2.6.1 / 2.6.3**。

| 按键 | 安装后 |
| --- | --- |
| `Enter` | 插入换行（插件命令，可在 `Settings > Shortcuts > 提示` 改键或解除绑定） |
| `Shift+Enter` | 原生换行（不变） |
| 补全列表打开时的 `Enter` | 仍然选中列表项 |
| 中文输入法组词时的 `Enter` | 仍然确认候选词 |

**Desktop 2.6.1 / 2.6.3 上如何配置插话 / 排队：** 2.6.1 / 2.6.3 的插件 API 只允许内置插件执行内置提交命令，也没有按指定方式提交草稿的接口，所以 2.4.0 不再提供独立的插话 / 排队 / 跟随系统命令；这些由 Desktop 原生按键完成（两版规则一致）：

- 原生 `Ctrl/Cmd+Enter` 使用与 `Settings > General > 后续消息行为` **相反**的投递；
- 原生 `Alt+Enter` 运行中**始终加入队列**；
- 原生 `Alt+Shift+Enter`（Windows/Linux）按默认投递提交但不把已上滚的时间线拉回底部；
- 发送按钮等默认提交按“后续消息行为”投递。

| 你想要的 | 设置 |
| --- | --- |
| `Enter` 换行、`Ctrl+Enter` 运行中插话引导、`Alt+Enter` 加入队列 | 把“后续消息行为”设为**加入队列（Queue）**（默认发送按钮此时也会排队） |
| `Enter` 换行、`Ctrl+Enter` 加入队列，保留发送按钮引导 | 把“后续消息行为”设为**引导（Steer）** |
| `Enter` 作为原生发送键、`Ctrl+Enter` 排队 | 设为**引导（Steer）**，并解除「插入换行」的 `Enter` 绑定或禁用插件 |
| 自定义插话 / 排队键位，或让 `Alt+Enter` 插话引导 | 2.6.1 / 2.6.3 暂不支持，需等待上游提交 API |

详细说明、2.6.5+ 混合/原生-only 配置步骤、按键改法和限制见 [`enter-newline/README.md`](desktop/shared/plugins/enter-newline/README.md)。

## composer-tab-lock

Desktop 2.6.x 的输入框在补全弹层没打开时会把 `Tab` / `Shift+Tab` 交给 Rune 默认焦点遍历，误触后焦点离开输入框。原生 `Settings > Shortcuts` 没有可绑定的空动作或禁用开关，所以本插件注册一个可编辑、隐藏的插件命令，默认绑定 `tab, shift+tab`，仅在主输入框聚焦时返回 `true` 吞掉按键；补全弹层打开时 `Tab` 仍优先用于选择补全项。命令可在 `Settings > Shortcuts > 提示` 搜索「保持输入框焦点」改键或解绑。**限制：目前只覆盖主输入框，设置搜索、重命名、引用/评论浮层等独立编辑框的 `Tab` 行为不变。**详见 [`composer-tab-lock/README.md`](desktop/shared/plugins/composer-tab-lock/README.md)。

## net-proxy

OpenCode Desktop 的模型请求、WebFetch、WebSearch 都发在同一个服务进程里。这个插件直接管理该进程的 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY`，所以切换不需要重启，也不需要中间人证书。

安装后输入框上方会出现一个胶囊：

| 胶囊显示 | 含义 |
| --- | --- |
| `代理: 自动` | 不干预，沿用进程原本继承的环境 |
| `代理: 开` | 已强制走代理（绿色） |
| `代理: 关` | 已强制直连 |
| `代理: 中断·直连` | 想走代理，但上游连不上，已按直连运行（红色） |

点开胶囊即可切换，也可以用 `/proxy on|off|auto` 或 `Ctrl/Cmd+Shift+P`。改上游地址（比如你的代理不在默认端口）：

```powershell
.\desktop\shared\plugins\net-proxy\net-proxy.cmd upstream http://127.0.0.1:1080
```

它不会修改系统或用户级环境变量，没有守护进程、监听端口或开机启动项。切换约 1 秒内对新请求生效；Desktop 没开时修改也可以，下次启动会直接应用。

注意两点：

- `自动` 是「不管理」，不等于直连；进程里原本继承的代理变量会继续生效。
- 代理变量作用于服务进程的 `fetch`。使用 WebSocket transport 的 provider 可能不读取这些变量；切换也不会迁移正在流式输出的响应。

完整说明见 [`net-proxy/README.md`](desktop/shared/plugins/net-proxy/README.md)。

## opencode-lsp

给 OpenCode V2 的 agent 补回 LSP 工具和编辑后自动诊断。插件默认关闭，确认信任当前项目和配置后，在全局配置里加 `"lsp": true` 启用。它恢复的是 agent 侧的能力，不提供 Desktop 编辑器的红波浪线、补全或跳转面板。

完整说明、启用方式和已知限制见 [`lsp/README.md`](desktop/shared/plugins/lsp/README.md)。

## session-overview

在窗口左上角恢复「任务全览」入口：点击图标或按 `Alt+Home`，在一个面板里搜索、打开、改名、归档或删除全部会话。

仅 Desktop 2.6.1 推荐安装；2.6.3 起原生 Home 已回归，改为可选安装、推荐不安装，已安装请在 `Settings > Extensions > Plugins` 禁用 `Session Overview`。完整说明和界面限制见 [`session-overview/README.md`](desktop/shared/plugins/session-overview/README.md)。

## session-directory

在会话标题栏加「更改目录」按钮，也可以按 `Ctrl+Shift+D`，通过系统目录选择器把当前会话移动到新目录；原项目目录消失后也能用。

完整说明和限制见 [`session-directory/README.md`](desktop/shared/plugins/session-directory/README.md)。

## msys-shell

Windows 上让 agent 的 shell 工具和命令插值使用 MSYS2 bash；Desktop 2.6.3+ 的内置持久终端也会跟随全局 `shell` 配置（2.6.1 的持久终端处理器尚未读取该配置）。2.6.7 上 `opencode-pty` 启动内置终端时不带 `-l` 且会用注册表环境覆盖服务 `PATH`，`msys-shell` 通过服务环境 `PROMPT_COMMAND` 在首个提示符前 source `bash-env.sh` 补齐工具链 PATH，不改 MSYS2 或用户 rc/profile。安装时记录原来的 shell 配置和后台服务环境，卸载时恢复。

详细参数和限制见 [`msys-shell/README.md`](desktop/windows/plugins/msys-shell/README.md)。

## CLI / TUI 键位

V1 和 V2 的终端客户端配置是两套体系，按版本分别安装。这套 CLI 配置方案只在 OpenCode V1 上实际使用过，未发现问题；V2 条目是按 V2 文档和 CLI schema 整理的迁移版本，**V2 的实际使用情况尚未验证**。

| 条目 | 版本 | 写入的全局配置 | 验证状态 | 说明 |
| --- | --- | --- | --- | --- |
| [`cli-tui/v1/keybinds`](cli-tui/v1/keybinds/README.md) | V1 | `~/.config/opencode/tui.jsonc` | 已实际使用 | 原 gist 的 `tui.jsonc`、Windows Terminal 动作与安装/自检/测试 |
| [`cli-tui/v2/keybinds`](cli-tui/v2/keybinds/README.md) | V2 | `~/.config/opencode/cli.json` | 未实际验证 | V2 点分命令 ID、`input.newline` 冲突修复、V1→V2 差异与安装/自检/测试 |

两者的 Windows Terminal 动作脚本分别位于各自 `windows-terminal/` 下，把 `ctrl+enter` 映射为 `sendInput` 序列 `\u001b[13;5u`；该动作是 Windows Terminal 全局设置，不需要时可以不运行。

## Desktop 升级后

插件依赖 OpenCode Desktop 的 Psychoscript / 服务端插件 API（不同版本的内部接口可能变化）。Desktop 升级后如果功能恢复默认、代理胶囊消失，或某个插件不再生效，跑一次自检：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\net-proxy\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\lsp\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\session-overview\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\session-directory\verify.ps1 -Deep
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1 -Deep

powershell -File .\cli-tui\v1\keybinds\verify.ps1 -Deep
powershell -File .\cli-tui\v2\keybinds\verify.ps1 -Deep
powershell -File .\cli-tui\v1\keybinds\windows-terminal\verify.ps1
powershell -File .\cli-tui\v2\keybinds\windows-terminal\verify.ps1
```

全部 `PASS` 说明文件和配置完整，不代表所有插件都推荐启用：`session-overview` 在 Desktop 2.6.3+ 上仍能加载，但推荐在 `Settings > Extensions > Plugins` 禁用；`enter-newline` 在 Desktop 2.6.5+ 上按上面的推荐混合方案保持启用（解除 `prompt.submit` 绑定、原生 `prompt.newline` 保留 `Shift+Enter`），只有选择原生-only 方案时才卸载/禁用（之后它的 `verify.ps1 -Deep` 会因配置不再指向本插件而失败，属预期）。插件失效时只会失去对应功能，不会让 Desktop 无法启动。旧的无头浏览器测试只适用于 Electron 版本，在 Rune 版本会提示 `Skipped` 并跳过；OpenCode Desktop 2.6.1 的 Rune 版本改用 `verify.ps1 -Deep` 和实际界面验证；`opencode-lsp` 仍有协议和真实语言服务器的测试，`msys-shell` 有安装/回滚隔离测试。行为测试和更多排查步骤见各插件自己的 README 和 [`docs/compatibility.md`](docs/compatibility.md)。

```powershell
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1
powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
powershell -File .\cli-tui\v1\keybinds\tests\test.ps1
powershell -File .\cli-tui\v2\keybinds\tests\test.ps1
```

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\net-proxy\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\lsp\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\session-overview\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\session-directory\install.ps1 -Uninstall
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -Uninstall

powershell -File .\cli-tui\v1\keybinds\install.ps1 -Uninstall
powershell -File .\cli-tui\v2\keybinds\install.ps1 -Uninstall
powershell -File .\cli-tui\v1\keybinds\windows-terminal\install.ps1 -Uninstall
powershell -File .\cli-tui\v2\keybinds\windows-terminal\install.ps1 -Uninstall
```

然后运行 `opencode-cli.exe reload` 或重启 Desktop。`msys-shell` 会按安装时保存的快照恢复之前的 `shell` 和服务环境；CLI / TUI 条目按各自快照恢复受管键位和 Windows Terminal 动作。

每个条目目录都是自包含的，安装、自检和文档都在里面。兼容性怎么判断、内部依赖了哪些结构，见 [`docs/compatibility.md`](docs/compatibility.md) 和 [`docs/desktop-internals.md`](docs/desktop-internals.md)。

功能需求基线见 [`docs/requirements.md`](docs/requirements.md)。要新增或修改条目，见 [`docs/maintenance.md`](docs/maintenance.md)。

## License

MIT，见 [LICENSE](LICENSE)。
