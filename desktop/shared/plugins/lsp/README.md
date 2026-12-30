# opencode-lsp

给 **OpenCode V2 / Desktop** 补回 agent 可用的 LSP 能力。

OpenCode V2 的迁移文档写得很明确：

> V2 accepts and preserves `lsp` configuration, but it does not run language servers,
> expose LSP tools, or produce LSP diagnostics.

这个插件在 V2 的插件运行时里启动语言服务器，向 agent 暴露 LSP 工具，并在
`edit` / `write` / `patch` 之后把诊断附加到工具结果里。

## 它恢复什么、不恢复什么

| 能力 | 状态 |
| --- | --- |
| agent 可调用的诊断、hover、定义、引用、符号、重命名预览 | 恢复 |
| 修改文件后自动附加诊断到工具结果 | 恢复 |
| Desktop 编辑器里的红波浪线 / 跳转 / 补全 UI | **不恢复** |
| 语言服务器本身 | **不内置**；npm 服务器按需下载，原生服务器用系统里已有的 |

这个插件是给 **agent 用** 的，不是给 Desktop 的编辑器做 IDE 前端。

## 要求

- OpenCode Desktop / V2；
- Windows 自带的 PowerShell 5.1，或 PowerShell 7+；
- 至少有一种可用的语言服务器：npm 上的服务器会按需下载，Go/Rust/C/C++ 等原生服务器需要系统里已有对应工具链；
- 插件安装后默认关闭，需要在全局配置或插件选项里显式开启（见下文）。

## 安装

在仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\lsp\install.ps1
```

脚本会把插件目录的绝对路径合并进全局配置：

`%USERPROFILE%\.config\opencode\opencode.json`

已有配置会先备份为 `opencode.json.bak`。然后重载：

```powershell
opencode-cli.exe reload
```

Desktop 里也可以在输入框使用 `/reload` 斜杠命令，或重启 Desktop。

卸载：

```powershell
powershell -File .\desktop\shared\plugins\lsp\install.ps1 -Uninstall
```

## 启用开关（默认关闭）

LSP 服务器是任意可执行程序，可能被用来执行恶意代码。**插件安装后默认关闭**，
不会自动启动任何服务器。确认你信任当前项目和配置后，在全局配置里显式打开：

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "lsp": true
}
```

或者用插件选项：

```jsonc
{
  "plugins": [
    {
      "package": "<repo>/desktop/shared/plugins/lsp",
      "options": { "enabled": true }
    }
  ]
}
```

关闭：

```jsonc
{
  "lsp": false
}
```

项目级 `lsp` 字段默认**不能**打开 LSP，也不能注入服务器命令，避免克隆一个
不受信任的仓库就执行任意代码。确实需要按项目配置时，才显式开启：

```jsonc
{
  "plugins": [
    {
      "package": "<repo>/desktop/shared/plugins/lsp",
      "options": { "allowProjectConfig": true }
    }
  ]
}
```

开启后可以用 `lsp_servers` 查看状态；关闭时它会提示 LSP 未启用。

保存配置后建议执行一次 `opencode-cli reload`（Desktop 里也可以 `/reload`）。这是
运行时重载，不需要重启 Desktop；但关闭/重新开启会停止并重启语言服务器，LSP 进程内
的缓存（例如 tsserver 的项目图和诊断）会丢失，下次使用需要重新索引。已保存的会话
历史和模型上下文不会因此清空。不要在 agent 正在执行 LSP 工具调用时切换，否则那次
调用可能因为服务器被关闭而失败。

## 语言服务器

插件不打包语言服务器，但会利用 OpenCode 自带的 Bun 运行时下载 npm 上的服务器，
所以**不需要系统安装 Node.js**。

解析顺序：

1. 项目里的 `node_modules/.bin`；
2. `PATH`；
3. npm 上提供的服务器：`npx --yes`（如果系统有 Node）；
4. 没有 Node 时，用 OpenCode 自带的 Bun：`opencode-cli.exe x --bun ...`。

TypeScript 还需要 TypeScript 5.x 的 `lib/tsserver.js`。插件会依次查找项目、Bun
全局目录和常见 npm 全局目录；都找不到时，如果 `autoInstall` 和
`bootstrapTypeScript` 没有关闭，会用自带 Bun 安装一次 `typescript@5`。

Go、Rust、C/C++、Zig、Swift、Terraform、Lua、Java、Kotlin、C#、Ruby、OCaml、
Haskell、Nix、Clojure、Gleam、Dart、Elixir 等原生服务器需要系统里已有对应工具链。

第一次使用某个 npm 服务器会多花几秒下载，之后走缓存。

## 配置

### 复用 V1 的 `lsp`

