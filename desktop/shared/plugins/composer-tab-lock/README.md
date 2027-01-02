# composer-tab-lock

让 OpenCode Desktop 的主输入框（composer）里的 `Tab` / `Shift+Tab` 不再把键盘焦点移到其他控件。

## 它做什么

- 仅在主输入框激活且获得焦点、并且没有打开选择器弹层时吞掉 `Tab` / `Shift+Tab`；
- 默认绑定 `tab, shift+tab`（可在 `Settings > Shortcuts > 提示` 搜索「保持输入框焦点」改键或解除绑定）；
- 不插入任何文字，光标和滚动位置留在原处；
- 补全 / `@` / `/` 弹层打开时，`Tab` 仍优先用于选择补全项；
- 焦点不在主输入框时返回 `false`，其他界面的 `Tab` 导航照常工作。

## 要求

- OpenCode Desktop 2.6.x（Rune / Psychoscript 插件运行时）；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+。

## 安装

```powershell
powershell -File .\desktop\shared\plugins\composer-tab-lock\install.ps1
```

安装后运行 `opencode-cli.exe reload` 让服务端重读配置；然后在 `Settings > Extensions > Plugins` 里确认信任并启用 `Composer Tab Lock`（已在列表里时可点该行的「重新加载」；新装插件若没有自动出现就重启 OpenCode Desktop）。`Ctrl+R` 在 Desktop 2.6.x 是重命名当前会话，不是重载。

安装脚本只把插件目录的绝对路径合并进 `%USERPROFILE%\.config\opencode\opencode.json`（保留已有条目和对象形式的插件项，第一次修改前备份），不修改快捷键或其他配置。插件不需要 `server-write` 能力。

验证：

```powershell
powershell -File .\desktop\shared\plugins\composer-tab-lock\verify.ps1 -Deep
```

## 限制

- 只处理主输入框。设置搜索、重命名、引用/评论浮层编辑框、文件/行评论编辑框等其他输入框的 `Tab` 行为不变。
- 依赖 Desktop 的插件命令与快捷键分发；大版本升级后如果按键不再生效，先运行自检。

内部依赖和调查记录见 [`docs/desktop-internals.md`](../../../../docs/desktop-internals.md)。

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\composer-tab-lock\install.ps1 -Uninstall
```

卸载后在 `Settings > Extensions > Plugins` 关闭或重启 Desktop。
