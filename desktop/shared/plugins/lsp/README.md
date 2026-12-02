# opencode-lsp

给 **OpenCode V2 / Desktop** 补回语言服务器能力（LSP）的服务端插件。

OpenCode V2 的迁移文档写得很明确：

> V2 accepts and preserves `lsp` configuration, but it does not run language servers,
> expose LSP tools, or produce LSP diagnostics.

也就是说，`lsp` 配置还认得，但 V2 本身不会启动语言服务器。这个插件在 V2 的
插件运行时里启动语言服务器，并向 agent 暴露 LSP 工具，同时在 `edit` / `write` /
`patch` 之后把诊断附加到工具结果里。

## 它恢复什么、不恢复什么

| 能力 | 状态 |
| --- | --- |
| agent 可调用的诊断、hover、定义、引用、符号、重命名预览 | 恢复 |
| 修改文件后自动附加诊断到工具结果 | 恢复 |
| Desktop 编辑器里的红波浪线 / 跳转 / 补全 UI | **不恢复** |
| 语言服务器本身（gopls、rust-analyzer、ts-ls 等） | **不内置**；npm 服务器按需下载，原生服务器用项目/系统里已有的 |

这个插件是给 **agent 用** 的，不是给 Desktop 的编辑器做 IDE 前端。Desktop 的
编辑器 UI 仍由 App 自己决定；插件只影响会话里模型能调用什么、能看到什么。

## 安装

在 `opencode-customizations` 仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\lsp\install.ps1
```

脚本会把插件目录的绝对路径合并进全局配置：

`%USERPROFILE%\.config\opencode\opencode.json`

已有配置会先备份为 `opencode.json.bak`。然后重载配置：

```powershell
opencode-cli.exe reload
```

Desktop 里也可以按 `Ctrl+R`，或重启 Desktop。

卸载：

```powershell
powershell -File .\desktop\shared\plugins\lsp\install.ps1 -Uninstall
```

## 语言服务器的前提

插件不打包语言服务器，但会利用 OpenCode 自带的 Bun 运行时自动下载 npm 上的服务器。
这个 Bun 就是 `opencode-cli.exe` 本身：设置 `BUN_BE_BUN=1` 后它会以 `bun` 的身份
运行，所以**不需要系统安装 Node.js**。

解析顺序：

1. 项目里的 `node_modules/.bin`；
2. `PATH`；
3. npm 上提供的服务器：`npx --yes`（如果系统有 Node）；
4. 没有 Node 时，用 OpenCode 自带的 Bun：`opencode-cli.exe x --bun ...`。

第一类（TypeScript / JavaScript / JSON / CSS / HTML / YAML / Bash / PHP /
Prisma / Svelte / Astro / Vue）会走上面的 npm 路径。第一次使用某个服务器时，
Bun 会把它下载到自己的缓存，可能多花几秒。

TypeScript 还有一个额外要求：`typescript-language-server` 需要 TypeScript 5.x 的
`lib/tsserver.js`。插件会依次查找：

- 项目及上级目录的 `node_modules/typescript/lib/tsserver.js`；
- `~/.bun/install/global/node_modules/typescript/lib/tsserver.js`；
- `%APPDATA%\npm\node_modules\typescript\lib\tsserver.js`；
- `/usr/local/lib/node_modules/...`、`/usr/lib/node_modules/...`。

都找不到时，如果 `autoInstall` 和 `bootstrapTypeScript` 没有关闭，插件会用自带的
Bun 执行一次 `bun add -g typescript@5`，然后继续。第一次会多花几秒。

第二类（Go / Rust / C/C++ / Zig / Swift / Terraform / Lua / Java / Kotlin /
C# / Ruby / OCaml / Haskell / Nix / Clojure / Gleam / Dart / Elixir）使用系统里
已有的服务器可执行文件，插件不会替它们下载。

`lsp_servers` 工具会列出每个服务器是 `available` 还是 `missing`，缺失时会给出
安装提示。

## 配置

### 直接复用 V1 的 `lsp`

插件会读取全局和项目配置里的 `lsp` 字段，所以原来的写法继续可用：

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "lsp": true
}
```

`lsp: false` 会关闭全部服务器。对象形式可以覆盖或禁用单个服务器：

