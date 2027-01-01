# OpenCode Desktop internals（调查笔记）

这份笔记记录做 Desktop 插件（`enter-newline`、`net-proxy`、`opencode-lsp`、`session-overview`、`session-directory`、`msys-shell`）时确认过的 Desktop 结构，方便下次升级后快速定位，而不是重新翻一遍 `app.asar`。内容覆盖 **OpenCode Desktop 2.3.0 / 2.3.2 / 2.4.4 / 2.5.1 / 2.6.1 / 2.6.3 / 2.6.4–2.6.6（预备）/ 2.6.7**（CLI 2.3.0 / 2.3.2 / 2.4.4 / 2.5.1 / 2.6.1 / 2.6.3 / 2.6.7）；其中 2.6.1 起不再使用 `app.asar`，见文末 Rune 调查笔记。

## 安装位置（Windows，Electron 2.5.1 及以前）

> 本节以及后面的 GUI 插件加载、DOM 标记、内置 Bun、设置存储等内容记录的是 Electron 时期；OpenCode Desktop 2.6.1+（Rune）的安装位置与插件格式见文末 Rune 调查笔记。

| 内容 | 路径 |
| --- | --- |
| 程序 | `%LOCALAPPDATA%\Programs\ai.opencode.desktop` |
| 渲染层/主进程代码 | `resources\app.asar` |
| 内置 CLI | `resources\opencode-cli.exe` |
| 用户数据 | `%APPDATA%\ai.opencode.desktop` |
| 日志 | `%APPDATA%\ai.opencode.desktop\logs\<timestamp>\{main,renderer}.log` |
| 全局配置 | `%USERPROFILE%\.config\opencode\opencode.json(c)` |

它是一个 Electron 应用，渲染层通过自定义协议 `oc://renderer/...` 加载。

## GUI 插件如何加载（Electron 2.5.1 及以前）

- 全局配置里的 `plugins` 支持 npm 包名、本地目录、`file://` 路径。
- 本地目录没有 `package.json` 时：
  - 目录名就是插件 id；
  - 根目录的 `gui-experimental.cjs`（或 `.js`）就是 GUI bundle；
  - 服务端还会找 `server`/`index`、`tui` 等入口；纯 GUI 插件可以没有它们。
- bundle 是 CommonJS，由宿主用类似下面的方式求值：

  ```js
  new Function("require", "module", "exports", code)(host.require, module, module.exports)
  ```

  `require("@opencode/plugin/gui")` 由宿主提供，不需要 npm install 或构建。
- bundle 的 `module.exports`（或 `.default`）必须是 `Plugin.define({...})` 的结果，
  且至少包含 `setup` 或 `main`。
- GUI 插件没有自己的 id 字段，id 来自插件包/目录名。

相关 API：

```powershell
opencode-cli.exe plugin list
opencode-cli.exe api get "/api/plugin/gui?id=<id>"
```

`/api/plugin/gui` 返回的 `data.code` 就是当前生效的 bundle，`data.revision` 是服务端
算出的修订值（不等于文件 SHA-256，比较内容更可靠）。

## 命令快捷键与输入框

- 命令注册表在 `document` 上以 **capture** 阶段监听 `keydown`。
- 命令字段（GUI 插件）：
  - `bind`：默认快捷键；
  - `editable: true`：焦点在文本框/可编辑区域时也生效；
  - `scope`：CSS 选择器，焦点必须位于其中；
  - `run()` 同步返回 `false`：放弃该按键，事件继续传给目标。
- 输入框（composer）内部标记（2.3.0）：

  ```html
  <form data-component="composer">
    ...
    <div data-component="composer-scroll">
      <div data-component="composer-editor" role="textbox" aria-multiline="true">
        ...
      </div>
    </div>
    <button data-action="composer-submit">...</button>
  </form>
  ```

  补全/历史/斜杠命令弹层是 form 的兄弟节点，行上带 `data-suggestion-id`。

- 2.3.0 的输入框按键逻辑在 `app/src/composer/editor/editor.tsx`：
  - 纯 `Enter`：`preventDefault()` + `props.controller.submit()`
  - `Shift+Enter`：浏览器默认换行
  - `Mod+Enter`：`submit({ alternate: true })`（steer/queue 交替投递）
  - `onBeforeInput` 把 `insertParagraph` 换成
    `document.execCommand("insertLineBreak")`，这也是插件换行采用的同一手法。

### 2.3.2 复核（2026-11-18）

- DOM 标记与上面的结构一致：`data-component="composer"`、
  `data-component="composer-editor"`、`data-suggestion-id`、
  `data-action="composer-submit"` 都还在。
- `onBeforeInput` 仍然把 `insertParagraph` 换成
  `document.execCommand("insertLineBreak")`。
- 变化：输入框的 `keydown` 入口先委托给 `controller.onKeyDown(event, height)`
  状态机，纯 Enter 的发送分支不再直接写在同一处（`app.asar` 内偏移约
  150,160,975，2.3.0 时约 147,569,700）。
- 影响：只依赖 asar 偏移/函数形状的改法（例如直接改 bundle 的字节补丁）每次
  更新都要重新定位；GUI 插件只依赖标记，因此 2.3.0 → 2.3.2 无需修改。

### 2.5.1 复核（2026-12-10）

- DOM 标记不变：`data-component="composer"`、`composer-editor`、
  `data-suggestion-id`、`data-action="composer-submit"` 都还在。
- 输入框 `keydown` 仍是同一段逻辑（2.5.1 内偏移约 150,797,978）：

  ```js
  if (key === `Enter` && !e.shiftKey && !e.isComposing && keyCode !== 229) {
    preventDefault()
    ...
    controller.submit(...)
  }
  ```

- `onBeforeInput` 仍把 `insertParagraph` 换成
  `document.execCommand("insertLineBreak")`。
- GUI 插件 API 未变：`Command` 仍有 `bind` / `editable` / `scope`，
  `run()` 同步返回 `false` 仍表示放弃按键。
- 设置页新增了 `interfaceMode`、`navigation`、`tabGrouping`、`tabPosition`，
  但没有输入框提交键；`questionSubmitKey` 仍只作用于 Question 答题面板。
- 这次从 2.4.6 升到 2.5.1 后插件不生效，原因不是上面这些结构变化，而是全局配置
  里的绝对路径仍指向旧仓库目录，服务端报 `failed to load plugin ... ENOENT`。
  改写路径后 `verify -Deep` 与 22 项行为测试均通过。

## Composer 胶囊与第一轮会话（2.4.4）

- `ComposerPill` 是按**会话**渲染的：`app/src/session/composer/plugin-pills.tsx`
  从当前 session 构造输入，子会话不显示。只有进入某个会话后才会出现这个插槽。
