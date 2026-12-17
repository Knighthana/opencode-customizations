# OpenCode Customizations

给 OpenCode Desktop 补上几个原生没有的功能：

- **enter-newline**：让 `Enter` 换行、`Ctrl/Cmd+Enter` 插话、`Alt+Enter` 加入队列；四个功能都能在系统快捷键页自由改键。
- **net-proxy**：在输入框上方加一个代理开关，随时切换「走代理 / 直连 / 不干预」。不用改系统环境变量，也不用重启应用。
- **opencode-lsp**：给 OpenCode V2 补回 LSP 工具和编辑后自动诊断。V2 会保留 `lsp` 配置，但默认不运行语言服务器。插件本身也默认关闭，需要显式开启。
- **session-overview**：在窗口左上角恢复「任务全览」图标和界面，在一个列表里搜索、打开、切换、改名、归档或删除全部会话（快捷键 `Alt+Home`）。
- **session-directory**：在会话标题栏加「更改目录」按钮（快捷键 `Ctrl+Shift+D`），通过原生目录选择器和 `/api/session/:id/move` 把当前会话移动到另一个目录；原项目目录消失时也能用。

五个插件可以单独安装，也可以一起装。OpenCode Desktop 2.6.1 起使用 Rune / Psychoscript 插件运行时（`plugin.toml` + `init.js`），旧的 Electron `gui-experimental.cjs` 不再加载。如果你不用 OpenCode Desktop，这个仓库目前没有你能用的东西。

## 我该装哪个？

| 你的情况 | 装这个 |
| --- | --- |
| 经常写多行 prompt，受够了 `Enter` 直接发送 | `enter-newline` |
| 想让 `Enter` 换行、`Ctrl/Cmd+Enter` 发送 | `enter-newline` |
| 有时需要代理访问模型或网页，有时又不需要 | `net-proxy` |
| 不想为了切代理改系统环境变量、重启 Desktop，或装常驻软件 | `net-proxy` |
| 用 V2，希望 agent 能查诊断、hover、定义、引用、符号 | `opencode-lsp` |
| 想要编辑器里的红波浪线、补全和跳转面板 | 这个仓库没有，需要 IDE |

## 安装

要求：

- OpenCode Desktop；
- Windows 自带的 PowerShell 5.1，或 PowerShell 7+（二选一）；
- 不需要 Node/npm，没有构建步骤；
- `net-proxy` 需要一个 HTTP 代理地址，默认是 `http://127.0.0.1:7897`；
- `opencode-lsp` 的 npm 语言服务器会通过 OpenCode 自带的 Bun 按需下载，Go/Rust/C/C++ 等原生服务器需要系统里已有对应工具链；插件默认关闭，需要在全局配置里加 `"lsp": true` 才启用。

在仓库根目录执行：

```powershell
# Enter 换行、Ctrl+Enter 发送
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1

# 输入框上方的代理开关
powershell -File .\desktop\shared\plugins\net-proxy\install.ps1

# V2 的 LSP 工具与编辑后自动诊断
powershell -File .\desktop\shared\plugins\lsp\install.ps1

# 左上角「任务全览」图标和全部会话管理界面
powershell -File .\desktop\shared\plugins\session-overview\install.ps1

# 会话标题栏「更改目录」按钮
powershell -File .\desktop\shared\plugins\session-directory\install.ps1
```

装完在 Desktop 窗口按 `Ctrl+R`，或者重启 OpenCode Desktop。用 PowerShell 7+ 的话，把命令里的 `powershell` 换成 `pwsh` 即可。

OpenCode Desktop 2.6.1+ 的 Psychoscript 插件带能力声明，首次加载或插件文件改变后需要在 `Settings > Extensions > Plugins` 里点开开关并确认「启用」。需要 `server-write` 的插件（`net-proxy`、`session-overview`、`session-directory`）会明确列出该能力。

安装脚本会把插件目录的绝对路径合并进 `%USERPROFILE%\.config\opencode\opencode.json`，保留已有配置，并在第一次修改前备份为 `opencode.json.bak`。

> 因为记录的是绝对路径，移动或重命名仓库后需要重新运行对应插件的 `install.ps1`，或直接改写 `opencode.json` 里的旧路径。否则插件列表里可能仍有条目，但功能不会生效；`verify.ps1 -Deep` 会指出不存在的路径。

