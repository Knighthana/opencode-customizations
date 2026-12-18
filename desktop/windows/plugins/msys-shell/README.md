# msys-shell

让 OpenCode Desktop 在 Windows 上使用 MSYS2 bash：agent 的 shell 工具、命令里的 shell 插值和内置终端都走 MSYS2，不再让模型用 PowerShell 语法反复试错。

## 它做什么

- agent 的 shell 命令在 MSYS2 bash 里执行，并使用所选 `MSYSTEM` 的工具链（默认 UCRT64）。
- 给模型提示当前 shell 是 bash，应使用 POSIX/bash 语法；需要 Windows 原生工具时仍可在 bash 里调用 `reg.exe`、`sc.exe`、`powershell.exe` 等。
- 同时把内置终端的 shell 切到 MSYS2 bash。
- 不改 `app.asar`，不写系统或用户级环境变量，也没有常驻守护进程或端口。

## 要求

- Windows + OpenCode Desktop 2.5.1（Electron）或 2.6.1+（Rune）；脚本同时识别两种安装目录布局；
- 已安装 MSYS2，能找到 `<msys2>\usr\bin\bash.exe`；
- Windows 自带的 PowerShell 5.1，或 PowerShell 7+；
- 请在**普通终端**里运行安装/卸载脚本，不要在 OpenCode 的内置终端或 shell 工具里运行。

## 安装

在仓库根目录执行：

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1
```

脚本会按常见位置查找 MSYS2；如果你的 MSYS2 不在常见位置，显式传入路径：

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -BashPath "<msys2>\usr\bin\bash.exe"
```

可选参数：

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `-BashPath` | 自动查找 | MSYS2 的 `usr\bin\bash.exe` 绝对路径 |
| `-Msystem` | `UCRT64` | 工具链环境：`UCRT64` / `MINGW64` / `MINGW32` / `CLANG64` / `CLANG32` / `CLANGARM64` / `MSYS` |
| `-CliPath` | Desktop 内置 CLI | 找不到内置 `opencode-cli.exe` 时手动指定 |

脚本会保留其他插件和配置，并记录安装前的 shell 设置与后台服务环境，供卸载时恢复。安装后按 `Ctrl+R` 或重启 OpenCode Desktop，然后自检：

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1
```

也可以直接让 agent 执行：

```bash
echo "$BASH_VERSION"; type ls; type gcc
```

## 回滚

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -Uninstall
```

卸载会移除插件，并把全局 shell 配置和后台服务环境恢复成安装前的值（原来没有的会删除）。完成后按 `Ctrl+R` 或重启 Desktop。重复卸载是安全的；仓库移动后可以重新运行安装脚本以更新路径并保留最初的回滚快照。

## 自检

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1
powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
```

`verify.ps1` 检查安装状态和插件加载情况；`tests/test.ps1` 在临时配置目录里测试安装、重复安装和回滚，不会碰真实配置或后台服务。

## 限制

- 仅面向 Windows + MSYS2。插件接口在 Desktop 升级后若发生变化，可能需要更新插件；`verify.ps1` 会检查插件加载状态。即使插件失效，bash 仍可通过已写入的配置和服务环境运行。
- 内置终端跟随全局 `shell` 配置；在设置里把「终端 Shell」切回“自动”或其他选项会让内置终端回到默认 shell（agent 的 shell 工具仍走 MSYS2 bash）。重新运行 `install.ps1` 可恢复。
- agent 执行的是非交互 bash，会自动补齐 MSYS2 工具链路径；内置交互式终端的 PATH 和提示符仍由 MSYS2 自己的 profile 初始化。
- 修改仓库位置后需要重新运行 `install.ps1`，因为配置里记录的是绝对路径；`verify.ps1` 会指出失效路径。