- 新会话页（路由 `/new-session`，`app/src/new-session/view.tsx`）用的是
  `@/composer/composer`，不是会话的 `SessionComposerRegion`，没有 pill lane。
  第一轮消息发出之前没有 session，所以插件胶囊不会出现。
- 新会话 composer 的容器标记是 `data-slot="new-session-composer"`；app 自己
  （pin board 定位）也会查询它。`net-proxy` 把未建会话时的开关挂在这个容器里。
- 对应的行为测试（Electron 历史测试，Rune 版本会跳过）：`desktop/shared/plugins/net-proxy/tests/test.ps1`。

## 内置 Bun

`resources\opencode-cli.exe` 同时是一个编译过的 Bun（2.4.3 对应 Bun 1.4.4）。
设置环境变量后它会以 Bun CLI 的身份运行：

```powershell
$env:BUN_BE_BUN = "1"
& "$env:LOCALAPPDATA\Programs\ai.opencode.desktop\resources\opencode-cli.exe" --version
# 1.4.4
```

`opencode-cli.exe x ...` 等价于 `bunx`，例如：

```powershell
& $exe x --bun typescript-language-server --stdio
```

`opencode-lsp` 插件用这个入口在**没有系统 Node.js** 的机器上按需安装并运行 npm
上的语言服务器；`BUN_BE_BUN` 只对子进程设置，不影响 Desktop 本身。

## opencode-lsp 客户端行为

- 一个服务器按 `server id + 工作区根` 缓存；同一项目内复用进程。默认关闭，只有
  全局 `lsp: true` 或插件 `options.enabled: true` 才会启动。
- 项目级 `lsp` 配置默认只能禁用服务器，不能添加或覆盖命令；需要显式
  `options.allowProjectConfig: true`。这样克隆不受信任的仓库不会直接执行其中的
  `command`。
- 打开文件时发送 `textDocument/didOpen`；内容变化时发送全量
  `textDocument/didChange`（`textDocumentSync = 1`）。
- 支持 push 诊断（`textDocument/publishDiagnostics`）和 pull 诊断
  （`textDocument/diagnostic`，如果服务器声明了 `diagnosticProvider`）。
- Windows 服务器的诊断 URI 可能把盘符小写化；客户端用文件路径归一化后匹配缓存，
  不能直接按 URI 字符串比较。
- 每个 `server id + 工作区根` 实例记录服务器 PID 和 generation；新 spawn 的进程
  标记为 cold，直到当前进程代际产出第一份权威诊断才变为 warm。进程退出时按代际
  从缓存移除实例，下次请求自动启动新进程并重新进入 cold。
- 冷启动诊断不能把空结果直接当作“无诊断”：TypeScript 实测 initialize 约 35s、
  didOpen 到 publishDiagnostics 约 19s，但 warm 请求可在毫秒级返回。插件跟踪
  `window/workDoneProgress` / `$/progress` 的 begin/end，在 progress 结束后的
  `publishDiagnostics` 才算权威；没有 progress 的 push 服务器如果冷启动首次发布为空，
  会先发 `textDocument/documentSymbol` barrier，再发一次同内容 `didChange` 强制重新
  发布，收到对应版本的发布后才确认结果。pull 诊断的 `textDocument/diagnostic`
  返回也区分 `full` / `unchanged`；超时/未就绪抛 `LspNotReadyError`，不折叠成空数组。
- 冷启动首次初始化沿用 `startTimeout`（默认 60000），冷启动后的首次请求（权威
  诊断以及 hover/definition/references 等非诊断请求）用 `coldTimeout`（默认等于
  `startTimeout`）；warm 请求仍用 `timeout`（默认 8000，调大全局 `timeout` 不是
  冷启动修复方式）。
- 服务器请求 `workspace/configuration`、`workspace/workspaceFolders`、
  `client/registerCapability`、`workspace/applyEdit` 等会得到合理响应；
  `workspace/applyEdit` 一律返回 `{ applied: false }`，插件不会偷偷改文件。
- 插件卸载时会对所有服务器发 `shutdown` / `exit`，然后清理缓存。
- npm 服务器通过 `BUN_BE_BUN=1` + `opencode-cli.exe x --bun` 启动；
  TypeScript 需要 `lib/tsserver.js`，找不到时用 `bun add -g typescript@5` 安装一次。

## 设置存储（Electron 2.5.1 及以前）

- `%APPDATA%\ai.opencode.desktop\opencode.settings`：窗口/onboarding/背景色等。
- 渲染层设置以 `settings.v3` 为 key 持久化（桌面端走主进程存储，不是普通
  `localStorage`）。
- 命令目录以 `command.catalog.v1` 持久化。
- `settings.keybinds` 是 `{ [commandId]: keybindString }`，用户在
  `Settings > Shortcuts` 里的自定义优先于命令默认值。
- `Settings > Extensions > Plugins` 的 GUI 开关按插件 id 记录。
- Rune 2.6.1+ 改用 SQLite `opencode.sqlite`（`%APPDATA%\rune-opencode.stable`）保存窗口状态、服务数据和 `settings.v3`；旧 Electron 的用户数据目录与 `opencode.settings` 不再使用。

## 升级后怎么查

### Rune（OpenCode Desktop 2.6.1 及以后）

1. 先跑仓库里的 `verify.ps1 -Deep`、`tests/` 和 `tools/check-public.ps1`；`verify` 只做文件/配置/结构检查，界面行为仍需实际确认。
2. 看服务端是否还认这个插件：

   ```powershell
   opencode-cli.exe plugin list
   ```

   窗口端 Psychoscript 插件还需要在 `Settings > Extensions > Plugins` 确认信任并启用；`opencode-desktop.dll` 里可以检索 `plugin.toml`、`defineWindow`、`@opencode/ui` 和内置插件源码来确认当前 API/槽位是否变化。
3. 看日志：

   ```
   %LOCALAPPDATA%\co.anomaly.opencode
   %USERPROFILE%\.local\share\opencode\log\opencode.log
   ```

4. 如果 Psychoscript 槽位或 API 变了：对照 `docs/compatibility.md` 的对应版本小节更新 `plugin.toml` / `init.js`，不要修改安装包或旧的 `gui-experimental.cjs`（2.6.1 起不再加载）。

### Electron（2.5.1 及以前，历史）

1. 先跑仓库里的 `verify.ps1 -Deep`。
2. 需要手动确认时，在 `app.asar` 里搜 ASCII 标记：

   ```powershell
   # verify.ps1 里的 Test-AsarPattern 就是流式搜索，不会整包读入内存
   ```

   重点看：`composer-editor`、`data-component="composer"`、
   `data-suggestion-id`、`insertLineBreak`、`data-slot="new-session-composer"`。

