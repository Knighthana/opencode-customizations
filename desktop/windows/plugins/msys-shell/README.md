# msys-shell

让 OpenCode Desktop 在 Windows 上用 MSYS2 bash 运行 agent shell 命令；支持 Desktop 2.5.1（Electron）和 2.6.1+（Rune）。低版本上 agent shell 与命令插值通过 wrapper 使用 MSYS2；Desktop 2.6.3+ 的内置终端也跟随全局 `shell` 配置。命令在当前项目目录执行，可用的工具链由 `MSYSTEM` 决定（默认 UCRT64），Windows 原生工具仍可从 bash 调用。

## 要求

- Windows + OpenCode Desktop 2.5.1（Electron）或 2.6.1+（Rune）；
- 已安装 MSYS2，能找到 `usr\bin\bash.exe`；
- Windows 自带的 PowerShell 5.1，或 PowerShell 7+（运行安装/校验脚本用）；
- 在 agent shell 里直接调用 PowerShell 7 时，`pwsh` 必须能从 shell 的 PATH 找到；安装器不会猜测 PowerShell 7 的安装位置，也不会自动改写 Windows 用户或系统 PATH。若 `pwsh` 不在 PATH 中，请用下文 `-ExtraPath` 或本机 wrapper 配置添加，不要依赖 `powershell.exe`（它始终是 Windows PowerShell 5.1）；
- 首次安装或重新编译时需要 MSYS2 的 gcc/clang/cc（ARM64 只使用 CLANGARM64）；当前缺少时应先通过 MSYS2 安装，只要有互联网连接就应使用 gcc/clang，只有确实无法安装时才按提示回退 Windows 自带的 .NET Framework 编译器（性能会明显受损，见「限制」）。

## 安装

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1
```

MSYS2 不在常见位置时显式指定：

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -BashPath "D:\msys64\usr\bin\bash.exe"
```

安装时会在本机编译 wrapper；已安装且兼容的 wrapper 会直接复用。需要重编时传 `-Rebuild`；`-Compiler <路径>` 或 `-CscPath <路径>` 单独传入也视为重编请求。编译优先使用 MSYS2 的 gcc/clang/cc，多个时询问选择；找不到时询问是否改用 Windows .NET Framework 编译器，但只有确实无法安装 MSYS2 编译器时才接受；有互联网连接时应先安装 gcc 或 clang 使用原生版本。无人值守安装用 `-Rebuild`、`-Compiler <路径>`、`-CscPath <路径>`、`-AllowDotNetFallback`、`-NonInteractive` 明确指定，不会等待输入。

其他参数：`-BashPath`（一个或多个候选路径，按顺序取第一个有效项）、`-Msystem`（`UCRT64`、`MINGW64`、`CLANG64` 等，默认 `UCRT64`）、`-ExtraPath`（一个或多个仅加入 wrapper shell PATH 的目录）、`-ConfigDir`、`-CliPath`、`-ShellDiscoveryFile`。

`-ExtraPath` 的目录会放在 MSYS2 工具链目录之后、继承的 Windows PATH 之前，只影响由 wrapper 启动的 shell 及其子进程，不修改 Windows 用户或系统 PATH。例如 PowerShell 7 安装在 PATH 之外时可传入：

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -ExtraPath "<PowerShell 7 安装目录>"
```

省略 `-ExtraPath` 时，重装/升级会保留当前 wrapper 配置里已有的 `extra_path` 条目；显式传入则替换，传空数组清空。也可以直接编辑本机 wrapper 配置中的 `extra_path=<目录>`（可重复）；不要把本机安装目录写进共享仓库。

安装后运行 `opencode-cli.exe reload` 或重启 OpenCode Desktop，然后自检：

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1 -Deep
```

## 使用

安装后正常使用 agent 的 shell 工具或内置终端即可，例如：

```bash
echo "$BASH_VERSION"; type ls; type gcc
```

shell 内默认以 UTF-8 输出：wrapper 在调用方未显式设置时补上 `PYTHONUTF8=1`、`PYTHONIOENCODING=utf-8` 和 `LANG=C.UTF-8`；这些变量只影响遵守它们的程序（Python/MSYS2 等）。wrapper 对标准输入/输出/错误只做字节转发，不增删 BOM。

控制台代码页按控制台所有权处理：

- wrapper 独占的控制台（例如 OpenCode agent shell 的隐藏控制台，通过进程列表确认只有 wrapper 自身）在 wrapper 运行期间切到 UTF-8，管道/重定向场景同样生效，退出时交由控制台结束，不恢复给后台子进程；
- 与其他进程共享的控制台只在标准输入和标准输出都是真实交互控制台时临时切到 UTF-8 并退出恢复；共享控制台的管道/重定向场景不修改控制台代码页；
- 不修改系统 ANSI 代码页、区域设置或注册表，也不承诺修正 ACP/ANSI 老程序的编码行为（例如 `ipconfig.exe` 的适配器名）。

PowerShell 注意：PowerShell 7 的默认文件写入是 UTF-8 无 BOM，但它的 stdout 在管道中仍受控制台代码页影响；独占控制台的场景下 wrapper 已处理。Windows PowerShell 5.1 的 `Set-Content` 默认 ANSI/GBK、`Out-File` 默认 UTF-16LE，无法由 wrapper 修正，建议优先使用 `pwsh` 并显式控制编码。

在 `Settings` 的终端 Shell 菜单里改选其他 shell 会立即生效，本项不会把选择改回去。

## 限制

- 仅支持 Windows + MSYS2；不自动改写 `opencode.jsonc`，已有该文件时会提示先合并到 `opencode.json`。
- 低版本（含 Desktop 2.5.1 / 2.6.1）的 agent shell 与命令插值通过 wrapper 使用 MSYS2，但内置持久终端不跟随全局 `shell`；2.6.3+ 才跟随。
- GUI 的终端 Shell 菜单会把本项显示为一个自定义路径条目。
- wrapper 在本机编译且未做 Authenticode 签名；ARM64 的 MSYS2 编译只使用 CLANGARM64，确实无法安装 MSYS2 编译器时才可按询问回退 .NET。
- C# 回退 wrapper 的性能远不如 MSYS2 原生编译版本：wrapper 启动约慢 4 倍，短命令整体耗时约翻倍（每次多约 60 ms）。它只在确实无法安装 MSYS2 编译器时应急使用；装好 gcc/clang 后应通过 `-Rebuild` 或 `-Compiler <路径>` 换回原生版本。已安装的 C# 版本在普通安装时会被继续复用，不会自动替换。
- 卸载会恢复安装前的整份 `opencode.json`，安装后手动对同一文件所做的其他修改也会被一并恢复。
- 从本项启动的 shell 里直接卸载时，配置会先恢复，但当前进程占用着生成的 shell 文件，可能留下目录；之后在普通终端再运行一次 `-Uninstall` 即可完成清理。

## 卸载

```powershell
powershell -File .\desktop\windows\plugins\msys-shell\install.ps1 -Uninstall
```

卸载会恢复安装前的 `opencode.json` 并删除生成的 shell 文件；装回其他 shell 后运行 `opencode-cli.exe reload` 或重启 OpenCode Desktop。若从本项启动的 shell 里执行卸载并提示文件仍被占用，换到普通终端重跑一次即可。
