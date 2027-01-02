# 维护手册

这份文档给要新增、修改或发布条目的人。只想使用插件，看根 [README](../README.md)。

## 先决定放哪里

目录按“定制作用在哪个客户端”划分，不按实现语言或文件类型。

| 目录 | 放什么 |
| --- | --- |
| `desktop/shared/` | Windows / macOS / Linux 通用的 Desktop 定制 |
| `desktop/windows/`、`macos/`、`linux/` | 确实依赖某个系统路径、API 或安装方式的 Desktop 定制 |
| `cli-tui/` | CLI / TUI 的主题、键位、TUI 插件；V1 与 V2 配置不同的条目按 `v1/`、`v2/` 分开维护 |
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
6. CLI / TUI 条目同样包含 README、配置模板、install/verify 和 tests；V1 与 V2 写法不同时分别放在 `cli-tui/v1/` 与 `cli-tui/v2/`，不要合并或覆盖。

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
- 实现细节、调查过程放 `docs/desktop-internals.md`；兼容性判定、验证记录和各 Desktop 版本变化放 `docs/compatibility.md`。
- 限制要如实写。不要为了显得完整而列一堆“支持的客户端”，读者关心的是自己用的那个能不能用。
- 不写本机绝对路径、日志原文或任何凭据。
- 验证记录和兼容性文档只写版本、平台、现象与结论，不写个人机器的会话数量、键位状态、插件启用列表等本地配置。
- 不提交二进制文件（如 `.exe` / `.dll`）；需要原生程序时随安装脚本在本地编译，`tools/check-public.ps1` 会拒绝已跟踪的二进制。

条目 README 章节白名单（二级标题只允许这些；需要时把细节并入对应章节）：

```text
## 是什么 / ## 作用 / ## 它做什么
## 要求
## 安装
## 使用
## 限制
## 卸载
```

条目 README 禁止项：

- 不写代码行数、源码文件名、算法/去重流程、内部机制；
- 不写状态字段、日志字段、迁移历史、备份/回滚实现细节；
- 不写工具/编译器/脚本文件名（如 `csc.exe`、`state.json`、`msys-bash.cs`）或缩写（如 `CAS`）；
- 不列测试用例、测试结果或 `tests/...` 文件清单；
- 不写评审回应、自我辩护或“不再用……”“修复了……”之类历史说明；
- `tools/check-public.ps1` 对 Desktop 条目的 README 做章节白名单与上述实现词黑名单检查。

## 编码边界

数据文件继续用 `_compat.ps1` 的 `Write-Utf8Text`（UTF-8 无 BOM）；PowerShell 脚本保持 ASCII / `\uXXXX` 或 UTF-8 with BOM，不用 `Set-Content -Encoding UTF8`。子进程管道显式按 UTF-8 无 BOM 字节读写，不依赖调用方控制台代码页。

wrapper 在独占控制台（`GetConsoleProcessList` 只有自身）时无论标准流是否为管道都切换控制台代码页到 UTF-8，退出时不恢复；仅在共享控制台且标准输入/输出都是真实交互控制台句柄时临时切换并退出恢复，共享控制台的管道/重定向不改；标准流只做字节转发，不增删 BOM。机器相关的 `extra_path` 只写本机 wrapper `.conf`，不写共享仓库或 Windows 用户/系统 PATH。

## 新增条目

- [ ] 选对 target 目录（Desktop 先考虑 `shared/`；CLI / TUI 按 V1 / V2 分目录维护）。
- [ ] 条目 README 写明：作用、要求、安装、使用、卸载、限制。
- [ ] `install` 只合并必要配置，修改前备份；遇到无法安全合并的配置（例如已有优先的 `opencode.jsonc`）提示用户手动处理，不要覆盖。
- [ ] `verify` 至少检查：文件齐全、全局配置指向本目录、服务端或客户端能加载。依赖 App 内部结构的再加 `-Deep`。
- [ ] 能自动测试的行为放进 `tests/`。
- [ ] Windows 脚本同时支持系统自带的 PowerShell 5.1 和 PowerShell 7+；宿主差异放进条目内的 `_compat.ps1`。非 Windows 目标（例如 Linux/macOS 的 CLI/TUI）不要求使用 PowerShell 或满足这一条。
- [ ] 在所属目录的 README 和根 README 里登记。
- [ ] 在 `CHANGELOG.md` 记录变更，并在 `docs/requirements.md` 增改对应需求（每段只允许一个「应」）。
- [ ] 提交前跑 `tools/check-public.ps1`。

## 兼容性策略

`verify.ps1` 不以 OpenCode Desktop 版本号作为放行条件，也不维护硬编码的“支持版本白名单”：它检查插件实际依赖的结构。但每次 Desktop 升级仍需在新版本上实际复核行为，并按结果更新里程碑 tag 与插件安装分配；`verify.ps1 -Deep` 全绿只表示文件、配置和结构检查通过，不代表界面行为没有冲突。OpenCode Desktop 2.6.1+ 使用 Rune / Psychoscript 插件：

- Psychoscript 窗口半：`plugin.toml`（`id` / `name` / `version` / `contract` / `entry` / `capabilities`）+ `init.js`（`require("@opencode/plugin")` 的 `defineWindow` 和 `require("@opencode/ui")`）；
- `AddCommand`、`AddComposerPill`、`AddSlot`、`AddDialog`、`AddPopover`、`Sessions`、`Composer`、`Server.RpcAsync` 等契约；
- 服务端 TypeScript 插件入口（`index.ts`）和 `/api/session/:id/move`、`/api/rpc/...` 等接口；
- 旧版 Electron 插件（`@opencode/plugin/gui`、`gui-experimental.cjs`、`app.asar` DOM 标记）只作为 2.5.1 及以前的历史兼容记录保留在文档中，不再用于新增插件。