3. 看服务端是否还认这个插件：

   ```powershell
   opencode-cli.exe plugin list
   opencode-cli.exe api get "/api/plugin/gui?id=enter-newline"
   ```

4. 看日志：

   ```
   %APPDATA%\ai.opencode.desktop\logs\<最新时间戳>\main.log
   %APPDATA%\ai.opencode.desktop\logs\<最新时间戳>\renderer.log
   ```

5. 如果 DOM 标记变了：
   - 更新 `desktop/shared/plugins/enter-newline/gui-experimental.cjs` 里的
     `COMPOSER` / `EDITOR` / `[data-suggestion-id]`（仅 Electron 2.5.1 及以前）；
   - 跑 `desktop\shared\plugins\enter-newline\tests\test.ps1`（Rune 树上会提示 `Skipped`）；
   - 再跑 `verify.ps1 -Deep`。

## 调查 app.asar 的小工具

`app.asar` 是“8 字节 pickle 头 + JSON 头 + 数据区”：

- 偏移 0：`uint32`，通常为 4；
- 偏移 4：`uint32`，payload 大小；
- 偏移 8：`uint32`，头部字符串长度；
- 偏移 16：JSON 头部，列出每个文件的 `size`、`offset`、`integrity`；
- 数据区起点 = `8 + payload 大小`；
- 文件内容偏移 = 数据区起点 + 条目的 `offset`。

当时 Electron 版 `verify.ps1` 不需要解析头部，只做 ASCII 流式搜索；要抽取具体文件时再按上面的
格式解析。Rune 版自检不再依赖 `app.asar`。

## msys-shell 与 shell 解析（2.5.1）

- shell 选择分为两层：全局/UI 的 shell 选择（`shell` 配置或 `GET /api/config/shell`
  的发现列表）和每次 shell 工具执行时的解析。Windows 自动发现在 2.6.1 的 CLI
  中按 PATH/`PATHEXT` 查找 `pwsh`、`powershell`、`git`（再推导
  `<git>\..\..\bin\bash.exe`），使用 `OPENCODE_GIT_BASH_PATH` 和
  `COMSPEC`/`cmd.exe`；不检查写死的 MSYS2 目录。Desktop 下拉菜单实测为
  `自动（默认）` + `/api/config/shell` 发现项 + 当前生效配置里的 `shell` 值；
  配置值不在发现列表时作为额外一项原样显示（见下方 2.6.1 细节）。
- 服务端插件 API 提供 `ctx.shell.hook("create.before")`，事件字段为
  `command`、`cwd`、`timeout`、`shell`、`env`，可在执行前修改。`Shell.create`
  先解析 shell，再触发该 hook，然后按 shell 名称拼参数：`cmd` 用 `/c`，
  `powershell`/`pwsh` 用 `-NoLogo -NoProfile -NonInteractive -Command`，
  `zsh` 用 `+o nomatch -c`，其余（包括 bash）用 `-c`。
- 内置终端走另一条 PTY 创建路径，**不触发** `shell.create.before`。需要区分两条
  API：`Pty.create`（`/api/pty`，`packages/server/src/handlers/pty.ts`）在
  `ShellSelect.login(command)` 为真时追加 `-l`，并把 `process.env` 与请求 `env`
  合并后传给子进程；内置持久终端走的 `persistentPty.create`
  （`packages/server/src/handlers/persistent-pty.ts`）**不追加 `-l`**，只传配置的
  `command` 和客户端给的 `args`（2.6.7 实测为 `<msys2>/usr/bin/bash.exe`，
  参数为空），并只把请求里的 `env` 交给 `opencode-pty`。因此 `msys-shell` 需要
  安装脚本额外写全局 `shell`。
- MSYS2 的 `bash -c` 是非登录非交互 shell，不会读 `/etc/profile`，从 Windows
  进程继承的 PATH 也不含 `/usr/bin`，所以单独把 `shell` 指向 `bash.exe` 时连
  `ls` 都找不到。`msys-shell` 的插件 hook 会在每次 `shell` 工具执行时补 PATH
  和 `MSYSTEM`；后台服务的 `BASH_ENV` 指向插件目录的 `bash-env.sh` 作为兜底
  （命令插值、插件加载失败时仍可用）。
- 登录终端由 MSYS2 `/etc/profile` 初始化；其中 `/etc/profile.d/000-msys2.sh`
  在未设置 `CHERE_INVOKING` 时会 `cd "$HOME"`。所以服务环境设置了
  `CHERE_INVOKING=1`，让内置终端留在 OpenCode 传入的工作目录；`MSYSTEM`
  决定 `/etc/profile` 选择哪个工具链（默认按 UCRT64 设置）。
- 内置持久终端（2.6.7 实测）：`opencode-pty.exe`（0.6.1）在 Windows 上从
  `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment` 与用户环境
  构造基础环境（二进制中可见 `System\CurrentControlSet\Control\Session Manager\Environment`、
  `adding SYS env:`、`adding USER env:`），再合并请求/守护进程环境；注册表里的
  `Path` 会按 Windows 大小写不敏感规则覆盖服务环境里的 `PATH`。所以仅把 MSYS2
  bin 前置到服务 `PATH` 无效（持久终端实际拿到不带 MSYS2 的 `Path`，只保留
  `BASH_ENV`/`MSYSTEM`/`CHERE_INVOKING` 等非注册表变量）。同时持久终端是非登录
  交互式 bash：不读 `/etc/profile`、忽略 `BASH_ENV`，只读 `/etc/bash.bashrc`
  设置提示符（仍显示 `$MSYSTEM`）。`msys-shell` 因此把服务环境 `PROMPT_COMMAND`
  设为 `if [ -f "${BASH_ENV:-}" ]; then . "$BASH_ENV"; fi`，bash 在首个提示符前
  执行并 source `bash-env.sh` 补齐 `/ucrt64/bin:/usr/local/bin:/usr/bin:/bin`；
  该变量不在注册表中，能通过 `opencode-pty` 的环境合并。
- 后台服务环境保存在 `%USERPROFILE%\.config\opencode\service.json` 的 `env`
  字段，由 `opencode-cli.exe service set/unset env <key> <value>` 管理。该命令
  先停止正在运行的后台服务再写入配置；OpenCode Desktop 的 sidecar 管理器会
  自动重新 `ensure` / 拉起服务并重连（`workspace/servers/sidecar/mod.rs`，
  `server_unavailable.rs` 也提供本地 `ReconnectLocal` 恢复入口），前端不会因此
  失去会话。安装脚本不禁止从 OpenCode 内置终端或 shell 工具运行；若当前命令
  恰好是后台服务的子进程并被一起终止，改用普通终端重跑安装脚本即可。
