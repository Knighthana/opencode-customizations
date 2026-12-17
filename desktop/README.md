# Desktop

OpenCode Desktop 的定制。

目前有两个插件，都在 `shared/plugins/`，Windows、macOS、Linux 共用同一套代码：

| 插件 | 作用 |
| --- | --- |
| [`enter-newline`](shared/plugins/enter-newline/README.md) | 可改键的换行、插话发送、加入队列发送、跟随系统发送 |
| [`net-proxy`](shared/plugins/net-proxy/README.md) | 输入框上方的代理开关 |

`windows/`、`macos/`、`linux/` 目前是空的，只用于将来确实依赖某个系统路径、API 或安装方式的条目。

安装方法见根 [README](../README.md)。安装和自检脚本目前只在 Windows 上验证过。
