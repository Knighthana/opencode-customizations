# CLI / TUI

OpenCode 命令行 / TUI 的定制放在这里。V1 与 V2 的终端客户端配置是两套体系，按版本分别维护，不互相替代。

| 条目 | 版本 | 作用 |
| --- | --- | --- |
| [`v1/keybinds`](v1/keybinds/README.md) | V1 | 原 gist 的个人键位：`tui.jsonc`、Windows Terminal `Ctrl+Enter` 动作、安装/自检/测试 |
| [`v2/keybinds`](v2/keybinds/README.md) | V2（未实际验证） | V2 的 `cli.json` 对照写法、Windows Terminal 动作、安装/自检/测试与 V1→V2 差异 |

> **验证状态：** 这套 CLI 键位方案只在 OpenCode V1 上实际使用过，未发现问题。V2 条目按 V2 文档和 CLI schema 整理，尚未在 V2 上实际使用验证；脚本的隔离测试只覆盖配置模板、合并、备份和回滚，不能证明 V2 TUI 行为。

两个条目都只操作各自版本的终端客户端配置：V1 写入全局 `tui.jsonc`，V2 写入全局 `cli.json`（`~/.config/opencode/` 下），保留其他设置、首次修改前备份，并支持 `-Uninstall`。它们不操作 Desktop 的 `opencode.json(c)`，也不能用 Desktop 插件方式安装。