插件会读取全局配置里的 `lsp` 字段：

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "lsp": true
}
```

对象形式可以覆盖或禁用单个服务器：

```jsonc
{
  "lsp": {
    "typescript": {
      "command": ["typescript-language-server", "--stdio"],
      "initialization": {
        "tsserver": { "path": "<path-to-typescript>/lib/tsserver.js" }
      }
    },
    "rust": { "disabled": true },
    "my-lang": {
      "command": ["my-language-server", "--stdio"],
      "extensions": [".mylang"],
      "languageIds": { ".mylang": "mylang" },
      "rootMarkers": ["mylang.toml"]
    }
  }
}
```

V1 的字段 `command`、`extensions`、`env`、`initialization`、`disabled` 都支持。
`rootMarkers`、`languageIds` 是这个插件额外支持的字段。

### 插件选项

```jsonc
{
  "plugins": [
    {
      "package": "<repo>/desktop/shared/plugins/lsp",
      "options": {
        "enabled": true,
        "diagnostics": true,
        "autoInstall": true,
        "bootstrapTypeScript": true,
        "allowProjectConfig": false,
        "timeout": 8000,
        "startTimeout": 60000,
        "coldTimeout": 60000,
        "settleMs": 400,
        "debug": false,
        "servers": {
          "typescript": {
            "command": ["typescript-language-server", "--stdio"]
          }
        },
        "disabled": ["rust"]
      }
    }
  ]
}
```

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `enabled` | `false` | 总开关；也可以用全局 `lsp: true` |
| `diagnostics` | `true` | 是否在 `edit`/`write`/`patch` 后注入诊断 |
| `autoInstall` | `true` | 允许 `npx` / 自带 Bun 下载 npm 服务器 |
| `bootstrapTypeScript` | `true` | 找不到 TypeScript 时用自带 Bun 安装 `typescript@5` |
| `allowProjectConfig` | `false` | 允许项目配置添加/覆盖服务器命令 |
| `timeout` | `8000` | warm 请求的单次 LSP 请求超时（毫秒） |
| `startTimeout` | `60000` | initialize 超时；包含首次下载服务器的时间 |
| `coldTimeout` | `startTimeout` | 冷启动后首次请求（含权威诊断、hover/definition 等）的等待上限；不影响 warm 请求的 `timeout` |
| `settleMs` | `400` | 收到诊断后等待更多通知的时间 |
| `debug` | `false` | 把 LSP 收发和 stderr 写到 `%TEMP%\opencode-lsp-debug.log` |
| `servers` | `{}` | 按 server id 覆盖内置服务器 |
| `disabled` | `[]` | 禁用内置服务器 id |

插件选项优先级高于 `lsp` 配置。

## 工具

注册在 `lsp` namespace 下，Code Mode 里是 `tools.lsp.*`：

| 工具 | 作用 |
| --- | --- |
| `lsp_servers` | 列出服务器、扩展名、命令是否可用、是否正在运行 |
| `lsp_config` | 显示合并后的实际配置，排查“为什么没启动” |
| `lsp_diagnostics` | 单个文件的诊断 |
| `lsp_workspace_diagnostics` | 扫描一个目录（默认最多 20 个文件） |
| `lsp_hover` | 类型/文档 hover |
| `lsp_definition` | 跳转定义 |
| `lsp_references` | 查找引用 |
| `lsp_symbols` | 文档符号或工作区符号 |
| `lsp_rename` | 重命名**预览**（不写文件） |
| `lsp_code_actions` | 快速修复 / 重构列表 |
| `lsp_restart` | 停掉某个文件的服务器，下次请求重新启动 |

位置参数统一使用 **1 开始的 line / character**。

## 自动诊断

`edit`、`write`、`patch` 成功后会附加 error/warning 诊断：

```text
<lsp-diagnostics file="src/foo.ts">
src/foo.ts:4:14 - error: Type 'boolean' is not assignable to type 'number'.
</lsp-diagnostics>
```

服务器没装、启动失败或超时都只是跳过诊断，不会阻断编辑。自动诊断只在能找到项目根
标记（`tsconfig.json`、`package.json`、`go.mod` 等）时运行，避免对散落文件误报。
觉得太吵时设 `"diagnostics": false`。

冷启动时，插件会在第一次工具调用或第一次编辑内部等待语言服务器就绪（等待上限为
`coldTimeout`；hover/definition/references 等非诊断请求在 cold 状态下也使用该预算），
并用 `$/progress` 或文档重新校验确认诊断已权威完成后再返回/附加；之后的请求走热缓存。
未就绪或超时会明确报错/跳过，不会把等待超时伪装成 `No diagnostics.`。

## 验证

```powershell
powershell -File .\desktop\shared\plugins\lsp\verify.ps1 -Deep
```

已在 OpenCode Desktop 2.6.1 / 2.6.3 / 2.6.7（Windows）上复核插件加载与 `lsp_servers` 工具。完整测试和测试来源见 [`tests/README.md`](tests/README.md)：

```powershell
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1
```

## 已知限制

- **不是 V1 的完整替代**：npm 上的服务器会通过自带 Bun 按需下载；Go / Rust /
  C/C++ 等原生服务器仍需要系统里已有对应工具链。首次使用 npm 服务器会多花几秒
  下载，之后走缓存。
- **没有 Desktop 编辑器 UI**：没有红波浪线、补全、跳转面板。需要这些请继续用
  VS Code / JetBrains，或等 OpenCode 官方恢复 LSP。
- **重命名只预览**：`lsp_rename` 返回文件与编辑数量，不落盘；真正修改仍走
  `edit` / `patch`，便于审查。
- **工作区诊断是启发式扫描**：会跳过 `node_modules`、`.git`、`dist`、`target`
  等目录，并受 `maxFiles` 限制。
- **服务器进程以项目权限运行**：只配置你信任的 `command`；不要为不受信任的
  仓库打开 `allowProjectConfig`。
