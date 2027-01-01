# msys-shell

让 OpenCode Desktop 在 Windows 上使用 MSYS2 bash：agent 的 shell 工具、命令里的 shell 插值都走 MSYS2（Desktop 2.6.3+ 的内置持久终端也跟随配置），不再让模型用 PowerShell 语法反复试错。

## 它做什么

- agent 的 shell 命令在 MSYS2 bash 里执行，并使用所选 `MSYSTEM` 的工具链（默认 UCRT64）。
- 给模型提示当前 shell 是 bash，应使用 POSIX/bash 语法；需要 Windows 原生工具时仍可在 bash 里调用 `reg.exe`、`sc.exe`、`powershell.exe` 等。
- Desktop 2.6.3+ 把内置持久终端也切到配置的 MSYS2 bash；2.6.1 的持久终端处理器尚未读取全局 `shell`（上游 2.6.3 修复），2.6.1 上只保证 agent shell 与命令插值走 MSYS2。
- Desktop 2.6.7 的内置持久终端由 `opencode-pty` 直接启动配置的 `bash.exe`（不带 `-l`，与 `/api/pty` 路径不同），是交互式非登录 bash：不读 `/etc/profile`，也忽略 `BASH_ENV`；而且 `opencode-pty` 在 Windows 上会从系统/用户注册表重建基础环境，注册表 `Path` 会覆盖服务环境 `PATH`。所以安装器把 `PROMPT_COMMAND` 写进 OpenCode 后台服务环境：`if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi`。bash 在首个提示符前执行它，复用 `bash-env.sh` 补齐 MSYS2 工具链 PATH，`git`、`gcc` 等直接可用；不修改 MSYS2 安装目录、用户 rc/profile 或系统/用户级环境变量。
- 不改 `app.asar`，不写系统或用户级环境变量，也不修改 MSYS2 或用户 rc/profile，没有常驻守护进程或端口。服务 `PATH` 不会由插件管理（旧版安装器写入过的 `PATH` 会在重装时清理并恢复）；`shell` 与服务环境 `BASH_ENV`、`MSYSTEM`、`CHERE_INVOKING`、`PROMPT_COMMAND` 都在 `msys-shell.state.json` 记录原值，卸载时恢复。

## 要求

- Windows + OpenCode Desktop 2.5.1（Electron）或 2.6.1+（Rune）；脚本同时识别两种安装目录布局；
- 已安装 MSYS2，能找到 `<msys2>\usr\bin\bash.exe`；
- Windows 自带的 PowerShell 5.1，或 PowerShell 7+；
- 安装/卸载脚本可以在普通终端或 OpenCode 的内置终端 / shell 工具里运行。修改服务环境会停止后台服务，OpenCode Desktop 会自动重新启动并重新连接；如果当前命令本身是后台服务的子进程且随服务一起被终止，改用普通终端重跑即可。

## 安装

在仓库根目录执行：

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1
```

脚本会收集 MSYS2 候选：`-BashPath` 有序列表、已保存状态、`MSYS2_ROOT`、常见目录猜测（如 `C:\msys64`，只是猜测不是标准位置）以及 PATH 中符合 `usr\bin\bash.exe` 布局的路径。安装时会通过内置 CLI 查询 `/api/config/shell` 做视觉去重；如果你的 MSYS2 不在这些来源里，显式传入路径：

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -BashPath "<msys2>\usr\bin\bash.exe"
```

## 可选参数

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `-BashPath` | 自动查找 | 一个或多个有优先顺序的 MSYS2 `usr\bin\bash.exe` 候选路径；可传数组 |
| `-Msystem` | `UCRT64` | 工具链环境：`UCRT64` / `MINGW64` / `MINGW32` / `CLANG64` / `CLANG32` / `CLANGARM64` / `MSYS` |
| `-CliPath` | Desktop 内置 CLI | 找不到内置 `opencode-cli.exe` 时手动指定 |
| `-ShellDiscoveryFile` | 实时查询 | 读取 `/api/config/shell` 的 JSON 输出文件；用于离线/测试，默认通过内置 CLI 查询 |

