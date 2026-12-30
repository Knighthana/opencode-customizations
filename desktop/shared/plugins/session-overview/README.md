# session-overview

在 OpenCode Desktop 窗口左上角恢复「任务全览」入口：点击后在一个界面里搜索、打开、切换、改名、归档或删除全部会话。

旧版 OpenCode Desktop 左上角有 `sessions-stack` 图标和 Home 全部会话界面；2.6.1 的 Rune 界面没有保留这个入口。这个插件用 `window.overlay` 槽位把同款图标放回左上角，并用 `AddDialog` 提供「任务全览」面板。

## 版本建议

- **OpenCode Desktop 2.6.1**：**推荐安装并默认启用**。2.6.1 没有原生 Home / 任务全览入口，插件补回左上角图标、`Alt+Home` 和全部会话管理面板。
- **OpenCode Desktop 2.6.3 及以后**：**可选安装，推荐不安装**。2.6.3 原生恢复了 Home 入口、`Alt+Home` / `Cmd+B` 快捷键，并把 Settings 移到 Home；继续启用本插件会造成左上角或标题栏图标重复 / 覆盖，且 `Alt+Home` 与原生快捷键冲突。
  - 已经安装的用户：在 `Settings > Extensions > Plugins` 关闭 **Session Overview** 开关（或在该行点「重新加载」/重启 Desktop），需要彻底移除时运行 `install.ps1 -Uninstall`。
  - 只有确实需要插件的全部会话搜索 / 状态筛选面板时，才在 2.6.3+ 上考虑启用。2.6.7 上已验证插件仍能加载、左上角图标能打开任务全览面板（搜索、列表和操作按钮正常），但图标位置与原生 Home 重叠、`Alt+Home` 也与原生快捷键冲突。

## 安装

要求：

- OpenCode Desktop 2.6.1+（Psychoscript 插件运行时）；2.6.3+ 请先看上面的版本建议；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+。

在仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\session-overview\install.ps1
```

安装后运行 `opencode-cli.exe reload` 让服务端重读配置，然后在 `Settings > Extensions > Plugins` 里启用 `Session Overview` 并确认信任（需要 `server-write` 能力，用于改名/归档/删除会话）；已在列表里时可点该行的「重新加载」，仍未出现就重启 OpenCode Desktop。

## 使用

- 左上角 `sessions-stack` 图标：打开「任务全览」。
- 快捷键 `Alt+Home`：也可以打开。
- 面板顶部可以按标题、目录或会话 ID 搜索；按「全部 / 运行中 / 需关注」筛选。
- 每一行可以直接点开或点「打开」，也可以用「改名 / 归档 / 删除」管理会话。
- 行首圆点显示状态：运行中、等待权限/回答、出错或空闲。

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\session-overview\install.ps1 -Uninstall
```

然后在 `Settings > Extensions > Plugins` 关闭或重启 Desktop。

## 自检

```powershell
powershell -File .\desktop\shared\plugins\session-overview\verify.ps1 -Deep
```

检查 `plugin.toml` / `init.js`、manifest 字段、核心槽位与 API 调用，以及全局配置是否指向本目录。

## 限制

- 依赖 Psychoscript 的 `Sessions`、`Tabs`、`Dialog`、`Server`、`AddSlot`、`AddDialog` API；Desktop 大版本升级后可能需要调整。
- 列表使用 `Sessions.List({ server: "*" })`，只显示 App 已加载的会话；归档会话是否显示取决于 App 的列表数据。
- 归档和删除通过服务端 `PATCH/DELETE /api/session/:id` 完成，失败时会弹出错误提示，不会静默假装成功。
- 依赖 `window.overlay`：Sidebar 布局在标题栏左侧原生图标旁显示图标按钮；顶部标签页布局在 2.6.1 上用任务全览图标替换会话搜索按钮位置，在 2.6.3+（含 2.6.7）上原生的 Home 按钮（同样是 `sessions-stack` 图标）排在搜索按钮之前，固定 `left: 52` 的覆盖层会盖住原生 Home 图标而不是搜索图标；因此搜索图标仍会显示，原生 Home 按钮和 `Alt+Home` 被插件入口占用。
- 已在 OpenCode Desktop 2.6.1 与 2.6.7（Windows）上验证加载和任务全览面板；Desktop 2.6.3+ 原生 Home 已回归，按上面的版本建议应保持禁用。

实现原理和内部依赖见 [`docs/desktop-internals.md`](../../../../docs/desktop-internals.md)。
