# OpenCode Desktop internals（调查笔记）

这份笔记记录做 `enter-newline` 时确认过的 Desktop 结构，方便下次升级后快速定位，
而不是重新翻一遍 `app.asar`。内容对应 **OpenCode Desktop 2.3.0 / 2.3.2 / 2.4.4 /
2.5.1**，CLI 2.3.0 / 2.3.2 / 2.4.4 / 2.5.1。

## 安装位置（Windows）

| 内容 | 路径 |
| --- | --- |
| 程序 | `%LOCALAPPDATA%\Programs\ai.opencode.desktop` |
| 渲染层/主进程代码 | `resources\app.asar` |
| 内置 CLI | `resources\opencode-cli.exe` |
| 用户数据 | `%APPDATA%\ai.opencode.desktop` |
| 日志 | `%APPDATA%\ai.opencode.desktop\logs\<timestamp>\{main,renderer}.log` |
| 全局配置 | `%USERPROFILE%\.config\opencode\opencode.json(c)` |

它是一个 Electron 应用，渲染层通过自定义协议 `oc://renderer/...` 加载。

## GUI 插件如何加载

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
- 对应的行为测试：`desktop/shared/plugins/net-proxy/tests/test.ps1`。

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
- 服务器请求 `workspace/configuration`、`workspace/workspaceFolders`、
  `client/registerCapability`、`workspace/applyEdit` 等会得到合理响应；
  `workspace/applyEdit` 一律返回 `{ applied: false }`，插件不会偷偷改文件。
- 插件卸载时会对所有服务器发 `shutdown` / `exit`，然后清理缓存。
- npm 服务器通过 `BUN_BE_BUN=1` + `opencode-cli.exe x --bun` 启动；
  TypeScript 需要 `lib/tsserver.js`，找不到时用 `bun add -g typescript@5` 安装一次。

## 设置存储

- `%APPDATA%\ai.opencode.desktop\opencode.settings`：窗口/onboarding/背景色等。
- 渲染层设置以 `settings.v3` 为 key 持久化（桌面端走主进程存储，不是普通
  `localStorage`）。
- 命令目录以 `command.catalog.v1` 持久化。
- `settings.keybinds` 是 `{ [commandId]: keybindString }`，用户在
  `Settings > Shortcuts` 里的自定义优先于命令默认值。
- `Settings > Extensions > Plugins` 的 GUI 开关按插件 id 记录。

## 升级后怎么查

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
     `COMPOSER` / `EDITOR` / `[data-suggestion-id]`；
   - 跑 `desktop\shared\plugins\enter-newline\tests\test.ps1`；
   - 再跑 `verify.ps1 -Deep`。

## 调查 app.asar 的小工具

`app.asar` 是“8 字节 pickle 头 + JSON 头 + 数据区”：

- 偏移 0：`uint32`，通常为 4；
- 偏移 4：`uint32`，payload 大小；
- 偏移 8：`uint32`，头部字符串长度；
- 偏移 16：JSON 头部，列出每个文件的 `size`、`offset`、`integrity`；
- 数据区起点 = `8 + payload 大小`；
- 文件内容偏移 = 数据区起点 + 条目的 `offset`。

`verify.ps1` 不需要解析头部，只做 ASCII 流式搜索；要抽取具体文件时再按上面的
格式解析。

## 注意

- 这些是 2.3.0–2.5.1 的内部实现，不是稳定 API；升级后以实际安装包为准。
- 不要把个人机器的绝对路径、token、日志内容提交到本仓库。

## OpenCode Desktop 2.6.1（Rune）调查笔记