> 安装和自检脚本目前只在 Windows 上验证过。插件代码本身不依赖操作系统，macOS/Linux 可以手动把插件目录加入 `~/.config/opencode/opencode.json`，但尚未验证。

## enter-newline

OpenCode Desktop 默认是 `Enter` 发送、`Shift+Enter` 换行，而且这个行为写死在输入框里，`opencode.json` 的 `keybinds` 改不了。这个插件把按键改成多数聊天软件的习惯：

| 按键 | 安装后 |
| --- | --- |
| `Enter` | 插入换行（默认） |
| `Shift+Enter` | 插入换行（原生，不变） |
| `Ctrl+Enter` / `Cmd+Enter` | 插话发送，引导当前轮次（默认） |
| `Alt+Enter` | 加入队列发送（默认） |
| 补全列表打开时的 `Enter` | 仍然选中列表项 |
| 中文输入法组词时的 `Enter` | 仍然确认候选词 |

四个功能（插入换行、插话发送、加入队列发送、跟随系统设置发送）都能在 `Settings > Shortcuts > 提示` 里换键或解除绑定。在输入框之外按这些键没有任何影响。详细行为见 [`enter-newline/README.md`](desktop/shared/plugins/enter-newline/README.md)。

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

OpenCode V2 的迁移文档明确说明：V2 接受并保留 `lsp` 配置，但不会运行语言服务器、不暴露 LSP 工具、也不产生 LSP 诊断。这个插件在 V2 的插件运行时里启动服务器，并向 agent 暴露：

- `lsp_diagnostics`、`lsp_workspace_diagnostics`
- `lsp_hover`、`lsp_definition`、`lsp_references`
- `lsp_symbols`、`lsp_rename`、`lsp_code_actions`
- `lsp_servers`、`lsp_config`、`lsp_restart`

`edit` / `write` / `patch` 成功后，它还会把 error/warning 诊断附加到工具结果，方便 agent 立刻修正。

它恢复的是 **agent 侧** 的 LSP 能力，不是 Desktop 编辑器的红波浪线、补全或跳转面板。语言服务器本身不内置：npm 上的服务器会通过 OpenCode 自带的 Bun 按需下载；Go、Rust、C/C++ 等原生服务器需要系统里已有对应工具链。

安装：

```powershell
powershell -File .\desktop\shared\plugins\lsp\install.ps1
```

LSP 服务器是可执行程序，可能被用来执行恶意代码，所以插件**默认关闭**。确认信任当前项目和配置后，在全局配置里显式打开：

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "lsp": true
}
```

关闭用 `"lsp": false`。项目级 `lsp` 字段默认不能开启 LSP 或注入服务器命令；需要显式设置 `allowProjectConfig: true`。

自检和测试：

```powershell
powershell -File .\desktop\shared\plugins\lsp\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1
```

完整说明、配置项和已知限制见 [`lsp/README.md`](desktop/shared/plugins/lsp/README.md)。

## Desktop 升级后

插件依赖 OpenCode Desktop 的 experimental GUI API 和少量内部 DOM 标记。Desktop 升级后如果功能恢复默认，或者代理胶囊消失，跑一次自检：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\net-proxy\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\lsp\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\session-overview\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\session-directory\verify.ps1 -Deep
```

全部 `PASS` 说明当前版本仍然兼容。插件失效时只会失去对应功能，不会让 Desktop 无法启动。旧的无头浏览器测试针对 Electron DOM 版本，OpenCode Desktop 2.6.1 的 Rune 版本改用 `verify.ps1 -Deep` 和实际界面验证；`opencode-lsp` 仍有协议和真实语言服务器的测试：

```powershell
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1
```

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\net-proxy\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\lsp\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\session-overview\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\session-directory\install.ps1 -Uninstall
```

然后按 `Ctrl+R` 或重启 Desktop。

每个插件目录都是自包含的，安装、自检和文档都在里面。兼容性怎么判断、内部依赖了哪些结构，见 [`docs/compatibility.md`](docs/compatibility.md) 和 [`docs/desktop-internals.md`](docs/desktop-internals.md)。

功能需求基线见 [`docs/requirements.md`](docs/requirements.md)。要新增或修改条目，见 [`docs/maintenance.md`](docs/maintenance.md)。

## License

MIT，见 [LICENSE](LICENSE)。