`-BashPath` 可以给有序候选列表，例如在 PowerShell 会话中：

```powershell
& .\desktop\windows\plugins\msys-shell\install.ps1 -BashPath @(
  "D:\msys64\usr\bin\bash.exe",
  "C:\msys64\usr\bin\bash.exe"
)
```

路径解析分两个阶段：

1. **发现**：收集 `-BashPath` 列表、已有配置/状态、`MSYS2_ROOT`、常见目录和 PATH 等来源，不提前裁剪。下面这些目录只是猜测来源，不是某种“标准安装位置”。
2. **校验、去重、选择**：
   - 逐项检查候选是否存在、是否为 `bash.exe`；无效项跳过并记录；
   - 按真实文件身份自去重，再和 Desktop 的 `/api/config/shell` 发现列表比较；
   - 如果同一可执行文件已经被 Desktop 发现，直接复用 API 返回的原始 `path` 字符串，避免 GUI 菜单里多出一个重复项；
   - 相对路径或带环境变量/助记符的路径只有在能确定解析基准并解析到同一真实文件时才判重，否则不误判；
   - 按用户给定顺序取第一个有效候选；如果用户显式给了列表但全部无效，直接报错，不静默改用自动发现结果；自动选择只是最后一步，只写入最终选中的值。

`auto`（自动默认）是 GUI 固定项；插件不会生成第二个 `auto` 项，也不会往候选列表里注入自己的条目。

脚本会保留其他插件和配置，并记录安装前的 shell 设置与后台服务环境，供卸载时恢复。安装后运行 `opencode-cli.exe reload` 或重启 OpenCode Desktop，然后自检：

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

卸载会移除插件，并把全局 shell 配置和后台服务环境恢复成安装前的值（原来没有的会删除）。完成后运行 `opencode-cli.exe reload` 或重启 Desktop。重复卸载是安全的；仓库移动后可以重新运行安装脚本以更新路径并保留最初的回滚快照。

## 自检

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1
powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
```

`verify.ps1` 检查安装状态、插件加载、服务环境（含 `PROMPT_COMMAND`）以及候选/去重/hook 保护结构；`tests/test.ps1` 在临时配置目录里测试安装、重复安装、回滚、有序候选列表、无效显式列表失败、真实文件身份去重、API 发现项复用、假 CLI 服务环境写入/恢复和旧版 `PATH` 覆盖清理，不会碰真实配置或后台服务。

## 限制

- 仅面向 Windows + MSYS2。插件接口在 Desktop 升级后若发生变化，可能需要更新插件；`verify.ps1` 会检查插件加载状态。即使插件失效，bash 仍可通过已写入的配置和服务环境运行。
- agent shell 遵循全局 `shell` 配置：在设置里把「终端 Shell」改成其他项或“自动（默认）”后，插件不再强制把 agent shell 切回 MSYS2 bash；重新运行 `install.ps1` 可恢复 MSYS2 选择。Desktop 2.6.3+ 的内置持久终端也遵循同一配置；2.6.1 的持久终端仍使用上游默认回退，不读取配置的 `shell`。已在 OpenCode Desktop 2.6.7 上复核插件加载、`verify.ps1 -Deep` 与 agent shell（MSYS2 bash 5.3.20 / UCRT64 / gcc），并复现内置持久终端的非登录 bash 环境（`PROMPT_COMMAND` 在首个提示符前补齐 PATH）。
- agent 执行的是非交互 bash，会自动补齐 MSYS2 工具链路径；2.6.3+ 内置交互式终端的 PATH 由服务环境 `PROMPT_COMMAND` 在首个提示符前 source `bash-env.sh` 补齐，提示符由 MSYS2 自己的 `/etc/bash.bashrc` 初始化。不依赖 `/etc/profile` 或 `BASH_ENV`：2.6.7 的 `opencode-pty` 启动持久终端时不带 `-l`，交互式非登录 shell 不读 `/etc/profile` 且忽略 `BASH_ENV`。
- 修改仓库位置后需要重新运行 `install.ps1`，因为配置里记录的是绝对路径；`verify.ps1` 会指出失效路径。
