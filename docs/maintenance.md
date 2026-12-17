# 维护手册

这份文档给要新增、修改或发布条目的人。只想使用插件，看根 [README](../README.md)。

## 先决定放哪里

目录按“定制作用在哪个客户端”划分，不按实现语言或文件类型。

| 目录 | 放什么 |
| --- | --- |
| `desktop/shared/` | Windows / macOS / Linux 通用的 Desktop 定制 |
| `desktop/windows/`、`macos/`、`linux/` | 确实依赖某个系统路径、API 或安装方式的 Desktop 定制 |
| `cli-tui/` | CLI / TUI 的 `cli.json`、主题、键位、TUI 插件 |
| `mobile/` | 移动端或窄屏客户端 |
| `web/` | 浏览器里的 OpenCode Web UI |
| `docs/` | 全仓库文档 |
| `shared/`（按需创建） | 明确跨客户端共用的代码或资源 |

判断规则：

1. 先看用户在哪里使用它，再看代码放在哪里。
2. Desktop 条目优先放 `shared/`；只有确实需要分系统时才拆到 `windows|macos|linux/`。
3. 同一功能不要按操作系统复制三份。平台差异写进条目 README 的支持表。
4. Mobile 和 Web 不继承 Desktop 的假设，输入方式、安装路径和可用 API 都要单独验证。
5. 条目自包含：`README.md`、`install.*`、`verify.*`、`tests/` 和插件本体放在同一个目录。

## 条目形状

```
<target>[/<os>]/plugins/<id>/
├─ README.md      给使用者的说明
├─ install.*      安装 / 卸载
├─ verify.*       安装状态与兼容性自检
├─ tests/         能自动化的行为测试
└─ <payload>      插件或配置本体
```

对 GUI 插件来说，目录名 `<id>` 就是插件 id。

## README 写什么

条目 README 面向第一次打开仓库的人，只回答四个问题：

1. 这是什么，解决什么问题；
2. 需要什么条件，装起来复杂不复杂；
3. 装完怎么用；
4. 有什么限制，升级后可能发生什么。

写作规则：

- 根 README 保持短，只做功能索引和快速安装；细节放条目 README。
- 不在 README 里写仓库内部约定、个人环境、内部规划或实现草稿。
- 实现细节、调查过程放 `docs/desktop-internals.md`；兼容性判定和历史样本放 `docs/compatibility.md`。
- 限制要如实写。不要为了显得完整而列一堆“支持的客户端”，读者关心的是自己用的那个能不能用。
- 不写本机绝对路径、日志原文或任何凭据。

## 新增条目

- [ ] 选对 target 目录（Desktop 先考虑 `shared/`）。
- [ ] 条目 README 写明：作用、要求、安装、使用、卸载、限制。
- [ ] `install` 只合并必要配置，修改前备份；遇到无法安全合并的配置（例如已有优先的 `opencode.jsonc`）提示用户手动处理，不要覆盖。
- [ ] `verify` 至少检查：文件齐全、全局配置指向本目录、服务端或客户端能加载。依赖 App 内部结构的再加 `-Deep`。
- [ ] 能自动测试的行为放进 `tests/`。
- [ ] Windows 脚本同时支持系统自带的 PowerShell 5.1 和 PowerShell 7+；宿主差异放进条目内的 `_compat.ps1`。
- [ ] 在所属目录的 README 和根 README 里登记。
- [ ] 在 `CHANGELOG.md` 记录变更。
- [ ] 提交前跑 `tools/check-public.ps1`。

## 兼容性策略

仓库不维护“支持版本白名单”。版本号不是契约，插件真正依赖的是可检查的结构：

- GUI 插件 API（`@opencode/plugin/gui`，目前是 experimental）；
- `/api/plugin/gui` 端点；
- 输入框内部 DOM 标记，例如 `data-component="composer"`、`data-component="composer-editor"`、`data-suggestion-id`。

`verify.ps1 -Deep` 直接检查这些结构。全绿即兼容；历史验证样本记录在 [`compatibility.md`](compatibility.md)，不需要每出一个 Desktop 版本就回来改表。

Desktop 升级后的处理顺序：

1. 先正常使用一次。行为正确就通常不需要动作。
2. 想确认或功能异常时，跑对应条目的 `verify.ps1 -Deep` 和行为测试。
3. 如果 `App still has ...` 失败，说明内部 DOM 标记变了：更新插件里的选择器，跑行为测试，再跑自检。
4. 如果插件完全不在 `Settings > Extensions > Plugins`，说明 GUI 插件加载方式变了，按最新官方文档迁移。
5. 优先用官方插件 API，不要直接修改 `app.asar`。字节补丁每次 Desktop 更新都要重新定位。

插件失效时应该只失去自己的功能，不能让 Desktop 无法启动。`run()` 里条件不满足就返回 `false`，把按键或操作交还给 App。

## 发布前检查

```powershell
# 私有语境、本机路径、疑似凭据
powershell -File .\tools\check-public.ps1

# 安装状态与结构兼容性
powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\net-proxy\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\lsp\verify.ps1 -Deep
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1 -Deep

# 行为测试（需要 Chrome 或 Edge）
powershell -File .\desktop\shared\plugins\enter-newline\tests\test.ps1
powershell -File .\desktop\shared\plugins\net-proxy\tests\test.ps1

# opencode-lsp 协议与真实语言服务器测试
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1

# msys-shell 安装/回滚隔离测试
powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
```

`verify` 会通过内置 CLI 查询服务端状态和 GUI bundle，运行时尽量让 Desktop 处于运行状态。报错时先看它打印的版本和失败项，再对照 [`compatibility.md`](compatibility.md)。

## 文档地图

| 文档 | 内容 |
| --- | --- |
| [根 README](../README.md) | 使用者入口：功能、安装、使用、限制 |
| 各条目 README | 单个插件的完整用法和限制 |
| [`compatibility.md`](compatibility.md) | 兼容性怎么判定、历史验证记录、升级后的排查流程 |
| [`desktop-internals.md`](desktop-internals.md) | `app.asar`、GUI 插件加载、composer DOM、设置存储等调查笔记 |
| [`CHANGELOG.md`](../CHANGELOG.md) | 版本变更 |
