# enter-newline

让 OpenCode Desktop 的输入框按聊天软件的习惯工作：`Enter` 换行，`Ctrl/Cmd+Enter` 发送。

OpenCode Desktop 默认是 `Enter` 直接发送。这个插件注册两个隐藏的输入框命令：`Enter` 通过 `Composer.InsertText("\n")` 插入换行，`Ctrl/Cmd+Enter` 调用内置 `prompt.submit` 发送，不依赖修改 `opencode.json` 的 `keybinds`。

## 按键

| 按键 | 安装后 |
| --- | --- |
| `Enter` | 插入换行（原来是发送） |
| `Shift+Enter` | 插入换行（原本就是这样） |
| `Ctrl+Enter` / `Cmd+Enter` | 发送；会话运行中默认按下方「Ctrl+Enter 发送方式」处理（默认插话/引导） |
| `Alt+Enter` | 会话运行中把后续消息加入队列（始终 queue） |
| 中文输入法组词时的 `Enter` | 仍然确认候选词 |
| 补全/选择器弹层打开时的 `Enter` | 交由 App 处理 |

只作用于输入框。在输入框之外按这些键，插件不介入。

### Ctrl+Enter 发送方式

OpenCode Desktop 2.6.1 在 `Settings > General > 后续消息行为` 里只能选择默认的「引导 / 加入队列」；系统快捷键页没有单独给后续消息的 Ctrl+Enter 发送方式提供选项。插件在 `Settings > General` 增加 `Enter Newline` 一节，提供：

| 选项 | 行为 |
| --- | --- |
| `插话（引导当前轮次）`（默认） | 会话运行中按 Ctrl+Enter 始终以 steer 发送，不受系统默认行为影响 |
| `加入队列` | 会话运行中按 Ctrl+Enter 始终排队 |
| `跟随系统设置的反向方式` | 使用系统的 `prompt.submit.alternate`（与系统默认相反） |
| `跟随系统设置` | 直接使用系统默认提交行为 |

空闲时所有选项都只是普通发送。`Alt+Enter` 独立绑定为「加入队列」，不受这个下拉选项影响。

## 安装

要求：

- OpenCode Desktop 2.6.1+（Psychoscript 插件运行时，`plugin.toml` + `init.js`）；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+。

在仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1
```

脚本会把插件目录的绝对路径加入 `%USERPROFILE%\.config\opencode\opencode.json`，保留已有的插件条目，并在第一次修改前备份为 `opencode.json.bak`。用 PowerShell 7+ 的话，把 `powershell` 换成 `pwsh`。

然后在 `Settings > Extensions > Plugins` 里启用 `Enter Newline`（首次启用会要求确认信任），或按 `Ctrl+R` / 重启应用。命令也会出现在 `Settings > Shortcuts` 的 `prompt` 分组。

> 安装和自检脚本目前只在 Windows 上验证过。插件代码本身不依赖操作系统。

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1 -Uninstall
```

然后在 `Settings > Extensions > Plugins` 关闭或重启 Desktop。

## 自检

Desktop 升级后如果按键行为恢复默认，跑一次：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
```

`-Deep` 会检查 `plugin.toml` / `init.js`、manifest 字段、配置是否指向本目录，以及关键 API 调用是否仍在。全部 `PASS` 说明文件与配置完整；实际按键还需要在输入框里确认一次。

## 限制

- 依赖 Psychoscript 的 `Command` / `Composer` API；Desktop 大版本升级后这些接口可能变化。
- 失效时插件只失去对应贡献，不会让 Desktop 无法启动；`verify.ps1 -Deep` 可以定位文件、配置或 API 层的问题。
- 输入框获得焦点时必须由 `Composer.Active()`、`Composer.Focused()` 守卫；选择器和 IME 组词中不拦截。
- 补全列表是否打开由 App 自行处理，插件在 `Composer.Picker()` 非空时返回 `false` 交出按键。
- 已在 OpenCode Desktop 2.6.1（Windows）上验证。

实现原理和内部依赖见 [`docs/desktop-internals.md`](../../../../docs/desktop-internals.md)。
