# session-directory

给当前会话换一个工作目录：在会话标题栏加「更改目录」按钮，并注册 `Ctrl+Shift+D` 命令，通过原生目录选择器选择新目录后把会话移动过去。

插件把移动会话做成常驻入口，原项目目录被删除或仓库移动后仍然可以重新指定目录。

## 安装

要求：

- OpenCode Desktop 2.6.1+（Psychoscript 插件运行时）；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+。

在仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\session-directory\install.ps1
```

安装后运行 `opencode-cli.exe reload` 让服务端重读配置，然后在 `Settings > Extensions > Plugins` 里启用 `Session Directory` 并确认信任（需要 `server-write` 能力，用于调用移动会话接口）；已在列表里时可点该行的「重新加载」，仍未出现就重启 OpenCode Desktop。

## 使用

- 打开一个会话，点击标题栏的「更改目录」。
- 或按 `Ctrl+Shift+D`。
- 在系统文件夹选择器里选择新目录，确认后会话会移动到该目录，并提示「会话工作目录已更改」。
- 原目录不存在时，原生界面可能仍会显示「会话位置不可用 / 选择目录」提示；两种入口都能重新选择目录。

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\session-directory\install.ps1 -Uninstall
```

然后在 `Settings > Extensions > Plugins` 关闭或重启 Desktop。

## 自检

```powershell
powershell -File .\desktop\shared\plugins\session-directory\verify.ps1 -Deep
```

检查插件文件、配置和关键接口是否齐全。

## 限制

- 依赖 Desktop 的目录选择、服务端请求和会话标题栏槽位 API；Desktop 大版本升级后可能需要调整。
- 只能移动 App 当前列出的会话；远程或只读服务器不支持写入/移动。
- 正在运行中的会话可能需要在一步结束后才能安全移动；失败时以 Toast 显示服务端错误。
- 已在 OpenCode Desktop 2.6.1 / 2.6.3 / 2.6.7（Windows）上验证。

实现原理和内部依赖见 [`docs/desktop-internals.md`](../../../../docs/desktop-internals.md)。