- `msys-shell` 安装脚本分两阶段选择：阶段一收集 `-BashPath` 有序列表、已有配置/状态、
  `MSYS2_ROOT`、常见目录（如 `C:\msys64`、`%LOCALAPPDATA%\Programs\msys64`、
  `%ProgramFiles%\msys64`，只是猜测来源，不是标准位置）和 PATH 中的候选；阶段二逐项校验、
  按真实文件身份（junction/symlink/大小写/斜杠归一）自去重，再与
  `opencode-cli.exe api get /api/config/shell` 的候选项按同一真实文件比较；若同一文件已被
  Desktop 发现，写入 API 返回的原始 `path` 字符串，避免 GUI 多出一项。显式 `-BashPath`
  列表有有效项时严格按用户顺序取第一个，整张列表无效则报错且不改配置；自动选择只是最后一步。
  安装脚本把插件以对象条目写入 `plugins`（选项 `bash`、`msystem`、`envScript`），同时写
  `shell`；修改前把原 `shell` 和服务环境四个键（`BASH_ENV`、`MSYSTEM`、`CHERE_INVOKING`、
  `PROMPT_COMMAND`）的 `{ present, value }` 记到
  `%USERPROFILE%\.config\opencode\msys-shell.state.json`，并把原配置备份为
  `opencode.json.msys-shell.bak`。卸载按该快照恢复/删除配置和 unset 服务环境，再移除状态文件
  和备份。重装复用已有快照，保证回滚仍回到最初状态。旧状态若含试验性的服务 `PATH`
  覆盖记录，重装会按记录恢复/移除并删除该旧记录（`opencode-pty` 会覆盖它，已不再使用）。
- 2.6.7 实测 Bash 行为：`PROMPT_COMMAND` 从环境继承并在每个主提示符前执行，交互式
  非登录 bash 也生效；在 `opencode-pty` 下用 `PROMPT_COMMAND` source `bash-env.sh`
  后，`command -v git` 与 `git --version` 正常。`PROMPT_COMMAND` 不在系统/用户注册表
  中，不会被 `opencode-pty` 的注册表环境覆盖。
- 2.6.1 实测 GUI「终端 Shell」菜单来源：固定的 `自动（默认）`、`/api/config/shell` 发现结果，
  以及当前生效配置中的单个 `shell` 值；配置值不在发现列表时原样追加显示（例如装入
  `msys-shell` 后显示 `D:/Programs/msys64/usr/bin/bash.exe`，而 API 列表仍只有
  `powershell`、`cmd`）。
- 2.6.1 的 `Shell.create` 先解析当前配置的 `shell`，再触发 `ctx.shell.hook("create.before")`；
  `msys-shell` hook 只在事件的 `shell` 规范化后与插件 `options.bash` 是同一真实文件时才注入
  MSYS2 环境，不再无条件把其他手动选择的 shell 改回 bash。
- 插件的 `ctx.tool.transform` 更新 `shell` 工具说明（best-effort），说明 MSYS2 bash 的语法及
  适用条件，不把未选中的 shell 描述为当前 shell；即使这一步或整个插件在升级后失效，`shell`
  配置和服务环境仍能让所选 bash 工作。

## OpenCode Desktop 2.6.1（Rune）调查笔记

- 安装目录不再有 `resources/app.asar`；改为主程序 `opencode-desktop.exe`（启动器）、`opencode-desktop.dll`（约 189 MB，含 Rune 运行时、内置插件、Psychoscript API 类型和 manifest schema）、`opencode-cli.exe`、`i18n/*.txt|*.spans`。
- 用户数据目录改为 `%APPDATA%\rune-opencode.stable`（`opencode.sqlite` 等），日志仍可在 `%LOCALAPPDATA%\co.anomaly.opencode` 与 OpenCode 服务日志 `%USERPROFILE%\.local\share\opencode\log\opencode.log` 查看。
- 旧插件目录中原有的 `gui-experimental.cjs` 被服务端直接忽略并打印迁移警告；新 GUI 插件必须在插件目录放 `plugin.toml`（`id/name/version/contract="1.21"/entry="init.js"`、可选 `app`、`capabilities`、`[[stores]]`）和 `init.js`。
- `init.js` 使用 `require("@opencode/plugin")` 的 `defineWindow(ctx)` 和 `require("@opencode/ui")`；窗口上下文注册 API 包括 `AddCommand`、`AddPanel`、`AddSetting(sPage)`、`AddMenuItem`、`AddTitlebarItem`、`AddComposerPill`、`AddSlot`、`AddDialog`、`AddPopover`、`AddWindow` 等（注意 `AddMenubarItem` 只在 app half 的 `defineApp` 上下文里）。
- 插件 UI 构造函数 `ui.row/col/box(props, childrenArray)` 的 children 必须是数组。
- 旧版 2.5.1 的 `app.asar` 可在历史安装包中解包，内含 renderer source map；旧左上角图标是 titlebar 的 `sessions-stack` home 按钮，打开 Home 全部会话界面。2.6.1 的品牌图标注册表里仍保留 `sessions-stack`。
- `AddSlot` 的槽位：`window.overlay` 可用 `pin: { left, top }` 把图标放在标题栏左侧（Sidebar 布局）或覆盖标题栏搜索图标位置（顶部标签页布局）；`sidebar.header` 只在 Sidebar 布局渲染，可用来探测当前布局；`session.header` 可放会话标题栏按钮；`new-session.composer.after` / `home.main` 可放新会话页控件。`AddTitlebarItem` 是标题栏右侧的更新/下载胶囊位置，不适合放普通功能入口。暗色主题下标题栏背景是 `bg-weak`（#080808），`bg-base` 是 #161616，`bg-strong` 更亮。`ui.box` 等控件默认显示箭头指针（API 文档：Desktop shows the arrow on controls），不要为了“像按钮”而设 `cursor: "pointer"`，否则会和标题栏其他图标不一致。
- 会话移动接口：`POST /api/session/{id}/move`，body `{ "directory": "..." }`；会话更新 `PATCH /api/session/{id}`（`title`、`archived`）；删除 `DELETE /api/session/{id}`。
- 新 Rune 设置存于 SQLite `state` 表的 `opencode.global.dat` / `settings.v3`；`navigation.mode` 支持 `tabs`（顶部标签页）与 `sessions`（侧边栏会话列表）。
- 后续消息（插话）投递（`v2.6.1` 源码复核）：`session/inbox/send.rs` 的 `SubmitMode::Default` 按 `followUpBehavior`（`Steer` / `Queue`）；`SubmitMode::Alternate` 使用相反投递；`SubmitMode::QueueFirst` 运行中始终优先加入队列；`SubmitMode::InPlace` 按默认投递但不滚动时间线。`crates/opencode-ui/src/keymap/mod.rs` 中 `prompt.submit.alternate` 默认 `mod+enter, mod+shift+enter`，`prompt.submit.first` 默认 `alt+enter`，`prompt.submit.inPlace` 默认 `ctrl+enter`（macOS）/ `alt+shift+enter`（Windows/Linux），`prompt.dictate` 默认 `mod+shift+m`；`shell/view/composer.rs` 把 `SubmitFirst` 映射为 `QueueFirst`、`SubmitAlternate` 映射为 `Alternate`、`SubmitInPlace` 映射为 `InPlace`。这些按键不列在 `Settings > Shortcuts` 的可改键清单中。
- `v2.6.1` 的 `plugin_host/services/ui_bindings.rs` 中 `CommandsHost::run` 对非特权 tier 只允许运行插件自己贡献的命令，否则返回 `Commands.Run: plugin ... may only run its own commands (denied ...)`；`Composer` 服务也没有提交草稿或指定投递方式的接口。因此 `enter-newline` 2.3.0 的 `runDelivery()` 调用 `prompt.submit*` 在 2.6.1 上实际失败，按键落回原生处理；2.4.0 删除 `steer` / `queue` / `system`，只保留 `newline`（`Composer.InsertText("\n")`）。
- 插件命令可改键：`CommandsService` 只有 `Run(commandId, input?)` 和 `Keybind(commandId)`（只读有效键位），没有写键位 API。通过 `AddCommand`（`section: "prompt"`、`editable: true`）发布的插件命令会自动出现在 `Settings > Shortcuts（快捷键） > 提示` 分组，按功能名列出有效键位，点击后可录制新按键或「解除绑定」。用户覆盖值存在 SQLite `state` 的 `settings.v3` → `keybinds`（命令 id 形如 `<plugin>.<id>`，初始为 `{}`）。`hidden: true` 只隐藏命令面板条目，不影响快捷键页展示；没有 `bind` 的命令也会以「未设置」列出。`enter-newline` 2.3.0 据此提供四个可改键功能（插入换行 / 插话发送 / 加入队列发送 / 跟随系统设置发送），命令标题不写死键名。

