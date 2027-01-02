# Desktop

OpenCode Desktop 的定制。

| 插件 | 平台 | 作用 |
| --- | --- | --- |
| [`enter-newline`](shared/plugins/enter-newline/README.md) | 通用 | 可改键的「插入换行」（其余提交键由原生规则处理） |
| [`composer-tab-lock`](shared/plugins/composer-tab-lock/README.md) | 通用 | 在主输入框里吞掉 `Tab` / `Shift+Tab`，保持焦点 |
| [`net-proxy`](shared/plugins/net-proxy/README.md) | 通用 | 输入框上方的代理开关 |
| [`opencode-lsp`](shared/plugins/lsp/README.md) | 通用 | V2 的 LSP 工具与编辑后自动诊断 |
| [`session-overview`](shared/plugins/session-overview/README.md) | 通用 | 左上角「任务全览」图标与全部会话管理界面 |
| [`session-directory`](shared/plugins/session-directory/README.md) | 通用 | 会话标题栏「更改目录」按钮与命令 |
| [`msys-shell`](windows/plugins/msys-shell/README.md) | Windows | agent shell 工具和内置终端使用 MSYS2 bash |

`shared/plugins/` 放不区分系统的插件；`windows/`、`macos/`、`linux/` 放依赖特定系统路径、API 或安装方式的条目。

安装方法见根 [README](../README.md)。安装和自检脚本目前只在 Windows 上验证过。
