# composer-tab-lock

让 OpenCode Desktop 的主输入框（composer）里的 `Tab` / `Shift+Tab` 不再把键盘焦点跳到别的控件。

## 问题

OpenCode Desktop 2.6.x（Rune）的主输入框在补全弹层没打开时，按 `Tab` / `Shift+Tab` 会把键盘焦点移到其他控件，打字时误触后必须再用鼠标点回输入框。`Settings > Shortcuts` 里没有“禁用 Tab 切换焦点”的原生选项，也没有可绑定的空动作；本插件用窗口插件的可编辑命令拦住主输入框里的这两个键。

## 行为

- 仅在主输入框激活且获得焦点、并且没有打开选择器弹层时吞掉 `Tab` / `Shift+Tab`；
- 默认绑定 `tab, shift+tab`（可在 `Settings > Shortcuts > 提示` 搜索「保持输入框焦点」改键或解除绑定）；
- 不插入任何文字，光标和滚动位置留在原处；
- 补全 / `@` / `/` 弹层打开时，`Tab` 仍优先用于选择补全项；
- 焦点不在主输入框时返回 `false`，其他界面的 `Tab` 导航照常工作。

## 安装

```powershell
powershell -File .\desktop\shared\plugins\composer-tab-lock\install.ps1
```

安装后运行 `opencode-cli.exe reload` 让服务端重读配置；然后在 `Settings > Extensions > Plugins` 里确认信任并启用 `Composer Tab Lock`（已在列表里时可点该行的「重新加载」；新装插件若没有自动出现就重启 OpenCode Desktop）。`Ctrl+R` 在 Desktop 2.6.x 是重命名当前会话，不是重载。

验证 / 卸载：

```powershell
powershell -File .\desktop\shared\plugins\composer-tab-lock\verify.ps1 -Deep
powershell -File .\desktop\shared\plugins\composer-tab-lock\install.ps1 -Uninstall
```

安装脚本只把插件目录的绝对路径合并进 `%USERPROFILE%\.config\opencode\opencode.json`（保留已有条目和对象形式的插件项，第一次修改前备份），不修改快捷键或其他配置。

## 说明

- 不依赖 `server-write` 或其他能力；纯窗口端 Psychoscript 插件；
- 只处理主输入框。设置搜索、重命名、引用/评论浮层编辑框、文件/行评论编辑框等其他输入框的 `Tab` 行为不变；
- Desktop 2.6.x 主窗口是 Rune 原生 UI（不是 Chromium/WebView），没有浏览器式 `tabindex` 或 Chromium 开关；插件 API 也没有全局按键捕获钩子，因此无法由本插件覆盖主输入框以外的字段（调查记录见 `docs/desktop-internals.md`）；
- 如果将来某个版本把「焦点遍历」做成开关，或者桌面端原生支持自定义 Tab 行为，可以改用原生设置并停用本插件。