## OpenCode Desktop 2.6.3（Rune）调查笔记

- 2.6.3 仍是 Rune / Psychoscript（contract 1.21），`opencode-desktop.dll` 里的插件 API、manifest 字段和槽位与 2.6.1 一致；安装目录仍是根目录 `opencode-desktop.exe` / `opencode-desktop.dll` / `opencode-cli.exe`。
- 2.6.3 原生恢复 Home：侧栏与顶部标签页标题栏加入 `sessions-stack` 图标的 Home 按钮（`shell/view/titlebar.rs` 的 `home_button`），`Bind::Home`（`Alt+Home`）从原来的打开会话搜索改为切换 Home 并聚焦 Home 搜索框；Settings 入口从侧栏/标题栏移到 Home。
- 这与 2.6.1 的 `session-overview` 插件冲突：插件用 `window.overlay` 固定 `pin` 覆盖搜索按钮位置（标签页布局 `left: 52`），并在 Sidebar 布局标题栏左侧追加图标；2.6.3 在搜索按钮前插入原生 Home 后，固定坐标会错位或与原生 Home 重复，`Alt+Home` 命令也会与原生 `Bind::Home` 重复。因此 2.6.3 上把该插件分配为可选安装、推荐不安装。
- `msys-shell` 与终端：`v2.6.1` 的 `packages/server/src/handlers/persistent-pty.ts` 在 `persistentPty.create` 只透传 `ctx.payload.command`，不解析位置配置里的 `shell`；因此 2.6.1 的 Desktop 持久终端不会跟随全局 `shell`（`install.ps1` 写全局 `shell` 只影响 agent shell / 命令插值 / 服务环境）。`v2.6.3` 在该处理器加入 `configuredShell`（`ShellSelect.resolve({ priority: "config" })`），持久终端才跟随配置的 `shell`。`msys-shell` 的 `install.ps1` / `verify.ps1` 路径探测同时识别 Rune（根目录 CLI）与 Electron（`resources\opencode-cli.exe`）布局，在 2.6.x 上不再因旧路径误报失败。
- Psychoscript 权限：`plugin_host/services/ui_bindings.rs` 的 `CommandsHost::run` 在 `is_privileged_tier(tier)` 为假时（`Tier::User` / `Tier::Package` 等安装/包插件）只允许运行插件自己贡献的命令；调用内置命令（如 `prompt.submit` / `prompt.submit.alternate`）会返回运行时错误。只有 `Tier::Bundled` / `Tier::Dev` / `Tier::Override` 有内置特权（见 `opencode-plugin-runtime/src/capabilities.rs`）。`Composer` 服务（contract 1.21）有只读的 `Delivery()`、`SendAttachment` 和 `InsertText`，没有提交草稿或指定投递方式的方法。
- 原生提交规则（`session/inbox/send.rs`）：`SubmitMode::Default` 按 `followUpBehavior`（`Steer` / `Queue`）；`SubmitMode::Alternate`（`Mod+Enter`）使用相反投递；`SubmitMode::QueueFirst`（`Alt+Enter`）运行中始终优先加入队列，与系统设置无关；`SubmitMode::InPlace` 不滚动时间线。
- 因此 `enter-newline` 2.3.0 的 `runDelivery()` 调用 `Commands.Run("prompt.submit*")` 在 2.6.1 / 2.6.3 上失败，按键落回原生处理；2.4.0 只保留 `newline` 命令（`Composer.InsertText("\n")`），其余投递由用户按原生规则配置“后续消息行为”。2026-12-18 上游 `dev` 的 contract 1.22（PR #72499）把 `Commands.Run` 允许列表扩大到部分 UI / `server-write` 命令，但仍未包含 `prompt.submit*`，`Composer` 也仅增加 `Submitted` 信号等观察接口，仍无提交方法。

## OpenCode Desktop 2.6.4–2.6.7（2026-12-24 远端复核；2026-12-26 本地合并）