- 安装目录不再有 `resources/app.asar`；改为主程序 `opencode-desktop.exe`（启动器）、`opencode-desktop.dll`（约 189 MB，含 Rune 运行时、内置插件、Psychoscript API 类型和 manifest schema）、`opencode-cli.exe`、`i18n/*.txt|*.spans`。
- 用户数据目录改为 `%APPDATA%\rune-opencode.stable`（`opencode.sqlite` 等），日志仍可在 `%LOCALAPPDATA%\co.anomaly.opencode` 与 OpenCode 服务日志 `%USERPROFILE%\.local\share\opencode\log\opencode.log` 查看。
- 旧插件目录中原有的 `gui-experimental.cjs` 被服务端直接忽略并打印迁移警告；新 GUI 插件必须在插件目录放 `plugin.toml`（`id/name/version/contract="1.21"/entry="init.js"`、可选 `app`、`capabilities`、`[[stores]]`）和 `init.js`。
- `init.js` 使用 `require("@opencode/plugin")` 的 `defineWindow(ctx)` 和 `require("@opencode/ui")`；窗口上下文注册 API 包括 `AddCommand`、`AddPanel`、`AddSetting(sPage)`、`AddMenuItem`、`AddTitlebarItem`、`AddComposerPill`、`AddSlot`、`AddDialog`、`AddPopover`、`AddWindow` 等（注意 `AddMenubarItem` 只在 app half 的 `defineApp` 上下文里）。
- 插件 UI 构造函数 `ui.row/col/box(props, childrenArray)` 的 children 必须是数组。
- 旧版 2.5.1 的 `app.asar` 可在历史安装包中解包，内含 renderer source map；旧左上角图标是 titlebar 的 `sessions-stack` home 按钮，打开 Home 全部会话界面。2.6.1 的品牌图标注册表里仍保留 `sessions-stack`。
- `AddSlot` 的槽位：`window.overlay` 可用 `pin: { left, top }` 把图标放在标题栏左侧（Sidebar 布局）或覆盖标题栏搜索图标位置（顶部标签页布局）；`sidebar.header` 只在 Sidebar 布局渲染，可用来探测当前布局；`session.header` 可放会话标题栏按钮；`new-session.composer.after` / `home.main` 可放新会话页控件。`AddTitlebarItem` 是标题栏右侧的更新/下载胶囊位置，不适合放普通功能入口。暗色主题下标题栏背景是 `bg-weak`（#080808），`bg-base` 是 #161616，`bg-strong` 更亮。
- 会话移动接口：`POST /api/session/{id}/move`，body `{ "directory": "..." }`；会话更新 `PATCH /api/session/{id}`（`title`、`archived`）；删除 `DELETE /api/session/{id}`。
- 新 Rune 设置存于 SQLite `state` 表的 `opencode.global.dat` / `settings.v3`；`navigation.mode` 支持 `tabs`（顶部标签页）与 `sessions`（侧边栏会话列表）。
- 后续消息（插话）投递：系统 `Settings > General > 后续消息行为`（`followUpBehavior`）只控制默认的 `引导 / 加入队列`；命令表里有 `prompt.submit`、`prompt.submit.alternate`（与系统默认相反）、`prompt.submit.first` 等，但快捷键页不单独列出这些 prompt 提交命令。`enter-newline` 用 `Composer.Delivery()` 判断当前默认投递，再决定调用 `prompt.submit` 还是 `prompt.submit.alternate`。
- 插件命令可改键：`CommandsService` 只有 `Run(commandId, input?)` 和 `Keybind(commandId)`（只读有效键位），没有写键位 API。通过 `AddCommand`（`section: "prompt"`、`editable: true`）发布的插件命令会自动出现在 `Settings > Shortcuts（快捷键） > 提示` 分组，按功能名列出有效键位，点击后可录制新按键或「解除绑定」。用户覆盖值存在 SQLite `state` 的 `settings.v3` → `keybinds`（命令 id 形如 `<plugin>.<id>`，初始为 `{}`）。`hidden: true` 只隐藏命令面板条目，不影响快捷键页展示；没有 `bind` 的命令也会以「未设置」列出。`enter-newline` 2.3.0 据此提供四个可改键功能（插入换行 / 插话发送 / 加入队列发送 / 跟随系统设置发送），命令标题不写死键名。