`verify.ps1 -Deep` 检查这些文件和接口结构。全绿表示当前插件文件与配置完整；是否推荐启用按「版本里程碑」的分配判断，历史验证样本记录在 [`compatibility.md`](compatibility.md)。

Desktop 升级后的处理顺序：

1. 先确认当前 Desktop 版本对应的里程碑 tag 与插件安装建议；还没有对应里程碑时按新版本重新评估，不假设旧 tag 的兼容承诺继续成立。
2. 正常使用一次，并跑对应条目的 `verify.ps1 -Deep`、测试和必要的实际界面确认。
3. 如果 `verify.ps1 -Deep` 报文件、配置或 API 缺失，按 [`compatibility.md`](compatibility.md) 中对应版本的小节（如 2.6.1 / 2.6.3）检查 `plugin.toml` / `init.js`、槽位和客户端 API；对话框/菜单空白通常先检查 `ui.row/col/box` 的子节点是否传成了数组。
4. 如果插件完全不在 `Settings > Extensions > Plugins`，说明 Psychoscript 插件加载方式变了，按最新官方文档迁移。
5. 优先用官方插件 API（当前是 Psychoscript 的 `plugin.toml` + `init.js`），不要直接修改安装包或旧 `app.asar`。

插件失效时应该只失去自己的功能，不能让 Desktop 无法启动。`run()` 里条件不满足就返回 `false`，把按键或操作交还给 App。

## 版本里程碑

- 仓库按已验证的 OpenCode Desktop 版本打 tag，格式 `<desktop-version>-v0.<n>.0`（例如 `2.5.1-v0.1.0`、`2.6.1-v0.2.0`、`2.6.3-v0.3.0`）；每个 tag 只承诺对应 Desktop 版本的兼容性，不提前使用 `v1.0.0` 这类正式版版本号。
- 打 tag 前必须保证该 tag 下所有相关 `verify.ps1 -Deep`、`tests/` 和 `tools/check-public.ps1` 通过，并实际复核界面行为；`verify` 全绿不能单独作为兼容性结论。tag 内不能保留“已知失败”或“未处理的冲突”。
- `verify.ps1 -Deep` 不能只匹配源码字符串：要对依赖的运行时权限前提（如非内置插件调用 `Commands.Run` 只能运行自己的命令）做否定检查；已知在当前 Desktop 上无法工作的命令不应继续留在插件或快捷键页里假装可用。
- 上游变化导致插件与新版本冲突时，要在该 tag 里给出明确的版本分配：哪些 Desktop 版本推荐安装 / 默认启用，哪些版本可选或推荐不安装，已安装用户如何通过 `Settings > Extensions > Plugins` 禁用（需要时卸载）。README、条目 README、`CHANGELOG.md`、`docs/compatibility.md` 和 tag 说明保持一致。
- 安装、自检脚本必须跟随当前 Desktop 的安装布局（Electron 2.5.1 及以前 vs Rune 2.6.1+），旧路径只在对应旧版本 tag 中保留，不能带进新版本 tag。

## 发布前检查

```powershell
# 私有语境、本机路径、疑似凭据
powershell -File .\tools\check-public.ps1

# 安装状态与结构兼容性
powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\composer-tab-lock\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\net-proxy\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\lsp\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\session-overview\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\session-directory\verify.ps1 -Deep
powershell -File .\desktop\windows\plugins\msys-shell\verify.ps1 -Deep

# CLI / TUI 键位（V1 / V2 分开）
powershell -File .\cli-tui\v1\keybinds\verify.ps1 -Deep
powershell -File .\cli-tui\v2\keybinds\verify.ps1 -Deep
powershell -File .\cli-tui\v1\keybinds\windows-terminal\verify.ps1
powershell -File .\cli-tui\v2\keybinds\windows-terminal\verify.ps1
powershell -File .\cli-tui\v1\keybinds\tests\test.ps1
powershell -File .\cli-tui\v2\keybinds\tests\test.ps1

# 旧 Electron 无头测试：Rune 版本提示 Skipped 并退出 0（历史保留）
powershell -File .\desktop\shared\plugins\enter-newline\tests\test.ps1
powershell -File .\desktop\shared\plugins\net-proxy\tests\test.ps1

# opencode-lsp 协议与真实语言服务器测试
powershell -File .\desktop\shared\plugins\lsp\tests\run.ps1

# msys-shell 安装/回滚隔离测试
powershell -File .\desktop\windows\plugins\msys-shell\tests\test.ps1
```

`verify` 检查插件文件、manifest、全局配置、关键 API 调用；涉及服务端的插件还会查询服务端日志和插件条目。报错时先看它打印的版本和失败项，再对照 [`compatibility.md`](compatibility.md)。

## 文档地图

| 文档 | 内容 |
| --- | --- |
| [根 README](../README.md) | 使用者入口：功能、安装、使用、限制 |
| 各条目 README | 单个插件的完整用法和限制 |
| [`maintenance.md`](maintenance.md) | 目录规则、条目形状、新增条目、版本里程碑、发布前检查与文档地图 |
| [`compatibility.md`](compatibility.md) | 兼容性怎么判定、历史验证记录、各 Desktop 版本的变化、升级后的排查流程 |
| [`desktop-internals.md`](desktop-internals.md) | `app.asar` / Rune DLL、GUI/Psychoscript 插件加载、composer DOM、设置存储等调查笔记 |
| [`requirements.md`](requirements.md) | 功能需求基线，每段用唯一一个「应」描述一条需求 |
| [`CHANGELOG.md`](../CHANGELOG.md) | 版本变更 |