- 记录时本机为 2.6.1，以下 2.6.4–2.6.6 内容先按上游 release notes 与 tag 源码摘录；2026-12-24 远端复核记录从 2.6.3 升级到 2.6.7，2026-12-26 本地复核从 2.6.1 直接升级到 2.6.7，均已完成实测。
- 2.6.4 / 2.6.5 / 2.6.6 的 Psychoscript contract 均为 1.22，2.6.7 为 1.23；`contract.json` 的 versioning 规则写明同 major 的旧 minor 插件原样运行，新 minor 只做增量，未知可选 props 会告警并回退默认值。现有窗口插件 manifest 的 `contract = "1.21"` 在 2.6.4+ 与 2.6.7 上均可加载。
- 2.6.5 `packages/desktop/crates/opencode-ui/src/keymap/mod.rs` 把 `Submit`、`Newline`、`SubmitAlternate`、`SubmitFirst`、`SubmitInPlace` 加入 `PROMPT: [SubmitFirst, SubmitInPlace, SubmitAlternate, Submit, Newline]`，用 `scoped(...)` 注册在 `Prompt` 分组，默认键位为 `prompt.submit = enter`、`prompt.newline = shift+enter`（macOS 另含 `alt+shift+enter`）、`prompt.submit.alternate = mod+enter, mod+shift+enter`、`prompt.submit.first = alt+enter`、`prompt.submit.inPlace = alt+shift+enter`（Windows/Linux）。`Settings > Shortcuts > Prompt` 可录制改键；`settings_get` / `settings_set` 明确拒绝代改 `keybinds`，需要用户在界面手动设置。
- 原生 `prompt.submit.first`（`SubmitMode::QueueFirst`，默认 `Alt+Enter`）虽然运行中始终走 Queue，但 `session/inbox/send.rs` 的 `first_queued` / `send_failed::enqueue_prompt_first` 会把它插到队列**最前**（`#63109`），不是队尾。若要让 `Alt+Enter` 追加到队尾，可在 `后续消息行为 = Queue` 时解除 `prompt.submit.first` 的绑定，并把遵循设置的 `prompt.submit` 绑定为 `Alt+Enter`；这是随设置生效的队尾追加，不是无条件始终 Queue。Desktop 2.6.7 没有独立的“无条件 Queue 且追加队尾”原生动作。
- **2.6.7 插件命令失效与 `Shift+Enter` 丢失原因（源码确认）**：`packages/desktop/apps/desktop/src/shell/view/composer/keys.rs` 的 `composer_on_key_inner` 在 `shortcuts::dispatch_shortcut` 之前调用 `dispatch_prompt_key`，而 `dispatch_prompt_key` 按 `Bind::PROMPT` 顺序寻找第一个匹配项；默认 `prompt.submit` 占用 `Enter`，`enter-newline` 的 `Enter` 命令会被抢占。另一方面 `settings/pages/shortcuts/machine.rs` 的录制保存为单个 `KeySequence`（`Event::Extended` 只是在已有 chord 后追加形成多段序列），保存会替换 `settings.v3.keybinds[id]`，因此把 `prompt.newline` 录成 `Enter` 会替换默认 `Shift+Enter`；要两者都保留，应让插件处理 `Enter`、原生 `prompt.newline` 保持默认 `Shift+Enter`，并解除 `prompt.submit` 绑定。
- 2.6.7 的 GUI 插件同步仍由本地 sidecar 的 `GET /api/plugin` + `GET /api/plugin/gui` 驱动：`plugin_host/runtime/sidecar.rs` / `fetch.rs` 读取本地插件目录，`sources::read` 只哈希 `kept` 文件（`plugin.toml`、脚本、JSON、locales、HTML、CSS、WGSL、icons）得到 SHA-256，信任记录在 Desktop SQLite 的 `plugin_trust` 表；2.6.7 的 `plugin_host/runtime/sidecar/staging.rs` 只是新增远程/Web 未提交 bundle 的字节预算缓存，不改变本地插件行为。
- 2.6.4 起 `persistent-pty.ts` 的 `configuredShell` 仍在（2.6.3 首次加入），用于解析位置配置的 `shell`。
- 2.6.6 的 GUI 插件发现改为按 server 作用域（Web / 远程 Desktop），`GET /api/plugin/gui?include=files` 返回 bundle 文件；本机 host server 的插件仍保留。
- 升级到 2.6.4+ 后第一步仍按 `docs/compatibility.md` 的升级流程跑相关 `verify.ps1 -Deep` 和测试，再验证实际界面；2.6.5+ 想同时保留 `Enter` / `Shift+Enter` 换行时，还应在 `Settings > Shortcuts > Prompt` 解除 `prompt.submit` 绑定，保留 `prompt.newline` 默认 `Shift+Enter` 和 `enter-newline` 插件。

## OpenCode Desktop 2.6.7（Rune）调查笔记

