# Desktop

OpenCode Desktop 的定制。

| 插件 | 平台 | 作用 |
| --- | --- | --- |
| [`enter-newline`](shared/plugins/enter-newline/README.md) | 通用 | `Enter` 换行、`Ctrl/Cmd+Enter` 发送 |
| [`net-proxy`](shared/plugins/net-proxy/README.md) | 通用 | 输入框上方的代理开关 |
| [`msys-shell`](windows/plugins/msys-shell/README.md) | Windows | agent shell 工具和内置终端使用 MSYS2 bash |

`shared/plugins/` 放不区分系统的插件；`windows/`、`macos/`、`linux/` 放依赖特定系统路径、API 或安装方式的条目。

安装方法见根 [README](../README.md)。安装和自检脚本目前只在 Windows 上验证过。
