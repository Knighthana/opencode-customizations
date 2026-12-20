# keybinds（V2）

OpenCode V2 CLI / TUI 的键位定制，对应 V1 条目 [`../../v1/keybinds/`](../../v1/keybinds/README.md) 的 V2 写法。V1 与 V2 的配置文件、schema 和命令 ID 是两套体系，不互相替代。

> **验证状态：** 这套 CLI 配置方案只在 OpenCode V1 上实际使用过，未发现问题；**V2 尚未实际使用验证**。下面内容是根据 V2 文档和 CLI schema 整理的迁移版本，V2 上的实际按键行为、命令 ID 是否变化以及与终端的交互都需要自行确认。`install.ps1` / `verify.ps1` / `tests/test.ps1` 只验证配置模板、合并、备份和回滚，不能证明 V2 TUI 行为正确。

## V2 键位内容

| 按键 | 行为 |
| --- | --- |
| `Enter` | 输入框插入换行 |
| `Ctrl+Enter` | 提交输入；会话运行中按 V2 TUI 自身规则处理 |
| `Shift+Enter` / `Alt+Enter` / `Ctrl+J` | 插入换行 |
| `Home` / `End` | 光标移到当前行首 / 行尾 |
| `Ctrl+A` / `Ctrl+E` | 光标移到整个输入缓冲区开头 / 结尾 |
| `Shift+Home` / `Shift+End` | 选择到当前行首 / 行尾 |
| `Ctrl+Shift+A` / `Ctrl+Shift+E` | 选择到缓冲区开头 / 结尾 |
| `Ctrl+G` / `Ctrl+Alt+G` | 跳到首条 / 最后一条消息 |

## 文件

| 文件 | 用途 |
| --- | --- |
| [`cli.json`](cli.json) | V2 键位模板，`$schema` 为 `https://opencode.ai/v2/cli.json`；也是安装脚本的输入 |
| [`windows-terminal.jsonc`](windows-terminal.jsonc) | Windows Terminal 的 `User.sendInput.CtrlEnter` 动作与 `ctrl+enter` 键绑定参考片段 |
| [`install.ps1`](install.ps1) / [`verify.ps1`](verify.ps1) | 安装/卸载与自检 |
| [`windows-terminal/install.ps1`](windows-terminal/install.ps1) / [`verify.ps1`](windows-terminal/verify.ps1) | 可选的 Windows Terminal `Ctrl+Enter` 动作安装与自检 |
| [`tests/test.ps1`](tests/test.ps1) | 使用临时目录的安装、重复安装、卸载、配置保留与 Windows Terminal 合并/回滚测试 |

## 要求

- OpenCode V2 CLI / TUI（仅按 V2 文档与 CLI schema 整理，尚未在 V2 上实际验证）；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+；
- Windows Terminal 动作可选，仅在 Windows 上需要区分 `Ctrl+Enter` 和 `Enter` 时使用。

## 安装

在仓库根目录执行：

```powershell
# 合并键位到 %USERPROFILE%\.config\opencode\cli.json
powershell -File .\cli-tui\v2\keybinds\install.ps1

# 可选：Windows Terminal 的 Ctrl+Enter 动作
powershell -File .\cli-tui\v2\keybinds\windows-terminal\install.ps1
```

`install.ps1` 只把模板中的受管键位合并进全局 `cli.json`，保留其他设置和键位：

- 第一次修改现有 `cli.json` 前备份为 `cli.json.cli-tui-v2-keybinds.bak`；
- 在 `cli-tui-v2-keybinds.state.json` 记录受管键位安装前的值；
- 如果发现旧 `tui.json` / `tui.jsonc` 会提示 V2 不读取 `tui.jsonc`，且 `cli.json` 存在后不再迁移 `tui.json`；
- 可用 `-ConfigDir <目录>` 指定其他配置目录（测试用）。

OpenCode V2 的 TUI 会监视 `cli.json`，保存后自动重载；不需要重启后台服务。

Windows Terminal 脚本把 `User.sendInput.CtrlEnter` 动作（`sendInput` 输入 `\u001b[13;5u`）和 `ctrl+enter` 键绑定合并进 `settings.json`；首次修改前备份为 `settings.json.cli-tui-v2-keybinds.bak`，其它设置保持不变。[`windows-terminal.jsonc`](windows-terminal.jsonc) 是同样的参考片段，可手动合并，不是整份替换；`-SettingsPath <path>` 可指定设置文件。

