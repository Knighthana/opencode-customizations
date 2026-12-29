# tests

## 一键测试

不需要系统安装 Node.js；通过 OpenCode Desktop 自带的 Bun 运行：

```powershell
# 完整测试：协议、配置、fake server、真实 TS/JSON 服务器
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1

# 只跑快速测试，跳过真实语言服务器下载/启动
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1 -SkipIntegration
```

退出码 `0` 表示通过；`1` 表示有失败。真实 TS/JSON 服务器的首次运行可能要下载
依赖，之后走缓存。

## 测试来源（不是照着实现写）

测试用例和 fixture 有意选用公开的高星仓库作为来源：

| 来源 | 用途 | 许可 |
| --- | --- | --- |
| [`microsoft/language-server-protocol`](https://github.com/microsoft/language-server-protocol) 3.17 `metaModel.json` | 校验方法名、消息方向、`InitializeParams` / `PublishDiagnosticsParams` 字段 | CC-BY-4.0 |
| [`neovim/neovim`](https://github.com/neovim/neovim) `test/functional/fixtures/fake-lsp-server.lua` | 初始化、full-sync didOpen/didChange、`workspace/configuration`、shutdown/exit 场景 | Apache-2.0（含 Vim 许可组件） |
| [`typescript-language-server/typescript-language-server`](https://github.com/typescript-language-server/typescript-language-server) `test-data/` | 真实的 TS hover/definition/references/symbols/rename fixture | MIT |
| Microsoft LSP 3.17 规范 | JSON-RPC 请求/通知方向与参数形状 | CC-BY-4.0 |

具体 commit、文件路径和许可证文本见
[`fixtures/NOTICE.md`](fixtures/NOTICE.md)。

## 测试分组

| 分组 | 验证内容 |
| --- | --- |
| `protocol` | 插件用到的每个 LSP 方法都存在于 3.17 metaModel，且方向正确；初始化/诊断参数包含必需字段 |
| `config` | V1/V2 的 `lsp: true/false/{}`、单服务器 `disabled`、插件 `options.servers/disabled`、扩展名继承 |
| `registry` | 扩展名到服务器、root marker、`languageId` 解析 |
| `client` | fake server 生命周期；initialize/initialized/didOpen/didChange/shutdown/exit；服务端 `workspace/configuration`、`workspace/workspaceFolders`、`client/registerCapability`、`workspace/applyEdit` 的响应；Windows 盘符大小写 URI 归一化 |
| `cold start` | 进程 PID/冷热状态；`$/progress` 期间忽略暂态空诊断；无 progress 的空发布经 documentSymbol barrier + 同内容 didChange 重新校验；非诊断请求也走冷启动预算；pull `full` 与 pull 超时；冷启动超时抛 `LspNotReadyError` 而不是返回空；服务器退出拒绝等待中的请求 |
| `integration: typescript` | 真实 `typescript-language-server` 的 TS2322 诊断、hover、definition、references、document symbols、rename |
| `integration: json` | 真实 `vscode-json-language-server` 的 trailing comma 诊断 |

## fake server

`fixtures/fake-lsp-server.mjs` 是给客户端测试用的最小 LSP 服务器，行为场景参考
Neovim 的 fake server，但用 JavaScript 重写。它把收到的每条消息写到
`FAKE_LSP_LOG`，测试据此断言客户端发出的字段和响应。

`fake-lsp.ps1` 则保留给插件内的 `selfTest` 使用：

```jsonc
{
  "plugins": [
    {
      "package": "<repo>/desktop/shared/plugins/lsp",
      "options": { "selfTest": true }
    }
  ]
}
```

重载后读取 `%TEMP%\opencode-lsp-selftest.json`，`ok: true` 表示协议层正常。

## 手动验证真实服务器

插件默认关闭；手动验证前先确保全局配置有 `"lsp": true`，或在插件 options 里设置
`"enabled": true`。

插件默认会利用 OpenCode 自带的 Bun 自动下载 `typescript-language-server`，并在
找不到 TypeScript 5.x 时自动执行 `bun add -g typescript@5`。所以通常不需要手动
安装 Node.js。

如果想手动控制版本：

```powershell
npm install -g typescript-language-server typescript@5
```

然后配置绝对命令：

```jsonc
{
  "plugins": [
    {
      "package": "<repo>/desktop/shared/plugins/lsp",
      "options": {
        "servers": {
          "typescript": {
            "command": ["typescript-language-server", "--stdio"]
          }
        }
      }
    }
  ]
}
```

如果 `lsp_servers` 显示 `available`，但 `lsp_diagnostics` 报
`Could not find a valid TypeScript installation`，在 `initialization` 里指定
`tsserver.path`。TypeScript 7 的包不再提供 `lib/tsserver.js`，
`typescript-language-server` 目前仍需要 TypeScript 5.x 的 `tsserver.js`。
