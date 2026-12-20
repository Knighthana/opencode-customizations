# keybinds（V1）

OpenCode V1 TUI 的个人键位定制，保留自原 gist：
[Knighthana/08157ea3f9198b52878eb787a91eafc7](https://gist.github.com/Knighthana/08157ea3f9198b52878eb787a91eafc7)。

这套方案已经在 **OpenCode V1** 上实际使用过，未发现问题。

这是 **V1 版本**的配置，只适用于 OpenCode V1 的终端客户端。OpenCode V2 已改用全局 `cli.json` 和点分命令 ID，不读取也不迁移 `tui.jsonc`；V2 条目请使用 [`../../v2/keybinds/`](../../v2/keybinds/README.md)，其实际表现尚未验证。

## V1 键位内容

| V1 命令 ID | 值 | 作用 |
| --- | --- | --- |
| `input_submit` | `ctrl+return` | `Ctrl+Enter` 提交 |
| `input_newline` | `return,shift+return,alt+return,ctrl+j` | `Enter` / `Shift+Enter` / `Alt+Enter` / `Ctrl+J` 换行 |
| `input_line_home` / `input_line_end` | `home` / `end` | 光标移到行首 / 行尾 |
| `input_buffer_home` / `input_buffer_end` | `ctrl+a` / `ctrl+e` | 光标移到缓冲区开头 / 结尾 |
| `input_select_line_home` / `input_select_line_end` | `shift+home` / `shift+end` | 选择到行首 / 行尾 |
| `input_select_buffer_home` / `input_select_buffer_end` | `ctrl+shift+a` / `ctrl+shift+e` | 选择到缓冲区开头 / 结尾 |
| `messages_first` / `messages_last` | `ctrl+g` / `ctrl+alt+g` | 跳到首条 / 最后一条消息 |
| `dialog.select.home` / `dialog.select.end` | `home` / `end` | 对话框跳到首项 / 末项 |

## 文件

| 文件 | 用途 |
| --- | --- |
| [`tui.jsonc`](tui.jsonc) | V1 键位模板，`$schema` 为 `https://opencode.ai/tui.json`，使用 V1 下划线命令 ID；也是安装脚本的输入 |
| [`windows-terminal-settings.jsonc`](windows-terminal-settings.jsonc) | 原 gist 的 Windows Terminal 动作片段 |
| [`opencode.jsonc`](opencode.jsonc) | 原 gist 同带的占位配置，只有空的 `lsp` 与 `provider`，不是 TUI 键位配置 |
| [`install.ps1`](install.ps1) / [`verify.ps1`](verify.ps1) | 安装/卸载与自检 |
| [`windows-terminal/install.ps1`](windows-terminal/install.ps1) / [`verify.ps1`](windows-terminal/verify.ps1) | 可选的 Windows Terminal `Ctrl+Enter` 动作安装与自检 |
| [`tests/test.ps1`](tests/test.ps1) | 使用临时目录的安装、重复安装、卸载、配置保留与 Windows Terminal 合并/回滚测试 |

## 要求

- OpenCode V1 CLI / TUI（这套方案实际使用过的版本；不要装到 V2，V2 请用 `cli-tui/v2/keybinds`）；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+；
- Windows Terminal 动作可选，仅在 Windows 上需要区分 `Ctrl+Enter` 和 `Enter` 时使用。

## 安装

在仓库根目录执行：

```powershell
# 合并键位到 %USERPROFILE%\.config\opencode\tui.jsonc
powershell -File .\cli-tui\v1\keybinds\install.ps1

# 可选：Windows Terminal 的 Ctrl+Enter 动作
powershell -File .\cli-tui\v1\keybinds\windows-terminal\install.ps1
```

`install.ps1` 只把模板中的受管键位合并进全局 `tui.jsonc`，保留其他主题、插件和其他键位：

- 第一次修改现有 `tui.jsonc` 前备份为 `tui.jsonc.cli-tui-v1-keybinds.bak`；
- 在 `cli-tui-v1-keybinds.state.json` 记录受管键位安装前的值；
- 如果同时存在 `tui.json`，V1 会先读 `tui.json` 再读 `tui.jsonc`，所以这里的键位覆盖同名项，`tui.json` 里的其他设置仍保留；
- 可用 `-ConfigDir <目录>` 指定其他配置目录（测试用）。

Windows Terminal 脚本把 `User.sendInput.CtrlEnter` 动作（`sendInput` 输入 `\u001b[13;5u`）和 `ctrl+enter` 键绑定合并进 `settings.json`；首次修改前备份为 `settings.json.cli-tui-v1-keybinds.bak`，其它设置保持不变。原 gist 片段把 `keys` 写在动作对象里，脚本写入的是 `actions` + `keybindings` 分开的格式，和实际 Windows Terminal 设置一致；需要时也可以按 [`windows-terminal-settings.jsonc`](windows-terminal-settings.jsonc) 手动配置。`-SettingsPath <path>` 可指定设置文件。

## 卸载

```powershell
powershell -File .\cli-tui\v1\keybinds\install.ps1 -Uninstall
powershell -File .\cli-tui\v1\keybinds\windows-terminal\install.ps1 -Uninstall
```

卸载时按安装前快照恢复受管键位，原本不存在的项会被移除；若 `tui.jsonc` 是脚本新建的且卸载后没有其他有效配置，文件会被删除。Windows Terminal 卸载只移除对应动作与键绑定，其他动作和键绑定保持不变。

## 自检与测试

```powershell
powershell -File .\cli-tui\v1\keybinds\verify.ps1 -Deep
powershell -File .\cli-tui\v1\keybinds\windows-terminal\verify.ps1
powershell -File .\cli-tui\v1\keybinds\tests\test.ps1
```

`verify.ps1 -Deep` 检查模板和全局 `tui.jsonc` 的 V1 schema、受管键位值、是否混入 V2 点分键名和多余模板键。`tui.jsonc` 未安装时输出 `SKIP` 并退出 0；已安装但解析失败、内容不符合模板或混入 V2 键名时输出 `FAIL` 并退出 1。Windows Terminal 自检在找不到设置文件或 `User.sendInput.CtrlEnter` 未安装时输出 `SKIP` 并退出 0；动作已存在但序列/绑定错误或与其他 `ctrl+enter` 冲突时输出 `FAIL` 并退出 1。全部 `PASS` 只证明配置、安装和回滚结构正确，不能替代实际 TUI 按键验证。

## 限制

- 仅适用于 OpenCode V1 TUI；V2 不读取也不迁移 `tui.jsonc`。
- Windows Terminal 的 `sendInput` 动作对窗口内所有标签页生效；其他不识别 CSI-u 序列的终端或程序可能需要单独处理。
- 原 gist 的 `opencode.jsonc` 只是占位，不参与安装；`windows-terminal-settings.jsonc` 保持原样作为记录，脚本安装时会使用规范化的 `actions` / `keybindings` 格式。
