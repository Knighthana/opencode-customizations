# enter-newline

给 OpenCode Desktop 的输入框加一个可改键的 **「插入换行」** 命令：默认按 `Enter`
插入换行，而不是直接发送。

2.4.0 起插件只负责这一个功能。Desktop 2.6.x 的插件 API 不允许第三方插件调用内置的
`prompt.submit*` 命令，也没有“按指定投递方式提交草稿”的接口，所以插话、加入队列和
跟随系统设置发送改由 Desktop 原生按键处理；配置方法见下一节。

> **Desktop 2.6.5+（含 2.6.7）想同时保留 `Enter` 和 `Shift+Enter` 换行时：** 继续启用本插件，
> 在 `Settings > Shortcuts > Prompt` 解除 `prompt.submit` 的绑定并保留原生 `prompt.newline`
> 默认 `Shift+Enter`；插件负责 `Enter`，原生负责 `Shift+Enter`。只想要 `Enter` 换行时也可改用
> 原生 `prompt.newline = Enter` 并卸载本插件，但原生 `Shift+Enter` 会一同被替换。详见下文。

## Desktop 2.6.1 / 2.6.3 上怎么配

先了解 Desktop 2.6.1 与 2.6.3 的原生提交规则（`Settings > General > 后续消息行为`，下文简称
“后续消息行为”；两版行为一致）：

| 操作 | Desktop 2.6.1 / 2.6.3 原生行为 |
| --- | --- |
| `Enter` | 默认提交方式：按“后续消息行为”引导或加入队列；被下面的“插入换行”命令拦截时插入换行 |
| `Shift+Enter` | 原生换行 |
| `Ctrl+Enter` / `Cmd+Enter` | 与“后续消息行为”**相反**的投递：设置是“引导”时排队，设置是“加入队列”时引导 |
| `Alt+Enter` | 运行中**始终**优先加入队列（不看“后续消息行为”） |
| `Alt+Shift+Enter`（Windows/Linux） | 原生原地提交：按默认投递，但不把已向上滚动的时间线拉回底部 |
| 输入框发送按钮 / 其他默认提交 | 按“后续消息行为”投递 |

按你想要的效果选择配置：

| 你想要的 | `Settings > General > 后续消息行为` | 说明 |
| --- | --- | --- |
| `Enter` 换行、`Ctrl+Enter` 运行中插话引导、`Alt+Enter` 运行中加入队列 | **加入队列（Queue）** | 保留插件的 `Enter` 换行；`Ctrl+Enter` 走原生反向投递变为引导；`Alt+Enter` 原生排队。代价是界面发送按钮等默认提交在运行中也会排队 |
| `Enter` 换行、`Ctrl+Enter` 加入队列（不追求用键盘直接插话） | **引导（Steer）** | `Ctrl+Enter` 走原生反向投递变为排队；`Alt+Enter` 始终排队；默认发送按钮保持引导 |
| `Enter` 作为原生发送键（按后续消息行为）、`Ctrl+Enter` 加入队列 | **引导（Steer）**，并在 `Settings > Shortcuts > 提示` 清除或改掉「插入换行」的 `Enter` 绑定（或禁用插件） | 释放 `Enter` 后回到 Desktop 原生默认行为 |
| 任意键触发插话 / 加入队列 / 跟随系统设置发送，或让 `Alt+Enter` 插话引导 | 2.6.1 / 2.6.3 暂不支持 | 需要上游提供受支持的提交 API 或允许插件调用 `prompt.submit*`，见 [`docs/compatibility.md`](../../../../docs/compatibility.md) |

空闲（没有运行中的轮次）时，`Ctrl+Enter`、`Alt+Enter` 和默认提交都直接发送。

## Desktop 2.6.5+（含 2.6.7，已实测）

上游 2.6.5 在 `Settings > Shortcuts > Prompt`（中文界面「快捷键 > 提示」）原生开放了
`prompt.submit`（Send prompt）、`prompt.newline`（Insert newline）、
`prompt.submit.alternate`、`prompt.submit.first`、`prompt.submit.inPlace` 五个可改键动作。
Desktop 2.6.5+ 的 composer 会先分发原生 Prompt 动作，再分发插件快捷键（2.6.7 源码顺序为
`prompt.submit.first` → `prompt.submit.inPlace` → `prompt.submit.alternate` →
`prompt.submit` → `prompt.newline`），因此原生默认的 `prompt.submit`（`Enter`）会抢在插件的
`Enter` 绑定之前执行。2.6.7 上实测：不解除 `prompt.submit` 时按 `Enter` 会直接发送消息，
不触发本插件。

### 推荐：插件负责 `Enter`，原生负责 `Shift+Enter`（同时保留两种换行键）

以 `后续消息行为 = 加入队列（Queue）` 为例，在 `Settings > Shortcuts > Prompt` 中：

1. 解除 `prompt.submit` 的 `Enter` 绑定（或设为 `none`）；**不要**设为 `Mod+Enter` /
   `Mod+Shift+Enter`：`prompt.submit.alternate` 默认同时占用 `Mod+Enter` /
   `Mod+Shift+Enter` 并先分发，`Mod+Enter` 会抢占反向投递。