- 安装目录与 2.6.1 / 2.6.3 相同：`%LOCALAPPDATA%\Programs\ai.opencode.desktop` 根目录下 `opencode-desktop.exe` / `opencode-desktop.dll` / `opencode-cli.exe` / `opencode-cli.version`（2.6.7）。用户数据仍在 `%APPDATA%\rune-opencode.stable\opencode.sqlite`；`plugin_trust` 保存四个窗口插件的 sha256（`enter-newline` 在 native-only 测试期间卸载过，合并远端后重新安装启用，旧 trust 记录保留），`plugin` 表仍为空（未手动改过启用开关）。
- contract：`packages/desktop/crates/opencode-plugin-spec/contract.json` 从 1.22 升到 1.23，只增加 `AudioPosition` 类型和 `Video` / `Audio` 服务成员；已有 `contract = "1.21"` 的 `plugin.toml` 继续加载。manifest 字段、`AddCommand` / `AddComposerPill` / `AddSlot` / `AddDialog` / `AddPopover` / `Sessions` / `Server.RpcAsync` / `Server.RequestAsync` 均未变。
- 输入框按键分发（`shell/view/composer/keys.rs` 的 `composer_on_key_inner`）：先处理 overlay / picker / dock / suggest / add / global，再调用 `dispatch_prompt_key` 匹配 `Bind::PROMPT` 的五个原生 prompt 快捷键（顺序 `SubmitFirst`、`SubmitInPlace`、`SubmitAlternate`、`Submit`、`Newline`），最后才走 `shortcuts::dispatch_shortcut`（包含插件命令）。因此 2.6.5+ 原生 `prompt.submit` 默认的 `Enter` 会先于插件的 `Enter` 命令命中；在 2.6.7 上实测，不解除 `prompt.submit` 时 `enter-newline` 4.x 完全无法拦截 `Enter`。解除 `prompt.submit` 绑定（`"none"`）后插件可重新接管 `Enter`，此时**推荐保留 `enter-newline` 启用并把原生 `prompt.newline` 留在默认 `Shift+Enter`**；只有不需要 `Shift+Enter` 时才用原生-only（`prompt.newline = "enter"` + 卸载插件）。原 `docs` 中“`prompt.submit` 改到 `Mod+Enter`”不可行：它和 `prompt.submit.alternate` 默认的 `Mod+Enter` 冲突，而且 `SubmitAlternate` 在 `PROMPT` 顺序中先于 `Submit`。
- `Settings > Shortcuts` 的键位冲突检测（`features/settings/src/pages/shortcuts/conflicts.rs`）：录制一个已被占用的按键会返回 `Replaceable` 列表，确认 Replace 后把冲突命令中冲突的按键删掉；若剩余为空则写 `"none"`。实测把原生 `Insert newline` 录成 `Enter` 并 Replace 后，`settings.v3.keybinds` 变为 `{"enter-newline.newline":"none","prompt.newline":"enter","prompt.submit":"none"}`，并且 `prompt.newline` 原来的 `Shift+Enter` 被替换掉而失效（录制保存单个 `KeySequence`，`+` 只是追加下一段多段序列，不能录并列快捷键）。最终混合方案（插件负责 `Enter` + 原生 `Shift+Enter`）的干净 `settings.v3.keybinds` 为 `{"prompt.submit":"none"}`；原生-only 方案为 `{"prompt.newline":"enter","prompt.submit":"none"}`。`overrides.rs` 每个覆盖按 id 存 `KeyBindings::parse_alternatives` 结果；prompt 类命令只接受带修饰键、`Enter` 或功能键的首 chord。
- 顶部标签栏（`shell/view/titlebar.rs`）：左侧顺序是菜单按钮、原生 Home（`SESSIONS_STACK` / `sessions-stack`，`Bind::Home`，Windows `Alt+Home`）、会话搜索（`search_button`）、自动化（`automations_button`），之后是标签条和 `+` 新会话按钮。2.6.1 时没有原生 Home，搜索按钮在第二位，所以 `session-overview` 旧的 `window.overlay` `pin: { left: 52, top: 8 }` 盖住的是搜索按钮；2.6.3+（含 2.6.7）它在同一坐标盖住的是原生 Home 按钮（两者都是 `sessions-stack` 图标），搜索和自动化图标仍可见。`Alt+Home` 也与原生 `Bind::Home` 冲突。因此 2.6.3+ 继续将 `session-overview` 标为可选、推荐不安装。
- 新会话（草稿）页：`plugin_host/ui/slots/pills.rs` 有 `draft_pill_views`，2.6.7 的新会话草稿 composer 会渲染 `AddComposerPill`（在输入框上方）；同时 `new-session.composer.after` 槽位仍会在草稿 composer 下方渲染。`net-proxy` 2.0.0 同时注册两者，实测新会话页出现两个「代理: 自动」胶囊；2.1.0 移除 `new-session.composer.after`，只保留 `AddComposerPill`（会话页 + 新会话页）和 `home.main`（Home 视图会话列表上方）。`net-proxy` 的 `AddComposerPill` / `Popover` / `Server.RpcAsync` 在 2.6.7 上工作正常，切换直连会立即写入 `net-proxy.json`。
- 插件运行时在 2.6.7 做了大量性能拆分：`plugin_host` 的 `scopes.rs`、`overlays.rs`、`slots/pills.rs` 拆分并加入缓存，`runtime/` 增加预编译/延迟加载，`bridge/commands/key.rs` 用缓存解析默认按键和 `psbc_web` 占位命令。对现有插件常见插槽和 API 没有破坏性改动。
- 安全加固（PR #73809 / #73856 / #73886 / #73901）：远程来源 GUI 插件按 `half.server` 限定 `Sessions` / `Tabs` / `Servers` / `Workspace` / `System` / `Notifications` / `App.Route` / `Server.OnEvent`；`Contracts.Use/Provide` 对 `opencode` 与内置插件命名空间要求内置 tier；`Server.RequestAsync` / `RpcAsync` 路径必须以单个 `/` 开头且不能含 `\` 或控制字符；`Console.Lines` / `Clear` / `Eval` 只对特权窗口半开放（`Console.Log/Warn/Error` 仍可用）；`System.OpenPath` 拒绝远程插件并要求 `workspace-write`。本仓库 6 个插件都是本地插件，不使用 `Console` / `Contracts`，请求路径是单个 `/api/...`，不受影响。
- 其他 2.6.7 变化：移除 `env_secrets` / `idle_compaction` / `wait` 实验、composer media pill；2.6.5 的原生 prompt 快捷键进入 `Settings > Shortcuts > 提示`（中文界面显示英文 `Insert newline` / `Prompt` / `Send prompt` / `Shell` 等系统词条与中文 `排到最前` / `发送时不滚动到底部` / `以另一种方式发送（引导或排队）`）。2.6.7 的 `session.header` 槽位与 `/api/session/:id/move` 仍工作，`session-directory` 的按钮会打开标题为「选择另一个目录以继续此会话」的原生选择器。
- 服务端插件：`opencode-cli.exe plugin list` 列出 `opencode-lsp` / `msys-shell` / `net-proxy` 等；`lsp` 工具在 agent 会话中可见（Code Mode 下为 `tools.lsp.*`），`lsp.servers` 正常列出内置语言服务器；`msys-shell` 的 shell hook 正常，agent shell 为 MSYS2 bash 5.3.20 / UCRT64 / gcc。2.6.7 中 `persistentPty` 的 `configuredShell` 未另做 GUI 终端实测，沿用 2.6.3+ 的行为说明。

### `composer-tab-lock` 与 Tab 焦点（2026-12-30 源码复核）

- Desktop 2.6.x 主窗口是 Rune 原生 UI（`opencode-desktop.dll` 内的 Rune 运行时），不是 Chromium/WebView；只有内置浏览器窗格走 CEF/Chromium。主窗口没有 DOM / `tabindex` / Chromium 启动开关，Tab 焦点遍历由 Rune `rune-runtime/src/runtime/input/focus/keys.rs` 的 `focus_key` → `handle_tab_key` 处理。
- Desktop 在 `packages/desktop/apps/desktop/src/lib.rs` 对 Rune 显式调用 `.tab_visits_controls(true)`，让 Tab 访问每个控件（注释说明这是对齐官方 Chromium 页面）；Rune 虽提供 `set_tab_visits_controls` / `set_full_keyboard_access`，Desktop 未把它暴露成用户设置、knob 或插件 API，而且关闭后 Tab 仍会在文本输入框和列表间移动。
- 主输入框（composer）之所以能被 `composer-tab-lock` 拦住：`shell/view/composer/keys.rs` 的 `composer_on_key_inner` 在返回 false 前调用 `shortcuts::dispatch_shortcut` → `plugin_host::key`，带 `editable: true` 的插件命令会在 Rune 默认焦点遍历之前消费 `tab, shift+tab`；更早的 `suggest_key` 先处理补全弹层里的 Tab。
- 引用/评论浮层与文件/行评论编辑框不被覆盖：独立字段的 `on_input_key`（`features/annotations/src/quote/editor.rs` / `line_comments/view/editor.rs`）经 `crates/opencode-ui/src/compact_comment.rs` 的 `key_of` / `field_step`，在 `@` 补全列表未打开时对 Tab 返回未处理，随后 Rune `focus_key` 在 `App::on_key` 和插件命令之前移走焦点。插件 API 的 `ui.surface.onKeyDown` 只在插件自己的 surface 持有焦点时生效，没有全局按键捕获钩子。

