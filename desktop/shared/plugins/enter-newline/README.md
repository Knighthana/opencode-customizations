# enter-newline

让 OpenCode Desktop 的输入框按聊天软件的习惯工作：`Enter` 换行，`Ctrl/Cmd+Enter` 发送。

OpenCode Desktop 默认是 `Enter` 直接发送，而且这个行为写死在输入框里，`opencode.json` 的 `keybinds` 改不了。这个插件接管输入框里的按键，把发送改成显式操作。

## 按键

| 按键 | 安装后 |
| --- | --- |
| `Enter` | 插入换行（原来是发送） |
| `Shift+Enter` | 插入换行（原本就是这样） |
| `Ctrl+Enter` / `Cmd+Enter` | 发送 / 排队（原来是交替投递 steer/queue） |
| `Alt+Enter` | 保持原来的「优先排队」 |
| 补全列表打开时的 `Enter` | 仍然选中列表项 |
| 中文输入法组词时的 `Enter` | 仍然确认候选词 |

只作用于输入框。在输入框之外按这些键，插件完全不干预。

## 安装

要求：

- OpenCode Desktop；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+。

在仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1
```

脚本会把插件目录的绝对路径加入 `%USERPROFILE%\.config\opencode\opencode.json`，保留已有的插件条目，并在第一次修改前备份为 `opencode.json.bak`。用 PowerShell 7+ 的话，把 `powershell` 换成 `pwsh`。

然后按 `Ctrl+R` 重新加载 Desktop，或重启应用。插件会出现在 `Settings > Extensions > Plugins`，命令会出现在 `Settings > Shortcuts` 的 `prompt` 分组。

> 安装和自检脚本目前只在 Windows 上验证过。插件代码本身不依赖操作系统。

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1 -Uninstall
```

然后按 `Ctrl+R` 或重启 Desktop。

## 自检

Desktop 升级后如果按键行为恢复默认，跑一次：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
```

`-Deep` 会检查配置、服务端加载、GUI bundle 是否与本地文件一致，以及插件依赖的 `app.asar` 内部标记是否还在。全部 `PASS` 说明当前 Desktop 仍然兼容。

还可以用无头 Chrome/Edge 跑行为测试，不需要 Node/npm：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\tests\test.ps1
```

## 限制

- 依赖 experimental 的 GUI 插件 API 和输入框内部 DOM 标记，Desktop 大版本升级后可能失效。
- 失效时插件会退回默认按键行为，不会让 Desktop 无法启动；跑一次 `verify.ps1 -Deep` 就能定位是哪一层变了。
- 回合运行中，App 自带的 “Steer/Queue ⌘⏎” 提示文字仍可能出现；实际 `Ctrl+Enter` 执行的是普通发送。
- 已在 OpenCode Desktop 2.3.0 / 2.3.2 / 2.5.1（Windows）上验证。其他版本用 `verify.ps1 -Deep` 判断。

实现原理和内部依赖见 [`docs/desktop-internals.md`](../../../../docs/desktop-internals.md)。