2. 保留 `prompt.newline` 默认 `Shift+Enter`（不要把它录成 `Enter`）。
3. 保留 `prompt.submit.alternate` 默认 `Ctrl/Cmd+Enter`（与“后续消息行为”相反，Queue 时
   运行中即插话引导）和 `prompt.submit.inPlace` 默认 `Alt+Shift+Enter`（Windows/Linux，
   原地默认投递）。
4. 保持 `enter-newline` 启用。它的「插入换行」默认绑定 `Enter`，在 `prompt.submit` 未绑定
   `Enter` 后不会再被原生抢占。
5. `Alt+Enter` 的原生默认 `prompt.submit.first`（“排到最前”）会插到队列**最前**，不是队尾
   （`SubmitMode::QueueFirst`，经 `first_queued` / `enqueue_prompt_first` 插队首）。若希望
   `Alt+Enter` 按队列尾部追加：保持 `后续消息行为 = Queue`，解除 `prompt.submit.first` 的
   绑定，再把 `prompt.submit` 录成 `Alt+Enter`；这样 `Alt+Enter` 走默认投递，运行中追加
   队尾（若改成“引导”会随之变成插话引导，2.6.7 没有无条件的始终 Queue 且队尾的原生
   动作）。若接受 `Alt+Enter` 插队首，保留 `prompt.submit.first` 默认 `Alt+Enter`、
   `prompt.submit` 未绑定即可。

本方案最终 `settings.v3.keybinds` 只需 `{"prompt.submit":"none"}`（若之前改过
`prompt.submit.alternate`，在界面点该行右侧恢复图标或重置快捷键后重新解绑
`prompt.submit`；其余保持默认）。2026-12-26 本机按此方案实测：`Enter` 和 `Shift+Enter`
都插入换行，`Ctrl+Enter` 正常发送。

> **为什么不能只录 `Enter` 到 `prompt.newline` 来同时保留两个键：** Settings > Shortcuts
> 里录制新键会替换该动作的整个绑定，不是追加并列键；行右侧的 `+` 是给当前绑定追加下一段
> 形成多段按键序列，不是第二个并列快捷键。把 `prompt.newline` 录为 `Enter` 会让原来的
> `Shift+Enter` 一并消失。

### 原生-only 备选（只保留 `Enter` 换行，失去 `Shift+Enter`）

只想要 `Enter` 换行、不需要 `Shift+Enter` 时：

1. 运行 `install.ps1 -Uninstall` 从 `opencode.json` 移除本插件（或在
   `Settings > Extensions > Plugins` 关闭 `Enter Newline`）；
2. 在 `Settings > Shortcuts > 提示` 把原生 **Insert newline**（默认 `Shift+Enter`）录制为
   `Enter`；出现冲突提示（`Send prompt` 和插件「插入换行」都占用 `Enter`）时选择
   **Replace**。结果：`settings.v3.keybinds` 为
   `{"prompt.newline":"enter","prompt.submit":"none"}`；
3. 插件卸载前还会残留一个 `"enter-newline.newline":"none"`；卸载后在快捷键页点「重置为
   默认值」再重新录制一次 `Insert newline = Enter` / Replace，即可得到干净的
   `{"prompt.newline":"enter","prompt.submit":"none"}`；
4. 保留默认 `Ctrl+Enter`（另一种方式发送，引导/排队）、`Alt+Shift+Enter`（发送时不滚动
   到底部）。`Alt+Enter` 的 `prompt.submit.first` 见上文“排到最前 / 队尾”说明。

本机 2026-12-26 也实测过该 native-only 方案：`Enter` 换行、`Ctrl+Enter` 发送并保留换行，
但 `Shift+Enter` 因绑定被替换而失效。不要把 `prompt.submit` 改到 `Mod+Enter`：默认的
`prompt.submit.alternate` 已经占用 `Mod+Enter` / `Mod+Shift+Enter`，且源码分发顺序是
`SubmitFirst`、`SubmitInPlace`、`SubmitAlternate`、`Submit`、`Newline`，所以 `Mod+Enter`
仍会命中 `alternate`。

2.6.1 / 2.6.3 没有这组可改键动作，也没有原生 `prompt.newline` 抢占按键，仍按上一节安装
并使用本插件。

## 功能与按键

| 功能 | 默认按键 | 行为 |
| --- | --- | --- |
| 插入换行 | `Enter` | 通过 `Composer.InsertText("\n")` 在光标处插入换行 |
| `Shift+Enter` | 不变 | 客户端原生换行快捷键 |
| 其他提交键 | — | 由 Desktop 原生规则处理，见上一节 |

输入框之外按 `Enter` 没有影响。输入框没有焦点、中文输入法正在组词、或者补全 / 选择器
弹层打开时，插件返回 `false` 不拦截按键。

## 自定义按键

1. 打开 `Settings > Shortcuts`（中文界面为 `Settings > 快捷键`）；
2. 搜索“换行”或 `Enter`，在「提示 / prompt」分组找到「插入换行」；
3. 点击右侧的快捷键按钮，录制新按键，或点「解除绑定」。