### 重载与 `Ctrl+R`（2026-12-30 源码复核）

- `packages/desktop/crates/opencode-ui/src/keymap/mod.rs` 把 `ctrl+r` 绑定为 `Bind::Rename` / `session.rename`（`command.session.rename`，重命名当前会话；Windows/Linux/macOS 的 Ctrl+R 都是它，macOS 的 Cmd+R 是另一回事）。它**不是**重载窗口或插件的快捷键。2.6.7 Windows `shell/menus/app_menu.rs` 的 `View/Reload` 项是 `Keys::None`；macOS 原生菜单 `shell/menus/menubar.rs` 给 `View/Reload` 设了 `mod+r`（Cmd+R），但 `Act::Reload` 只做 `resync_shared` / `resync_view` 并重载可见浏览器标签，不等于重载窗口插件。
- 服务端/配置重载：`opencode-cli.exe reload`（2026-12-30 实测输出 `Configuration reloaded`，日志显示重新加载插件）；Desktop 输入框的 `/reload` 斜杠命令对应内核 `config.reload`（`Write::Reload`，源码确认）。
- 窗口插件重载：`Settings > Extensions > Plugins` 对 `Running` / `Errored` / `Dormant` 的插件显示「重新加载」按钮（i18n `rune.plugins.reload`，中文「重新加载」），调用 `plugin_host::reload_plugin(app, i)`；本地插件文件由 sidecar watcher / `plugin.updated` SSE 触发 resync。新增窗口插件若未在窗口中自动出现，可靠方式是重启 OpenCode Desktop；`Ctrl+R` 不会让它出现，只会尝试重命名当前会话。
- 历史文档里从 2026-11-18 初始提交 `84b627c` 沿用的“按 Ctrl+R 重载”说法没有实测依据，2026-12-30 已从各 README / 安装脚本中移除。

## OpenCode Desktop 2.7.0（Rune）调查笔记

- 2027-01-01 本机自动升级到 2.7.0（`%LOCALAPPDATA%\Programs\ai.opencode.desktop\opencode-cli.version` 为 `2.7.0`；服务端进程来自 `%APPDATA%\rune-opencode.stable\cli\2.7.0-x64-...`）。安装布局与 2.6.x 相同；`contract.json` 与 2.6.7 完全一致（仍为 `1.23`），`contract = "1.21"` 的窗口插件 manifest 无需改动。
- `v2.6.7..v2.7.0` 的 Desktop 源码核对：`plugin_host/ui/slots.rs`、`ui/window_slots.rs`、`ui/overlays.rs`、`services/composer`、`shell/view/composer/keys.rs`、`shell/view/titlebar.rs` 的左侧顺序（菜单、原生 Home、搜索、自动化）和 `session.header` 槽位均没有破坏性改动；`opencode-plugin-runtime` / `plugin_host` 的变化主要是预编译/缓存、资源恢复、图片渲染与性能优化。`opencode-ui/src/keymap/mod.rs` 只把 `NoProject` / `project.none` 改为 `HomeFolder` / `project.home`，并把 `session.find.next` / `session.find.previous` 从隐藏项改为快捷键列表行；`prompt.*` 五个动作、默认键位和 `dispatch_prompt_key` 先于插件命令的顺序未变。
- 2.7.0 release notes 中与本仓库插件相关的 Desktop 变化：长用户提示默认折叠、超过 16 KiB 或 200 行的粘贴转为文本附件（`composer_stage_pasted_text`）、Markdown 表格尺寸/重排改进、GPU 崩溃后回退 CPU 渲染、无障碍与 Windows/Linux 的 `F10`/左 `Alt` 菜单键处理、减少渲染包体与启动延迟；Core 侧移除 `webfetch` 工具改由 Code Mode `fetch()` 获取网页并新增 `opencode_api` 权限，但 `opencode-lsp` 的 `ctx.tool.namespace` / `tool.transform` / `execute.after` 与 `lsp.*` 工具仍正常（1.23 contract 未变）。
- 实测对应关系：`enter-newline` 2.4.0 在 2.7.0 草稿里 `Enter` / `Shift+Enter` 均换行且不发送（键位仍是 `{"prompt.submit":"none"}`）；`composer-tab-lock` 的 `tab, shift+tab` 命令仍在 Rune 焦点遍历前被 `plugin_host::key` 消费；`net-proxy` 的 `AddComposerPill`（会话页 + 草稿页各一个）、`Popover.Toggle`、`home.main` 槽位与 RPC 正常；`session-directory` 的 `session.header` 按钮 + `Workspace.PickDirectoryAsync` 原生选择器正常；`session-overview` 启用后能打开任务全览（35 个会话）但固定 `left: 52` 覆盖层仍盖住原生 Home，保持可选、推荐不安装。
- `Settings > Extensions > Plugins` 在 2.7.0 仍列出 7 个本地插件；4 个窗口插件为 On、`session-overview` 为 Off，`plugin_trust` 仍为 4 条，`plugin` 表仅 `session-overview enabled=0`。`opencode-cli.exe plugin list` 列出全部 7 个插件；服务日志 `%USERPROFILE%\.local\share\opencode\log\opencode.log` 中无本地插件加载错误。
- 本机 `msys-shell` 的 `service.json` 原停留在 2026-12-19（没有 `PROMPT_COMMAND`），导致 `verify.ps1 -Deep` 的 `Service PROMPT_COMMAND sources BASH_ENV` 失败；这是旧安装状态，新版本无关。2027-01-01 13:37 会话空闲后已由独立后台任务自动重跑 `install.ps1`（exit 0），服务环境补齐 `PROMPT_COMMAND`，Desktop 自动重启并重连后台服务，随后 `verify.ps1 -Deep` 全部 PASS。安装脚本不再检查 `OPENCODE_TERMINAL`，可以从 OpenCode 内置终端或 shell 工具运行。

## 注意

- 这些是 2.3.0–2.7.0 的内部实现，不是稳定 API；升级后以实际安装包（或 `opencode-desktop.dll`）为准。
- 不要把个人机器的绝对路径、token、日志内容提交到本仓库。
