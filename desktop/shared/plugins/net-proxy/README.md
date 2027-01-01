# net-proxy

在 OpenCode Desktop 的输入框上方加一个代理开关，随时切换「走代理 / 直连 / 不干预」。

它管理的是 OpenCode 服务进程的 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY`。模型请求、WebFetch、WebSearch 都从这个进程发出，因此切换不需要重启，也不需要中间人证书。它不会修改系统或用户级环境变量，没有守护进程、监听端口或开机启动项。

## 安装

要求：

- OpenCode Desktop 2.6.1+（Psychoscript 插件运行时，`plugin.toml` + `init.js` + 服务端 `index.ts`）；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+；
- 一个 HTTP 代理地址；默认是 `http://localhost`（不预设端口），请改成你的实际代理地址，例如 `http://localhost:<PROXY_PORT>`。

在仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\net-proxy\install.ps1
```

脚本会把插件目录的绝对路径加入 `%USERPROFILE%\.config\opencode\opencode.json`，保留已有条目，并在第一次修改前备份为 `opencode.json.bak`。安装后运行 `opencode-cli.exe reload` 让服务端重读配置，然后在 `Settings > Extensions > Plugins` 里启用 `Net Proxy` 并确认信任（需要 `server-write` 能力）；已在列表里时可点该行的「重新加载」，仍未出现就重启 OpenCode Desktop。

这个插件面向 Desktop。CLI/TUI 默认不启用，只有 `OPENCODE_CLIENT=desktop` 时才会生效。

> 安装和自检脚本目前只在 Windows 上验证过。插件代码本身不依赖操作系统。

## 使用

输入框上方会出现一个胶囊。会话里它在输入框上方；还没有会话时（新会话页，也就是
第一轮消息发出之前），同一个开关也会出现在新会话的输入框上方，可以先选好代理
再发第一条消息。原生 Home 视图会在会话列表上方再显示一次同一个开关。

| 胶囊显示 | 含义 |
| --- | --- |
| `代理: 自动` | 不干预，沿用进程原本继承的环境 |
| `代理: 开` | 已强制走代理（绿色） |
| `代理: 关` | 已强制直连 |
| `代理: 中断·直连` | 想走代理，但上游连不上，已按直连运行（红色） |

点开胶囊选择「走代理 / 直连 / 不干预」。也可以用 `/proxy on|off|auto`，或按 `Ctrl/Cmd+Shift+P` 调用命令面板。

切换后约 1 秒内对**新请求**生效。Desktop 没开时修改也可以，下次启动会直接按保存的状态应用。

## 改上游地址

默认上游是 `http://localhost`（不预设端口）。把你的本地代理地址填进去：

```powershell
.\desktop\shared\plugins\net-proxy\net-proxy.cmd upstream http://localhost:<PROXY_PORT>
```

状态保存在：

```
%USERPROFILE%\.config\opencode\net-proxy.json
```

或在设置了 `XDG_CONFIG_HOME` 时保存在 `$XDG_CONFIG_HOME/opencode/net-proxy.json`：

```json
{ "mode": "auto", "upstream": "http://localhost:<PROXY_PORT>" }
```

`upstream` 会原样保存。如果 URL 带账号密码，它们也会在这个文件里；插件日志只打印协议、主机和端口，不打印账号密码。

## 命令行

不用 GUI 也能切换：

```powershell
.\desktop\shared\plugins\net-proxy\net-proxy.cmd on
.\desktop\shared\plugins\net-proxy\net-proxy.cmd off
.\desktop\shared\plugins\net-proxy\net-proxy.cmd auto
.\desktop\shared\plugins\net-proxy\net-proxy.cmd status
```

## 三种模式

| 模式 | 行为 |
| --- | --- |
| `auto`（默认） | 不管理，保留服务进程继承的 `HTTP(S)_PROXY` |
| `proxy` | 把 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY`（含小写）设为上游地址 |
| `direct` | 删除上述变量，强制直连 |

`auto` 是「不管理」，不等于直连。如果进程启动时本来就带着代理变量，`auto` 下这些变量仍然生效。

`NO_PROXY` 不修改。

## 自检

Desktop 升级后如果胶囊消失或插件加载失败：

```powershell
powershell -File .\desktop\shared\plugins\net-proxy\verify.ps1 -Deep
```

检查内容包括 `plugin.toml` / `init.js` / `index.ts` 是否齐全、manifest 字段与能力声明、全局配置是否指向本目录、服务端插件条目、代理状态文件是否合法，以及 `-Deep` 的 ComposerPill/RPC 契约。全部 `PASS` 说明文件与配置完整；界面上的胶囊和菜单还需要实际点一次确认。已在 OpenCode Desktop 2.6.1 / 2.6.3 / 2.6.7（Windows）上复核 `verify.ps1 -Deep`。

## 限制

- 窗口端使用 Psychoscript 的 `AddComposerPill` / `AddSlot` / `Server.RpcAsync` API，服务端沿用 TypeScript RPC；Desktop 升级后可能需要小幅调整。失效表现为胶囊消失或菜单异常，不会静默改变网络走向。
- 会话页和新会话页都由 `AddComposerPill` 显示同一个开关（Desktop 2.6.7 的草稿 composer 也会渲染 composer pill），Home 视图用 `home.main` 槽位显示一次；不再使用 `new-session.composer.after`，否则 2.6.7 的新会话页会出现两个重复的代理开关。Desktop 改掉 `home.main` 槽位时只影响 Home 视图，会话和新会话页里的胶囊不受影响。`@opencode/ui` 的 `ui.row`/`ui.col` 子节点必须传数组，传成可变参数会出现空菜单。
- 代理变量作用于服务进程的 `fetch`。使用 WebSocket transport 的 provider 可能不读取这些变量。
- 切换只影响新请求，正在流式输出的响应不会迁移。
- 切换到 `proxy` 时会先对上游做一次 1.5 秒 TCP 探测；连不上就按直连运行，胶囊显示 `代理: 中断·直连`。运行中不会自动复检，代理中途挂掉后需要手动切到直连。
- 探测只判断端口可达，不校验认证或节点质量。
- 状态文件属于全局配置，多个 profile 共用；内容只有模式和上游地址。上游 URL 的账号密码（如果有）会原样保存在这里，不会写进日志。
- 服务端每秒对状态文件做一次 `stat` 检查是否有外部修改；只读元数据，不写文件。切换本身只改进程内的环境变量，点开关时才写一次 JSON。