解除绑定后 `Enter` 恢复 Desktop 自己的默认提交行为。键位保存在 Desktop 的设置
（`settings.v3.keybinds`）里，不写进 `opencode.json`。2.6.1 / 2.6.3 上不能再自定义“插话
发送 / 加入队列发送 / 跟随系统设置发送”的独立键位，原因见上一节和“限制”。

## 安装

要求：

- OpenCode Desktop 2.6.1+（Rune / Psychoscript 插件运行时，`plugin.toml` + `init.js`）；
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+；
- **Desktop 2.6.5+（含 2.6.7）推荐保持本插件启用负责 `Enter`**，同时解除 `prompt.submit`
  绑定、保留原生 `prompt.newline` 默认 `Shift+Enter`；只想要 `Enter` 换行时可改用原生-only
  并卸载本插件（见上文）。2.6.1 / 2.6.3 按上面的配置表调整“后续消息行为”。

在仓库根目录执行：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1
```

脚本会把插件目录的绝对路径加入 `%USERPROFILE%\.config\opencode\opencode.json`，
保留已有的插件条目，并且只在第一次修改前备份为 `opencode.json.bak`。用 PowerShell 7+
的话，把命令里的 `powershell` 换成 `pwsh`。安装结束时输出的按键提示按 Desktop 2.6.1 /
2.6.3 的原生规则说明。

然后运行 `opencode-cli.exe reload` 让服务端重读配置，再在
`Settings > Extensions > Plugins` 里启用 `Enter Newline`（首次启用或插件文件
变化后会要求确认信任）；已在列表里的插件可点该行的「重新加载」，仍未生效就重启
OpenCode Desktop。启用后「插入换行」会出现在 `Settings > Shortcuts` 的「提示 / prompt」分组。

> 安装和自检脚本目前只在 Windows 上验证过。插件代码本身不依赖操作系统。

## 卸载

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\install.ps1 -Uninstall
```

然后在 `Settings > Extensions > Plugins` 关闭或重启 Desktop。卸载后 `Enter` 恢复
Desktop 原生行为。

## 自检

Desktop 升级后如果按键行为恢复默认，跑一次：

```powershell
powershell -File .\desktop\shared\plugins\enter-newline\verify.ps1 -Deep
```

`-Deep` 会检查 `plugin.toml` / `init.js`、manifest 字段、「插入换行」命令的默认按键、
可改键标记、守卫调用、配置是否指向本目录，以及是否误用了非内置插件不能调用的
`Commands.Run` 或已删除的 `steer` / `queue` / `system` 命令。全部 `PASS` 说明文件、
配置和代码结构完整；实际按键仍需要在输入框里确认一次。

## 限制

- 2.6.1 / 2.6.3 的 Psychoscript API 中，`Commands.Run` 对安装的第三方插件只允许
  运行插件自己的命令；插件调用内置 `prompt.submit` / `prompt.submit.alternate` 会失败。
  `Composer` 服务只提供只读的 `Delivery()` 和 `SendAttachment`，没有按指定投递方式
  提交草稿的方法。
- 因此 2.4.0 移除了 2.3.0 的 `steer` / `queue` / `system` 命令；它们在 Rune 2.6.x
  上无法工作，留在快捷键页只会误导用户。
- `Alt+Enter` 在 Desktop 2.6.1 / 2.6.3 原生就是“运行中始终优先排队”，不受
  “后续消息行为”影响；当前配置无法把它变成插话引导。
- `Enter` 原生默认提交已被「插入换行」占用。把“后续消息行为”设为“加入队列”能换来
  `Ctrl+Enter` 插话引导，但发送按钮等默认提交入口在运行中也会排队。
- 当前代码在 OpenCode Desktop 2.6.1 / 2.6.3（Windows）上通过 `verify.ps1 -Deep`；2.6.1
  的提交键位与 `Commands.Run` 权限限制已对照上游 `v2.6.1` 源码复核。完整按键行为仍需
  在界面中确认。等上游提供提交 API 后可以恢复四个可改键功能。
- Desktop 2.6.5+（已实测 2.6.7）的原生 prompt 快捷键先于插件命令分发：默认 `prompt.submit`
  占用 `Enter` 时本插件无法拦截 `Enter`，必须解除 `prompt.submit` 绑定本插件才能接管
  `Enter`；同时 Settings 录制新键会替换整个绑定，把 `prompt.newline` 录成 `Enter` 会使
  `Shift+Enter` 失效（详见上文两种方案）。
- 原生-only 方案卸载本插件后 `verify.ps1 -Deep` 的 `config points at this plugin` 会按
  预期失败（与 `msys-shell` 未安装时相同），表示配置已不再加载本插件；混合方案保持安装
  时自检正常。

实现原理和内部依赖见 [`docs/desktop-internals.md`](../../../../docs/desktop-internals.md)，
版本变化见 [`docs/compatibility.md`](../../../../docs/compatibility.md)。
