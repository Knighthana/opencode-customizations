# enter-newline

让 OpenCode Desktop 的输入框按聊天软件的习惯工作：`Enter` 换行，`Ctrl/Cmd+Enter` 插话发送，`Alt+Enter` 加入队列。四个输入框功能都可以在 `Settings > Shortcuts`（快捷键）里自由换键或解除绑定。

OpenCode Desktop 默认是 `Enter` 直接发送。这个插件把输入框动作注册成四个独立命令，每个命令对应一个功能，而不是把某个键写死成某个动作。

## 功能与按键

| 功能 | 默认按键 | 行为 |
| --- | --- | --- |
| 插入换行 | `Enter` | 通过 `Composer.InsertText("\n")` 插入换行 |
| 插话发送（引导当前轮次） | `Ctrl+Enter` / `Cmd+Enter` | 空闲时普通发送；会话运行中始终以 steer 插话到当前轮次 |
| 加入队列发送 | `Alt+Enter` | 空闲时普通发送；会话运行中始终把后续消息加入队列 |
| 跟随系统设置发送 | 未分配 | 空闲时普通发送；会话运行中按 `Settings > General > 后续消息行为` 的引导/加入队列设置发送 |
| `Shift+Enter` | 不变 | 原生换行快捷键 |

输入框之外按这些键不影响 App。中文输入法组词时、补全/选择器弹层打开时，插件不拦截按键。

## 自定义按键

系统自带的快捷键页就是按「功能 → 按键」组织的：

1. 打开 `Settings > Shortcuts`（中文界面为 `Settings > 快捷键`）；
2. 搜索 `Enter`、`发送`、`换行` 等功能名，在「提示 / prompt」分组找到上面四个功能；
3. 点击右侧的快捷键按钮，按下新组合即可改键，也可以点「解除绑定」；
4. 键位保存在 Desktop 自己的设置（`settings.v3.keybinds`）里，不写进插件的 `opencode.json`。

例如，把「加入队列发送」改成 `Ctrl+Shift+Enter`，或给「跟随系统设置发送」分配一个按键。把「插入换行」解除绑定后，`Enter` 会恢复 App 自己的默认发送行为。

中文命令名不包含固定键名（如不会叫「Alt+Enter：加入队列」），所以改键后列表里的名称仍然准确。系统设置里原有的「后续消息行为」继续决定 App 默认的引导/加入队列行为，也决定「跟随系统设置发送」的行为；插件的「插话发送」和「加入队列发送」不受它影响。

## 安装

要求：

- OpenCode Desktop 2.6.1+（Psychoscript 插件运行时，`plugin.toml` + `init.js`）；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+。

在仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1
```

脚本会把插件目录的绝对路径加入 `%USERPROFILE%\.config\opencode\opencode.json`，保留已有的插件条目，并在第一次修改前备份为 `opencode.json.bak`。用 PowerShell 7+ 的话，把 `powershell` 换成 `pwsh`。

然后在 `Settings > Extensions > Plugins` 里启用 `Enter Newline`（首次启用或插件文件变化后会要求确认信任），或按 `Ctrl+R` / 重启应用。启用后四个命令会出现在 `Settings > Shortcuts` 的「提示 / prompt」分组。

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

`-Deep` 会检查 `plugin.toml` / `init.js`、manifest 字段、四个功能命令的默认按键、可改键标记、配置是否指向本目录，以及关键 API 调用是否仍在。全部 `PASS` 说明文件与配置完整；实际按键还需要在输入框里确认一次。

## 限制

- 依赖 Psychoscript 的 `Command` / `Composer` API；Desktop 大版本升级后这些接口可能变化。
- 插件不提供自己的改键界面，而是使用系统 `Settings > Shortcuts > 提示` 分组；如果未来系统不再列出插件命令，需要按 `docs/compatibility.md` 排查。
- 失效时插件只失去对应贡献，不会让 Desktop 无法启动；`verify.ps1 -Deep` 可以定位文件、配置或 API 层的问题。
- 输入框获得焦点时必须由 `Composer.Active()`、`Composer.Focused()` 守卫；选择器和 IME 组词中不拦截。
- 补全列表是否打开由 App 自行处理，插件在 `Composer.Picker()` 非空时返回 `false` 交出按键。
- 已在 OpenCode Desktop 2.6.1 / 2.6.3（Windows）上验证。

实现原理和内部依赖见 [`docs/desktop-internals.md`](../../../../docs/desktop-internals.md)。
