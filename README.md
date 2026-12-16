# OpenCode Customizations

给 OpenCode Desktop 补上三个原生没有的功能：

- **enter-newline**：让 `Enter` 换行、`Ctrl/Cmd+Enter` 发送。写长 prompt 时不再一按回车就发出去。
- **net-proxy**：在输入框上方加一个代理开关，随时切换「走代理 / 直连 / 不干预」。不用改系统环境变量，也不用重启应用。
- **msys-shell**（Windows）：让 agent 的 shell 工具和内置终端使用 MSYS2 bash，并可一键安装、回滚。

插件可以单独安装，也可以一起装。如果你不用 OpenCode Desktop，这个仓库目前没有你能用的东西。

## 我该装哪个？

| 你的情况 | 装这个 |
| --- | --- |
| 经常写多行 prompt，受够了 `Enter` 直接发送 | `enter-newline` |
| 想让 `Enter` 换行、`Ctrl/Cmd+Enter` 发送 | `enter-newline` |
| 有时需要代理访问模型或网页，有时又不需要 | `net-proxy` |
| 不想为了切代理改系统环境变量、重启 Desktop，或装常驻软件 | `net-proxy` |
| Windows 上想让 agent 用 MSYS2 bash 而不是 PowerShell，并且要求可卸载回滚 | `msys-shell` |

## 安装

要求：

- OpenCode Desktop；
- Windows 自带的 PowerShell 5.1，或 PowerShell 7+（二选一）；
- 不需要 Node/npm，没有构建步骤；
- `net-proxy` 需要一个 HTTP 代理地址，默认是 `http://127.0.0.1:7897`；
- `msys-shell` 仅限 Windows，需要已安装 MSYS2；安装/卸载必须在普通终端里运行，不要在 OpenCode 内置终端或 shell 工具里运行（安装/卸载会重启后台服务）。

在仓库根目录执行：

```powershell
# Enter 换行、Ctrl+Enter 发送
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1

# 输入框上方的代理开关
powershell -File .\desktop\shared\plugins\net-proxy\install.ps1

# Windows：agent shell 和内置终端改用 MSYS2 bash
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1
```

`msys-shell` 找不到 MSYS2 时用 `-BashPath "<msys2>\usr\bin\bash.exe"` 指定位置。装完在 Desktop 窗口按 `Ctrl+R`，或者重启 OpenCode Desktop。

安装脚本会把插件条目合并进 `%USERPROFILE%\.config\opencode\opencode.json`，保留已有配置，并在修改前备份原配置（例如 `opencode.json.bak` 或插件专用的备份文件）。用 PowerShell 7+ 的话，把命令里的 `powershell` 换成 `pwsh` 即可。

> 因为记录的是绝对路径，移动或重命名仓库后需要重新运行对应插件的 `install.ps1`，或直接改写 `opencode.json` 里的旧路径。否则插件列表里可能仍有条目，但功能不会生效；`verify.ps1 -Deep` 会指出不存在的路径。

> 安装和自检脚本目前只在 Windows 上验证过。插件代码本身不依赖操作系统，macOS/Linux 可以手动把插件目录加入 `~/.config/opencode/opencode.json`，但尚未验证。

## enter-newline

OpenCode Desktop 默认是 `Enter` 发送、`Shift+Enter` 换行，而且这个行为写死在输入框里，`opencode.json` 的 `keybinds` 改不了。这个插件把按键改成多数聊天软件的习惯：

| 按键 | 安装后 |
| --- | --- |
| `Enter` | 插入换行 |
| `Shift+Enter` | 插入换行（原本就是这样） |
| `Ctrl+Enter` / `Cmd+Enter` | 发送 / 排队 |
| `Alt+Enter` | 保持原来的「优先排队」 |
| 补全列表打开时的 `Enter` | 仍然选中列表项 |
| 中文输入法组词时的 `Enter` | 仍然确认候选词 |

在输入框之外按这些键没有任何影响。详细行为见 [`enter-newline/README.md`](desktop/shared/plugins/enter-newline/README.md)。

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

## msys-shell

Windows 上让 agent 的 shell 工具和内置终端使用 MSYS2 bash。安装时记录原来的 shell 配置和后台服务环境，卸载时恢复。

```powershell
# 安装（可在普通终端里加 -BashPath 指定 MSYS2 位置）
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1

# 卸载并恢复原状
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -Uninstall
```

详细参数和限制见 [`msys-shell/README.md`](desktop/windows/plugins/msys-shell/README.md)。

## Desktop 升级后

GUI 插件依赖 OpenCode Desktop 的 experimental API 和少量内部 DOM 标记（`msys-shell` 依赖服务端 shell 工具 hook）。Desktop 升级后如果功能恢复默认、代理胶囊消失，或 `msys-shell` 不再生效，跑一次自检：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\net-proxy\verify.ps1 -Deep
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1 -Deep
```

全部 `PASS` 说明当前版本仍然兼容。插件失效时只会失去对应功能，不会让 Desktop 无法启动。`enter-newline` 有浏览器行为测试，`msys-shell` 的安装/回滚逻辑有不触碰真实配置的独立测试：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\tests\test.ps1
powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
```

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1 -Uninstall
powershell -File .\desktop\shared\plugins\net-proxy\install.ps1 -Uninstall
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -Uninstall
```

然后按 `Ctrl+R` 或重启 Desktop。`msys-shell` 会按安装时保存的快照恢复之前的 `shell` 和服务环境。

## 仓库结构

```
desktop/shared/plugins/enter-newline/   插件本体、安装、自检、行为测试
desktop/shared/plugins/net-proxy/       插件本体、安装、自检、命令行开关
desktop/windows/plugins/msys-shell/     Windows MSYS2 shell 插件、安装/回滚、自检
docs/                                   兼容性判定和 Desktop 内部结构笔记
```

每个插件目录都是自包含的，安装、自检和文档都在里面。兼容性怎么判断、内部依赖了哪些结构，见 [`docs/compatibility.md`](docs/compatibility.md) 和 [`docs/desktop-internals.md`](docs/desktop-internals.md)。

要新增或修改条目，见 [`docs/maintenance.md`](docs/maintenance.md)。

## License

MIT，见 [LICENSE](LICENSE)。