```jsonc
{
  "lsp": {
    "typescript": {
      "command": ["typescript-language-server", "--stdio"],
      "initialization": {
        "tsserver": { "path": "/path/to/typescript/lib/tsserver.js" }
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
`rootMarkers`、`languageIds` 是这个插件额外支持的字段，用来决定工作区根和
LSP `languageId`。

### 插件选项

也可以只对插件本身配置，不改 `lsp`：

```jsonc
{
  "plugins": [
    {
      "package": "<repo>/desktop/shared/plugins/lsp",
      "options": {
        "diagnostics": true,
        "autoInstall": true,
        "bootstrapTypeScript": true,
        "timeout": 8000,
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

插件选项优先级高于 `lsp` 配置。

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `enabled` | `true` | `false` 关闭全部服务器 |
| `diagnostics` | `true` | 是否在 `edit`/`write`/`patch` 后注入诊断 |
| `autoInstall` | `true` | 允许 `npx` / 自带 Bun 下载 npm 服务器 |
| `bootstrapTypeScript` | `true` | 找不到 TypeScript 时用自带 Bun 安装 `typescript@5` |
| `timeout` | `8000` | 单次 LSP 请求超时（毫秒） |
| `startTimeout` | `60000` | initialize 超时；包含首次下载服务器的时间 |
| `settleMs` | `400` | 收到诊断后等待更多通知的时间 |
| `debug` | `false` | 把 LSP 收发和 stderr 写到 `%TEMP%\opencode-lsp-debug.log` |
| `servers` | `{}` | 按 server id 覆盖内置服务器 |
| `disabled` | `[]` | 禁用内置服务器 id |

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

位置参数统一使用 **1 开始的 line / character**，和大多数编辑器显示一致。

## 自动诊断

插件注册 `tool.execute.after` hook。`edit`、`write`、`patch` 成功后会：

1. 从工具输入里取出受影响的文件（`path` / `filePath` / patch 的
   `*** Update File:` 等）；
2. 找到对应语言服务器，打开/同步文件；
3. 取 `error` 和 `warning` 级诊断；
4. 以 `<lsp-diagnostics file="...">...</lsp-diagnostics>` 追加到工具结果。

这样做不会阻断编辑：服务器没装、启动失败、超时都只是跳过诊断，编辑本身照常成功。
自动诊断只在能找到项目根标记（`tsconfig.json`、`package.json`、`go.mod` 等）时
运行，避免对没有项目上下文的散落文件产生大量误报。
如果觉得诊断太吵，设 `"diagnostics": false`。

## 行为细节

- 一个服务器按 `server id + 工作区根` 缓存；同一项目内复用进程。
- 打开文件时发送 `textDocument/didOpen`；内容变化时发送全量
  `textDocument/didChange`（`textDocumentSync = 1`）。
- 支持 push 诊断（`textDocument/publishDiagnostics`）和 pull 诊断
  （`textDocument/diagnostic`，如果服务器声明了 `diagnosticProvider`）。
- 服务器请求 `workspace/configuration`、`workspace/workspaceFolders`、
  `client/registerCapability`、`workspace/applyEdit` 等会得到合理响应；
  `workspace/applyEdit` 一律返回 `{ applied: false }`，插件不会偷偷改文件。
- 插件卸载时会对所有服务器发 `shutdown` / `exit`，然后清理缓存。

## 自检

基础检查：

```powershell
powershell -File .\desktop\shared\plugins\lsp\verify.ps1
```

它检查：

- 全局配置是否指向这个插件目录；
- `opencode-cli.exe plugin list` 是否列出 `opencode-lsp`；
- `index.ts` 和 `lib/` 是否存在。

完整测试（协议 metaModel、配置、fake server、真实 TS/JSON 服务器）：

```powershell
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1
```

跳过真实语言服务器的快速版本：

```powershell
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1 -SkipIntegration
```

测试来源和分组见 [`tests/README.md`](tests/README.md) 与
[`tests/fixtures/NOTICE.md`](tests/fixtures/NOTICE.md)。核心来源是
`microsoft/language-server-protocol` 的 3.17 metaModel、Neovim 的 fake LSP
测试场景，以及 `typescript-language-server` 的公开 test-data。

协议级自检（使用 `tests/fake-lsp.ps1`，不需要真实语言服务器）：

在插件选项里临时加：

```jsonc
{
  "selfTest": true
}
```

重载后读取：

```text
%TEMP%\opencode-lsp-selftest.json
```

`ok: true` 表示 initialize、诊断、hover、definition、references、
documentSymbol 全部走通。自检只用于开发/升级后验证，平时不要开着。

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
- **服务器进程以项目权限运行**：只配置你信任的 `command`；不要把不受信任的
  仓库配置直接拿来用。

## 目录

```text
lsp/
├─ index.ts              # 插件入口：工具注册、自动诊断 hook、实例缓存
├─ lib/
│  ├─ client.ts          # LSP JSON-RPC / stdio 客户端
│  ├─ config.ts          # 读取 V1/V2 的 lsp 配置并合并插件选项
│  ├─ format.ts          # 诊断/位置/符号/rename 的文本格式化
│  ├─ servers.ts         # 内置服务器表、命令解析、根目录探测
│  ├─ types.ts           # 共用类型
│  └─ uri.ts             # path <-> file:// URI
├─ tests/
│  ├─ run.ts              # 测试入口：metaModel、配置、fake、真实服务器
│  ├─ run.ps1             # 用自带 Bun 启动 run.ts
│  ├─ fixtures/           # LSP metaModel、TS/JSON fixture、fake server
│  └─ fake-lsp.ps1        # 插件 selfTest 用的最小 LSP 服务器
├─ install.ps1
├─ verify.ps1
└─ README.md
```