## 卸载

```powershell
powershell -File .\cli-tui\v2\keybinds\install.ps1 -Uninstall
powershell -File .\cli-tui\v2\keybinds\windows-terminal\install.ps1 -Uninstall
```

卸载时按安装前快照恢复受管键位，原本不存在的项会被移除；若 `cli.json` 是脚本新建的且卸载后没有其他有效配置，文件会被删除。Windows Terminal 卸载只移除对应动作与键绑定，其他动作和键绑定保持不变（同名旧条目会按快照恢复）。

## 自检与测试

```powershell
powershell -File .\cli-tui\v2\keybinds\verify.ps1 -Deep
powershell -File .\cli-tui\v2\keybinds\windows-terminal\verify.ps1
powershell -File .\cli-tui\v2\keybinds\tests\test.ps1
```

`verify.ps1 -Deep` 检查模板和全局 `cli.json` 的 V2 schema、受管键位值、点分命令 ID 与旧 V1 键名残留。`cli.json` 未安装时输出 `SKIP` 并退出 0；已安装但解析失败、内容不符合模板或混入 V1 键名时输出 `FAIL` 并退出 1。Windows Terminal 自检在找不到设置文件或 `User.sendInput.CtrlEnter` 未安装时输出 `SKIP` 并退出 0；动作已存在但序列/绑定错误或与其他 `ctrl+enter` 冲突时输出 `FAIL` 并退出 1。全部 `PASS` 只证明配置、安装和回滚结构正确，不能替代实际 TUI 按键验证。

## 与 V1 的对照

| V1 `tui.jsonc` | V2 `cli.json` | 说明 |
| --- | --- | --- |
| `input_submit` | `input.submit` | V2 使用点分命令 ID |
| `input_newline` | `input.newline` | V2 去掉 `ctrl+return` 并补上 `return`，避免和 `input.submit` 同时匹配 |
| `input_line_home` / `input_line_end` | `input.line.home` / `input.line.end` | 同上 |
| `input_buffer_home` / `input_buffer_end` | `input.buffer.home` / `input.buffer.end` | 同上 |
| `input_select_line_home` / `input_select_line_end` | `input.select.line.home` / `input.select.line.end` | 同上 |
| `input_select_buffer_home` / `input_select_buffer_end` | `input.select.buffer.home` / `input.select.buffer.end` | 同上 |
| `messages_first` / `messages_last` | `session.first` / `session.last` | V2 只保留 `ctrl+g` / `ctrl+alt+g`，不占用 `Home` / `End` |
| `dialog.select.home` / `dialog.select.end` | 省略 | V2 默认已是 `home` / `end`，不重复覆盖 |

其他差异：

- V1 使用 `tui.jsonc` 与 `https://opencode.ai/tui.json`；V2 终端客户端只读全局 `~/.config/opencode/cli.json`，schema 为 `https://opencode.ai/v2/cli.json`。V2 只在缺少 `cli.json` 时迁移一次全局 `tui.json`，不读取 `tui.jsonc`。
- V2 的 `session.first` 默认含 `home`/`alt+home`、`session.last` 默认含 `end`；这里收窄为 `ctrl+g` / `ctrl+alt+g`，把 `Home` / `End` 留给输入框行编辑。
- 原 gist 的 `opencode.jsonc` 只是空的 `lsp` / `provider` 占位，V2 条目没有带入。
- `Ctrl+A` 在这套键位里是缓冲区开头，不是全选；V2 默认全选为 `Super+A`。
- Windows Terminal 的 `sendInput` 动作全局生效，传统终端需要该动作把 `Ctrl+Enter` 发成 CSI-u 序列 `\u001b[13;5u` 才能和 `Enter` 区分；其他能原生区分 `Ctrl+Enter` 或支持 Kitty 键盘协议的终端可以不用该片段。

## 限制

- 仅适用于 OpenCode V2 CLI / TUI；V1 请用 `cli-tui/v1/keybinds`。
- 该方案没有在 V2 上实际使用过，V2 的具体命令 ID 可能随版本变化；首次使用前应在 V2 上逐项确认按键行为。
- 安装、自检脚本只在临时目录的隔离测试中验证，未自动安装到本机，也不作用于 Desktop 的 `opencode.json(c)`。
